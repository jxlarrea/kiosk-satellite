import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart'
    show TouchFeedback;
import '../compass/compass_touch_claims.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';

/// The height of a Swipe card's row of page dots.
double _dotsHeight(DashboardMetrics m) => math.max(18, m.gap * 2);

/// The height of a Tabs card's row of tabs.
double tabBarHeight(DashboardMetrics m) => math.max(36, m.featureHeight * .85);

/// The cards a Swipe or Tabs card shows: all of them in the editor ([shows]
/// null), else those whose visibility conditions are met.
List<DashboardCard> _shown(
  DashboardCard card,
  bool Function(Object? visibility)? shows,
) => [
  for (final c in card.stackCards)
    if (shows == null || shows(c.config['visibility'])) c,
];

/// A Swipe card's height at [width]: its tallest page, so it keeps its
/// size from page to page, and the dots under it.
double swipeHeight(
  DashboardCard card,
  double width,
  DashboardMetrics m, {
  bool Function(Object? visibility)? shows,
}) {
  final pages = _shown(card, shows);
  final tall = pages.isEmpty
      ? m.rowHeight
      : pages.map((c) => stackedHeight(c, width, m)).reduce(math.max);
  return tall + (card.config['show_dots'] == false ? 0 : _dotsHeight(m));
}

/// A Tabs card's height at [width]: its row of tabs over its tallest tab,
/// so it keeps its size from tab to tab.
double tabsHeight(
  DashboardCard card,
  double width,
  DashboardMetrics m, {
  bool Function(Object? visibility)? shows,
}) {
  final tabs = _shown(card, shows);
  final tall = tabs.isEmpty
      ? m.rowHeight
      : tabs.map((c) => stackedHeight(c, width, m)).reduce(math.max);
  return tabBarHeight(m) + m.gap + tall;
}

/// A tab's name: its card's `tab_name`, else the card's own name, title
/// or heading, else its place counted from 1. Empty with no [place].
String tabLabel(Map<String, Object?> card, int? place) {
  for (final key in const ['tab_name', 'name', 'title', 'heading']) {
    final v = card[key];
    if (v is String && v.trim().isNotEmpty) return v.trim();
  }
  return place == null ? '' : '${place + 1}';
}

/// A tab's icon: its card's `tab_icon`, else the card's own icon.
String? tabIcon(Map<String, Object?> card) {
  for (final key in const ['tab_icon', 'icon']) {
    final v = card[key];
    if (v is String && v.isNotEmpty) return v;
  }
  return null;
}

/// Its cards one at a time, swiped through sideways, with a dot for each
/// page under them that also turns to it. `autoplay` turns the pages on
/// its own every that many seconds, back to the first after the last.
class SwipeCard extends StatefulWidget {
  const SwipeCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<SwipeCard> createState() => _SwipeCardState();
}

class _SwipeCardState extends State<SwipeCard> {
  final _pages = PageController();
  int _page = 0;
  int _count = 0;
  Timer? _autoplay;

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didUpdateWidget(SwipeCard old) {
    super.didUpdateWidget(old);
    if (old.card.config['autoplay'] != widget.card.config['autoplay']) _arm();
  }

  /// Starts the turn of the pages over, as after a swipe by hand.
  void _arm() {
    _autoplay?.cancel();
    final every = widget.card.config['autoplay'];
    if (every is! num || every <= 0 || widget.scope.preview) return;
    _autoplay = Timer.periodic(Duration(seconds: every.round()), (_) {
      if (!mounted || _count < 2 || !_pages.hasClients) return;
      final next = (_page + 1) % _count;
      if (next == 0) {
        _pages.jumpToPage(0);
      } else {
        _pages.animateToPage(
          next,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _autoplay?.cancel();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, m = scope.metrics, t = scope.theme;
    final editing = scope.preview || scope.manager.editor.value != null;
    final inputs = scope.manager.visibilityInputs(
      MediaQuery.sizeOf(context).width,
    );
    final pages = _shown(
      widget.card,
      editing ? null : (v) => visibilityMet(v, inputs),
    );
    _count = pages.length;
    if (pages.isEmpty) return const SizedBox.shrink();
    if (_page >= pages.length) _page = 0;
    final dots = widget.card.config['show_dots'] != false && pages.length > 1;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        return Column(
          children: [
            Expanded(
              // A swipe on it turns the page, never a Compass swipe.
              child: CompassClaimTouches(
                child: PageView.builder(
                  controller: _pages,
                  itemCount: pages.length,
                  onPageChanged: (i) {
                    setState(() => _page = i);
                    _arm();
                  },
                  itemBuilder: (context, i) => Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      height: math.min(
                        stackedHeight(pages[i], width, m),
                        box.maxHeight,
                      ),
                      child: DashboardCardView(card: pages[i], scope: scope),
                    ),
                  ),
                ),
              ),
            ),
            if (dots)
              SizedBox(
                height: _dotsHeight(m),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < pages.length; i++)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _pages.animateToPage(
                          i,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeInOut,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: i == _page ? 18 : 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: i == _page
                                  ? t.text.withValues(alpha: .75)
                                  : t.muted.withValues(alpha: .4),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              )
            else if (widget.card.config['show_dots'] != false)
              SizedBox(height: _dotsHeight(m)),
          ],
        );
      },
    );
  }
}

