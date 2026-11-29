import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../app_container.dart';
import '../l10n/messages.dart';
import '../l10n/generated/ui_strings.dart';
import '../managers/device/haptics.dart';
import '../managers/device/tap_sound.dart';
import '../managers/glance/glance_manager.dart';
import '../managers/settings/definitions.dart' as defs;
import 'clock_faces.dart';
import 'glass_chip.dart';
import 'text_snapshot.dart';
import 'mdi_icon.dart';

/// The screensaver's At a Glance row: a few entity states (issue #37).
///
/// Two styles. The default draws each entity as a chip: a stadium pill in
/// one translucent dark grey, the icon in its own circle leading the name
/// with the value bold under it. Chips sharing a single line hug their
/// text; the moment they wrap, every chip takes the widest one's width,
/// so a stacked grid lines up instead of reading as rags. The pill
/// carries its own contrast, so the row reads over the photo modes as
/// well as the plain ones, and the circle takes the entity's state color
/// unless "Monochromatic icons" keeps it grey. "Floating text style"
/// keeps the original floating text, icon beside name over value in one
/// muted tone.
///
/// The text never colors in either style. The point is a row you can read
/// across a dark room without it competing with the clock, so state may
/// light the icon's circle but never tints the words: an open garage door
/// reads "Open", it does not glow orange.
///
/// The one exception is the Clock screensaver's Night mode ([night]): in
/// the dark both styles are drawn in the night color alone, the chips
/// included, so the row dims with the digits instead of staying a bright
/// white pill on an otherwise dark screen.
class GlanceRow extends StatelessWidget {
  const GlanceRow({
    super.key,
    required this.container,
    this.scale = 1,
    this.tint,
    this.night,
    this.narrow = false,
    this.glass,
    this.shadows = const [],
  });

  final AppContainer container;

  /// A drop shadow under the chips' text and icons, as Weather Mood gives
  /// its own chips. Chips style only.
  final List<Shadow> shadows;

  /// Weather Mood's glass, so the chips match its weather chips: the scene
  /// bends at their edges under the same rim and tint. Null keeps the dark
  /// pill every other mode shows. Chips style only.
  final GlassPalette? glass;

  /// Shrinks the whole row on small panels, where the clock above it has
  /// already taken what space there is.
  final double scale;

  /// The clock face's digit color, so the row reads as part of the face —
  /// and stays legible when the face's backdrop is bright (a flip clock
  /// with light cards would swallow the default light grey). Null keeps
  /// the standalone grey-on-black palette. Floating-text style only; the
  /// chips bring their own backdrop and palette.
  final Color? tint;

  /// The Clock screensaver's night color while its Night mode holds, null
  /// otherwise. Unlike [tint] it reaches both styles: the floating text
  /// takes it as its tint, and the chips give up their white-on-grey
  /// palette and state accents for a pill, circle, glyph and text all in
  /// this one color, since a lit chip defeats a screen dimmed for sleep.
  final Color? night;

  /// Wraps the row into a narrow centred block even on a landscape panel,
  /// for the modes whose bottom corners are spoken for (the Immich
  /// metadata panels): the chips cap their line width, the text style
  /// caps at portrait's two columns, and either way the row stays clear
  /// of the corners instead of spreading into them.
  final bool narrow;

  /// The width one entity gets. Every entity gets the same, so the row's
  /// geometry depends on how many there are and never on how long their
  /// names happen to be.
  static const _slotWidth = 210.0;

  /// The most entities placed side by side on a portrait panel. Past two
  /// there is no width left for a name.
  static const _portraitColumns = 2;

  /// The most the type is allowed to shrink when the slots are squeezed.
  /// Below this it stops being readable from across a room, which is the
  /// only reason the row exists.
  static const _minFit = 0.72;

  /// The widest a narrowed chip wrap may run: two chips at their 250 cap
  /// plus the gutter, with a little slack, so the narrowed grid lands on
  /// two columns even when every name runs to the cap. The chips size to
  /// content, so narrowing is a width cap rather than a column count.
  static const _narrowWidth = 520.0;

  /// The narrowest the row can wrap to and still read well, at the
  /// caller's [scale]: one line when that is shorter, otherwise two
  /// columns. A caller with a gap to fit, like the space between the
  /// Immich metadata panels, checks it against this (issue #916). Zero
  /// with nothing to show.
  static double compactWidth(
    BuildContext context,
    AppContainer container,
    double scale,
  ) {
    final entities = [
      for (final entity in container.glance.entities.value)
        if (!glanceValueBlank(entity)) entity,
    ];
    if (entities.isEmpty) return 0;
    scale *= container.settings.get(defs.screensaverGlanceScale) / 100;
    final columns = min(_portraitColumns, entities.length);
    if (container.settings.get(defs.screensaverGlanceTextOnly)) {
      return columns * _slotWidth * scale * _minFit;
    }
    final hideNames = container.settings.get(defs.screensaverGlanceHideNames);
    final font = glanceFont(container);
    final widths = [
      for (final entity in entities)
        _chipWidth(context, entity, scale, font, hideNames: hideNames),
    ];
    final spacing = 10 * scale;
    final line =
        widths.fold(0.0, (a, b) => a + b) + spacing * (entities.length - 1);
    final grid = columns * widths.reduce(max) + spacing * (columns - 1);
    return min(line, grid);
  }

