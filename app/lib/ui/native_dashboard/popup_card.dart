import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../build_failure.dart';
import '../mdi_icon.dart';
import '../theme.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';
import 'glass_material.dart';
import 'wood_material.dart';

/// How long a popup stays open on its own, by its `auto_close` in
/// milliseconds. Null for until it is closed.
Duration? popupAutoClose(DashboardCard card) {
  final ms = card.config['auto_close'];
  if (ms is! num || !ms.isFinite || ms <= 0) return null;
  // At least a second, so a small number never closes it as it opens.
  return Duration(milliseconds: ms.round().clamp(1000, 86400000));
}

/// A Popup card where the editor shows it: a row naming the popup, how it
/// opens and how many cards it holds. A dashboard never draws it in its
/// section, only in the sheet [NativePopupLayer] shows when it opens.
class PopupPlaceholder extends StatelessWidget {
  const PopupPlaceholder({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, m = scope.metrics;
    final l = l10n(context);
    final hash = card.popupHash;
    final count = card.stackCards.length;
    return CardShell(
      scope: scope,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: m.pad),
        child: Row(
          children: [
            MdiIcon(
              name: card.icon ?? 'mdi:card-multiple-outline',
              size: m.name * 1.5,
              color: t.muted,
              fallback: Icons.layers_outlined,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                [l.nativeDashboardsPopup, ?card.name].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: scope.titleText,
              ),
            ),
            Text(
              [
                if (hash.isNotEmpty) '#$hash',
                '${l.nativeDashboardsStackCards}: $count',
              ].join(' · '),
              style: scope.secondaryText,
            ),
          ],
        ),
      ),
    );
  }
}

/// The popup open over the native dashboard: a
/// sheet that slides up from the bottom with its header and its cards laid
/// out as a section lays them out. A swipe down on its header, a tap
/// outside it or back closes it, and it has no close button. A popup that
/// is centered, by its own position ([DashboardCard.popupCentered]) or its
/// dashboard's ([NativeDashboard.popupsCentered]), is a dialog in the
/// middle of the screen, with a close button in place of the handle and
/// the swipe.
class NativePopupLayer extends StatelessWidget {
  const NativePopupLayer({super.key, required this.manager});

  final NativeDashboardManager manager;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DashboardCard?>(
    valueListenable: manager.popup,
    builder: (context, card, _) => card == null
        ? const SizedBox.shrink()
        : SizedBox.expand(
            child: BuildFailureScope(
              note: l10n(context).nativeDashboardMoreInfoFailed,
              onTap: manager.closePopup,
              child: _PopupSheet(
                key: ValueKey(card.id),
                manager: manager,
                card: card,
              ),
            ),
          ),
  );
}

class _PopupSheet extends StatefulWidget {
  const _PopupSheet({super.key, required this.manager, required this.card});

  final NativeDashboardManager manager;
  final DashboardCard card;

  @override
  State<_PopupSheet> createState() => _PopupSheetState();
}

