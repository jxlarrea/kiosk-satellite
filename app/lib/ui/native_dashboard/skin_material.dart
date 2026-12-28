import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'dashboard_skins.dart';

/// A card drawn in a skin's material: its shadows, the blur behind it,
/// its fill, highlights and inner shadows, and its border, all in one
/// painter, with [child] clipped to its shape. The card's state, on,
/// pressed or unavailable, picks the layers the skin sets for it. Blur is
/// left out where [blur] is false, as on a slow device.
class SkinCardShell extends StatefulWidget {
  const SkinCardShell({
    super.key,
    required this.material,
    required this.radius,
    required this.child,
    this.on = false,
    this.unavailable = false,
    this.blur = true,
    this.smooth = true,
    this.fill,
    this.skin = '',
  });

  /// The skin the material is of, by the Skin setting's value: what it
  /// bakes is let go with that skin ([SkinMaterialPainter.forgetBakesExcept]).
  final String skin;

  final SkinMaterial material;
  final double radius;
  final Widget child;
  final bool on;
  final bool unavailable;
  final bool blur;

  /// Superellipse corners where the skin asks for them. False draws round
  /// corners instead, cheaper on a slow GPU.
  final bool smooth;

  /// A card's own background color, in place of the skin's fill.
  final Color? fill;

  @override
  State<SkinCardShell> createState() => _SkinCardShellState();
}

class _SkinCardShellState extends State<SkinCardShell> {
  bool _pressed = false;

  void _press(bool down) {
    if (_pressed != down) setState(() => _pressed = down);
  }

  @override
  Widget build(BuildContext context) {
    var m = widget.material.forState(
      on: widget.on,
      pressed: _pressed,
      unavailable: widget.unavailable,
    );
    final own = widget.fill;
    if (own != null) m = m.merge(SkinMaterial(fill: SkinPaint(color: own)));
    if (!widget.smooth && m.squircle) m = m.rounded();
    final radii = m.radii(widget.radius);
    // Flutter's own clips for these shapes: a general path clip costs a
    // frame of its own on a slow GPU, as on the Echo Show 5.
    Widget clip(Widget child) => m.squircle
        ? ClipRSuperellipse(borderRadius: radii, child: child)
        : ClipRRect(borderRadius: radii, child: child);
    final blur = widget.blur ? m.blur : null;
    // The tree keeps one shape in every state: a pressed look that added a
    // layer would build the card's content again under the finger, and a
    // template card's own tap would be lost with it.
    final base = widget.material;
    final blurs =
        widget.blur &&
        [
          base,
          base.on,
          base.pressed,
          base.unavailable,
        ].any((s) => (s?.blur ?? 0) > 0);
    // What makes this card's material differ from another's of the same
    // skin and size: its state and own color. The layers under the
    // content are baked once per key and size.
    final key =
        '${widget.skin}\n'
        '${identityHashCode(widget.material)}|${widget.on}|$_pressed|'
        '${widget.unavailable}|${own?.toARGB32()}|${widget.smooth}|'
        // An image that finished decoding bakes the material again.
        '${dashboardSkins.version}';
    Widget card = CustomPaint(
      painter: SkinMaterialPainter(
        m,
        radii,
        under: true,
        bakeKey: key,
        ratio: MediaQuery.devicePixelRatioOf(context),
      ),
      foregroundPainter: SkinMaterialPainter(m, radii, under: false),
      child: clip(widget.child),
    );
    if (blurs) {
      card = Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: clip(
              BackdropFilter(
                enabled: (blur ?? 0) > 0,
                filter: ui.ImageFilter.blur(
                  sigmaX: blur ?? 0,
                  sigmaY: blur ?? 0,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          card,
        ],
      );
    }
    // Skip Opacity when no state of this material uses alpha < 1.0:
    // RenderOpacity sets alwaysNeedsCompositing even at full alpha, while
    // materials that fade on press/on/unavailable keep Opacity mounted so
    // pointer-down never changes tree shape under an active tap.
    final fades = [
      base,
      base.on,
      base.pressed,
      base.unavailable,
    ].any((s) => (s?.opacity ?? 1) < 1);
    if (fades) {
      card = Opacity(opacity: m.opacity.clamp(0.0, 1.0), child: card);
    }
    if (!widget.material.reactsToPress) return card;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _press(true),
      onPointerUp: (_) => _press(false),
      onPointerCancel: (_) => _press(false),
      child: card,
    );
  }
}

