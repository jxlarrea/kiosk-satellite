import 'package:flutter/material.dart';

import '../../l10n/generated/ui_strings.dart';
import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_gradient.dart';
import '../color_picker.dart';
import '../kit.dart';
import 'dashboard_editor.dart' show StepRow;
import 'dashboard_theme.dart' show hexCardColor;
import 'gradient_background.dart';

/// Whether a dashboard in [skin] shows the ready-made gradients in their
/// dark look: in the dark theme, and always on Glass, whose words are light.
/// [dark] is the theme to show them for, the app's own when null.
bool gradientsDark(BuildContext context, String skin, {bool? dark}) =>
    skin == 'glass' ||
    (dark ?? Theme.of(context).brightness == Brightness.dark);

/// The name of a ready-made gradient, by its id.
String gradientName(UiStrings l, String id) => switch (id) {
  'aurora' => l.nativeDashboardsGradientAurora,
  'tide' => l.nativeDashboardsGradientTide,
  'ember' => l.nativeDashboardsGradientEmber,
  'dusk' => l.nativeDashboardsGradientDusk,
  'orchid' => l.nativeDashboardsGradientOrchid,
  'meadow' => l.nativeDashboardsGradientMeadow,
  'midnight' => l.nativeDashboardsGradientMidnight,
  'slate' => l.nativeDashboardsGradientSlate,
  'forest' => l.nativeDashboardsGradientForest,
  'clay' => l.nativeDashboardsGradientClay,
  'sand' => l.nativeDashboardsGradientSand,
  _ => id,
};

/// The ready-made gradients with their names, in the order they are listed.
List<(String, String)> gradientChoices(UiStrings l) => [
  for (final id in gradientPresets.keys) (id, gradientName(l, id)),
];

/// What Custom starts from over the gradient [value]: the ready-made one
/// itself when the controls can draw it, else three dark blues.
String customGradientStart(String value, {required bool dark}) {
  final css = gradientCss(value, dark: dark);
  return DashboardGradient.parse(css)?.simple == null
      ? 'linear-gradient(160deg, #26364f, #1a2436, #0c121d)'
      : css;
}

/// A gradient setting that holds [value] as the remote admin's control
/// draws it: the ready-made gradients ([choices]) in the look [dark] asks for, and what
/// the controls of a custom one show. `valid` is false for a text that is
/// no gradient the app draws.
Map<String, Object?> gradientInfo(
  List<(String, String)> choices,
  String value, {
  required bool dark,
}) {
  final preset = gradientPresets.containsKey(value);
  final css = gradientCss(value, dark: dark);
  final read = DashboardGradient.parse(css);
  return {
    'value': preset ? value : css,
    'valid': read != null,
    'custom': !preset,
    'dark': dark,
    'css': css,
    'layers': read?.layers.length ?? 0,
    'simple': ?read?.simple?.toJson(),
    'start': customGradientStart(value, dark: dark),
    'presets': [
      for (final (id, name) in choices) [id, name, gradientCss(id, dark: dark)],
    ],
  };
}

/// Picks a dashboard's gradient: a grid of the ready-made ones, then Custom
/// with its shape, its angle or center, its colors and the CSS of it all.
/// CSS with more to it than the controls show is changed as text only, and
/// a text that is no gradient is never handed on.
class GradientField extends StatefulWidget {
  const GradientField({
    super.key,
    required this.value,
    required this.dark,
    required this.onChanged,
  });

  final String value;
  final bool dark;

  /// Gets a ready-made gradient's name or CSS. [merge] while typing or
  /// stepping, so the edits fold into one undo step.
  final void Function(String value, {bool merge}) onChanged;

  @override
  State<GradientField> createState() => _GradientFieldState();
}

class _GradientFieldState extends State<GradientField> {
  late final _text = TextEditingController(text: _custom ? widget.value : '');

  /// The value handed on last, which comes back as the field's own.
  late String _sent = widget.value;

  /// The gradient Custom had before a ready-made one was picked.
  String? _before;
  bool _bad = false;

  bool get _custom => !gradientPresets.containsKey(widget.value);

