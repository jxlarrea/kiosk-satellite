import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// The non-digital clock screensaver faces (issue #56): the split-flap Flip
/// Clock, the Roller Clock, whose oversized cropped digits roll upward as
/// time advances, and the Hand Clock dial. Flip and Hand are driven by the
/// same tick as the digital face — [ClockScreensaver] passes the current
/// time in and each face redraws only what changed.
///
/// The font family for a `screensaver.clock_font` value (issue #391).
/// Besides Rubik and two bundled faces (Nunito, the rounded Apple StandBy
/// look, and DSEG14, the LCD option, neither a look any system font has),
/// the options are Android's own generic families, which
/// the engine resolves through the platform font manager (fonts.xml
/// aliases every Android ships, though what each maps to varies by ROM —
/// AOSP serves Noto Serif for serif, Dancing Script for cursive; Fire OS
/// substitutes Amazon's faces). Null is the platform default (Roboto on
/// stock Android), and an alias a ROM lacks falls back there too, so a
/// stale stored value can never break the clock; anything unknown keeps
/// Rubik, the original face.
/// The weight a `screensaver.clock_font_weight` value asks for, or null
/// for Default, which leaves each face to its own.
FontWeight? clockWeightOverride(String weight) => switch (weight) {
  'light' => FontWeight.w300,
  'regular' => FontWeight.w400,
  'medium' => FontWeight.w500,
  'bold' => FontWeight.w700,
  'black' => FontWeight.w900,
  _ => null,
};

/// The optical size a face should ask a `screensaver.clock_font` value
/// for, or null where the font has no such axis. Inter's text cut is
/// spaced for body sizes and reads loose as a clock; its display end
/// (32, the axis maximum) is the one made for large type.
double? clockOpticalSize(String font) => font == 'inter' ? 32 : null;

/// The variations a digit style should carry: none for fonts without an
/// optical size axis, so their weight keeps coming from fontWeight the
/// way it always has; with one, the optical size and the weight together,
/// since naming any axis takes over from the automatic weight mapping.
List<FontVariation>? clockFontVariations(
  double? opticalSize,
  FontWeight weight,
) => opticalSize == null
    ? null
    : [
        FontVariation('opsz', opticalSize),
        FontVariation('wght', weight.value.toDouble()),
      ];

/// The digital face's time weight for a `screensaver.clock_font` value.
/// The face is w300 by design, but Nunito exists to be the Apple StandBy
/// look, whose digits are heavy: at w300 it read as a thin clock that
/// happened to be rounded. Nunito is a variable font, so w700 is a real
/// cut of the axis, not a synthetic bold.
FontWeight clockFontWeight(String font) =>
    font == 'nunito' ? FontWeight.w700 : FontWeight.w300;

String? clockFontFamily(String font) => switch (font) {
  'nunito' => 'Nunito',
  'inter' => 'Inter',
  'oswald' => 'Oswald',
  'roboto_slab' => 'RobotoSlab',
  'system' => null,
  'serif' => 'serif',
  'condensed' => 'sans-serif-condensed',
  'monospace' => 'monospace',
  'casual' => 'casual',
  'cursive' => 'cursive',
  'lcd' => 'DSEG14',
  _ => 'Rubik',
};

/// A split-flap clock: two rounded cards (hours, minutes) with a hinge line
/// across the middle, and a third for the seconds when [seconds] is on
/// (issue #1866). A changing card animates the classic two-phase flip —
/// the top half of the old value folds down over the hinge, then the bottom
/// half of the new value unfolds from it.
///
/// [backdropColor] is the wall behind the cards — the hinge gap paints it,
/// so the split shows the background rather than a derived grey (the shade
/// the wall used to take read as an unwanted gradient on OLED panels,
/// issue #391).
class FlipClockFace extends StatelessWidget {
  const FlipClockFace({
    super.key,
    required this.now,
    required this.use24h,
    required this.digitColor,
    required this.cardColor,
    required this.backdropColor,
    required this.scale,
    required this.fontFamily,
    this.weight,
    this.opticalSize,
    this.vertical = false,
    this.seconds = false,
    this.room = 1,
  });