  @override
  Widget build(
    BuildContext context,
  ) => ValueListenableBuilder<List<GlanceEntity>>(
    valueListenable: container.glance.entities,
    builder: (context, all, _) {
      // A chip whose value is blank has nothing to say (issue #691): a
      // text sensor that empties once its alert clears drops out of the
      // row and comes back with the next value.
      final entities = [
        for (final entity in all)
          if (!glanceValueBlank(entity)) entity,
      ];
      if (entities.isEmpty) return const SizedBox.shrink();
      final cards = !container.settings.get(defs.screensaverGlanceTextOnly);
      // Hide names: icon and value only, the value grown into the
      // name's room. Read once here so the chip measurement and the
      // chips agree on the line they are sizing to.
      final hideNames = container.settings.get(defs.screensaverGlanceHideNames);
      // The Font family and Font weight rows, the widgets' vocabulary:
      // resolved once so the chip measurement and the chips agree.
      final font = glanceFont(container);
      // The Row scaling slider, on top of the caller's own computed
      // scale, so every placement of the row follows it alike (the
      // Widget scaling precedent). Shadowing the field keeps the whole
      // build reading one corrected scale.
      final scale =
          this.scale *
          (container.settings.get(defs.screensaverGlanceScale).toDouble() /
              100);
      final row = LayoutBuilder(
        builder: (context, constraints) {
          if (cards) {
            // Narrow caps the line width so the chips break clear of a
            // mode's claimed bottom corners; a portrait screen narrows
            // itself by running out of width.
            final bw = container.settings.get(defs.screensaverGlanceBwIcons);
            final maxWidth = narrow
                ? min(constraints.maxWidth, _narrowWidth * scale)
                : constraints.maxWidth;
            final spacing = 10 * scale;
            // Each chip's natural width, measured up front so the layout
            // can be decided in one pass: chips that share a single line
            // hug their text, the reference look, but the moment they
            // wrap they take one shared width — the widest chip's — so
            // the grid's edges line up instead of reading as rags.
            final widths = [
              for (final entity in entities)
                _chipWidth(context, entity, scale, font, hideNames: hideNames),
            ];
            final total =
                widths.fold(0.0, (a, b) => a + b) +
                spacing * (entities.length - 1);
            if (total <= maxWidth) {
              // One line, content-hugging. heightFactor 1: hug the chips'
              // height. An expanding Center filled whatever box the caller
              // gave, so the bottom-pinned overlay's row floated to the
              // middle of the screen.
              return Center(
                heightFactor: 1,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (index, entity) in entities.indexed) ...[
                      if (index > 0) SizedBox(width: spacing),
                      GlanceTap(
                        key: ValueKey(entity.entityId),
                        container: container,
                        entity: entity,
                        scale: scale,
                        color: night,
                        child: _GlanceCard(
                          entity: entity,
                          scale: scale,
                          bw: bw,
                          hideName: hideNames,
                          night: night,
                          font: font,
                          glass: glass,
                          shadows: shadows,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }
            // Wrapped: the uniform grid. As many shared-width chips per
            // line as the width takes, the last line centred short.
            final chip = min(widths.reduce(max), maxWidth);
            final columns = max(
              1,
              min(entities.length, (maxWidth + spacing) ~/ (chip + spacing)),
            );
            final lines = <List<GlanceEntity>>[
              for (var i = 0; i < entities.length; i += columns)
                entities.sublist(i, min(i + columns, entities.length)),
            ];
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, line) in lines.indexed) ...[
                  if (index > 0) SizedBox(height: spacing),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final (column, entity) in line.indexed) ...[
                        if (column > 0) SizedBox(width: spacing),
                        SizedBox(
                          width: chip,
                          child: GlanceTap(
                            key: ValueKey(entity.entityId),
                            container: container,
                            entity: entity,
                            scale: scale,
                            color: night,
                            child: _GlanceCard(
                              entity: entity,
                              scale: scale,
                              bw: bw,
                              hideName: hideNames,
                              night: night,
                              font: font,
                              glass: glass,
                              shadows: shadows,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            );
          }
          // Two across at most on a portrait panel, wrapping onto
          // further rows; a landscape one takes them all in a single
          // row. Three squeezed across a portrait screen left every
          // name truncated to a stub. A narrowed landscape row wraps
          // the same way portrait does.
          final size = MediaQuery.sizeOf(context);
          final perRow = narrow || size.height > size.width
              ? min(_portraitColumns, entities.length)
              : entities.length;
          final rows = <List<GlanceEntity>>[
            for (var i = 0; i < entities.length; i += perRow)
              entities.sublist(i, min(i + perRow, entities.length)),
          ];
          // Widths here are LOGICAL pixels: a 540px portrait panel at
          // this density is only 443 of them. The slot is shared by
          // every row so the columns line up down the grid.
          final slot = min(_slotWidth * scale, constraints.maxWidth / perRow);
          // How much the slot had to give up, floored so the type never
          // shrinks past reading distance; past that point the names
          // truncate rather than the row becoming unreadable.
          final fit = (slot / (_slotWidth * scale)).clamp(_minFit, 1.0);
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, row) in rows.indexed) ...[
                if (index > 0) SizedBox(height: 16 * scale * fit),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  // Explicit, because this row is handed a full-width
                  // box when pinned to the bottom of the clock
                  // screensaver: left to the default it would lay the
                  // slots out from the left edge and the centre entity
                  // would no longer meet the clock. A short final row
                  // centres under the ones above it.
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Equal-width slots, each entity centred in its own.
                    // Sizing them to their content instead let a long
                    // name drag the row sideways, so its centre stopped
                    // agreeing with the clock's above it.
                    for (final entity in row)
                      SizedBox(
                        width: slot,
                        child: Center(
                          child: GlanceTap(
                            key: ValueKey(entity.entityId),
                            container: container,
                            entity: entity,
                            scale: scale * fit,
                            color: night ?? tint,
                            pill: false,
                            child: _GlanceItem(
                              entity: entity,
                              scale: scale * fit,
                              tint: night ?? tint,
                              hideName: hideNames,
                              font: font,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          );
        },
      );
      // One read of the scene behind serves every glass chip in the row.
      return glass != null && cards ? BackdropGroup(child: row) : row;
    },
  );
}

/// One entity on the row, and what a touch on it does. Every entity takes
/// its own taps and the screensaver stays up, its dimming included: the
/// touch is marked on its way down, ahead of the kiosk screen's own report
/// of it, as the timer pills and the Now Playing controls do. Without a tap
/// action a tap does nothing at all. A tap anywhere off the row still
/// dismisses the screensaver.
///
/// The feedback, for an entity with a tap action: it sinks a little while
/// pressed and springs back on release, a ripple spreads from the finger,
/// and the outline lights once the action has run. A refused or failed
/// action shakes the entity and lights its outline red instead. At night
/// everything stays in the night color. Haptic feedback adds a buzz to the
/// tap and Play tap sounds a short tock.
class GlanceTap extends StatefulWidget {
  const GlanceTap({
    super.key,
    required this.container,
    required this.entity,
    required this.scale,
    required this.child,
    this.color,
    this.pill = true,
  });

  final AppContainer container;
  final GlanceEntity entity;
  final double scale;
  final Widget child;

  /// The color the feedback is drawn in: the night color or the clock
  /// tint, null for white.
  final Color? color;

  /// The chips style: the ripple and the outline follow the stadium. The
  /// floating text gets a rounded box around the item instead.
  final bool pill;

  @override
  State<GlanceTap> createState() => _GlanceTapState();
}

class _GlanceTapState extends State<GlanceTap> with TickerProviderStateMixin {
  // Made on first use, so an entity without a tap action, or one never
  // tapped, holds no controllers at all.
  AnimationController? _pressController;
  AnimationController? _rippleController;
  AnimationController? _outlineController;
  AnimationController? _shakeController;

  AnimationController get _press => _pressController ??= AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 110),
    reverseDuration: const Duration(milliseconds: 320),
  );
  AnimationController get _ripple => _rippleController ??= AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  AnimationController get _outline =>
      _outlineController ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 900),
      );
  AnimationController get _shake => _shakeController ??= AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  Offset _origin = Offset.zero;
  bool _failed = false;
  bool _busy = false;

  /// Night mode and the tinted clock refuse a red outline: it would be
  /// the brightest thing on a screen dimmed for sleep.
  static const _red = Color(0xFFE57373);

  @override
  void dispose() {
    _pressController?.dispose();
    _rippleController?.dispose();
    _outlineController?.dispose();
    _shakeController?.dispose();
    super.dispose();
  }

  Future<void> _tap() async {
    final c = widget.container;
    if (c.settings.get(defs.screensaverGlanceHaptics)) {
      Haptics.tap(strength: c.settings.get(defs.haHapticsStrength));
    }
    if (c.settings.get(defs.screensaverGlanceTapSound)) {
      TapSound.tock(
        volume: c.settings.get(defs.screensaverGlanceTapSoundVolume) / 100,
      );
    }
    if (_busy) return;
    _busy = true;
    unawaited(_ripple.forward(from: 0));
    final outcome = await c.glance.tap(widget.entity);
    _busy = false;
    if (!mounted) return;
    setState(() => _failed = outcome != GlanceTapOutcome.ran);
    unawaited(_outline.forward(from: 0));
    if (_failed) unawaited(_shake.forward(from: 0));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.entity.action == null) {
      // Takes the tap so the screensaver stays up, and does nothing with
      // it. The empty onTap wins the tap over the screensaver's own
      // tap-to-wake underneath.
      return Listener(
        onPointerDown: (_) => widget.container.screensaver.markGlanceTouch(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          child: widget.child,
        ),
      );
    }
    final color = widget.color ?? Colors.white;
    return GlanceTapTarget(child: _actionTarget(color));
  }

  Widget _actionTarget(Color color) {
    return Listener(
      onPointerDown: (event) {
        widget.container.screensaver.markGlanceTouch();
        _origin = event.localPosition;
        _press.forward();
      },
      onPointerUp: (_) => _press.reverse(),
      onPointerCancel: (_) => _press.reverse(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        child: AnimatedBuilder(
          animation: Listenable.merge([_press, _shake]),
          builder: (context, child) {
            final t = _shake.value;
            // Three swings that die away, about the width of a hairline
            // gap: enough to read as "no" without throwing the row about.
            final dx = sin(t * pi * 6) * (1 - t) * 7 * widget.scale;
            final pressed = Curves.easeOut.transform(_press.value);
            return Transform.translate(
              offset: Offset(dx, 0),
              child: Transform.scale(scale: 1 - 0.05 * pressed, child: child),
            );
          },
          child: CustomPaint(
            foregroundPainter: _GlanceTapPainter(
              ripple: _ripple,
              outline: _outline,
              origin: () => _origin,
              color: color,
              outlineColor: _failed && widget.color == null ? _red : color,
              pill: widget.pill,
              scale: widget.scale,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Marks an At a Glance entity that has a tap action, so Lockdown Mode's
/// in-app shield can let a touch through to it and to nothing else (Allow
/// At a Glance tap actions). Every marked entity on screen is in [boxes]
/// while it is laid out.
class GlanceTapTarget extends SingleChildRenderObjectWidget {
  const GlanceTapTarget({super.key, super.child});

  /// The marked entities on screen now.
  static final boxes = <RenderBox>{};

  /// Whether [global] lands on a marked entity.
  static bool hits(Offset global) {
    for (final box in boxes) {
      if (!box.attached || !box.hasSize) continue;
      if ((Offset.zero & box.size).contains(box.globalToLocal(global))) {
        return true;
      }
    }
    return false;
  }

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTapTarget();
}

class _RenderTapTarget extends RenderProxyBox {
  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    GlanceTapTarget.boxes.add(this);
  }

  @override
  void detach() {
    GlanceTapTarget.boxes.remove(this);
    super.detach();
  }
}

/// The ripple and the outline over a tapped entity. Paints nothing at
/// rest, so an idle row costs no more than before.
class _GlanceTapPainter extends CustomPainter {
  _GlanceTapPainter({
    required this.ripple,
    required this.outline,
    required this.origin,
    required this.color,
    required this.outlineColor,
    required this.pill,
    required this.scale,
  }) : super(repaint: Listenable.merge([ripple, outline]));

  final Animation<double> ripple;
  final Animation<double> outline;
  final Offset Function() origin;
  final Color color;
  final Color outlineColor;
  final bool pill;
  final double scale;

  /// The shape the feedback follows. A StadiumBorder for the chips, the
  /// pill's own shape. For the floating text a rounded box whose radius
  /// never passes half its height (see _GlanceCard on over-sized RRects).
  Path _shape(Rect rect) => pill
      ? const StadiumBorder().getOuterPath(rect)
      : (Path()..addRRect(
          RRect.fromRectAndRadius(
            rect.inflate(8 * scale),
            Radius.circular(min(14 * scale, rect.height / 2 + 8 * scale)),
          ),
        ));

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = ripple.value;
    if (r > 0 && r < 1) {
      final reach = sqrt(size.width * size.width + size.height * size.height);
      canvas.save();
      canvas.clipPath(_shape(rect));
      canvas.drawCircle(
        origin(),
        reach * Curves.easeOutCubic.transform(r),
        Paint()..color = color.withValues(alpha: 0.3 * (1 - r)),
      );
      canvas.restore();
    }
    final o = outline.value;
    if (o > 0 && o < 1) {
      // Lit at once, then fading out.
      final fade = 1 - Curves.easeIn.transform(o);
      canvas.drawPath(
        _shape(rect.deflate(0.75)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 * scale
          ..color = outlineColor.withValues(alpha: 0.85 * fade),
      );
    }
  }

  @override
  bool shouldRepaint(_GlanceTapPainter old) =>
      old.color != color ||
      old.outlineColor != outlineColor ||
      old.pill != pill ||
      old.scale != scale;
}

/// The width a chip wants: its widest text line plus the fixed chrome
/// (padding, icon circle, gap, the hairline border Container folds into
/// its padding), capped exactly like the chip itself. Measured with a
/// TextPainter so GlanceRow can pick between the content-hugging line and
/// the uniform grid without laying anything out twice; keep the sizes here
/// in lockstep with _GlanceCard's.
double _chipWidth(
  BuildContext context,
  GlanceEntity entity,
  double scale,
  GlanceFont font, {
  required bool hideNames,
}) {
  double line(String text, double size, FontWeight weight) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: font.style(fontSize: size, weight: weight),
      ),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    return painter.width;
  }

  final text = hideNames
      ? line(
          glanceStateText(entity, strings: l10n(context)),
          _GlanceCard.valueAloneSize * scale,
          FontWeight.w600,
        )
      : max(
          line(entity.displayName, 13 * scale, FontWeight.w400),
          line(
            glanceStateText(entity, strings: l10n(context)),
            17 * scale,
            FontWeight.w600,
          ),
        );
  // 6 + 40 + 10 + 18: left pad, circle, gap, right pad; +2 for the border.
  return min(text + 74 * scale + 2, 250 * scale);
}

/// The accent behind an entity's icon in the chip style: the pastel of its
/// active state, null for the neutral circle. Approximates the way Home
/// Assistant lights up an active tile, so color means "something is going
/// on" and never decoration: a lit light glows amber, an unlocked lock
/// warns red, and everything idle (and every plain sensor) stays grey.
Color? glanceIconAccent(GlanceEntity entity) {
  // Material 300-level pastels: solid circles in the reference style,
  // light enough that the dark icon glyph stays readable on all of them.
  const amber = Color(0xFFFFD54F);
  const red = Color(0xFFE57373);
  const green = Color(0xFF81C784);
  const blue = Color(0xFF64B5F6);
  const purple = Color(0xFFB39DDB);
  const orange = Color(0xFFFF8A65);
  const indigo = Color(0xFF9FA8DA);
  const cyan = Color(0xFF4DD0E1);
  final domain = entity.entityId.split('.').first;
  final state = entity.state;
  final on = state == 'on';
  return switch (domain) {
    'light' || 'switch' || 'input_boolean' => on ? amber : null,
    'fan' => on ? cyan : null,
    'lock' => switch (state) {
      'unlocked' => red,
      'locked' => green,
      _ => null,
    },
    'cover' => switch (state) {
      'open' || 'opening' || 'closing' => purple,
      _ => null,
    },
    'binary_sensor' =>
      !on
          ? null
          : switch (entity.deviceClass) {
              'moisture' ||
              'smoke' ||
              'gas' ||
              'carbon_monoxide' ||
              'problem' ||
              'safety' ||
              'tamper' ||
              'battery' => red,
              _ => amber,
            },
    'climate' => switch (state) {
      'heat' => orange,
      'cool' => blue,
      'heat_cool' || 'auto' => green,
      'dry' => amber,
      'fan_only' => cyan,
      _ => null,
    },
    'media_player' => state == 'playing' ? indigo : null,
    'person' || 'device_tracker' => state == 'home' ? green : null,
    'alarm_control_panel' => switch (state) {
      'triggered' => red,
      'arming' || 'pending' => amber,
      'armed_away' ||
      'armed_home' ||
      'armed_night' ||
      'armed_vacation' ||
      'armed_custom_bypass' => green,
      _ => null,
    },
    'vacuum' => state == 'cleaning' || state == 'returning' ? blue : null,
    'sun' => state == 'above_horizon' ? amber : null,
    _ => null,
  };
}

/// One entity as a chip: a stadium pill in one translucent dark grey,
/// sized to its content, the icon in its own circle leading the name with
/// the value bold under it. The circle takes the entity's state color
/// ([glanceIconAccent]) unless Monochromatic icons keeps it in the
/// neutral grey; the text never colors either way, and the clock tint
/// never reaches the chip, because the pill, not the backdrop, is what
/// the text has to stay legible against.
///
/// Night mode is the exception ([night]): the whole chip is drawn in the
/// night color, the pill and circle as faint washes of it, the glyph and
/// text in it outright, and the state accents stand down, so the row
/// dims with the clock instead of staying lit beside it.
class _GlanceCard extends StatelessWidget {
  const _GlanceCard({
    required this.entity,
    required this.scale,
    required this.bw,
    required this.hideName,
    required this.font,
    this.night,
    this.glass,
    this.shadows = const [],
  });

  final GlanceEntity entity;
  final double scale;
  final GlanceFont font;

  /// A drop shadow under the text and icon, as [GlanceRow.shadows].
  final List<Shadow> shadows;

  /// The Clock screensaver's night color while its Night mode holds.
  final Color? night;

  /// Glass instead of the dark pill, as [GlanceRow.glass].
  final GlassPalette? glass;

  /// Monochromatic icons: keep the circle in the neutral grey even for an
  /// active entity.
  final bool bw;

  /// Hide names: the value alone beside the circle, at [valueAloneSize].
  final bool hideName;

  /// The value's size when it has the chip to itself: as tall as the two
  /// lines it replaces, so the chip keeps its height and the reading
  /// gets bigger rather than the pill getting shorter.
  static const valueAloneSize = 24.0;

  /// Dark enough to hold white text over a bright photo, translucent
  /// enough that the photo still shows the chip is sitting on it.
  static const _background = Color(0xB31C1C1E);

  /// The circle behind an idle entity's icon, a step lighter than the
  /// pill so the circle reads even without an accent.
  static const _circleNeutral = Color(0x24FFFFFF);

  /// The icon glyph on a colored circle: dark on the pastel, the way the
  /// reference chips draw a black bulb on the amber circle.
  static const _iconOnAccent = Color(0xDE212121);

  /// The hairline around the pill, a touch of white so the chip's edge
  /// reads even where the photo behind it is as dark as the pill.
  static const _border = Color(0x30FFFFFF);

  @override
  Widget build(BuildContext context) {
    // Full white for name and value both: the pill provides the
    // contrast, so the hierarchy lives in size and weight alone. At
    // night the name steps back a little from the value, the way the
    // floating text reads, since the pill no longer carries the contrast.
    final night = this.night;
    final label = night?.withValues(alpha: 0.75) ?? Colors.white;
    final value = night ?? Colors.white;
    // No state accents in the dark: a pastel circle is exactly the light
    // Night mode exists to put out.
    final accent = bw || night != null ? null : glanceIconAccent(entity);
    final background = night?.withValues(alpha: 0.16) ?? _background;
    final border = night?.withValues(alpha: 0.4) ?? _border;
    final glass = night == null ? this.glass : null;
    final circle =
        night?.withValues(alpha: 0.28) ?? glass?.circle ?? _circleNeutral;
    Widget pill(Decoration? decoration, Widget child) => Container(
      // Capped so one long name cannot stretch its pill across the
      // screen; the name inside truncates instead.
      constraints: BoxConstraints(maxWidth: 250 * scale),
      padding: EdgeInsets.fromLTRB(6 * scale, 6 * scale, 18 * scale, 6 * scale),
      decoration: decoration,
      child: child,
    );
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 40 * scale,
          height: 40 * scale,
          alignment: Alignment.center,
          // Glass keeps the disc clear and lights the glyph in the
          // accent instead, with the chip glowing in the same color.
          decoration:
              glass?.disc(scale) ??
              BoxDecoration(color: accent ?? circle, shape: BoxShape.circle),
          // Full white on the neutral circle; the dark glyph only on a
          // pastel, where white would wash out. The night color on its
          // own wash at night.
          child: GlanceIcon(
            entity: entity,
            size: 22 * scale,
            shadows: shadows,
            color: glass != null
                ? accent ?? value
                : accent != null
                ? _iconOnAccent
                : value,
          ),
        ),
        SizedBox(width: 10 * scale),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!hideName)
                Text(
                  entity.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: font.style(
                    color: label,
                    fontSize: 13 * scale,
                    height: 1.15,
                    shadows: shadows,
                  ),
                ),
              Text(
                glanceStateText(entity, strings: l10n(context)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: font.style(
                  color: value,
                  fontSize: (hideName ? valueAloneSize : 17) * scale,
                  height: 1.2,
                  weight: FontWeight.w600,
                  shadows: shadows,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    // Blurred shadows redraw every frame on Impeller unless the pill's
    // content is kept as an image until what it shows changes.
    final body = shadows.isEmpty
        ? content
        : TextSnapshot(
            content: (
              entity.displayName,
              glanceStateText(entity, strings: l10n(context)),
              entity.icon,
              accent,
              hideName,
              scale,
              font.family,
              font.weight,
            ),
            bleed: 20 * scale,
            child: content,
          );
    if (glass != null) {
      return GlassChip(
        palette: glass,
        fallback: pill(glass.decoration, body),
        child: pill(null, body),
      );
    }
    // A StadiumBorder, not a BoxDecoration with a large corner radius: the
    // stadium's radius is always half the pill's own height. A radius
    // bigger than the box (40 * scale on a ~52px pill) is an over-sized
    // RRect the engine must renormalize, and re-rasterizing that shape at
    // a new size froze Impeller's raster thread on the Tab S8, the whole
    // app kept running behind a stuck last frame.
    return pill(
      ShapeDecoration(
        color: background,
        shape: StadiumBorder(side: BorderSide(color: border)),
      ),
      body,
    );
  }
}

class _GlanceItem extends StatelessWidget {
  const _GlanceItem({
    required this.entity,
    required this.scale,
    required this.hideName,
    required this.font,
    this.tint,
  });

  final GlanceEntity entity;
  final double scale;
  final GlanceFont font;
  final Color? tint;

  /// Hide names: the value alone beside the icon, grown to the height
  /// the two lines took.
  final bool hideName;

  @override
  Widget build(BuildContext context) {
    // The date's tone for the name, a brighter one for the value: the value
    // is the thing being checked, the label only says what it belongs to.
    // A tinted row keeps the same two-tone reading in the face's color.
    final label = tint?.withValues(alpha: 0.65) ?? const Color(0xFF9E9E9E);
    final value = tint ?? const Color(0xFFE8E8E8);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlanceIcon(entity: entity, size: 34 * scale, color: label),
        SizedBox(width: 12 * scale),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!hideName)
                Text(
                  entity.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: font.style(
                    color: label,
                    fontSize: 15 * scale,
                    height: 1.15,
                  ),
                ),
              Text(
                glanceStateText(entity, strings: l10n(context)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: font.style(
                  color: value,
                  fontSize: (hideName ? 26 : 19) * scale,
                  height: 1.2,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The state as a person reads it: Home Assistant's raw values are lowercase
/// slugs, and a numeric sensor means nothing without its unit.
String glanceStateText(GlanceEntity entity, {UiStrings? strings}) {
  final state = entity.state;
  if (state == null || state.isEmpty) return '…';
  if (state == 'unavailable') {
    return strings?.glanceUnavailable ?? 'Unavailable';
  }
  // An entity configured to show an attribute (issue #132) shows that
  // instead of the state. Slug-like values get the same prettifying the
  // state would; units and precision do not apply, they are state-only.
  final attribute = entity.attribute;
  if (attribute != null) {
    final value = entity.attributeValue;
    if (value == null || value.isEmpty) return '…';
    if (double.tryParse(value) != null) return value;
    return _pretty(value);
  }
  if (state == 'unknown') return strings?.glanceUnknown ?? 'Unknown';
  // Home Assistant's own wording when it has one (issue #919): "Closed"
  // for a window that is "off", in the server's language. Numbers never
  // have one and fall through to the rounding below.
  final label = entity.labels?.label(
    entity.entityId,
    entity.deviceClass,
    state,
  );
  if (label != null) return label;
  final unit = entity.unit;
  // A numeric state rounds to the entity's Display precision, padded the
  // same way Home Assistant's own cards pad it, so the row and the
  // dashboard never disagree about the same sensor (issue #74). States
  // arrive raw over the socket; the registry is where the setting lives.
  final precision = entity.precision;
  if (precision != null) {
    final number = double.tryParse(state);
    if (number != null) {
      final rounded = number.toStringAsFixed(precision);
      return unit == null || unit.isEmpty ? rounded : '$rounded $unit';
    }
  }
  final pretty = _pretty(state);
  return unit == null || unit.isEmpty ? pretty : '$pretty $unit';
}

/// Whether an entity's reading is in but blank (issue #691): an empty
/// state, or an empty or missing attribute when it shows one. The row
/// leaves the chip out and the entity widget hides rather than showing
/// "…". Unavailable still reads.
bool glanceValueBlank(GlanceEntity entity) {
  final state = entity.state;
  if (state == null) return false;
  if (state.trim().isEmpty) return true;
  if (state == 'unavailable') return false;
  if (entity.attribute == null) return false;
  return (entity.attributeValue ?? '').trim().isEmpty;
}

String _pretty(String value) => value
    .split('_')
    .map(
      (word) => word.isEmpty ? word : word[0].toUpperCase() + word.substring(1),
    )
    .join(' ');

/// The icon an entity draws with: the one it carries, when someone set one
/// in Home Assistant, and the domain default otherwise.
///
/// An icon set by hand is a Material Design Icon name, which the app now
/// draws for real from the bundled set (see ui/mdi_icon.dart). The default
/// stays a Material one: Home Assistant computes those in its frontend and
/// never sends them, so it is this app's own guess at what the entity is,
/// and it has to be on screen in the first frame, before any icon file has
/// been read.
class GlanceIcon extends StatelessWidget {
  const GlanceIcon({
    super.key,
    required this.entity,
    required this.size,
    required this.color,
    this.shadows = const [],
  });

  final GlanceEntity entity;
  final double size;
  final Color color;
  final List<Shadow> shadows;

  @override
  Widget build(BuildContext context) {
    final own = entity.icon;
    final fallback = glanceIcon(entity);
    if (own == null || !MdiIcons.looksLikeIcon(own)) {
      return Icon(fallback, size: size, color: color, shadows: shadows);
    }
    return MdiIcon(
      name: own,
      size: size,
      color: color,
      fallback: fallback,
      shadows: shadows,
    );
  }
}

/// The domain default: what this app draws when Home Assistant sends no
/// icon of its own, which is most of the time. A row of identical dots
/// would defeat the point of glancing at it.
IconData glanceIcon(GlanceEntity entity) {
  final domain = entity.entityId.split('.').first;
  final deviceClass = entity.deviceClass;
  final state = entity.state;
  final open = state == 'on' || state == 'open' || state == 'unlocked';
  return switch (domain) {
    'lock' => state == 'unlocked' ? Icons.lock_open : Icons.lock,
    'cover' => switch (deviceClass) {
      'garage' => Icons.garage,
      'gate' => Icons.fence,
      'door' => Icons.sensor_door,
      'window' => Icons.sensor_window,
      _ => Icons.blinds,
    },
    'binary_sensor' => switch (deviceClass) {
      'garage_door' => Icons.garage,
      'door' => Icons.sensor_door,
      'window' => Icons.sensor_window,
      'motion' => open ? Icons.directions_run : Icons.sensors_off,
      'moisture' => Icons.water_drop,
      'smoke' => Icons.local_fire_department,
      'lock' => open ? Icons.lock_open : Icons.lock,
      'presence' || 'occupancy' => open ? Icons.person : Icons.person_outline,
      'battery' => Icons.battery_alert,
      _ => open ? Icons.check_circle : Icons.circle_outlined,
    },
    'light' => open ? Icons.lightbulb : Icons.lightbulb_outline,
    'switch' => open ? Icons.toggle_on : Icons.toggle_off,
    'fan' => Icons.mode_fan_off,
    'climate' => Icons.thermostat,
    'water_heater' => Icons.water_damage,
    'alarm_control_panel' =>
      state == 'disarmed' ? Icons.shield_outlined : Icons.shield,
    'person' ||
    'device_tracker' => state == 'home' ? Icons.home : Icons.directions_walk,
    'vacuum' => Icons.cleaning_services,
    'media_player' => Icons.speaker,
    'camera' => Icons.videocam,
    'sun' => state == 'above_horizon' ? Icons.wb_sunny : Icons.nights_stay,
    'weather' => Icons.cloud,
    'automation' || 'script' => Icons.play_circle_outline,
    'input_boolean' => open ? Icons.toggle_on : Icons.toggle_off,
    'sensor' => switch (deviceClass) {
      'temperature' => Icons.thermostat,
      'humidity' => Icons.water_drop,
      'battery' => Icons.battery_full,
      'power' || 'energy' => Icons.bolt,
      'illuminance' => Icons.light_mode,
      'pressure' => Icons.speed,
      'carbon_dioxide' || 'carbon_monoxide' => Icons.cloud_queue,
      'timestamp' => Icons.schedule,
      _ => Icons.sensors,
    },
    _ => Icons.sensors,
  };
}

/// The At a Glance row's font: the Font family and Font weight rows
/// resolved through the clock's vocabulary, so the row can wear the same
/// face as the clock or the widgets. A weight override replaces every
/// line's own weight; Default keeps regular names and semibold values.
class GlanceFont {
  const GlanceFont({this.family, this.weight, this.opticalSize});

  final String? family;
  final FontWeight? weight;
  final double? opticalSize;

  /// A line's style: [weight] is the line's own, which the override beats.
  TextStyle style({
    Color? color,
    required double fontSize,
    double? height,
    FontWeight? weight,
    List<Shadow>? shadows,
  }) {
    final w = this.weight ?? weight ?? FontWeight.w400;
    return TextStyle(
      color: color,
      fontSize: fontSize,
      height: height,
      shadows: shadows,
      fontWeight: w,
      fontFamily: family,
      fontVariations: clockFontVariations(opticalSize, w),
    );
  }
}

GlanceFont glanceFont(AppContainer container) {
  final font = container.settings.get(defs.screensaverGlanceFont);
  return GlanceFont(
    family: clockFontFamily(font),
    weight: clockWeightOverride(
      container.settings.get(defs.screensaverGlanceFontWeight),
    ),
    opticalSize: clockOpticalSize(font),
  );
}
