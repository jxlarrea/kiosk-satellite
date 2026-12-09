import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../build_failure.dart';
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
    ).withTextScale(manager.textScale.value);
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
            children: [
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
            width: math.min(420.0, size.width - 32),
            child: panel,
          ),
        ),
      ],
    );
  }
}