  @override
  void didUpdateWidget(GradientField old) {
    super.didUpdateWidget(old);
    if (widget.value == old.value || widget.value == _sent) return;
    // Changed from outside, such as by Undo.
    _sent = widget.value;
    _bad = false;
    if (_custom) _text.text = widget.value;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send(String value, {bool merge = false}) {
    _sent = value;
    if (_bad) setState(() => _bad = false);
    widget.onChanged(value, merge: merge);
  }

  void _preset(String id) {
    if (widget.value == id) return;
    if (_custom) _before = widget.value;
    _send(id);
  }

  void _ownOne() {
    if (_custom) return;
    final css = _before ?? customGradientStart(widget.value, dark: widget.dark);
    _text.text = css;
    _send(css);
  }

  void _set(SimpleGradient next, {bool merge = false}) {
    _text.text = next.css;
    _send(next.css, merge: merge);
  }

  void _typed(String text) {
    final css = cleanGradient(text);
    final bad = DashboardGradient.parse(css) == null;
    if (bad != _bad) setState(() => _bad = bad);
    if (!bad && css != widget.value) _send(css, merge: true);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 560;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _grid(context, columns: wide ? 6 : 4, height: wide ? 58 : 52),
          if (_custom) ..._controls(context),
        ],
      );
    },
  );

  Widget _grid(
    BuildContext context, {
    required int columns,
    required double height,
  }) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final tiles = [
      for (final e in gradientPresets.entries)
        _Tile(
          name: gradientName(l, e.key),
          height: height,
          on: widget.value == e.key,
          onTap: () => _preset(e.key),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: GradientSwatch(
              css: widget.dark ? e.value.dark : e.value.light,
            ),
          ),
        ),
      _Tile(
        name: l.calendarColorCustom,
        height: height,
        on: _custom,
        onTap: _ownOne,
        child: CustomPaint(
          painter: _DashedBorder(scheme.outline),
          child: Center(
            child: Icon(Icons.tune, size: 22, color: scheme.onSurfaceVariant),
          ),
        ),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 10, 5, 10),
      child: Column(
        children: [
          for (var i = 0; i < tiles.length; i += columns) ...[
            if (i > 0) const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var k = i; k < i + columns; k++) ...[
                  if (k > i) const SizedBox(width: 10),
                  Expanded(
                    child: k < tiles.length ? tiles[k] : const SizedBox(),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _controls(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    final gradient = readGradient(widget.value);
    final simple = _bad ? null : gradient?.simple;
    final note = theme.textTheme.bodySmall?.copyWith(
      fontSize: 13,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return [
      if (simple != null) ...[
        _Labeled(
          title: l.nativeDashboardsGradientShape,
          trailing: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: 'linear',
                label: Text(l.nativeDashboardsGradientLinear, maxLines: 1),
              ),
              ButtonSegment(
                value: 'radial',
                label: Text(l.nativeDashboardsGradientRadial, maxLines: 1),
              ),
            ],
            selected: {simple.shape},
            onSelectionChanged: (v) => _set(simple.copyWith(shape: v.first)),
          ),
        ),
        if (simple.shape == 'linear')
          StepRow(
            title: l.nativeDashboardsGradientAngle,
            value: simple.angle,
            shown: '${simple.angle}°',
            min: 0,
            max: 359,
            step: 15,
            wrap: true,
            onChanged: (v) => _set(simple.copyWith(angle: v), merge: true),
          )
        else
          _Labeled(
            title: l.nativeDashboardsGradientCenter,
            child: KsDropdown<String>(
              expand: true,
              value: simple.center,
              items: [
                for (final (id, name) in gradientCenterNames(l))
                  DropdownMenuItem(value: id, child: Text(name)),
              ],
              onChanged: (v) {
                if (v != null) _set(simple.copyWith(center: v));
              },
            ),
          ),
        _Labeled(
          title: l.nativeDashboardsGradientColors,
          child: _Colors(
            colors: simple.colors,
            onChanged: (colors) => _set(simple.copyWith(colors: colors)),
          ),
        ),
      ],
      _Labeled(
        title: l.nativeDashboardsGradientCss,
        child: TextField(
          controller: _text,
          minLines: 5,
          maxLines: 10,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.multiline,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 13,
            height: 1.5,
          ),
          decoration: InputDecoration(
            errorText: _bad ? l.nativeDashboardsGradientInvalid : null,
            errorMaxLines: 3,
          ),
          onChanged: _typed,
        ),
      ),
      if (!_bad && simple == null && gradient != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            gradient.layers.length > 1
                ? l.nativeDashboardsGradientLayers
                : l.nativeDashboardsGradientTextOnly,
            style: note,
          ),
        ),
    ];
  }
}

