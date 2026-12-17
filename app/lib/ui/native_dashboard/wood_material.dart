import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// One board of wood, as `shaders/dashboard_wood.frag` draws it: its two
/// colors and how its grain runs.
@immutable
class WoodSpec {
  const WoodSpec({
    required this.light,
    required this.dark,
    required this.spacing,
    required this.rings,
    required this.fibres,
    required this.pores,
    this.wander = 1,
    this.figure = .3,
    this.vignette = 0,
    this.seed = Offset.zero,
  });

  /// The wood between two rings and the dark line of a ring.
  final Color light;
  final Color dark;

  /// The room between two rings, in logical pixels.
  final double spacing;

  /// How dark a ring gets, how much the fibres show and how dark the pores
  /// are, each from 0 to 1.
  final double rings;
  final double fibres;
  final double pores;

  /// How far the rings wander, how much the tone changes along the board
  /// and how much darker the picture's corners are.
  final double wander;
  final double figure;
  final double vignette;

  /// Where on the tree the board was cut.
  final Offset seed;

  /// The board's color seen from afar, for what is drawn in one color.
  Color get tone => Color.lerp(light, dark, .3 + rings * .3)!;

  @override
  bool operator ==(Object other) =>
      other is WoodSpec &&
      other.light == light &&
      other.dark == dark &&
      other.spacing == spacing &&
      other.rings == rings &&
      other.fibres == fibres &&
      other.pores == pores &&
      other.wander == wander &&
      other.figure == figure &&
      other.vignette == vignette &&
      other.seed == seed;

  @override
  int get hashCode => Object.hash(
    light,
    dark,
    spacing,
    rings,
    fibres,
    pores,
    wander,
    figure,
    vignette,
    seed,
  );
}

/// The woods of the Wood skin. Under the app's dark theme cards of walnut
/// on a page of darker walnut, under its light theme cards of pale maple
/// on a page of oak. The cards are a step lighter than the page,
/// no more: far apart, the page reads as a hole behind them.
abstract final class Woods {
  static const pageDark = WoodSpec(
    light: Color(0xFF47301F),
    dark: Color(0xFF2B1B11),
    spacing: 11,
    rings: .5,
    fibres: .2,
    pores: .18,
    vignette: .35,
    seed: Offset(3, 9),
  );
  static const cardDark = WoodSpec(
    light: Color(0xFF61442F),
    dark: Color(0xFF412A1B),
    spacing: 9,
    rings: .5,
    fibres: .2,
    pores: .16,
    wander: .8,
    seed: Offset(40, 70),
  );
  static const pageLight = WoodSpec(
    light: Color(0xFFD6BC97),
    dark: Color(0xFFAE8B62),
    spacing: 11,
    rings: .5,
    fibres: .2,
    pores: .12,
    vignette: .3,
    seed: Offset(3, 9),
  );
  static const cardLight = WoodSpec(
    light: Color(0xFFF2E5CE),
    dark: Color(0xFFDCC4A0),
    spacing: 9,
    rings: .45,
    fibres: .18,
    pores: .08,
    wander: .8,
    figure: .25,
    seed: Offset(40, 70),
  );

  static WoodSpec page({required bool dark}) => dark ? pageDark : pageLight;
  static WoodSpec card({required bool dark}) => dark ? cardDark : cardLight;
}

/// Whether a picture becomes an image at once, with `toImageSync`. Not on
/// the legacy renderer: two such images drawn back to back as image
/// shaders, as a panel's shadow and its wood are, crash the app there. The
/// UI thread compares the two through the raster thread's resource cache
/// while the raster thread uses it (flutter/flutter#195888). An image from
/// `toImage` is safe there and comes a frame or two later, so the wood is
/// its plain color and has no shadow until then.
final bool _imagesAtOnce = ui.ImageFilter.isShaderFilterSupported;

/// [picture] as an image of [width] by [height] pixels from `toImage`.
/// Null when it could not be drawn. The picture is disposed.
Future<ui.Image?> _imageLater(ui.Picture picture, int width, int height) async {
  try {
    return await picture.toImage(width, height);
  } catch (_) {
    return null;
  } finally {
    picture.dispose();
  }
}