/// Paints a [SkinMaterial]: [under] the card's content its outer shadows,
/// tint, fill, highlights and inner shadows, and over it its border, so
/// the border stays crisp over a picture that fills the card.
class SkinMaterialPainter extends CustomPainter {
  const SkinMaterialPainter(
    this.m,
    this.radii, {
    required this.under,
    this.bakeKey,
    this.ratio = 1,
  });

  final SkinMaterial m;
  final BorderRadius radii;
  final bool under;

  /// With a key, the layers under the content are drawn once into an
  /// image, per key, size and pixel ratio, and each frame after only
  /// copies it: blurred shadows cost a frame of their own on a slow GPU,
  /// and an image costs next to nothing.
  final String? bakeKey;
  final double ratio;

  /// The baked materials, newest last. The oldest go past [_bakeLimit].
  static final _bakes = <String, ui.Image>{};

  /// Bytes the baked materials may take together, newest kept: less on a
  /// device with little memory ([small]), and that much again for each
  /// plugin skin worn at once ([skins]). One budget for two skins had
  /// each push the other's shadows out, baked again every time its
  /// dashboard took the screen.
  static int get _bakeBudget => (small ? 6 : 16) * 1024 * 1024 * skins;

  /// How many plugin skins the dashboards wear at once, 1 at least. Set by
  /// the skins worn.
  static int skins = 1;

  /// Set by the cards from the dashboards' manager.
  static bool small = false;

  /// Lets go of every baked material.
  static void forgetBakes() {
    for (final image in _bakes.values) {
      image.dispose();
    }
    _bakes.clear();
    _bakeBytes = 0;
  }

  /// Lets go of the baked materials of every skin but those in [worn], as
  /// when the last dashboard in a skin closes. A bake's key starts with
  /// its skin ([SkinCardShell.skin]).
  static void forgetBakesExcept(Set<String> worn) {
    _bakes.removeWhere((id, image) {
      final end = id.indexOf('\n');
      if (end >= 0 && worn.contains(id.substring(0, end))) return false;
      _bakeBytes -= _bytes(image);
      image.dispose();
      return true;
    });
  }

  /// The skins with baked materials kept, for the tests.
  @visibleForTesting
  static Set<String> get bakedSkins => {
    for (final id in _bakes.keys)
      if (id.indexOf('\n') case final end when end >= 0) id.substring(0, end),
  };

  static var _bakeBytes = 0;

  static int _bytes(ui.Image i) => i.width * i.height * 4;

  /// How far the outer shadows reach past the card.
  double get _reach => m.shadows
      .where((s) => !s.inset)
      .fold(
        0.0,
        (r, s) => math.max(r, s.blur * 2 + s.spread + s.offset.distance),
      );

  Path _shape(Rect rect) => m.squircle
      ? (Path()..addRSuperellipse(radii.toRSuperellipse(rect)))
      : (Path()..addRRect(radii.toRRect(rect)));

  @override
  void paint(Canvas canvas, Size size) {
    if (under) {
      final key = bakeKey;
      final outer = m.shadows.where((s) => !s.inset).toList();
      if (key != null &&
          outer.isNotEmpty &&
          size.width > 0 &&
          size.height > 0) {
        _bakedShadows(canvas, size, key, outer);
      } else {
        _drawShadows(canvas, size, outer);
      }
      _drawBody(canvas, size);
      return;
    }
    final rect = Offset.zero & size;
    final b = m.border;
    if (b != null && b.width > 0) {
      final inner = rect.deflate(b.width / 2);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = b.width;
      if (b.gradient != null) {
        paint.shader = b.gradient!.createShader(rect);
      } else {
        paint.color = b.color ?? const Color(0x00000000);
      }
      // The shape's own stroke rather than a path's: cheaper to draw.
      if (m.squircle) {
        canvas.drawRSuperellipse(radii.toRSuperellipse(inner), paint);
      } else {
        canvas.drawRRect(radii.toRRect(inner), paint);
      }
    }
  }

