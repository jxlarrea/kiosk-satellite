import 'package:flutter/material.dart';

import '../core/color_recents.dart';
import '../l10n/messages.dart';
import 'kit.dart';
import 'theme.dart';

/// Pick an RGB color: a live preview, three channel sliders, and a row of
/// presets for the common clock colors. Returns "r,g,b" (matching how the
/// setting is stored), or null if cancelled.
///
/// Built from sliders rather than a package: it is the one color control in
/// the app, and a dependency-free RGB dialog is plenty for choosing a legible
/// clock tint.
///
/// With [offerDefault] the dialog also has a Default button, which answers
/// an empty string: the caller clears the color.
///
/// With [offerOpacity] it also has an Opacity slider, and a color that is
/// not fully opaque comes back as "r,g,b,a" with its alpha from 0 to 255.
/// [initial] can carry the alpha the same way. The recent colors keep the
/// alpha too: a see-through one shows over a checkerboard and a tap on a
/// recent color sets the opacity it was saved with. Without [offerOpacity]
/// the recent colors show and apply as "r,g,b".
///
/// A tap on the preview turns its values into a text field, which takes a
/// color typed as [parseColorEntry] reads it.
Future<String?> pickColor(
  BuildContext context, {
  required String initial,
  required String title,
  bool offerDefault = false,
  bool offerOpacity = false,
}) async {
  final recent = await ColorRecents.load();
  if (!context.mounted) return null;
  final picked = await showDialog<String>(
    context: context,
    builder: (_) => _ColorPickerDialog(
      initial: initial,
      title: title,
      recent: offerOpacity ? recent : ColorRecents.opaque(recent),
      offerDefault: offerDefault,
      offerOpacity: offerOpacity,
    ),
  );
  if (picked != null && picked.isNotEmpty) {
    await ColorRecents.remember(picked);
  }
  return picked;
}

Color _parse(String rgb) {
  final parts = rgb.split(',').map((p) => int.tryParse(p.trim())).toList();
  if ((parts.length == 3 || parts.length == 4) &&
      parts.every((p) => p != null)) {
    return Color.fromARGB(
      parts.length == 4 ? parts[3]!.clamp(0, 255) : 255,
      parts[0]!.clamp(0, 255),
      parts[1]!.clamp(0, 255),
      parts[2]!.clamp(0, 255),
    );
  }
  return const Color(0xFFFAFAFA);
}

String _toRgb(Color c) =>
    '${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()}';

final _hexEntry = RegExp(
  r'^#?([0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$',
);
final _rgbEntry = RegExp(r'^rgba?\((.*)\)$', caseSensitive: false);
final _channelEntry = RegExp(r'^\d{1,3}$');
final _alphaEntry = RegExp(r'^(\d+(?:\.\d+)?|\.\d+)(%?)$');