/// The boards the Wood skin draws with: each drawn once by the shader into
/// a picture and kept, the page at the screen's size and the sheet its
/// cards are cut from. Listeners hear when the shader has loaded, so what
/// drew in a plain color draws its wood.
class WoodBoards extends ChangeNotifier {
  ui.FragmentProgram? _program;
  bool _loading = false;
  final _boards = <(WoodSpec, int, int), ui.Image>{};

  /// The boards on their way from `toImage`. [_forgotten] counts the runs
  /// of [forget], so a board that arrives after one is let go.
  final _drawing = <(WoodSpec, int, int)>{};
  var _forgotten = 0;

  /// Whether a shader load, board or shadow is still on its way from `toImage`.
  bool get busy =>
      _loading || _drawing.isNotEmpty || _WoodShadow._drawing.isNotEmpty;

  /// The boards kept, the newest last: a page and a sheet for the screen
  /// and for the remote admin's preview.
  static const _keep = 6;

  /// The sheet cards are cut from is this tall, in logical pixels, and as
  /// wide as the screen's long side.
  static const sheetHeight = 512.0;

  /// The sheet for a screen of [screen]: the same one in both rotations.
  static Size sheetFor(Size screen) =>
      Size((screen.longestSide / 64).ceil() * 64.0, sheetHeight);

  void _load() {
    if (_loading) return;
    _loading = true;
    unawaited(() async {
      try {
        _program = await ui.FragmentProgram.fromAsset(
          'shaders/dashboard_wood.frag',
        );
        notifyListeners();
      } catch (_) {
        // Without the shader the wood is its plain color.
      }
    }());
  }

  /// The board [spec] at [size] logical pixels, [ratio] pixels each. Null
  /// until the shader has loaded. On the legacy renderer also null until
  /// the board is drawn.
  ui.Image? board(WoodSpec spec, Size size, double ratio) {
    final program = _program;
    if (program == null) {
      _load();
      return null;
    }
    final w = math.max(1, (size.width * ratio).ceil());
    final h = math.max(1, (size.height * ratio).ceil());
    final key = (spec, w, h);
    var image = _boards.remove(key);
    if (image == null) {
      if (_drawing.contains(key)) return null;
      final shader = program.fragmentShader();
      var i = 0;
      void set(double v) => shader.setFloat(i++, v);
      set(w.toDouble());
      set(h.toDouble());
      set(ratio);
      set(spec.seed.dx);
      set(spec.seed.dy);
      for (final c in [spec.light, spec.dark]) {
        set(c.r);
        set(c.g);
        set(c.b);
        set(1);
      }
      set(spec.spacing);
      set(spec.rings);
      set(spec.fibres);
      set(spec.pores);
      set(spec.wander);
      set(spec.figure);
      set(spec.vignette);
      set(1);
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint()..shader = shader,
      );
      final picture = recorder.endRecording();
      if (!_imagesAtOnce) {
        _drawing.add(key);
        final forgotten = _forgotten;
        unawaited(() async {
          final drawn = await _imageLater(picture, w, h);
          _drawing.remove(key);
          if (drawn == null) return;
          if (forgotten == _forgotten) {
            _keepBoard(key, drawn);
          } else {
            drawn.dispose();
          }
          notifyListeners();
        }());
        shader.dispose();
        return null;
      }
      image = picture.toImageSync(w, h);
      picture.dispose();
      shader.dispose();
    }
    return _keepBoard(key, image);
  }

  /// Keeps [image] as the newest board and lets the oldest go.
  ui.Image _keepBoard((WoodSpec, int, int) key, ui.Image image) {
    _boards.remove(key)?.dispose();
    while (_boards.length >= _keep) {
      _boards.remove(_boards.keys.first)!.dispose();
    }
    return _boards[key] = image;
  }

  /// A shadow has arrived from `toImage`: the panels draw again.
  void _shadowDrawn() => notifyListeners();

  /// Lets go of every board and shadow, as when the dashboards change
  /// skin.
  void forget() {
    for (final image in _boards.values) {
      image.dispose();
    }
    _boards.clear();
    _forgotten++;
    _WoodShadow.forget();
  }
}

/// The Wood skin's boards.
final woodBoards = WoodBoards();

/// The pixel ratio boards are drawn at: sharper than two pixels a point
/// shows nothing more of wood.
double woodRatio(BuildContext context) =>
    math.min(MediaQuery.devicePixelRatioOf(context), 2.0);

