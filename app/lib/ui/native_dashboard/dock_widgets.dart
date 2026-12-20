import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';

/// The More button at the end of the last dock when other docks do not
/// fit on the screen: a card like the dock's own, with three dots.
class DockMoreButton extends StatelessWidget {
  const DockMoreButton({super.key, required this.scope, required this.onTap});

  final CardScope scope;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: l10n(context).fleetMore,
    child: CardShell(
      scope: scope,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: scope.tapped(onTap),
          child: Center(
            child: Icon(Icons.more_horiz, color: scope.theme.muted),
          ),
        ),
      ),
    ),
  );
}

/// Shows the cards of the [folded] docks, the ones that do not fit on the
/// screen, each as a bar of its cards. A tap on one of them closes it, so
/// a Navigation button goes where it points with nothing left over it.
Future<void> showFoldedDocks(
  BuildContext context, {
  required List<DashboardDock> folded,
  required CardScope scope,
}) {
  final t = scope.theme, m = scope.metrics;
  final screen = screenClassOf(MediaQuery.sizeOf(context));
  final inputs = scope.manager.visibilityInputs(
    MediaQuery.sizeOf(context).width,
  );
  return showDialog<void>(
    context: context,
    builder: (dialog) {
      Offset? down;
      return Dialog(
        backgroundColor: t.dialog ?? t.background,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Listener(
            onPointerDown: (e) => down = e.position,
            onPointerUp: (e) {
              final start = down;
              if (start == null || (e.position - start).distance > 12) return;
              // After the tap's own action has run.
              Timer(const Duration(milliseconds: 120), () {
                if (dialog.mounted) Navigator.of(dialog).maybePop();
              });
            },
            child: Padding(
              padding: EdgeInsets.all(dockPadding(m)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final dock in folded)
                    Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: dockPadding(m) / 2,
                      ),
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final cards = [
                            for (final c in dock.cards)
                              if (c.showsWith((v) => visibilityMet(v, inputs)))
                                c,
                          ];
                          // The dock's own room between its cards.
                          final pad = dockPadding(m);
                          final gap = dock.cardSpacing ?? pad;
                          final lengths = dockCardLengths(
                            cards,
                            box.maxWidth,
                            gap,
                            side: false,
                            m: m,
                            dashboard: scope.dashboard,
                          );
                          // As thick as the dock is, within the screen.
                          final thick = math.min(
                            dock.size ?? defaultDockSize('bottom', screen),
                            MediaQuery.sizeOf(context).height * .6,
                          );
                          return SizedBox(
                            height: thick - 2 * pad,
                            child: Row(
                              children: [
                                for (final (i, c) in cards.indexed) ...[
                                  if (i > 0) SizedBox(width: gap),
                                  SizedBox(
                                    width: lengths[i],
                                    child: DashboardCardView(
                                      card: c,
                                      scope: dock.flat
                                          ? scope.inDock(vertical: false)
                                          : scope.forDock(
                                              dock,
                                              vertical: false,
                                            ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// The name of the dock at [index] on [edge] in a list of docks, such as
/// "Dock 3 · Left".
String dockLabel(BuildContext context, int index, String edge) {
  final l = l10n(context);
  final side = switch (edge) {
    'right' => l.nativeDashboardsMarginRight,
    'top' => l.nativeDashboardsMarginTop,
    'bottom' => l.nativeDashboardsMarginBottom,
    _ => l.nativeDashboardsMarginLeft,
  };
  return '${l.nativeDashboardsDock} ${index + 1} · $side';
}
