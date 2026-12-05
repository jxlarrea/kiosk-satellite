import 'package:flutter/material.dart';

import '../core/color_recents.dart';
import '../l10n/messages.dart';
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
Future<String?> pickColor(
  BuildContext context, {
  required String initial,
  required String title,
  bool offerDefault = false,
}) async {
  final recent = await ColorRecents.load();
  if (!context.mounted) return null;
  final picked = await showDialog<String>(
    context: context,
    builder: (_) => _ColorPickerDialog(
      initial: initial,
      title: title,
      recent: recent,
      offerDefault: offerDefault,
    ),
  );
  if (picked != null && picked.isNotEmpty) {
    await ColorRecents.remember(picked);
  }
  return picked;
}

Color _parse(String rgb) {
  final parts = rgb.split(',').map((p) => int.tryParse(p.trim())).toList();
  if (parts.length == 3 && parts.every((p) => p != null)) {
    return Color.fromARGB(
      255,
      parts[0]!.clamp(0, 255),
      parts[1]!.clamp(0, 255),
      parts[2]!.clamp(0, 255),
    );
  }
  return const Color(0xFFFAFAFA);
}

String _toRgb(Color c) =>
    '${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()}';

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog({
    required this.initial,
    required this.title,
    this.recent = const [],
    this.offerDefault = false,
  });

  final String initial;
  final String title;
  final bool offerDefault;

  /// The last colors saved, newest first, as "r,g,b".
  final List<String> recent;

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  late int _r;
  late int _g;
  late int _b;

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
  }

  Color get _color => Color.fromARGB(255, _r, _g, _b);

  Widget _swatch(Color c, String name, ColorScheme scheme) => GestureDetector(
    onTap: () => setState(() {
      _r = (c.r * 255).round();
      _g = (c.g * 255).round();
      _b = (c.b * 255).round();
    }),
    child: Tooltip(
      message: name,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: Border.all(color: scheme.outline),
        ),
      ),
    ),
  );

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
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Live preview over a checkerboard-ish neutral so light and dark
            // both read.
            Container(
              height: 64,
              decoration: BoxDecoration(
                color: _color,
                borderRadius: BorderRadius.circular(Ks.radiusControl),
                border: Border.all(color: scheme.outline),
              ),
              alignment: Alignment.center,
              child: Text(
                '$_r, $_g, $_b',
                style: TextStyle(
                  // Contrast the label against the chosen color.
                  color: _color.computeLuminance() > 0.5
                      ? Colors.black
                      : Colors.white,
                ),
              ),
            ),
            const SizedBox(height: 12),
            _channel('R', _r, const Color(0xFFE53935), (v) => _r = v),
            _channel('G', _g, const Color(0xFF43A047), (v) => _g = v),
            _channel('B', _b, const Color(0xFF1E88E5), (v) => _b = v),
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
                  for (final rgb in widget.recent)
                    _swatch(_parse(rgb), rgb.replaceAll(',', ', '), scheme),
                ],
              ),
            ],
          ],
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
        FilledButton(
          onPressed: () => Navigator.pop(context, _toRgb(_color)),
          child: Text(l10n(context).commonSave),
        ),
      ],
    );
  }
}