/// The Wood skin's page: one wide board, a little darker toward its
/// corners. Drawn once into a picture at the screen's size and shown.
class WoodBackground extends StatelessWidget {
  const WoodBackground({super.key, required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _WoodPagePainter(
        Woods.page(dark: dark),
        woodRatio(context),
        // No taller than the screen: the remote admin's editor preview
        // lays a view out many screens tall to measure it. The picture
        // stretches to fill.
        MediaQuery.sizeOf(context).height,
      ),
      child: const SizedBox.expand(),
    ),
  );
}

class _WoodPagePainter extends CustomPainter {
  _WoodPagePainter(this.spec, this.ratio, this.screen)
    : super(repaint: woodBoards);

  final WoodSpec spec;
  final double ratio;
  final double screen;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final image = woodBoards.board(
      spec,
      Size(size.width, math.min(size.height, screen)),
      ratio,
    );
    if (image == null) {
      canvas.drawRect(rect, Paint()..color = spec.tone);
      return;
    }
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      rect,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_WoodPagePainter old) =>
      old.spec != spec || old.ratio != ratio || old.screen != screen;
}

/// The seed of the card being drawn, so each card is cut from its own
/// place on the sheet and two cards of one size do not share their grain.
class WoodGrain extends InheritedWidget {
  const WoodGrain({super.key, required this.seed, required super.child});

  /// A seed from [id], the same each time the app runs.
  WoodGrain.of(String id, {super.key, required super.child}) : seed = _hash(id);

  final int seed;

  static int _hash(String id) {
    var h = 0x811c9dc5;
    for (final unit in id.codeUnits) {
      h = ((h ^ unit) * 0x01000193) & 0x7fffffff;
    }
    return h;
  }

  static int? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<WoodGrain>()?.seed;

  @override
  bool updateShouldNotify(WoodGrain oldWidget) => oldWidget.seed != seed;
}

/// A panel of wood with [child] on it: a card, a dialog or a list, cut
/// from the sheet of [dark]. It lies a little above the page with a soft
/// shadow under it, and its upper left edge is lit. [stain] is a card's
/// own background color, which stains the wood and lets its grain show.
///
/// A card costs about what a plain one does to draw: one pass over its
/// area for the wood, a line around it and a shadow that is only drawn
/// where it shows.
class WoodBody extends StatelessWidget {
  const WoodBody({
    super.key,
    required this.dark,
    required this.radius,
    required this.child,
    this.stain,
    this.raised = 1,
  });

  final bool dark;
  final BorderRadius radius;
  final Widget child;
  final Color? stain;

  /// How far above the page the panel lies: 1 for a card, more for a
  /// dialog, 0 for none.
  final double raised;

  /// How strongly a stain covers the wood.
  static const stainStrength = .8;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: WoodPanelPainter(
      spec: Woods.card(dark: dark),
      sheet: WoodBoards.sheetFor(MediaQuery.sizeOf(context)),
      ratio: woodRatio(context),
      radius: radius,
      seed: WoodGrain.maybeOf(context),
      stain: stain,
      raised: raised,
    ),
    // What is on the panel stays inside its edge: a graph or a picture
    // that runs to the panel's sides would cover the line around it.
    child: ClipRRect(clipper: _InsideEdge(radius), child: child),
  );
}

/// Clips to a panel's shape less the line around it.
class _InsideEdge extends CustomClipper<RRect> {
  const _InsideEdge(this.radius);

  final BorderRadius radius;

  @override
  RRect getClip(Size size) => radius.toRRect(Offset.zero & size).deflate(1);

  @override
  bool shouldReclip(_InsideEdge oldClipper) => oldClipper.radius != radius;
}

/// The shadow of a panel above the page, drawn once into a small picture
/// of a panel just large enough to hold its four corners. A panel of any
/// size takes its corners from it and stretches its edges, and leaves out
/// the middle, which the panel covers: a blur drawn again with each frame
/// costs a slow GPU a frame of its own, and a picture as large as the
/// panel would be painted under all of it for nothing.
class _WoodShadow {
  _WoodShadow._(this.image, this.scale, this.reach, this.inner);

  final ui.Image image;

  /// Pixels of the picture per logical pixel.
  final double scale;

  /// How far the shadow reaches past the panel, and how far in from a
  /// corner it still bends.
  final double reach;
  final double inner;

  /// The straight stretch between the corners in the picture.
  static const _flat = 4.0;

  static final _kept = <(double, double, double), _WoodShadow>{};