/// The places the center of a radial gradient can have, with their names.
List<(String, String)> gradientCenterNames(UiStrings l) => [
  ('top left', l.screensaverMediaTopLeft),
  ('top', l.nativeDashboardsMarginTop),
  ('top right', l.screensaverMediaTopRight),
  ('left', l.nativeDashboardsMarginLeft),
  ('center', l.nativeDashboardsAlignCenter),
  ('right', l.nativeDashboardsMarginRight),
  ('bottom left', l.screensaverMediaBottomLeft),
  ('bottom', l.nativeDashboardsMarginBottom),
  ('bottom right', l.screensaverMediaBottomRight),
];

/// One gradient of the grid: its picture with a ring while it is the one
/// picked, and its name under it.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.name,
    required this.height,
    required this.on,
    required this.onTap,
    required this.child,
  });

  final String name;
  final double height;
  final bool on;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: on,
      label: name,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            CustomPaint(
              foregroundPainter: on ? _Ring(scheme.primary) : null,
              child: SizedBox(
                height: height,
                width: double.infinity,
                child: child,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.3,
                fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                color: on ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A ring around the picked gradient, with room between the two.
class _Ring extends CustomPainter {
  const _Ring(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      (Offset.zero & size).inflate(3.25),
      const Radius.circular(15.25),
    ),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = color,
  );

  @override
  bool shouldRepaint(_Ring old) => old.color != color;
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = color;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(.75),
          const Radius.circular(11.25),
        ),
      );
    for (final m in path.computeMetrics()) {
      for (var at = 0.0; at < m.length; at += 8) {
        canvas.drawPath(m.extractPath(at, at + 4.5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}

/// A setting of the gradient: its title with a small control beside it or a
/// wide one under it, as the editor's rows are.
class _Labeled extends StatelessWidget {
  const _Labeled({required this.title, this.trailing, this.child});

  final String title;
  final Widget? trailing;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style:
                        (theme.listTileTheme.titleTextStyle ??
                                theme.textTheme.bodyLarge)
                            ?.copyWith(fontSize: 15),
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          ?child,
        ],
      ),
    );
  }
}

/// The colors of a gradient in order, from two to six: each with a handle
/// that drags it, a swatch that opens the color picker and a remove button,
/// then Add color.
class _Colors extends StatelessWidget {
  const _Colors({required this.colors, required this.onChanged});

  final List<String> colors;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          // The index arrives adjusted for the removal.
          onReorderItem: (from, to) {
            final next = [...colors];
            next.insert(to, next.removeAt(from));
            onChanged(next);
          },
          children: [
            for (final (i, color) in colors.indexed)
              Material(
                key: ValueKey(i),
                color: Colors.transparent,
                child: SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      ReorderableDragStartListener(
                        index: i,
                        child: SizedBox(
                          width: 32,
                          height: 48,
                          child: Icon(
                            Icons.drag_indicator,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      _Swatch(
                        color: color,
                        onChanged: (c) => onChanged([...colors]..[i] = c),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          color.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15),
                        ),
                      ),
                      IconButton(
                        tooltip: l.commonRemove,
                        icon: const Icon(Icons.close),
                        onPressed: colors.length > SimpleGradient.least
                            ? () => onChanged([...colors]..removeAt(i))
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (colors.length < SimpleGradient.most)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => onChanged([...colors, colors.last]),
              icon: const Icon(Icons.add),
              label: Text(l.nativeDashboardsAddColor),
            ),
          ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color, required this.onChanged});

  final String color;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final shown = hexCardColor(color) ?? const Color(0xFF000000);
    return Tooltip(
      message: l.calendarEditColor,
      child: InkResponse(
        radius: 22,
        onTap: () async {
          int part(double v) => (v * 255).round();
          final picked = await pickColor(
            context,
            initial:
                '${part(shown.r)},${part(shown.g)},${part(shown.b)},'
                '${part(shown.a)}',
            title: l.calendarEditColor,
            offerOpacity: true,
          );
          if (picked == null || picked.isEmpty) return;
          final parts = [for (final p in picked.split(',')) int.parse(p)];
          onChanged(
            argbHex(
              (parts.length > 3 ? parts[3] : 255) << 24 |
                  parts[0] << 16 |
                  parts[1] << 8 |
                  parts[2],
            ),
          );
        },
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: shown,
            shape: BoxShape.circle,
            border: Border.all(color: Theme.of(context).colorScheme.outline),
          ),
        ),
      ),
    );
  }
}