  /// The outer shadows from an image drawn once per key: standard rounded
  /// rectangles bake a small 9-slice patch shared across all card sizes of
  /// that radius, while squircles and tiny pills bake at their exact size.
  void _bakedShadows(
    Canvas canvas,
    Size size,
    String key,
    List<SkinShadow> outer,
  ) {
    final reach = _reach.ceilToDouble();
    final scale = ratio * (outer.every((s) => s.blur >= 4) ? .5 : 1);
    final maxCorner = [
      radii.topLeft.x,
      radii.topLeft.y,
      radii.topRight.x,
      radii.topRight.y,
      radii.bottomLeft.x,
      radii.bottomLeft.y,
      radii.bottomRight.x,
      radii.bottomRight.y,
    ].fold<double>(0, math.max);
    final inner = (maxCorner + reach).ceilToDouble();
    const flat = 8.0;
    if (!m.squircle &&
        size.width >= inner * 2 + flat &&
        size.height >= inner * 2 + flat) {
      final patchCard = inner * 2 + flat;
      final id = '$key|nine|$scale|${radii.hashCode}';
      var image = _bakes.remove(id);
      if (image == null) {
        final recorder = ui.PictureRecorder();
        final c = Canvas(recorder)
          ..scale(scale)
          ..translate(reach, reach);
        _drawShadows(c, Size(patchCard, patchCard), outer);
        final picture = recorder.endRecording();
        final px = ((patchCard + reach * 2) * scale).ceil();
        image = picture.toImageSync(px, px);
        picture.dispose();
        _evictToBudget(image);
      }
      _bakes[id] = image;
      final cStart = ((reach + inner + 2) * scale).ceilToDouble();
      final cEnd = math.max(
        cStart + 1,
        ((reach + inner + flat - 2) * scale).floorToDouble(),
      );
      canvas
        ..save()
        ..scale(1 / scale)
        ..drawImageNine(
          image,
          Rect.fromLTRB(cStart, cStart, cEnd, cEnd),
          Rect.fromLTWH(
            -reach * scale,
            -reach * scale,
            (size.width + reach * 2) * scale,
            (size.height + reach * 2) * scale,
          ),
          Paint()..filterQuality = FilterQuality.low,
        )
        ..restore();
      return;
    }
    final id =
        '$key|${size.width.toStringAsFixed(1)}x'
        '${size.height.toStringAsFixed(1)}|$scale|${radii.hashCode}';
    var image = _bakes.remove(id);
    if (image == null) {
      final recorder = ui.PictureRecorder();
      final c = Canvas(recorder)
        ..scale(scale)
        ..translate(reach, reach);
      _drawShadows(c, size, outer);
      final picture = recorder.endRecording();
      image = picture.toImageSync(
        ((size.width + reach * 2) * scale).ceil(),
        ((size.height + reach * 2) * scale).ceil(),
      );
      picture.dispose();
      _evictToBudget(image);
    }
    _bakes[id] = image;
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(-reach, -reach, image.width / scale, image.height / scale),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  static void _evictToBudget(ui.Image added) {
    _bakeBytes += _bytes(added);
    while (_bakeBytes > _bakeBudget && _bakes.isNotEmpty) {
      final old = _bakes.remove(_bakes.keys.first)!;
      _bakeBytes -= _bytes(old);
      old.dispose();
    }
  }

  void _drawShadows(Canvas canvas, Size size, List<SkinShadow> outer) {
    final rect = Offset.zero & size;
    for (final s in outer) {
      final path = _shape(rect.inflate(s.spread)).shift(s.offset);
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..maskFilter = s.blur > 0
              ? MaskFilter.blur(BlurStyle.normal, _sigma(s.blur))
              : null,
      );
    }
  }

  /// The layers inside the card: tint, fill, highlights and inner shadows.
  void _drawBody(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = _shape(rect);
    canvas.save();
    canvas.clipPath(shape);
    if (m.tint != null) canvas.drawRect(rect, Paint()..color = m.tint!);
    final fill = m.fill;
    if (fill != null) _layer(canvas, rect, fill);
    for (final h in m.highlights) {
      _layer(canvas, rect, h);
    }
    for (final s in m.shadows.where((s) => s.inset)) {
      // A blurred ring around the outside of the card, pushed in by its
      // offset and spread, seen through the card's own shape.
      final ring = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect.inflate(s.blur * 2 + 40))
        ..addPath(_shape(rect.deflate(s.spread)).shift(s.offset), Offset.zero);
      canvas.drawPath(
        ring,
        Paint()
          ..color = s.color
          ..maskFilter = s.blur > 0
              ? MaskFilter.blur(BlurStyle.normal, _sigma(s.blur))
              : null,
      );
    }
    canvas.restore();
  }

  void _layer(Canvas canvas, Rect rect, SkinPaint p) {
    final paint = Paint()..blendMode = p.blend ?? BlendMode.srcOver;
    if (p.image != null) {
      final image = skinImage(p.image!);
      if (image == null) return;
      paint.color = Color.fromRGBO(0, 0, 0, p.opacity);
      if (p.tile) {
        paint.shader = ImageShader(
          image,
          TileMode.repeated,
          TileMode.repeated,
          Matrix4.identity().storage,
          filterQuality: FilterQuality.low,
        );
        canvas.drawRect(rect, paint);
      } else {
        paintImage(
          canvas: canvas,
          rect: rect,
          image: image,
          fit: BoxFit.cover,
          opacity: p.opacity,
          blendMode: paint.blendMode,
          filterQuality: FilterQuality.medium,
        );
      }
      return;
    }
    if (p.gradient != null) {
      paint.shader = p.gradient!.createShader(rect);
      if (p.opacity < 1) {
        canvas.saveLayer(
          rect,
          Paint()..color = Color.fromRGBO(0, 0, 0, p.opacity),
        );
        canvas.drawRect(rect, paint);
        canvas.restore();
      } else {
        canvas.drawRect(rect, paint);
      }
      return;
    }
    if (p.color != null) {
      paint.color = p.color!.withValues(alpha: p.color!.a * p.opacity);
      canvas.drawRect(rect, paint);
    }
  }

  // CSS blurs by radius, Flutter by sigma.
  static double _sigma(double radius) => radius * .57735 + .5;

  @override
  bool shouldRepaint(SkinMaterialPainter old) =>
      old.bakeKey != bakeKey ||
      old.radii != radii ||
      old.under != under ||
      old.ratio != ratio ||
      (bakeKey == null && old.m != m);
}