  /// The shadows on their way from `toImage`. [_forgotten] counts the
  /// runs of [forget], so a shadow that arrives after one is let go.
  static final _drawing = <(double, double, double)>{};
  static var _forgotten = 0;

  static void forget() {
    for (final s in _kept.values) {
      s.image.dispose();
    }
    _kept.clear();
    _forgotten++;
  }

  /// The shadow of a panel with corners of [radius], [raised] above the
  /// page: a tight one where it meets the page and a soft one that falls
  /// down and to the right, away from the light. Null on the legacy
  /// renderer until it is drawn.
  static _WoodShadow? of(double radius, double raised, double ratio) {
    final key = (radius, raised, ratio);
    final kept = _kept[key];
    if (kept != null || _drawing.contains(key)) return kept;
    final blur = 10 * raised;
    final offset = Offset(1.5 * raised, 4 * raised);
    // CSS blurs by radius, Flutter by sigma.
    double sigma(double blur) => blur * .57735 + .5;
    final reach = (blur * 2 + offset.distance).ceilToDouble();
    final inner = radius + (sigma(blur) * 2.5 + offset.dy).ceilToDouble();
    final side = (reach + inner) * 2 + _flat;
    final panel = RRect.fromRectAndRadius(
      Rect.fromLTWH(reach, reach, inner * 2 + _flat, inner * 2 + _flat),
      Radius.circular(radius),
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio);
    canvas.drawRRect(
      panel.shift(const Offset(0, 1)),
      Paint()
        ..color = const Color(0x59000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma(2)),
    );
    canvas.drawRRect(
      panel.shift(offset),
      Paint()
        ..color = const Color(0x4D000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma(blur)),
    );
    final picture = recorder.endRecording();
    final pixels = (side * ratio).ceil();
    if (_imagesAtOnce) {
      final image = picture.toImageSync(pixels, pixels);
      picture.dispose();
      return _kept[key] = _WoodShadow._(image, ratio, reach, inner);
    }
    _drawing.add(key);
    final forgotten = _forgotten;
    unawaited(() async {
      final drawn = await _imageLater(picture, pixels, pixels);
      _drawing.remove(key);
      if (drawn == null) return;
      if (forgotten == _forgotten) {
        _kept[key] = _WoodShadow._(drawn, ratio, reach, inner);
      } else {
        drawn.dispose();
      }
      woodBoards._shadowDrawn();
    }());
    return null;
  }

  /// Draws the shadow around a panel of [size] at the canvas's origin, as
  /// one mesh of eight pieces: the corners as they are and the edges
  /// stretched between them.
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final c = reach + inner, side = c * 2 + _flat;
    // A panel too small for two whole corners takes the part of each
    // nearest its own corner, at its own size. Squeezing a corner to fit
    // would pull the dark middle of the shadow out past the panel's edge.
    final ix = math.min(inner, w / 2), iy = math.min(inner, h / 2);
    final cx = reach + ix, cy = reach + iy;
    // How far under the panel's straight edges the shadow is drawn.
    const under = 2.0;
    final positions = <double>[], coordinates = <double>[];
    final indices = <int>[];
    void piece(Rect to, Rect from) {
      if (to.width <= 0 || to.height <= 0) return;
      final at = positions.length ~/ 2;
      positions.addAll([
        to.left, to.top, to.right, to.top, //
        to.right, to.bottom, to.left, to.bottom, //
      ]);
      coordinates.addAll([
        from.left * scale, from.top * scale, //
        from.right * scale, from.top * scale, //
        from.right * scale, from.bottom * scale, //
        from.left * scale, from.bottom * scale, //
      ]);
      indices.addAll([at, at + 1, at + 2, at, at + 2, at + 3]);
    }