  final DateTime now;
  final bool use24h;

  /// Whether a third card shows the seconds. The three cards are the size
  /// that fits them in the room two cards take.
  final bool seconds;

  /// How much of its size the face keeps when something under it needs
  /// room, the At a Glance row: 1 for all of it.
  final double room;

  /// Whether the hours card sits above the minutes card instead of beside
  /// it (issue #767), so a portrait screen's height sizes the cards.
  final bool vertical;
  final Color digitColor;
  final Color cardColor;
  final Color backdropColor;
  final double scale;
  final String? fontFamily;

  /// The digits' weight, or null for the cards' own regular.
  final FontWeight? weight;

  /// The font's optical size to ask for, where it has the axis.
  final double? opticalSize;

  // Stacked, the hours card shows two digits like the minutes card under
  // it, 05 over 38.
  String get _hours {
    final h = use24h ? now.hour : (now.hour % 12 == 0 ? 12 : now.hour % 12);
    return use24h || vertical ? h.toString().padLeft(2, '0') : h.toString();
  }

  String get _minutes => now.minute.toString().padLeft(2, '0');

  String get _seconds => now.second.toString().padLeft(2, '0');

  /// A card's height on a [size] screen. A card is 0.84 of its height
  /// wide and the gap between two cards 0.08 of it.
  ///
  /// Two cards are noticeably taller than wide, as the reference cards
  /// are. Stacked, they and the gap between them share the height, and a
  /// card may take most of the width.
  ///
  /// Three cards take the room two take at their largest: 0.81 of the
  /// width side by side and 0.89 of the height stacked. [room] is there
  /// for the row under the face, so it comes off the height alone. Cards
  /// the width already holds below that height keep their size.
  static double cardHeight(
    Size size, {
    required double scale,
    bool vertical = false,
    bool seconds = false,
    double room = 1,
  }) {
    if (!seconds) {
      final fit = vertical
          ? min(size.height * 0.43, size.width * 0.9 / 0.84)
          : min(size.height * 0.72, size.width * 0.46);
      return (fit * (scale * room)).clamp(60.0, 2000.0);
    }
    final fit = vertical
        ? min(size.height * 0.43 * 2.08 / 3.16 * room, size.width * 0.9 / 0.84)
        : min(size.height * 0.72 * room, size.width * 0.46 * 1.76 / 2.68);
    return (fit * scale).clamp(60.0, 2000.0);
  }