/// A color typed into the picker, as its channels and its opacity in
/// percent. The opacity is null when the text gives none, and the whole
/// answer is null when the text is not a color. Reads what CSS writes:
///
///  * hex with or without the #: "#FFB347", "#FB3" and with the opacity
///    last "#FFB34780" or "#FB38".
///  * the channels from 0 to 255, bare or inside rgb() or rgba():
///    "255, 179, 71" or "rgb(255 179 71)". An opacity after them is a
///    fraction up to 1 or a percentage: "255, 179, 71, 0.5",
///    "rgba(255, 179, 71, 50%)". A number over 1 with no % is refused,
///    since it could mean either.
({int r, int g, int b, int? opacity})? parseColorEntry(String text) {
  final typed = text.trim();
  final hex = _hexEntry.firstMatch(typed)?.group(1);
  if (hex != null) {
    // 3 and 4 digits are the short form, each digit doubled.
    final full = hex.length < 6 ? hex.split('').map((d) => '$d$d').join() : hex;
    int pair(int i) => int.parse(full.substring(i, i + 2), radix: 16);
    return (
      r: pair(0),
      g: pair(2),
      b: pair(4),
      opacity: full.length == 8 ? (pair(6) * 100 / 255).round() : null,
    );
  }
  final inner = _rgbEntry.firstMatch(typed)?.group(1) ?? typed;
  // Commas, spaces, the slash of "rgb(r g b / a)" and the dot the
  // preview puts before its opacity all separate the values.
  final parts = inner
      .split(RegExp(r'[\s,/·]+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.length != 3 && parts.length != 4) return null;
  final channels = <int>[];
  for (final part in parts.take(3)) {
    if (!_channelEntry.hasMatch(part)) return null;
    final value = int.parse(part);
    if (value > 255) return null;
    channels.add(value);
  }
  int? opacity;
  if (parts.length == 4) {
    final alpha = _alphaEntry.firstMatch(parts[3]);
    if (alpha == null) return null;
    final value = double.parse(alpha.group(1)!);
    final percent = alpha.group(2)!.isNotEmpty;
    if (value > (percent ? 100 : 1)) return null;
    opacity = (percent ? value : value * 100).round();
  }
  return (r: channels[0], g: channels[1], b: channels[2], opacity: opacity);
}

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({
    required this.initial,
    required this.title,
    this.recent = const [],
    this.offerDefault = false,
    this.offerOpacity = false,
  });

  final String initial;
  final String title;
  final bool offerDefault;
  final bool offerOpacity;

  /// The last colors saved, newest first, as "r,g,b" or "r,g,b,a".
  final List<String> recent;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late int _r;
  late int _g;
  late int _b;

  /// The opacity in percent, 100 unless [_ColorPickerDialog.offerOpacity].
  late int _opacity;

  /// Whether the preview shows the text field in place of its values.
  bool _typing = false;

  /// Whether the text was refused: the field shows the error border until
  /// it changes.
  bool _refused = false;

  final _entry = TextEditingController();

  static const _presets = <(String, Color)>[
    ('White', Color(0xFFFAFAFA)),
    ('Warm', Color(0xFFFFE0B2)),
    ('Amber', Color(0xFFFFB300)),
    ('Red', Color(0xFFEF5350)),
    ('Green', Color(0xFF66BB6A)),
    ('Blue', Color(0xFF42A5F5)),
    ('Cyan', Color(0xFF26C6DA)),
    ('Dim', Color(0xFF616161)),
  ];

  @override
  void initState() {
    super.initState();
    final c = _parse(widget.initial);
    _r = (c.r * 255).round();
    _g = (c.g * 255).round();
    _b = (c.b * 255).round();
    _opacity = widget.offerOpacity ? (c.a * 100).round() : 100;
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  /// Puts the text field on the preview, holding the color as the preview
  /// writes it, all of it selected so typing replaces it.
  void _startTyping() {
    final text = _opacity < 100 ? '$_r, $_g, $_b, $_opacity%' : '$_r, $_g, $_b';
    _entry.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    setState(() {
      _typing = true;
      _refused = false;
    });
  }

  /// Takes the typed color and puts the values back on the preview. A
  /// color typed with no opacity leaves the opacity alone, as a preset
  /// does. Answers false, and changes nothing, when the text is not a
  /// color.
  bool _takeTyped() {
    final typed = parseColorEntry(_entry.text);
    if (typed == null) return false;
    setState(() {
      _r = typed.r;
      _g = typed.g;
      _b = typed.b;
      final opacity = typed.opacity;
      if (widget.offerOpacity && opacity != null) _opacity = opacity;
      _typing = false;
      _refused = false;
    });
    return true;
  }

  /// Enter and Save: text that is not a color stays in the field, marked.
  bool _submitTyped() {
    if (_takeTyped()) return true;
    setState(() => _refused = true);
    return false;
  }

  /// A touch anywhere else: text that is not a color is dropped.
  void _leaveTyping() {
    if (!_takeTyped()) setState(() => _typing = false);
  }

  /// The text field on the preview. It is the app's own field, so it
  /// reads on any color.
  Widget _entryField(ColorScheme scheme) {
    final refused = OutlineInputBorder(
      borderRadius: BorderRadius.circular(Ks.radiusControl),
      borderSide: BorderSide(color: scheme.error, width: 1.5),
    );
    return SizedBox(
      width: 240,
      child: TextField(
        controller: _entry,
        autofocus: true,
        textAlign: TextAlign.center,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 10,
          ),
          enabledBorder: _refused ? refused : null,
          focusedBorder: _refused ? refused : null,
        ),
        onChanged: (_) {
          if (_refused) setState(() => _refused = false);
        },
        // In place of the default, which drops the focus before the text
        // is checked.
        onEditingComplete: _submitTyped,
        onTapOutside: (_) => _leaveTyping(),
      ),
    );
  }

  Color get _color => Color.fromARGB(255, _r, _g, _b);

  /// What Save answers: "r,g,b", with the alpha after it when the color
  /// is not fully opaque.
  String get _answer {
    final alpha = (_opacity * 255 / 100).round();
    return alpha == 255 ? _toRgb(_color) : '${_toRgb(_color)},$alpha';
  }

  /// A 34 circle of [c] that sets the sliders to it. A preset leaves the
  /// opacity alone. A recent color gives its [opacity] in percent, which a
  /// tap sets too, and under 100 it shows over a checkerboard.
  Widget _swatch(Color c, String name, ColorScheme scheme, {int? opacity}) {
    final seeThrough = opacity != null && opacity < 100;
    final circle = Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: seeThrough ? c.withValues(alpha: opacity / 100) : c,
        shape: BoxShape.circle,
        border: Border.all(color: scheme.outline),
      ),
    );
    return GestureDetector(
      onTap: () => setState(() {
        _r = (c.r * 255).round();
        _g = (c.g * 255).round();
        _b = (c.b * 255).round();
        if (opacity != null) _opacity = opacity;
      }),
      child: Tooltip(
        message: name,
        child: seeThrough
            ? ClipOval(
                child: CustomPaint(
                  // 4 cells across the circle.
                  painter: const _CheckerPainter(cell: 8.5),
                  child: circle,
                ),
              )
            : circle,
      ),
    );
  }

  /// A recent color's swatch. Its opacity counts only in a picker that
  /// offers one.
  Widget _recentSwatch(String color, ColorScheme scheme) {
    final c = _parse(color);
    final opacity = widget.offerOpacity ? (c.a * 100).round() : null;
    final rgb = _toRgb(c).replaceAll(',', ', ');
    return _swatch(
      c.withValues(alpha: 1),
      opacity != null && opacity < 100 ? '$rgb · $opacity%' : rgb,
      scheme,
      opacity: opacity,
    );
  }

  Widget _channel(String label, int value, Color tint, ValueChanged<int> set) {
    return Row(
      children: [
        SizedBox(
          width: 18,
          child: Text(label, style: TextStyle(color: tint)),
        ),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            min: 0,
            max: 255,
            activeColor: tint,
            onChanged: (v) => setState(() => set(v.round())),
          ),
        ),
        SizedBox(width: 34, child: Text('$value', textAlign: TextAlign.end)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // A keyboard on a short screen, such as an Echo Show 5, leaves the
    // body no room between the title and the buttons. The title and most
    // of the dialog's margin give their place to the text field until the
    // keyboard is gone.
    final media = MediaQuery.of(context);
    final cramped =
        _typing &&
        media.viewInsets.bottom > 0 &&
        media.size.height - media.viewInsets.bottom < 300;
    return AlertDialog(
      title: cramped ? null : Text(widget.title),
      insetPadding: cramped
          ? const EdgeInsets.symmetric(horizontal: 40, vertical: 8)
          : null,
      // The body scrolls, so the preview stays in reach on a screen the
      // keyboard leaves little of.
      content: SizedBox(
        width: 360,
        child: EdgeFade(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Live preview. A see-through color shows over a
                // checkerboard, so its opacity reads. A tap on it puts a
                // text field in place of its values.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _typing ? null : _startTyping,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Ks.radiusControl),
                    child: CustomPaint(
                      painter: _opacity < 100 ? const _CheckerPainter() : null,
                      child: Container(
                        height: 64,
                        decoration: BoxDecoration(
                          color: _color.withValues(alpha: _opacity / 100),
                          borderRadius: BorderRadius.circular(Ks.radiusControl),
                          border: Border.all(color: scheme.outline),
                        ),
                        alignment: Alignment.center,
                        child: _typing
                            ? _entryField(scheme)
                            : Text(
                                _opacity < 100
                                    ? '$_r, $_g, $_b · $_opacity%'
                                    : '$_r, $_g, $_b',
                                style: TextStyle(
                                  // Contrast the label against the chosen
                                  // color, as it shows over the checkerboard.
                                  color:
                                      Color.alphaBlend(
                                            _color.withValues(
                                              alpha: _opacity / 100,
                                            ),
                                            const Color(0xFFDCDCDC),
                                          ).computeLuminance() >
                                          0.5
                                      ? Colors.black
                                      : Colors.white,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _channel('R', _r, const Color(0xFFE53935), (v) => _r = v),
                _channel('G', _g, const Color(0xFF43A047), (v) => _g = v),
                _channel('B', _b, const Color(0xFF1E88E5), (v) => _b = v),
                if (widget.offerOpacity)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n(context).commonColorOpacity,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Slider(
                          value: _opacity.toDouble(),
                          min: 0,
                          max: 100,
                          divisions: 20,
                          onChanged: (v) =>
                              setState(() => _opacity = v.round()),
                        ),
                      ),
                      SizedBox(
                        width: 44,
                        child: Text('$_opacity%', textAlign: TextAlign.end),
                      ),
                    ],
                  ),
                const SizedBox(height: 8),
                // The 8 presets as 34 swatches, the row swatch's size, the
                // same set on the remote.
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final (name, c) in _presets)
                      _swatch(c, commonColorName(context, name), scheme),
                  ],
                ),
                // The last colors saved, so one used before needs no sliders.
                if (widget.recent.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      l10n(context).commonColorRecent,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final color in widget.recent)
                        _recentSwatch(color, scheme),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (widget.offerDefault)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: Text(l10n(context).fleetDefault),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n(context).commonCancel),
        ),
        // Save is part of the text field to a touch, so the field keeps
        // what was typed until Save has read it.
        TextFieldTapRegion(
          child: FilledButton(
            onPressed: () {
              if (_typing && !_submitTyped()) return;
              Navigator.pop(context, _answer);
            },
            child: Text(l10n(context).commonSave),
          ),
        ),
      ],
    );
  }
}

/// A light and dark grey checkerboard, under a see-through color.
class _CheckerPainter extends CustomPainter {
  const _CheckerPainter({this.cell = 10});

  /// The side of one square.
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFF0F0F0),
    );
    final dark = Paint()..color = const Color(0xFFC8C8C8);
    for (var y = 0; y * cell < size.height; y++) {
      for (var x = y.isEven ? 0 : 1; x * cell < size.width; x += 2) {
        canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), dark);
      }
    }
  }

  @override
  bool shouldRepaint(_CheckerPainter old) => old.cell != cell;
}
