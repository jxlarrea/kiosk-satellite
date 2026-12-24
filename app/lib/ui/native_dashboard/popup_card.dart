import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/dashboard_popup.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../build_failure.dart';
import '../mdi_icon.dart';
import '../theme.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';
import 'glass_material.dart';
import 'holder_cards.dart';
import 'pill_card.dart';
import 'popup_geometry.dart';
import 'template_cards.dart';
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

/// The popup open over the native dashboard: a sheet with its header and
/// its cards laid out as a section lays them out.
///
/// Where it opens, how large it is and how it closes are its
/// [PopupLook]: the Popup card's own keys, else its dashboard's. With
/// none it is a sheet that slides up from the bottom edge, closed by a
/// swipe down on its header, a tap outside it or back. At the top it
/// slides down. Anywhere else it stands free of the edges and fades in,
/// with a close button in place of the handle and the swipe.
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
                // Two dashboards can hold cards of the same id.
                key: ValueKey((manager.popupDashboard?.id, card.id)),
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

  /// The card touched to open it and where, for a popup that opens next
  /// to it. Read once: the popup stays where it opened.
  final _anchor = recentPopupAnchor();

  NativeDashboardManager get m => widget.manager;

  /// Read once, as the popup's cards listen to it.
  late final _viewPath = m.popupViewPath;

  @override
  void initState() {
    super.initState();
    m.popupAsked.addListener(_armAutoClose);
    _armAutoClose();
  }

  /// `auto_close`: the popup closes after that long with no
  /// touch on it, or since an automation last asked for it.
  void _armAutoClose() {
    _autoClose?.cancel();
    final after = popupAutoClose(widget.card);
    if (after != null) _autoClose = Timer(after, m.closePopup);
  }

  @override
  void dispose() {
    m.popupAsked.removeListener(_armAutoClose);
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
    final dashboard = m.popupDashboard;
    final card = widget.card;
    // Where it opens, how large it is and how it closes: the popup's own
    // keys, else its dashboard's.
    final look = PopupLook.of(card, dashboard);
    // A sheet of its own color draws its header and its cards on a theme
    // made for it, as a card of its own background color does: what
    // writes on the sheet itself, such as a heading, stays readable.
    final own = t.namedColor(look.background);
    final surface = own == null ? t : t.onSheet(own);
    // The popup's cards keep the room between them its view's cards keep.
    final scope = CardScope(
      m,
      surface,
      metrics.forTheme(t),
      dashboard: dashboard,
      viewPath: _viewPath,
      // The popup's own, for its header and the cards it holds.
      transition: lightTransitionOf(card.config['transition']),
    ).forView(m.viewOnScreen);
    final g = popupGeometry(
      look,
      size,
      phone: screen == ScreenClass.phone,
      round: t.sketch
          ? 6.0
          : t.wood
          ? 20.0
          : 28.0,
      // Notebook draws its sheet in a box of ink with square corners,
      // which a round sheet would not fill.
      ownRadius: !t.sketch,
      anchor: _anchor?.card,
      touch: _anchor?.at,
    );
    final corners = g.corners;
    final inner = g.width - metrics.padding * 2;
    final sheetColor = own == null
        ? (t.glass ? (t.dialog ?? t.card) : t.background)
        : t.onCard(own).card;
    final visibilityIds = {
      for (final c in card.stackCards)
        ...conditionEntities(c.config['visibility']),
    };

    // A sheet at the bottom is dragged down by its handle. Anything else
    // has a close button, unless the popup sets whether it has one. A
    // popup with neither closes by a touch outside it whatever it sets,
    // so there is always a way out of it.
    final handle = g.dragged;
    final closeButton = look.header && (look.closeButton ?? !handle);
    final outsideCloses = look.closeOnBackdrop || !(handle || closeButton);

    final safe = MediaQuery.paddingOf(context);
    Widget? header = look.header
        ? _Header(
            scope: scope,
            card: card,
            onClose: m.closePopup,
            handle: handle,
            closeButton: closeButton,
          )
        : handle
        // With no header the handle alone is what the sheet is dragged
        // by.
        ? _Handle(color: surface.muted, alone: true)
        : null;
    // The header is where the sheet is dragged down to close.
    if (header != null && handle) {
      header = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (d) =>
            setState(() => _dragged = math.max(0, _dragged + d.delta.dy)),
        onVerticalDragEnd: (d) {
          if (_dragged > 80 || (d.primaryVelocity ?? 0) > 700) {
            m.closePopup();
          } else {
            setState(() => _dragged = 0);
          }
        },
        child: header,
      );
    }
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
          child: PageDotsHost(
            child: Stack(
              children: [
                for (final p in packed.cards)
                  Positioned.fromRect(
                    rect: p.rect,
                    child: DashboardCardView(
                      key: ValueKey(p.card.id),
                      card: p.drawn,
                      scope: scope,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
    final cards = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        metrics.padding,
        // With nothing over them the cards keep the room from the sheet's
        // top they keep from its sides.
        header == null ? metrics.padding : 0,
        metrics.padding,
        // A sheet reaches the screen's edge, under what the system draws
        // there.
        metrics.padding + (g.reachesBottom ? safe.bottom : 0),
      ),
      child: body,
    );
    // On Wood the board under it is the surface, stained by a color of
    // the popup's own.
    final wood = t.wood;

    Widget sheet = Material(
      color: t.glass || wood ? Colors.transparent : sheetColor,
      shape: RoundedRectangleBorder(borderRadius: corners),
      clipBehavior: Clip.antiAlias,
      textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: surface.text,
        shadows: t.textShadows,
        fontFamily: t.fontFamily,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: g.maxHeight),
        child: SizedBox(
          // Its own height, or as tall as its cards.
          height: g.height,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (g.reachesTop) SizedBox(height: safe.top),
              ?header,
              // A sheet of a height of its own keeps its cards at its
              // top.
              if (g.height == null)
                Flexible(child: cards)
              else
                Expanded(child: cards),
            ],
          ),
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
    if (wood) {
      sheet = WoodBody(
        dark: !t.daylight,
        radius: corners,
        raised: 2,
        stain: own,
        child: sheet,
      );
    }

    // How dark the page behind it goes, and how much it blurs where the
    // device can afford it.
    final dim = look.dim ?? (t.glass ? .3 : .45);
    final blur = m.smallDevice ? 0.0 : look.blur;
    Widget backdrop = FadeTransition(
      opacity: _enter,
      child: ColoredBox(color: Colors.black.withValues(alpha: dim)),
    );
    if (blur > 0) {
      backdrop = Stack(
        fit: StackFit.expand,
        children: [
          // The blur comes in with the sheet: a backdrop filter cannot
          // fade, so its strength grows.
          AnimatedBuilder(
            animation: _enter,
            builder: (context, _) => ClipRect(
              child: BackdropFilter(
                enabled: _enter.value > 0,
                filter: ui.ImageFilter.blur(
                  sigmaX: blur * _enter.value,
                  sigmaY: blur * _enter.value,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          backdrop,
        ],
      );
    }

    final layer = Stack(
      children: [
        Positioned.fill(
          child: outsideCloses
              ? Semantics(
                  button: true,
                  label: MaterialLocalizations.of(
                    context,
                  ).modalBarrierDismissLabel,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: m.closePopup,
                    child: backdrop,
                  ),
                )
              // A touch outside it stops here, so the dashboard under it
              // stays as it is.
              : AbsorbPointer(child: backdrop),
        ),
        Positioned.fill(
          child: Padding(
            padding: g.margin,
            child: Align(
              alignment: g.alignment,
              child: SizedBox(
                width: g.width,
                child: AnimatedBuilder(
                  animation: _enter,
                  builder: (context, child) {
                    final shown = Curves.easeOutCubic.transform(_enter.value);
                    final away = 1 - shown;
                    return switch (g.entry) {
                      // A popup that stands free fades in as it grows to
                      // its size.
                      PopupEntry.grow => Opacity(
                        opacity: math.min(1, _enter.value / .6),
                        child: Transform.scale(
                          scale: .94 + .06 * shown,
                          child: child,
                        ),
                      ),
                      // A sheet slides in from the edge it opens against.
                      PopupEntry.up => Transform.translate(
                        offset: Offset(0, _dragged + away * size.height * .5),
                        child: child,
                      ),
                      PopupEntry.down => Transform.translate(
                        offset: Offset(0, -away * size.height * .5),
                        child: child,
                      ),
                      PopupEntry.fromLeft => Transform.translate(
                        offset: Offset(-away * size.width * .5, 0),
                        child: child,
                      ),
                      PopupEntry.fromRight => Transform.translate(
                        offset: Offset(away * size.width * .5, 0),
                        child: child,
                      ),
                    };
                  },
                  // A touch on the sheet starts the auto close over.
                  child: Listener(
                    onPointerDown: (_) => _armAutoClose(),
                    child: sheet,
                  ),
                ),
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

/// The bar a sheet at the bottom is dragged down by. [alone] is a sheet
/// with no header, where it keeps room of its own around it.
class _Handle extends StatelessWidget {
  const _Handle({required this.color, this.alone = false});

  final Color color;
  final bool alone;

  @override
  Widget build(BuildContext context) => Padding(
    padding: alone
        ? const EdgeInsets.symmetric(vertical: 10)
        : const EdgeInsets.only(bottom: 8),
    child: Center(
      child: Container(
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: color.withValues(alpha: .4),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    ),
  );
}

/// The popup's header: its icon and name over its `subtitle` or its
/// entity's state, then its sub-buttons and its close button. A sheet
/// dragged down to close has its [handle] over them.
class _Header extends StatelessWidget {
  const _Header({
    required this.scope,
    required this.card,
    required this.onClose,
    required this.handle,
    required this.closeButton,
  });

  final CardScope scope;
  final DashboardCard card;
  final VoidCallback onClose;
  final bool handle;
  final bool closeButton;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, m = scope.metrics;
    final id = card.entity;
    final subs = PillSub.of(card.config);
    final subtitle = switch (card.config['subtitle']) {
      final String text when text.trim().isNotEmpty => text,
      _ => null,
    };
    // [words] is the line under the name: the subtitle as Home Assistant
    // renders it, else the entity's state.
    Widget row(EntityState? s, String? words) {
      final icon = card.icon ?? s?.icon;
      final name = card.name ?? scope.nameOf(s) ?? '';
      final tap = id == null ? null : tapAction(card, id);
      final under = words ?? (s == null ? null : stateText(scope, s));
      // Round, or the rounded square of Linen's icons.
      final ShapeBorder disc = t.linen
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(m.disc * linenChipRound),
            )
          : const CircleBorder();
      return LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            if (icon != null) ...[
              Material(
                color: entityIsActive(s) || wearsStateColor(s)
                    ? t.soft(t.domainColor(s))
                    : t.box,
                shape: disc,
                child: InkWell(
                  customBorder: disc,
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
                  if (under != null && under.isNotEmpty)
                    Text(
                      under,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: scope.secondaryText,
                    ),
                ],
              ),
            ),
            // The sub-buttons take up to half of a narrow header and
            // scroll past that, so the name always keeps room.
            if (subs.isNotEmpty) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .5),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  child: PillSubButtons(
                    scope: scope,
                    subs: subs,
                    height: m.disc * .85,
                  ),
                ),
              ),
            ],
            if (closeButton)
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                color: t.muted,
                onPressed: onClose,
                icon: const Icon(Icons.close),
              ),
          ],
        ),
      );
    }

    Widget stated(String? words) => id == null
        ? row(null, words)
        : ValueListenableBuilder<EntityState?>(
            valueListenable: scope.manager.entities.watch(id),
            builder: (context, s, _) => row(s, words),
          );

    return Padding(
      // Without the handle the row keeps about the room it had under it.
      // The close button brings its own room on the right.
      padding: EdgeInsets.fromLTRB(
        m.padding,
        handle ? 8 : 16,
        closeButton ? m.padding / 2 : m.padding,
        m.gap,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (handle) _Handle(color: t.muted),
          if (subtitle == null)
            stated(null)
          else
            TemplatedBuilder(
              manager: scope.manager,
              fields: {'subtitle': subtitle},
              variables: {'config': card.config, 'entity': ?id},
              builder: (context, values, _) =>
                  stated(values['subtitle']!.trim()),
            ),
        ],
      ),
    );
  }
}