class _PopupSheetState extends State<_PopupSheet>
    with SingleTickerProviderStateMixin {
  late final _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..forward();

  /// How far the header was dragged down, in pixels.
  double _dragged = 0;
  Timer? _autoClose;

  NativeDashboardManager get m => widget.manager;

  @override
  void initState() {
    super.initState();
    _armAutoClose();
  }

  /// `auto_close`: the popup closes after that long with no
  /// touch on it.
  void _armAutoClose() {
    _autoClose?.cancel();
    final after = popupAutoClose(widget.card);
    if (after != null) _autoClose = Timer(after, m.closePopup);
  }

  @override
  void dispose() {
    _autoClose?.cancel();
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final screen = screenClassOf(size);
    final metrics = DashboardMetrics.of(
      screen,
    ).withTextScale(m.textScaleOf(m.viewOnScreen));
    final t = DashboardTheme.of(context, id: m.skinOnScreen);
    final radius = t.cardRadius;
    final dashboard = m.current.value ?? m.home.value;
    // The popup's cards keep the room between them its view's cards keep.
    final scope = CardScope(
      m,
      t,
      radius == null ? metrics : metrics.withRadius(radius),
      dashboard: dashboard,
      viewPath: m.current.value != null ? m.viewPath : m.homeViewPath,
    ).forView(m.viewOnScreen);
    final card = widget.card;
    final round = t.sketch
        ? 6.0
        : t.wood
        ? 20.0
        : 28.0;
    // In the middle of the screen it is a dialog with four round corners
    // and a margin on every screen. At the bottom it is a sheet, as wide
    // as the screen on a phone.
    // The popup's own position, else its dashboard's.
    final centered =
        widget.card.popupCentered ?? dashboard?.popupsCentered ?? false;
    final corners = centered
        ? BorderRadius.circular(round)
        : BorderRadius.vertical(top: Radius.circular(round));
    final phone = screen == ScreenClass.phone;
    final width = phone && !centered
        ? size.width
        : math.min(size.width - 32, 760.0);
    final inner = width - metrics.padding * 2;
    final sheetColor = t.glass ? (t.dialog ?? t.card) : t.background;
    final visibilityIds = {
      for (final c in card.stackCards)
        ...conditionEntities(c.config['visibility']),
    };

    final header = _Header(
      scope: scope,
      card: card,
      onClose: m.closePopup,
      sheet: !centered,
    );
    final body = ListenableBuilder(
      listenable: Listenable.merge([
        m.words,
        m.precisions,
        // A card sized by what it shows, such as a Markdown card whose
        // template renders nothing, opens at a guess from its text and
        // reports its height once drawn: the sheet fits it then, rather
        // than keep the guess until it opens again.
        measuredCardHeights,
        for (final id in visibilityIds) m.entities.watch(id),
      ]),
      builder: (context, _) {
        final inputs = m.visibilityInputs(size.width);
        final packed = packCards(
          card.stackCards,
          inner,
          scope.metrics,
          shows: (v) => visibilityMet(v, inputs),
        );
        return SizedBox(
          height: packed.height,
          child: Stack(
            children: [
              for (final p in packed.cards)
                Positioned.fromRect(
                  rect: p.rect,
                  child: DashboardCardView(
                    key: ValueKey(p.card.id),
                    card: p.card,
                    scope: scope,
                  ),
                ),
            ],
          ),
        );
      },
    );

    Widget sheet = Material(
      // On wood the board under it is the surface.
      color: t.glass || t.wood ? Colors.transparent : sheetColor,
      shape: RoundedRectangleBorder(borderRadius: corners),
      clipBehavior: Clip.antiAlias,
      textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: t.text,
        shadows: t.textShadows,
        fontFamily: t.fontFamily,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: size.height * .88),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The header is where the sheet is dragged down to close. A
            // centered popup has nowhere to be dragged to.
            if (centered)
              header
            else
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: (d) => setState(
                  () => _dragged = math.max(0, _dragged + d.delta.dy),
                ),
                onVerticalDragEnd: (d) {
                  if (_dragged > 80 || (d.primaryVelocity ?? 0) > 700) {
                    m.closePopup();
                  } else {
                    setState(() => _dragged = 0);
                  }
                },
                child: header,
              ),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  metrics.padding,
                  0,
                  metrics.padding,
                  // A sheet reaches the screen's edge, under what the
                  // system draws there.
                  metrics.padding +
                      (centered ? 0 : MediaQuery.paddingOf(context).bottom),
                ),
                child: body,
              ),
            ),
          ],
        ),
      ),
    );
    if (t.glass) {
      sheet = GlassBody(
        radius: corners,
        tint: sheetColor,
        fallback: BoxDecoration(
          color: sheetColor,
          borderRadius: corners,
          border: Border.all(color: Colors.white.withValues(alpha: .22)),
        ),
        child: sheet,
      );
    }
    if (t.sketch) {
      sheet = CustomPaint(
        foregroundPainter: SketchBoxPainter(color: t.cardBorder, width: 1.8),
        child: sheet,
      );
    }
    // On Wood the sheet is a board of the same wood.
    if (t.wood) {
      sheet = WoodBody(
        dark: !t.daylight,
        radius: corners,
        raised: 2,
        child: sheet,
      );
    }

    final layer = Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            button: true,
            label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: m.closePopup,
              child: FadeTransition(
                opacity: _enter,
                child: ColoredBox(
                  color: t.glass
                      ? const Color(0x4D000000)
                      : const Color(0x73000000),
                ),
              ),
            ),
          ),
        ),
        Align(
          alignment: centered ? Alignment.center : Alignment.bottomCenter,
          child: SizedBox(
            width: width,
            child: AnimatedBuilder(
              animation: _enter,
              builder: (context, child) {
                final shown = Curves.easeOutCubic.transform(_enter.value);
                // A centered popup fades in as it grows to its size. A
                // sheet slides up from the bottom edge.
                if (centered) {
                  return Opacity(
                    opacity: math.min(1, _enter.value / .6),
                    child: Transform.scale(
                      scale: .94 + .06 * shown,
                      child: child,
                    ),
                  );
                }
                return Transform.translate(
                  offset: Offset(0, _dragged + (1 - shown) * size.height * .5),
                  child: child,
                );
              },
              // A touch on the sheet starts the auto close over.
              child: Listener(
                onPointerDown: (_) => _armAutoClose(),
                child: sheet,
              ),
            ),
          ),
        ),
      ],
    );
    // Glass is dark whatever the app's theme: its chips and buttons too.
    final base = t.glass ? buildTheme(Brightness.dark) : Theme.of(context);
    return Theme(
      data: dashboardMaterialTheme(base, t),
      child: t.glass ? GlassStill(child: layer) : layer,
    );
  }
}

