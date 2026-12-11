import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../build_failure.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'glass_material.dart';
import 'wood_material.dart';

/// The question in [NativeDashboardManager.confirmation], over the native
/// dashboard, its popup and its more info dialog: an action with
/// `confirmation` asks it before it runs. Confirm runs the action. Cancel,
/// a tap outside the dialog and back leave it.
class NativeConfirmLayer extends StatelessWidget {
  const NativeConfirmLayer({super.key, required this.manager});

  final NativeDashboardManager manager;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<ActionConfirmation?>(
        valueListenable: manager.confirmation,
        builder: (context, question, _) => question == null
            ? const SizedBox.shrink()
            // It fills the room it is given, as the more info dialog does.
            : SizedBox.expand(
                child: BuildFailureScope(
                  note: l10n(context).nativeDashboardMoreInfoFailed,
                  onTap: () => manager.answerConfirmation(false, question),
                  child: _ConfirmDialog(
                    key: ObjectKey(question),
                    manager: manager,
                    question: question,
                  ),
                ),
              ),
      );
}

class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    super.key,
    required this.manager,
    required this.question,
  });

  final NativeDashboardManager manager;
  final ActionConfirmation question;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final size = MediaQuery.sizeOf(context);
    final metrics = DashboardMetrics.of(
      screenClassOf(size),
    ).withTextScale(manager.textScaleOf(manager.viewOnScreen));
    final t = DashboardTheme.of(context, id: manager.themeId.value);
    final scope = CardScope(manager, t, metrics);
    // The dialog is a card of the theme, as the more info dialog is.
    final panelColor = t.dialog ?? t.card;
    final radius = BorderRadius.circular(
      t.sketch
          ? 6
          : t.wood
          ? 20
          : 28,
    );
    void answer(bool yes) => manager.answerConfirmation(yes, question);
    Widget panel = Material(
      // On glass the pane under it carries the color and the rim.
      // On wood the panel under it is the surface.
      color: t.glass || t.wood ? Colors.transparent : panelColor,
      shape: RoundedRectangleBorder(borderRadius: radius),
      textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: t.text,
        shadows: t.textShadows,
        fontFamily: t.fontFamily,
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: size.height - 32),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: question.code != null
                // A code an alarm or a lock asks for, typed on a keypad.
                ? [
                    _CodeEntry(
                      scope: scope,
                      title: question.text ?? l.nativeDashboardsEnterCode,
                      digits: question.code == 'number',
                      onCancel: () => answer(false),
                      onDone: (code) =>
                          manager.answerConfirmation(true, question, code),
                    ),
                  ]
                : [
                    Text(
                      question.text ?? l.nativeDashboardsConfirmDefault,
                      style: scope.titleText.copyWith(fontSize: metrics.title),
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: t.text,
                            textStyle: scope.titleText,
                            minimumSize: const Size(96, 48),
                          ),
                          onPressed: scope.tapped(() => answer(false)),
                          child: Text(l.commonCancel),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: t.primary,
                            foregroundColor: t.primary.computeLuminance() > .5
                                ? Colors.black
                                : Colors.white,
                            textStyle: scope.titleText,
                            minimumSize: const Size(96, 48),
                          ),
                          onPressed: scope.tapped(() => answer(true)),
                          child: Text(l.tlsConfirm),
                        ),
                      ],
                    ),
                  ],
          ),
        ),
      ),
    );
    if (t.glass) {
      panel = GlassBody(
        radius: radius,
        tint: panelColor,
        fallback: BoxDecoration(
          color: panelColor,
          borderRadius: radius,
          border: Border.all(color: Colors.white.withValues(alpha: .22)),
        ),
        child: panel,
      );
    }
    // Notebook draws its frame by hand, like its cards.
    if (t.sketch) {
      panel = CustomPaint(
        foregroundPainter: SketchBoxPainter(color: t.cardBorder, width: 1.8),
        child: panel,
      );
    }
    // On Wood it is a panel of the cards' wood.
    if (t.wood) {
      panel = WoodBody(
        dark: !t.daylight,
        radius: radius,
        raised: 2,
        child: panel,
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            button: true,
            label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => answer(false),
              // A lighter scrim on glass, so its colors still show.
              child: ColoredBox(
                color: t.glass
                    ? const Color(0x4D000000)
                    : const Color(0x8A000000),
              ),
            ),
          ),
        ),
        Center(
          child: SizedBox(
            width: math.min(
              question.code == 'number' ? 340.0 : 420.0,
              size.width - 32,
            ),
            child: panel,
          ),
        ),
      ],
    );
  }
}