/// A row of tabs over its cards, one tab's card at a time. Each tab is
/// one card, such as a stack of several, named by its `tab_name` and
/// `tab_icon`. It opens on `default_tab`, the first unless set.
class TabsCard extends StatefulWidget {
  const TabsCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<TabsCard> createState() => _TabsCardState();
}

class _TabsCardState extends State<TabsCard> {
  late int _tab = switch (widget.card.config['default_tab']) {
    final int i when i >= 0 => i,
    _ => 0,
  };

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, m = scope.metrics;
    final editing = scope.preview || scope.manager.editor.value != null;
    final inputs = scope.manager.visibilityInputs(
      MediaQuery.sizeOf(context).width,
    );
    final tabs = _shown(
      widget.card,
      editing ? null : (v) => visibilityMet(v, inputs),
    );
    if (tabs.isEmpty) return const SizedBox.shrink();
    final at = _tab.clamp(0, tabs.length - 1);
    final bar = tabBarHeight(m);
    return LayoutBuilder(
      builder: (context, box) {
        final card = tabs[at];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: bar,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final (i, c) in tabs.indexed) ...[
                    if (i > 0) SizedBox(width: m.gap * .75),
                    _Tab(
                      scope: scope,
                      label: tabLabel(c.config, i),
                      icon: tabIcon(c.config),
                      picked: i == at,
                      height: bar,
                      onTap: () {
                        scope.feedback(TouchFeedback.tap);
                        setState(() => _tab = i);
                      },
                    ),
                  ],
                ],
              ),
            ),
            SizedBox(height: m.gap),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  height: math.min(
                    stackedHeight(card, box.maxWidth, m),
                    math.max(0.0, box.maxHeight - bar - m.gap),
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: KeyedSubtree(
                      key: ValueKey(card.id),
                      child: DashboardCardView(card: card, scope: scope),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.scope,
    required this.label,
    required this.icon,
    required this.picked,
    required this.height,
    required this.onTap,
  });

  final CardScope scope;
  final String label;
  final String? icon;
  final bool picked;
  final double height;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, m = scope.metrics;
    final color = picked ? t.text : t.muted;
    // A tab is drawn in the cards' own material, glass or a plugin skin's
    // included, fully rounded. The picked one is marked as the Navigation
    // card marks the view on screen, so it reads in every theme.
    final round = CardScope(
      scope.manager,
      t,
      m.withRadius(height / 2),
      preview: scope.preview,
      dashboard: scope.dashboard,
      viewPath: scope.viewPath,
    );
    return CardShell(
      scope: round,
      on: picked,
      child: Material(
        color: picked
            ? t.primary.withValues(alpha: t.dark ? .22 : .14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(height / 2),
        child: InkWell(
          borderRadius: BorderRadius.circular(height / 2),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: height * .4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  MdiIcon(
                    name: icon!,
                    size: height * .5,
                    color: color,
                    fallback: Icons.tab,
                  ),
                  if (label.isNotEmpty) SizedBox(width: height * .2),
                ],
                if (label.isNotEmpty)
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: m.state + 1,
                      fontWeight: picked ? FontWeight.w600 : FontWeight.w500,
                      color: color,
                      shadows: t.textShadows,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
