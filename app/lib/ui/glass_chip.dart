import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// The glass shader, on renderers that can run it as a backdrop filter.
final Future<ui.FragmentProgram?> _glassProgram =
    ui.ImageFilter.isShaderFilterSupported
    ? ui.FragmentProgram.fromAsset(
        'shaders/weather_mood_glass.frag',
      ).then<ui.FragmentProgram?>((program) => program, onError: (_) => null)
    : Future.value(null);

/// The colors of a glass chip at a Background opacity from 0 to 1, for
/// the tinted chip renderers without backdrop shaders draw instead. The
/// fill follows the opacity, and the edge and icon circles fade with it, so
/// a fully transparent chip leaves only its content.
class GlassPalette {
  GlassPalette(this.opacity, {this.light = 1})
    : fill = const Color(0xFF1C1C1E).withValues(alpha: opacity),
      edge = Colors.white.withValues(alpha: .16 * opacity),
      circle = Colors.white.withValues(
        alpha: .14 * (opacity / .7).clamp(0.0, 1.0),
      ),
      ring = Colors.white.withValues(
        alpha: .26 * (opacity / .5).clamp(0.0, 1.0),
      );

  final double opacity;
  final Color fill, edge, circle;

  /// How bright the light on the tinted chip is, from 0 to 1: full under a
  /// day sky and low under a night one, where it would glare. The glass
  /// measures the scene behind it instead.
  final double light;

  /// The thin light ring around an icon's disc, like the chip's own rim.
  final Color ring;

  /// An icon's disc: a translucent circle inside a light ring.
  BoxDecoration disc(double scale) => BoxDecoration(
    color: circle,
    shape: BoxShape.circle,
    border: Border.all(color: ring, width: 1.2 * scale),
  );

  /// Light catching the top of the glass: a faint sheen that fades out
  /// toward the bottom of each chip.
  Color get sheen => Color.alphaBlend(
    Colors.white.withValues(alpha: .12 * (opacity / .5).clamp(0.0, 1.0)),
    fill,
  );

  /// The tinted chip, lit like the glass. A StadiumBorder keeps the radius
  /// at half the chip's own height; an oversized corner radius once froze
  /// Impeller's raster thread.
  ShapeDecoration get decoration => ShapeDecoration(
    // The sheen comes from the upper left, as the light does.
    gradient: LinearGradient(
      begin: const Alignment(-.45, -1),
      end: const Alignment(.45, 1),
      colors: [sheen, fill],
      stops: const [0, .6],
    ),
    shape: GlassRim(
      side: BorderSide(color: edge),
      strength: (opacity / .5).clamp(0.0, 1.0),
      light: light,
    ),
  );
}

/// The outline of a tinted chip with the light the shader gives the glass,
/// for renderers that cannot run the shader: light from the upper left as a
/// bright line on the rim with an echo across from it and warm light
/// pooled inside the far rim. The chip cannot see the scene behind it, so
/// nothing bends and [light] says how bright the scene is. It is all
/// strokes and fills with gradients, which cost next to nothing to draw.
class GlassRim extends StadiumBorder {
  const GlassRim({super.side, this.strength = 1, this.light = 1});

  /// How much of the light shows, from 0 to 1. It fades with Background
  /// opacity, as the fill and the edge do.
  final double strength;

  /// How bright the light is, from 0 to 1.
  final double light;

  /// Toward the light.
  static const _light = Offset(-.7071, -.7071);

  /// How much the rim faces the light at nine points around a cap, from
  /// straight at it to straight away, and where a gradient across the cap
  /// puts them.
  static const _facings = [1.0, .75, .5, .25, 0.0, -.25, -.5, -.75, -1.0];
  static const _stops = [0.0, .125, .25, .375, .5, .625, .75, .875, 1.0];

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    super.paint(canvas, rect, textDirection: textDirection);
    if (strength <= 0 || rect.height <= 0 || rect.width < rect.height) return;
    // The shader's sizes, on a chip 54 logical pixels tall at 100%.
    final unit = rect.height / 54;
    final light = this.light * strength;
    double lit(double facing) => math.max(facing, 0);
    double far(double facing) => math.max(-facing, 0);
    // Light that crossed the pane pools warm toward the far end.
    final pool = Offset(rect.right - rect.height * .5, rect.bottom);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)),
      Paint()
        ..shader = ui.Gradient.radial(pool, rect.height * 1.3, [
          _warm.withValues(alpha: .14 * light),
          _warm.withValues(alpha: 0),
        ]),
    );
    // Warm light inside the far rim, brightest at the rim itself.
    for (final (inset, width, share) in const [
      (.5, 1.0, .55),
      (1.75, 3.5, .15),
    ]) {
      _band(
        canvas,
        rect,
        inset * unit,
        width * unit,
        _warm,
        (facing) => .2 * light * share * far(facing),
      );
    }
    // The line of light on the rim and its echo.
    _band(
      canvas,
      rect,
      .65 * unit,
      1.3 * unit,
      const Color(0xFFFFFFFF),
      (facing) =>
          .5 *
          light *
          (.78 * math.pow(lit(facing), 1.5) + .4 * math.pow(far(facing), 1.5)),
    );
  }

  static const _warm = Color(0xFFFFF2E0);

  /// A stroke [width] wide along the stadium [inset] from the outline, in
  /// [color] at the opacity [alpha] gives for how much each part of the rim
  /// faces the light. Across a cap that follows from where a point is, so a
  /// gradient through the cap's center draws it. The straight edges face
  /// one way each. Each part is cut off where the next begins, on a hard
  /// line, so no seam and no overlap shows between them.
  void _band(
    Canvas canvas,
    Rect rect,
    double inset,
    double width,
    Color color,
    double Function(double facing) alpha,
  ) {
    final box = rect.deflate(inset);
    final radius = box.height / 2;
    if (radius <= 0) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    Color at(double facing) =>
        color.withValues(alpha: alpha(facing).clamp(0.0, 1.0));
    final left = box.left + radius, right = box.right - radius;
    void part(double from, double to, VoidCallback draw) {
      canvas.save();
      canvas.clipRect(
        Rect.fromLTRB(from, rect.top - 1, to, rect.bottom + 1),
        doAntiAlias: false,
      );
      draw();
      canvas.restore();
    }

    part(left, right, () {
      for (final (y, facing) in [(box.top, .7071), (box.bottom, -.7071)]) {
        final edge = at(facing);
        if (edge.a <= 0) continue;
        canvas.drawLine(
          Offset(left - width, y),
          Offset(right + width, y),
          paint..color = edge,
        );
      }
    });
    paint.color = const Color(0xFFFFFFFF);
    for (final (x, from, to) in [
      (left, rect.left - 1, left),
      (right, right, rect.right + 1),
    ]) {
      final center = Offset(x, box.center.dy);
      part(from, to, () {
        canvas.drawCircle(
          center,
          radius,
          paint
            ..shader = ui.Gradient.linear(
              center + _light * radius,
              center - _light * radius,
              [for (final facing in _facings) at(facing)],
              _stops,
            ),
        );
      });
    }
  }

  @override
  GlassRim copyWith({BorderSide? side}) =>
      GlassRim(side: side ?? this.side, strength: strength, light: light);

  @override
  ShapeBorder scale(double t) =>
      GlassRim(side: side.scale(t), strength: strength, light: light);

  @override
  bool operator ==(Object other) =>
      other is GlassRim &&
      other.side == side &&
      other.strength == strength &&
      other.light == light;

  @override
  int get hashCode => Object.hash(side, strength, light);
}