/// The code a question asks for: dots for what was typed over a keypad
/// for a code of digits, or a text field for any other code, with Cancel
/// and Confirm under it. Confirm sends what was typed, which may be
/// nothing.
class _CodeEntry extends StatefulWidget {
  const _CodeEntry({
    required this.scope,
    required this.title,
    required this.digits,
    required this.onCancel,
    required this.onDone,
  });

  final CardScope scope;
  final String title;
  final bool digits;
  final VoidCallback onCancel;
  final ValueChanged<String> onDone;

  @override
  State<_CodeEntry> createState() => _CodeEntryState();
}

class _CodeEntryState extends State<_CodeEntry> {
  var _code = '';

  /// The longest code the keypad takes.
  static const _longest = 12;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scope = widget.scope, t = scope.theme, ctl = t.controls;
    final m = scope.metrics;
    final keyHeight = (m.featureHeight * 1.3).roundToDouble();
    final fill = ctl.fill == const Color(0x00000000) ? t.box : ctl.fill;
    Widget key(String k, {String? glyph, String? label}) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Semantics(
          button: true,
          label: label ?? k,
          child: SizedBox(
            height: keyHeight,
            child: Material(
              color: fill,
              shape: ctl.shape(Size(keyHeight * 2, keyHeight)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('code-key-${glyph == null ? k : 'delete'}'),
                onTap: scope.tapped(
                  () => setState(() {
                    if (glyph != null) {
                      if (_code.isNotEmpty) {
                        _code = _code.substring(0, _code.length - 1);
                      }
                    } else if (_code.length < _longest) {
                      _code += k;
                    }
                  }),
                ),
                child: ExcludeSemantics(
                  child: Center(
                    child: glyph != null
                        ? MdiIcon(
                            name: glyph,
                            size: keyHeight * .46,
                            color: ctl.icon,
                            fallback: Icons.backspace_outlined,
                          )
                        : Text(
                            k,
                            style: scope.titleText.copyWith(
                              fontSize: keyHeight * .42,
                              color: ctl.icon,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          textAlign: widget.digits ? TextAlign.center : TextAlign.start,
          style: scope.titleText.copyWith(fontSize: m.title),
        ),
        const SizedBox(height: 16),
        if (widget.digits) ...[
          // A dot for each digit typed, never the digits.
          Semantics(
            label: widget.title,
            value: '${_code.length}',
            child: SizedBox(
              height: keyHeight * .8,
              child: Center(
                child: Text(
                  _code.isEmpty ? ' ' : '\u2022' * _code.length,
                  key: const ValueKey('code-dots'),
                  maxLines: 1,
                  style: scope.titleText.copyWith(
                    fontSize: keyHeight * .5,
                    letterSpacing: 6,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final keys in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(children: [for (final k in keys) key(k)]),
          Row(
            children: [
              const Expanded(child: SizedBox.shrink()),
              key('0'),
              key('', glyph: 'mdi:backspace-outline', label: l.commonDelete),
            ],
          ),
        ] else
          TextField(
            key: const ValueKey('code-text'),
            autofocus: true,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            style: scope.titleText,
            cursorColor: t.primary,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: fill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (v) => _code = v,
            onSubmitted: widget.onDone,
          ),
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: t.text,
                textStyle: scope.titleText,
                minimumSize: const Size(96, 48),
              ),
              onPressed: scope.tapped(widget.onCancel),
              child: Text(l.commonCancel),
            ),
            FilledButton(
              key: const ValueKey('code-confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: t.primary,
                foregroundColor: t.primary.computeLuminance() > .5
                    ? Colors.black
                    : Colors.white,
                textStyle: scope.titleText,
                minimumSize: const Size(96, 48),
              ),
              onPressed: scope.tapped(() => widget.onDone(_code)),
              child: Text(l.tlsConfirm),
            ),
          ],
        ),
      ],
    );
  }
}