  @override
  Widget build(BuildContext context) {
    final cardH = cardHeight(
      MediaQuery.of(context).size,
      scale: scale,
      vertical: vertical,
      seconds: seconds,
      room: room,
    );
    final cardW = cardH * 0.84;
    final gap = cardH * 0.08;
    final fontSize = _fontSize(cardW, cardH);
    return Flex(
      direction: vertical ? Axis.vertical : Axis.horizontal,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, value) in [
          _hours,
          _minutes,
          if (seconds) _seconds,
        ].indexed) ...[
          if (i > 0) SizedBox(width: gap, height: gap),
          FlipCard(
            value: value,
            width: cardW,
            height: cardH,
            fontSize: fontSize,
            digitColor: digitColor,
            cardColor: cardColor,
            backdropColor: backdropColor,
            fontFamily: fontFamily,
            weight: weight,
            opticalSize: opticalSize,
          ),
        ],
      ],
    );
  }

  /// The digits' size: 0.66 of the card's height, brought down for a font
  /// whose digit pair is wider than the card at that size (Inter's tabular
  /// figures, a heavy weight), which would otherwise wrap its second digit
  /// onto a line below. Measured once here so both cards share one size
  /// rather than the single-digit hour keeping the full size while the
  /// minutes shrink beside it. Tabular figures share an advance, so "00"
  /// is as wide as any pair.
  double _fontSize(double cardW, double cardH) {
    final size = cardH * 0.66;
    final painter = TextPainter(
      text: TextSpan(
        text: '00',
        style: flipDigitStyle(
          fontFamily: fontFamily,
          color: digitColor,
          fontSize: size,
          weight: weight,
          opticalSize: opticalSize,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final room = cardW * 0.92;
    final width = painter.width;
    painter.dispose();
    return width > room ? size * room / width : size;
  }
}

/// A flip card's digit style, the one the cards draw with and the face
/// measures with, so the size it picks is the size that gets drawn.
TextStyle flipDigitStyle({
  required String? fontFamily,
  required Color color,
  required double fontSize,
  required FontWeight? weight,
  required double? opticalSize,
}) => TextStyle(
  fontFamily: fontFamily,
  color: color,
  fontSize: fontSize,
  fontWeight: weight ?? FontWeight.w400,
  fontVariations: clockFontVariations(opticalSize, weight ?? FontWeight.w400),
  fontFeatures: const [FontFeature.tabularFigures()],
  height: 1.0,
);

/// One flip card of two characters, whose top half folds down over the
/// old value when [value] changes. The Flip Clock screensaver and the
/// Timers card of native dashboards draw with it.
class FlipCard extends StatefulWidget {
  const FlipCard({
    super.key,
    required this.value,
    required this.width,
    required this.height,
    required this.fontSize,
    required this.digitColor,
    required this.cardColor,
    required this.backdropColor,
    required this.fontFamily,
    this.weight,
    this.opticalSize,
  });

  final String value;
  final double width;
  final double height;
  final double fontSize;
  final Color digitColor;
  final Color cardColor;
  final Color backdropColor;
  final String? fontFamily;
  final FontWeight? weight;
  final double? opticalSize;

  @override
  State<FlipCard> createState() => _FlipCardState();
}

class _FlipCardState extends State<FlipCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  String _previous = '';

  @override
  void didUpdateWidget(FlipCard old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _previous = old.value;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _face(String value) {
    return Container(
      width: widget.width,
      height: widget.height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: widget.cardColor,
        borderRadius: BorderRadius.circular(widget.height * 0.09),
      ),
      // One line always: the face sized the digits to fit, and the
      // FittedBox is the belt should a fallback font measure differently
      // from what it draws, shrinking rather than wrapping.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          value,
          maxLines: 1,
          softWrap: false,
          style: flipDigitStyle(
            fontFamily: widget.fontFamily,
            color: widget.digitColor,
            fontSize: widget.fontSize,
            weight: widget.weight,
            opticalSize: widget.opticalSize,
          ),
        ),
      ),
    );
  }

  /// The top or bottom half of a card face, clipped without moving the
  /// glyphs: the half is what the flap shows, not a re-layout.
  Widget _half(String value, {required bool top}) {
    return ClipRect(
      child: Align(
        alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
        heightFactor: 0.5,
        child: _face(value),
      ),
    );
  }

  Matrix4 _fold(double angle) => Matrix4.identity()
    ..setEntry(3, 2, 0.0015)
    ..rotateX(angle);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = Curves.easeIn.transform(_controller.value);
        final animating = _controller.isAnimating && _previous.isNotEmpty;
        final old = animating ? _previous : widget.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            // The static halves underneath: new value on top, old below —
            // what the flap progressively reveals and covers.
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _half(widget.value, top: true),
                _half(old, top: false),
              ],
            ),
            // Phase 1: the old top half folds down to the hinge.
            if (animating && t < 0.5)
              Positioned(
                top: 0,
                child: Transform(
                  alignment: Alignment.bottomCenter,
                  transform: _fold(t * pi),
                  child: _half(_previous, top: true),
                ),
              ),
            // Phase 2: the new bottom half unfolds from the hinge.
            if (animating && t >= 0.5)
              Positioned(
                bottom: 0,
                child: Transform(
                  alignment: Alignment.topCenter,
                  transform: _fold((1 - t) * -pi),
                  child: _half(widget.value, top: false),
                ),
              ),
            // The hinge gap across the middle, painted the wall's own
            // color so the split shows the background through the card.
            Container(
              width: widget.width,
              height: max(widget.height * 0.008, 1.5),
              color: widget.backdropColor,
            ),
          ],
        );
      },
    );
  }
}