/// A chip of thick glass over the scene: it bends the scene along its rim,
/// frosts it lightly and catches light on its edge. The shader does all of
/// it from the scene alone. A blur ahead of it would wash the bend out.
/// Renderers without backdrop shaders, the moments before the shader loads
/// and a fully transparent [palette] show [fallback] instead. A blurred copy
/// of the scene behind every chip would cost the legacy renderer a backdrop
/// read and blur per chip on every frame. Chips under one [BackdropGroup]
/// share a single read of the scene.
class GlassChip extends StatelessWidget {
  const GlassChip({
    super.key,
    required this.palette,
    required this.fallback,
    required this.child,
  });
  final GlassPalette palette;
  final Widget fallback;

  /// The chip's content without any decoration: the glass draws the tint
  /// and rim itself.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (palette.opacity <= 0) return fallback;
    return FutureBuilder<ui.FragmentProgram?>(
      future: _glassProgram,
      builder: (context, snapshot) {
        final program = snapshot.data;
        if (program == null) return fallback;
        return ClipPath(
          clipper: const ShapeBorderClipper(shape: StadiumBorder()),
          child: _GlassBackdrop(
            program: program,
            tint: palette.opacity,
            backdropKey: BackdropGroup.of(context)?.backdropKey,
            child: child,
          ),
        );
      },
    );
  }
}

class _GlassBackdrop extends SingleChildRenderObjectWidget {
  const _GlassBackdrop({
    required this.program,
    required this.tint,
    required this.backdropKey,
    super.child,
  });
  final ui.FragmentProgram program;
  final double tint;
  final BackdropKey? backdropKey;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlassBackdrop(program.fragmentShader(), tint, backdropKey);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderGlassBackdrop renderObject,
  ) => renderObject
    ..tint = tint
    ..backdropKey = backdropKey;
}

/// Paints its child over the glass. The shader needs the chip's place on
/// screen, which is only known once it paints.
class _RenderGlassBackdrop extends RenderProxyBox {
  _RenderGlassBackdrop(this._shader, this._tint, this._backdropKey);
  final ui.FragmentShader _shader;
  double _tint;
  BackdropKey? _backdropKey;

  set backdropKey(BackdropKey? value) {
    if (value == _backdropKey) return;
    _backdropKey = value;
    markNeedsPaint();
  }

  set tint(double value) {
    if (value == _tint) return;
    _tint = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    // The backdrop is in the view's device pixels. The root view's own
    // ratio applies here: the MediaQuery ratio below a UI scale exemption
    // differs from it.
    RenderObject root = this;
    while (root.parent != null) {
      root = root.parent!;
    }
    final ratio = root is RenderView
        ? root.configuration.devicePixelRatio
        : 1.0;
    final rect = MatrixUtils.transformRect(
      getTransformTo(null),
      Offset.zero & size,
    );
    _shader
      ..setFloat(2, rect.left * ratio)
      ..setFloat(3, rect.top * ratio)
      ..setFloat(4, rect.width * ratio)
      ..setFloat(5, rect.height * ratio)
      ..setFloat(6, _tint)
      ..setFloat(7, rect.height / size.height * ratio);
    final layer = (this.layer as BackdropFilterLayer?) ?? BackdropFilterLayer();
    layer
      ..filter = ui.ImageFilter.shader(_shader)
      ..backdropKey = _backdropKey;
    this.layer = layer;
    context.pushLayer(layer, super.paint, offset);
  }

  @override
  void dispose() {
    _shader.dispose();
    super.dispose();
  }
}