    // The corners.
    piece(Rect.fromLTRB(-reach, -reach, ix, iy), Rect.fromLTRB(0, 0, cx, cy));
    piece(
      Rect.fromLTRB(w - ix, -reach, w + reach, iy),
      Rect.fromLTRB(side - cx, 0, side, cy),
    );
    piece(
      Rect.fromLTRB(w - ix, h - iy, w + reach, h + reach),
      Rect.fromLTRB(side - cx, side - cy, side, side),
    );
    piece(
      Rect.fromLTRB(-reach, h - iy, ix, h + reach),
      Rect.fromLTRB(0, side - cy, cx, side),
    );
    // The edges: above, to the right, below and to the left.
    piece(
      Rect.fromLTRB(ix, -reach, w - ix, under),
      Rect.fromLTRB(c + 1, 0, c + _flat - 1, reach + under),
    );
    piece(
      Rect.fromLTRB(w - under, iy, w + reach, h - iy),
      Rect.fromLTRB(side - reach - under, c + 1, side, c + _flat - 1),
    );
    piece(
      Rect.fromLTRB(ix, h - under, w - ix, h + reach),
      Rect.fromLTRB(c + 1, side - reach - under, c + _flat - 1, side),
    );
    piece(
      Rect.fromLTRB(-reach, iy, under, h - iy),
      Rect.fromLTRB(0, c + 1, reach + under, c + _flat - 1),
    );
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      Float32List.fromList(positions),
      textureCoordinates: Float32List.fromList(coordinates),
      indices: Uint16List.fromList(indices),
    );
    canvas.drawVertices(
      vertices,
      BlendMode.srcOver,
      Paint()
        ..shader = ImageShader(
          image,
          TileMode.clamp,
          TileMode.clamp,
          Matrix4.identity().storage,
          filterQuality: FilterQuality.low,
        ),
    );
    vertices.dispose();
  }
}

/// Paints a panel of wood: its shadow, its place on the sheet with its
/// stain, and a lit and a shaded edge.
class WoodPanelPainter extends CustomPainter {
  WoodPanelPainter({
    required this.spec,
    required this.sheet,
    required this.ratio,
    required this.radius,
    this.seed,
    this.stain,
    this.raised = 1,
  }) : super(repaint: woodBoards);

  final WoodSpec spec;
  final Size sheet;
  final double ratio;
  final BorderRadius radius;
  final int? seed;
  final Color? stain;
  final double raised;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final shape = radius.toRRect(rect);
    if (raised > 0) {
      final round = [
        radius.topLeft.x,
        radius.topRight.x,
        radius.bottomLeft.x,
        radius.bottomRight.x,
      ].reduce(math.max);
      _WoodShadow.of(round, raised, ratio)?.paint(canvas, size);
    }
    final own = stain;
    final wood = Paint();
    final image = woodBoards.board(spec, sheet, ratio);
    if (image == null) {
      wood.color = spec.tone;
    } else {
      // The panel's place on the sheet, by its seed: inside the sheet
      // where the panel fits, so its grain runs on unbroken.
      final random = math.Random(
        seed ?? (size.width * 31 + size.height * 17).round(),
      );
      double place(double sheet, double panel) =>
          random.nextDouble() * (panel < sheet ? sheet - panel : sheet);
      final x = place(sheet.width, size.width);
      final y = place(sheet.height, size.height);
      wood.shader = ImageShader(
        image,
        TileMode.mirror,
        TileMode.mirror,
        Float64List.fromList([
          1 / ratio, 0, 0, 0, //
          0, 1 / ratio, 0, 0, //
          0, 0, 1, 0, //
          -x, -y, 0, 1, //
        ]),
        filterQuality: FilterQuality.low,
      );
    }
    canvas.drawRRect(shape, wood);
    // The stain is a pass of its own. A color filter on the wood's paint
    // would save it, but a filter makes the renderer draw the card into a
    // picture of its own first, which costs far more: outlines stroked
    // through a filter took 32 ms a frame on a Galaxy Tab S8.
    if (own != null) {
      canvas.drawRRect(
        shape,
        Paint()..color = own.withValues(alpha: own.a * WoodBody.stainStrength),
      );
    }
    // A dialog, one large panel, has the satin of oiled wood: lighter
    // toward the light and darker away from it. The cards leave it out,
    // as it would be a second pass over each of them.
    if (raised > 1) {
      canvas.drawRRect(
        shape,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0x14FFFFFF), Color(0x00FFFFFF), Color(0x1A000000)],
            stops: [0, .45, 1],
          ).createShader(rect),
      );
    }
    // The eased edge: lit above and to the left, shaded below.
    canvas.drawRRect(
      shape.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x47FFFFFF), Color(0x0DFFFFFF), Color(0x59000000)],
          stops: [0, .5, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(WoodPanelPainter old) =>
      old.spec != spec ||
      old.sheet != sheet ||
      old.ratio != ratio ||
      old.radius != radius ||
      old.seed != seed ||
      old.stain != stain ||
      old.raised != raised;
}