/// The two-character display hour, zero padded (the reference face pads
/// even in 12-hour mode: "02 58").
String _displayHour(int hour, bool use24h) {
  final h = use24h ? hour : (hour % 12 == 0 ? 12 : hour % 12);
  return h.toString().padLeft(2, '0');
}

/// Each roller digit's progress through its own period, 0 just after it
/// changed to 1 as it is about to. This is what places the digits at
/// different heights: a digit drifts upward across its whole period, so
/// its height IS the time — the minute-ones digit climbs over its minute,
/// the hour-ones over its hour, and one about to change sits cropped
/// against the top edge with its successor waiting below.
///
/// Kept a pure function of the wall time so it is testable and so a
/// rebuild at any moment lands every digit exactly where it belongs (no
/// accumulated animation state to drift).
List<double> rollerProgress(DateTime now, bool use24h) {
  // Milliseconds included: the face renders per frame, and whole seconds
  // would make the drift tick visibly instead of gliding.
  final frac = now.millisecond / 1000;
  final sec = now.minute * 60 + now.second + frac;
  // The hour-tens digit has an irregular period (in 24h it holds for 10,
  // 10 and 4 hours; 12h is lumpier still), so walk the hour wheel to find
  // its last and next change instead of assuming one.
  String h1(int hour) => _displayHour((hour + 24) % 24, use24h)[0];
  bool changesAt(int hour) => h1(hour) != h1(hour - 1);
  var back = 0;
  while (back < 24 && !changesAt(now.hour - back)) {
    back++;
  }
  var ahead = 1;
  while (ahead < 24 && !changesAt(now.hour + ahead)) {
    ahead++;
  }
  final h1Period = (back + ahead) * 3600;
  return [
    (back * 3600 + sec) / h1Period,
    sec / 3600,
    (now.minute % 10 * 60 + now.second + frac) / 600,
    (now.second + frac) / 60,
  ];
}

/// The Roller Clock: four oversized digits side by side, cropped at their
/// columns' edges so the glyphs run into each other, each column rolling
/// upward — the old digit slides up and out while the next one rises from
/// the bottom. Digit heights come from [rollerProgress], as on the Lenovo
/// Smart Clock 2 face this mirrors.
///
/// Self-ticking: the drift glides one physical pixel at a time on a timer,
/// aligned to each minute boundary so digit rolls start right on the mark,
/// and pauses while tickers are muted. Each glyph sits behind a
/// RepaintBoundary, so each step only recomposites four cached layers at new
/// offsets without re-rasterising text.
class RollerClockFace extends StatefulWidget {
  const RollerClockFace({
    super.key,
    required this.use24h,
    required this.digitColor,
    required this.scale,
    required this.fontFamily,
    this.weight,
    this.opticalSize,
  });

  final bool use24h;
  final Color digitColor;
  final double scale;
  final String? fontFamily;

  /// The digits' weight, or null for the roller's own heavy.
  final FontWeight? weight;

  /// The font's optical size to ask for, where it has the axis.
  final double? opticalSize;

  @override
  State<RollerClockFace> createState() => _RollerClockFaceState();
}