/// A skin's background: its fill, a blurred image baked once at a quarter
/// of the screen's size and stretched, glows over it and a tint over all.
/// Nothing in it is drawn again per frame.
class SkinBackdrop extends StatefulWidget {
  const SkinBackdrop({super.key, required this.background});

  final SkinBackground background;

  @override
  State<SkinBackdrop> createState() => _SkinBackdropState();
}

class _SkinBackdropState extends State<SkinBackdrop> {
  ui.Image? _blurred;
  String? _blurredOf;

  @override
  void dispose() {
    _blurred?.dispose();
    super.dispose();
  }

  Future<void> _bake(ui.Image source, String key, double blur) async {
    _blurredOf = key;
    // A quarter of the screen is plenty for a blur, and cheap to stretch.
    final scale = math.min(1.0, 480 / math.max(source.width, source.height));
    final w = math.max(1, (source.width * scale).round());
    final h = math.max(1, (source.height * scale).round());
    final recorder = ui.PictureRecorder();
    // Drawn straight at the small size and blurred there: half the blur
    // asked for at this size reads as about the blur asked for on screen.
    Canvas(recorder).drawImageRect(
      source,
      Offset.zero & Size(source.width.toDouble(), source.height.toDouble()),
      Offset.zero & Size(w.toDouble(), h.toDouble()),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: blur / 2,
          sigmaY: blur / 2,
          tileMode: TileMode.clamp,
        ),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(w, h);
    picture.dispose();
    if (!mounted || _blurredOf != key) {
      image.dispose();
      return;
    }
    setState(() {
      _blurred?.dispose();
      _blurred = image;
    });
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.background;
    final source = b.fill.image == null ? null : skinImage(b.fill.image!);
    if (source != null && b.blur > 0) {
      final key = '${b.fill.image}|${b.blur}';
      if (_blurredOf != key) unawaited(_bake(source, key, b.blur));
    }
    final blurred = _blurred;
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (source != null)
            RawImage(
              image: b.blur > 0 ? blurred : source,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
            )
          else
            CustomPaint(painter: _BackgroundPainter(b)),
          if (b.glows.isNotEmpty || b.tint != null)
            CustomPaint(painter: _GlowPainter(b)),
        ],
      ),
    );
  }
}

class _BackgroundPainter extends CustomPainter {
  const _BackgroundPainter(this.b);
  final SkinBackground b;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final p = Paint();
    if (b.fill.gradient != null) {
      p.shader = b.fill.gradient!.createShader(rect);
    } else {
      p.color = b.fill.color ?? const Color(0xFF000000);
    }
    canvas.drawRect(rect, p);
  }

  @override
  bool shouldRepaint(_BackgroundPainter old) => old.b != b;
}

class _GlowPainter extends CustomPainter {
  const _GlowPainter(this.b);
  final SkinBackground b;

  @override
  void paint(Canvas canvas, Size size) {
    for (final g in b.glows) {
      final r = size.longestSide * g.radius;
      final c = g.at.alongSize(size);
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [g.color, g.color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
    if (b.tint != null) {
      canvas.drawRect(Offset.zero & size, Paint()..color = b.tint!);
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.b != b;
}