/// The popup's header: its icon and name and its entity's state, under a
/// handle to drag it down by when it is a [sheet], and with a close button
/// when it is a dialog, which cannot be dragged away.
class _Header extends StatelessWidget {
  const _Header({
    required this.scope,
    required this.card,
    required this.onClose,
    required this.sheet,
  });

  final CardScope scope;
  final DashboardCard card;
  final VoidCallback onClose;
  final bool sheet;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, m = scope.metrics;
    final id = card.entity;
    Widget row(EntityState? s) {
      final icon = card.icon ?? s?.icon;
      final name = card.name ?? scope.nameOf(s) ?? '';
      final tap = id == null ? null : tapAction(card, id);
      return Row(
        children: [
          if (icon != null) ...[
            Material(
              color: entityIsActive(s) || wearsStateColor(s)
                  ? t.soft(t.domainColor(s))
                  : t.box,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: runCardAction(scope, tap, id),
                onLongPress: runCardAction(
                  scope,
                  id == null ? null : const {'action': 'more-info'},
                  id,
                ),
                child: SizedBox.square(
                  dimension: m.disc,
                  child: Center(
                    child: MdiIcon(
                      name: icon,
                      size: m.disc * .55,
                      color: entityIsActive(s) || wearsStateColor(s)
                          ? t.domainColor(s)
                          : t.text,
                      fallback: Icons.circle_outlined,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: scope.titleText.copyWith(fontSize: m.name * 1.15),
                ),
                if (s != null)
                  Text(
                    stateText(scope, s),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: scope.secondaryText,
                  ),
              ],
            ),
          ),
          if (!sheet)
            IconButton(
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              color: t.muted,
              onPressed: onClose,
              icon: const Icon(Icons.close),
            ),
        ],
      );
    }

    return Padding(
      // Without the handle the row keeps about the room it had under it.
      // The close button brings its own room on the right.
      padding: EdgeInsets.fromLTRB(
        m.padding,
        sheet ? 8 : 16,
        sheet ? m.padding : m.padding / 2,
        m.gap,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (sheet)
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: t.muted.withValues(alpha: .4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          if (id == null)
            row(null)
          else
            ValueListenableBuilder<EntityState?>(
              valueListenable: scope.manager.entities.watch(id),
              builder: (context, s, _) => row(s),
            ),
        ],
      ),
    );
  }
}