class _RollerClockFaceState extends State<RollerClockFace> {
  Timer? _timer;
  ValueListenable<TickerModeData>? _tickerMode;
  double _height = 0;
  double _dpr = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final mode = TickerMode.getValuesNotifier(context);
    var changed = false;
    if (size.height != _height || dpr != _dpr) {
      _height = size.height;
      _dpr = dpr;
      changed = true;
    }
    if (mode != _tickerMode) {
      _tickerMode?.removeListener(_syncTimer);
      _tickerMode = mode..addListener(_syncTimer);
      changed = true;
    }
    if (changed) _syncTimer();
  }

  @override
  void didUpdateWidget(RollerClockFace old) {
    super.didUpdateWidget(old);
    if (old.scale != widget.scale) _syncTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tickerMode?.removeListener(_syncTimer);
    super.dispose();
  }

  /// Microseconds for the minute-ones column to drift one physical pixel,
  /// clamped between 33 ms and 1 s.
  int _stepMicros() {
    final colH = (_height * widget.scale).clamp(80.0, 4000.0);
    final physicalTravel = colH * 0.38 * _dpr;
    if (physicalTravel <= 0) return 1000000;
    final us = (60 * 1000000 / physicalTravel).round();
    return us.clamp(33000, 1000000);
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (!(_tickerMode?.value.enabled ?? true)) return;
    _armNext();
  }

  void _armNext() {
    final now = DateTime.now();
    final intoMinuteUs =
        now.second * 1000000 + now.millisecond * 1000 + now.microsecond;
    // Land at least 1 ms past the minute mark so the digit roll triggers on
    // the first wake rather than waking just shy of zero.
    final toMinuteUs = max(1000, 60 * 1000000 - intoMinuteUs + 1000);
    final delayUs = min(_stepMicros(), toMinuteUs);
    _timer = Timer(Duration(microseconds: delayUs), () {
      if (!mounted || !(_tickerMode?.value.enabled ?? true)) return;
      setState(() {});
      _armNext();
    });
  }

  @override
  Widget build(BuildContext context) =>
      _build(context, MediaQuery.sizeOf(context), DateTime.now());

  Widget _build(BuildContext context, Size size, DateTime now) {
    final digits =
        _displayHour(now.hour, widget.use24h) +
        now.minute.toString().padLeft(2, '0');
    final progress = rollerProgress(now, widget.use24h);
    final digitColor = widget.digitColor;
    final scale = widget.scale;
    // The glyphs are meant to bleed past their columns: the column is
    // narrower than the glyph, and the row narrower than four glyphs. The
    // column is the full display height (times the size setting), so the
    // travel crops digits against the screen edges themselves.
    final colH = (size.height * scale).clamp(80.0, 4000.0);
    // Larger than the column on purpose: the reference's digits fill the
    // panel, with the crop doing the framing.
    final fontSize = colH * 1.05;
    final colW = min(fontSize * 0.46, size.width / 4.2);
    // How far a digit travels across its period: a fresh digit sits cropped
    // against the bottom edge, one about to change against the top, as on
    // the reference.
    final travel = colH * 0.38;
    // A thin seam of background between the columns: the glyphs are cropped
    // hard at their column edges, and the gap is what reads as the digit
    // separation where neighbouring glyphs would otherwise touch.
    final seam = max(2.0, colH * 0.012);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < 4; i++) ...[
          if (i > 0) SizedBox(width: seam),
          _RollingDigit(
            digit: digits[i],
            dy: travel * (0.5 - progress[i]),
            exitDy: -travel / 2,
            width: colW,
            height: colH,
            fontSize: fontSize,
            color: digitColor,
            fontFamily: widget.fontFamily,
            weight: widget.weight,
            opticalSize: widget.opticalSize,
          ),
        ],
      ],
    );
  }
}

class _RollingDigit extends StatefulWidget {
  const _RollingDigit({
    required this.digit,
    required this.dy,
    required this.exitDy,
    required this.width,
    required this.height,
    required this.fontSize,
    required this.color,
    required this.fontFamily,
    this.weight,
    this.opticalSize,
  });

  final String digit;

  /// Resting vertical offset from the column centre, from the digit's
  /// progress through its period (fresh sits low, expiring sits high).
  final double dy;

  /// Where an expiring digit rests when its replacement arrives — the top
  /// of the travel — so the exit slide starts from where it was drawn.
  final double exitDy;

  final double width;
  final double height;
  final double fontSize;
  final Color color;
  final String? fontFamily;
  final FontWeight? weight;
  final double? opticalSize;

  @override
  State<_RollingDigit> createState() => _RollingDigitState();
}

class _RollingDigitState extends State<_RollingDigit>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  String _previous = '';
  late Widget _currentGlyph = _glyph(widget.digit);
  Widget? _previousGlyph;

  bool _styleChanged(_RollingDigit old) =>
      old.fontSize != widget.fontSize ||
      old.color != widget.color ||
      old.fontFamily != widget.fontFamily ||
      old.weight != widget.weight ||
      old.opticalSize != widget.opticalSize;

  @override
  void didUpdateWidget(_RollingDigit old) {
    super.didUpdateWidget(old);
    final restyled = _styleChanged(old);
    if (old.digit != widget.digit) {
      _previous = old.digit;
      _previousGlyph = restyled ? _glyph(_previous) : _currentGlyph;
      _currentGlyph = _glyph(widget.digit);
      _controller.forward(from: 0);
    } else if (restyled) {
      _currentGlyph = _glyph(widget.digit);
      if (_previous.isNotEmpty) _previousGlyph = _glyph(_previous);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _glyph(String d) {
    // OverflowBox: the glyph is bigger than the column on purpose — the
    // column crops its sides against its neighbours and its ends against
    // the screen edges. BOTH axes must be unbounded: with only the width
    // freed, the Text overflowed its height-constrained box and clipped
    // ITSELF (TextOverflow.clip), and since that clip travels with the
    // drift transform it squared digits off in mid-air at a height that
    // followed each digit's progress (issue #68). Unbounded, the paragraph
    // never overflows and the only clip left is the column's own.
    // The RepaintBoundary keeps the per-frame drift a compositor move
    // rather than a text re-rasterisation.
    return OverflowBox(
      maxWidth: double.infinity,
      maxHeight: double.infinity,
      child: RepaintBoundary(
        child: Text(
          d,
          style: TextStyle(
            fontFamily: widget.fontFamily,
            color: widget.color,
            fontSize: widget.fontSize,
            fontWeight: widget.weight ?? FontWeight.w800,
            fontVariations: [
              if (widget.opticalSize case final opsz?)
                FontVariation('opsz', opsz),
              FontVariation(
                'wght',
                (widget.weight ?? FontWeight.w800).value.toDouble(),
              ),
            ],
            height: 1.0,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _controller,
          child: Center(child: _currentGlyph),
          builder: (context, resting) {
            final t = Curves.easeInOutCubic.transform(_controller.value);
            final rolling = _controller.isAnimating && _previous.isNotEmpty;
            if (!rolling) {
              return Transform.translate(
                offset: Offset(0, widget.dy),
                child: resting,
              );
            }
            return Stack(
              children: [
                // The expiring digit exits upward from the top of its
                // travel and the new one rises to the bottom of its own.
                Positioned.fill(
                  child: Transform.translate(
                    offset: Offset(0, widget.exitDy - widget.height * t),
                    child: Center(child: _previousGlyph ?? _glyph(_previous)),
                  ),
                ),
                Positioned.fill(
                  child: Transform.translate(
                    offset: Offset(0, widget.dy + widget.height * (1 - t)),
                    child: resting,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The angles of a dial's hands, in turns clockwise from 12: the hour hand
/// creeps across its hour, the minute hand steps once a minute and the
/// seconds hand once a second, the way a quartz movement ticks. With the
/// seconds hand off the face only rebuilds once a minute, so the minute
/// hand lands on its mark rather than creeping between ticks.
({double hour, double minute, double second}) handAngles(DateTime now) => (
  hour: (now.hour % 12 + now.minute / 60) / 12,
  minute: now.minute / 60,
  second: now.second / 60,
);

/// The Hand Clock: a round dial with a tick for every minute, heavier ones
/// for the hours, numbers at 12, 3, 6 and 9 or at every hour, and the hour,
/// minute and optional seconds hands. No disc is drawn: the dial sits
/// straight on the backdrop, like the other faces' digits.
///
/// The dial and the hands paint on separate layers, the dial behind a
/// RepaintBoundary, so a seconds tick only redraws three lines instead of
/// laying out the numbers again.
class HandClockFace extends StatelessWidget {
  const HandClockFace({
    super.key,
    required this.now,
    required this.color,
    required this.scale,
    required this.fontFamily,
    this.allNumbers = false,
    this.seconds = true,
    this.weight,
    this.opticalSize,
  });

  final DateTime now;

  /// The hands, numbers and ticks all take this one color.
  final Color color;
  final double scale;
  final String? fontFamily;

  /// Every hour numbered rather than only 12, 3, 6 and 9.
  final bool allNumbers;
  final bool seconds;

  /// The numbers' weight, or null for the dial's own regular.
  final FontWeight? weight;

  /// The font's optical size to ask for, where it has the axis.
  final double? opticalSize;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final diameter = (min(size.width, size.height) * 0.86 * scale).clamp(
      80.0,
      4000.0,
    );
    return SizedBox.square(
      dimension: diameter,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: _DialPainter(
                color: color,
                allNumbers: allNumbers,
                fontFamily: fontFamily,
                weight: weight ?? FontWeight.w400,
                opticalSize: opticalSize,
              ),
            ),
          ),
          CustomPaint(
            painter: _HandsPainter(
              angles: handAngles(now),
              color: color,
              seconds: seconds,
            ),
          ),
        ],
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.color,
    required this.allNumbers,
    required this.fontFamily,
    required this.weight,
    required this.opticalSize,
  });

  final Color color;
  final bool allNumbers;
  final String? fontFamily;
  final FontWeight weight;
  final double? opticalSize;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final center = size.center(Offset.zero);
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < 60; i++) {
      final hour = i % 5 == 0;
      final a = i / 60 * 2 * pi;
      final dir = Offset(sin(a), -cos(a));
      paint
        ..color = hour ? color : color.withValues(alpha: color.a * .45)
        ..strokeWidth = r * (hour ? .022 : .008);
      canvas.drawLine(
        center + dir * r * (hour ? .86 : .9),
        center + dir * r * .96,
        paint,
      );
    }
    // Twelve numbers have to share the ring, so they come in smaller than
    // the four.
    final fontSize = r * (allNumbers ? .15 : .19);
    for (var h = 1; h <= 12; h++) {
      if (!allNumbers && h % 3 != 0) continue;
      final a = h / 12 * 2 * pi;
      final painter = TextPainter(
        text: TextSpan(
          text: '$h',
          style: TextStyle(
            fontFamily: fontFamily,
            color: color,
            fontSize: fontSize,
            fontWeight: weight,
            fontVariations: clockFontVariations(opticalSize, weight),
            height: 1.0,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final at = center + Offset(sin(a), -cos(a)) * r * .7;
      painter.paint(canvas, at - Offset(painter.width / 2, painter.height / 2));
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.color != color ||
      old.allNumbers != allNumbers ||
      old.fontFamily != fontFamily ||
      old.weight != weight ||
      old.opticalSize != opticalSize;
}

class _HandsPainter extends CustomPainter {
  _HandsPainter({
    required this.angles,
    required this.color,
    required this.seconds,
  });

  final ({double hour, double minute, double second}) angles;
  final Color color;
  final bool seconds;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round;
    // A hand runs from a short tail behind the pivot out to its tip.
    void hand(double turns, double length, double tail, double width) {
      final a = turns * 2 * pi;
      final dir = Offset(sin(a), -cos(a));
      canvas.drawLine(
        center - dir * r * tail,
        center + dir * r * length,
        paint..strokeWidth = r * width,
      );
    }

    // The minute and seconds hands reach past the numbers into the ticks,
    // so a tip never stops on top of a number.
    hand(angles.hour, .5, .06, .05);
    hand(angles.minute, .82, .06, .034);
    if (seconds) hand(angles.second, .9, .16, .012);
    canvas.drawCircle(center, r * .045, paint);
  }

  @override
  bool shouldRepaint(_HandsPainter old) =>
      old.angles != angles || old.color != color || old.seconds != seconds;
}
