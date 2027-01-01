import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart'
    show NativeDashboardManager, TouchFeedback;
import '../compass/compass_touch_claims.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';
import 'scrolling_cards.dart';

/// Whether a Swipe card keeps a row for its page dots under its cards.
bool _dotsBelow(DashboardCard card) =>
    card.config['show_dots'] != false && !card.dotsInHeading;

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
    if (c.showsWith(shows)) c,
];

/// A Swipe card's height at [width]: its tallest page, so it keeps its
/// size from page to page, and the dots under it unless the heading above
/// it has them.
double swipeHeight(
  DashboardCard card,
  double width,
  DashboardMetrics m, {
  bool Function(Object? visibility)? shows,
}) {
  final pages = _shown(card, shows);
  final tall = pages.isEmpty
      ? m.rowHeight
      : pages
            .map((c) => stackedHeight(c, width, m, shows: shows))
            .reduce(math.max);
  return tall + (_dotsBelow(card) ? _dotsHeight(m) : 0);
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
      : tabs
            .map((c) => stackedHeight(c, width, m, shows: shows))
            .reduce(math.max);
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

/// Listens to [manager.conditionChanges] for [conditions] and rebuilds only
/// when at least one condition's boolean outcome actually flips, skipping
/// noisy entity attribute updates and minute ticks that leave visibility
/// unchanged.
class VisibilityGate extends StatefulWidget {
  const VisibilityGate({
    super.key,
    required this.manager,
    required this.conditions,
    required this.width,
    required this.enabled,
    required this.builder,
    this.watchKey,
  });

  final NativeDashboardManager manager;
  final List<Object?> conditions;
  final double width;
  final bool enabled;
  final Object? watchKey;
  final Widget Function(BuildContext context, VisibilityInputs? inputs) builder;

  @override
  State<VisibilityGate> createState() => _VisibilityGateState();
}

class _VisibilityGateState extends State<VisibilityGate> {
  Listenable? _listenable;
  List<bool>? _mask;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(VisibilityGate old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled ||
        !identical(old.manager, widget.manager) ||
        old.watchKey != widget.watchKey ||
        (widget.watchKey == null &&
            !identical(old.conditions, widget.conditions))) {
      _unbind();
      _bind();
    } else if (old.width != widget.width && widget.enabled) {
      _mask = _evaluate(widget.manager.visibilityInputs(widget.width));
    }
  }

  @override
  void dispose() {
    _unbind();
    super.dispose();
  }

  List<bool> _evaluate(VisibilityInputs inputs) => [
    for (final c in widget.conditions) visibilityMet(c, inputs),
  ];

  void _bind() {
    if (!widget.enabled || widget.conditions.isEmpty) {
      _mask = const [];
      return;
    }
    _mask = _evaluate(widget.manager.visibilityInputs(widget.width));
    _listenable = widget.manager.conditionChanges(widget.conditions)
      ..addListener(_onChanged);
  }

  void _unbind() {
    _listenable?.removeListener(_onChanged);
    _listenable = null;
  }

  void _onChanged() {
    if (!mounted || !widget.enabled) return;
    final next = _evaluate(widget.manager.visibilityInputs(widget.width));
    if (listEquals(_mask, next)) return;
    setState(() => _mask = next);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.builder(context, null);
    final inputs = widget.manager.visibilityInputs(widget.width);
    _mask ??= _evaluate(inputs);
    return widget.builder(context, inputs);
  }
}

/// Builds a card that holds others with the test of which of its cards
/// show: none in the editor, which shows them all, else their visibility
/// conditions, tested again whenever their boolean outcome changes.
class ShownCardsBuilder extends StatelessWidget {
  const ShownCardsBuilder({
    super.key,
    required this.card,
    required this.scope,
    required this.builder,
  });

  final DashboardCard card;
  final CardScope scope;
  final Widget Function(
    BuildContext context,
    bool Function(Object? visibility)? shows,
  )
  builder;

  @override
  Widget build(BuildContext context) {
    final manager = scope.manager;
    final editing = scope.preview || manager.editor.value != null;
    final width = MediaQuery.sizeOf(context).width;
    return VisibilityGate(
      manager: manager,
      conditions: card.innerVisibilityLists.toList(growable: false),
      watchKey: card,
      width: width,
      enabled: !editing,
      // A card in it that measures a new height moves the ones after it,
      // also when the card that holds them stays as tall as it was.
      builder: (context, inputs) => ListenableBuilder(
        listenable: measuredCardHeights,
        builder: (context, _) => inputs == null
            ? builder(context, null)
            : builder(context, (v) => visibilityMet(v, inputs)),
      ),
    );
  }
}

/// The page a Swipe card shows and how to turn it to another, for the page
/// dots in the heading above it.
class SwipePages {
  final page = ValueNotifier(0);
  void Function(int page)? turn;
}

/// Where the Swipe cards and the headings of a view or a popup meet: each
/// Swipe card's pages by its id. The same dashboard can be on screen more
/// than once, as in the remote editor's picture, so each has its own.
class PageDotsHost extends StatefulWidget {
  const PageDotsHost({super.key, required this.child});

  final Widget child;

  static SwipePages? _of(BuildContext context, String id) => context
      .getInheritedWidgetOfExactType<_PageDots>()
      ?.pages
      .putIfAbsent(id, SwipePages.new);

  @override
  State<PageDotsHost> createState() => _PageDotsHostState();
}

class _PageDotsHostState extends State<PageDotsHost> {
  final _pages = <String, SwipePages>{};

  @override
  Widget build(BuildContext context) =>
      _PageDots(pages: _pages, child: widget.child);
}

class _PageDots extends InheritedWidget {
  const _PageDots({required this.pages, required super.child});

  final Map<String, SwipePages> pages;

  @override
  bool updateShouldNotify(_PageDots old) => false;
}

/// The most pages a heading shows as dots. More would crowd out its title,
/// so it shows them as a number, such as 3 / 12.
const headingDotsMost = 8;

/// A heading, [child], with the page dots of the Swipe card under it at its
/// right end, after the states or the count it shows there. It has none
/// while the Swipe card has a single page.
class HeadingPageDots extends StatelessWidget {
  const HeadingPageDots({
    super.key,
    required this.swipe,
    required this.scope,
    required this.child,
  });

  final DashboardCard swipe;
  final CardScope scope;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pages = PageDotsHost._of(context, swipe.id);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: child),
        ShownCardsBuilder(
          card: swipe,
          scope: scope,
          builder: (context, shows) {
            final count = _shown(swipe, shows).length;
            if (count < 2) return const SizedBox.shrink();
            Widget dots(int page) => Padding(
              // With the room each dot keeps at its sides, a full gap.
              padding: EdgeInsets.only(left: scope.metrics.gap - 4),
              child: count > headingDotsMost
                  ? Center(
                      widthFactor: 1,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          '${page + 1} / $count',
                          style: TextStyle(
                            fontSize: scope.metrics.state + .5,
                            fontWeight: FontWeight.w600,
                            color: scope.theme.text,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    )
                  : _Dots(
                      count: count,
                      page: page,
                      theme: scope.theme,
                      onTap: (i) => pages?.turn?.call(i),
                    ),
            );
            if (pages == null) return dots(0);
            return ValueListenableBuilder(
              valueListenable: pages.page,
              builder: (context, page, _) => dots(math.min(page, count - 1)),
            );
          },
        ),
      ],
    );
  }
}

/// A dot for each page, the one that shows drawn longer. A tap on one turns
/// to its page.
class _Dots extends StatelessWidget {
  const _Dots({
    required this.count,
    required this.page,
    required this.theme,
    required this.onTap,
  });

  final int count;
  final int page;
  final DashboardTheme theme;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var i = 0; i < count; i++)
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onTap(i),
          child: Center(
            widthFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: i == page ? 18 : 7,
                height: 7,
                decoration: BoxDecoration(
                  color: i == page
                      ? theme.text.withValues(alpha: .75)
                      : theme.muted.withValues(alpha: .4),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Its cards one at a time, swiped through sideways, with a dot for each
/// page that also turns to it, under them or in the heading above. `autoplay` turns the pages on
/// its own every that many seconds, back to the first after the last.
/// With `loop` a swipe past the last page goes on to the first, and one
/// back from the first to the last. With a height of its own and `scroll`,
/// a page taller than it scrolls up and down.
class SwipeCard extends StatefulWidget {
  const SwipeCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<SwipeCard> createState() => _SwipeCardState();
}

class _SwipeCardState extends State<SwipeCard> {
  /// Where a looping card's pager starts, far enough from its start that
  /// swipes back never get there.
  static const _loopStart = 10000;

  late PageController _pages = _pagesAt(0);

  /// The pager's own page. A looping one counts on past the last page.
  late int _at = _pages.initialPage;

  /// The pager's page that shows the first card.
  late int _first = _pages.initialPage;
  int _page = 0;
  int _count = 0;
  Timer? _autoplay;
  bool _stageShown = true;

  /// Where the heading above reads the page from.
  SwipePages? _shared;

  bool get _loops => widget.card.config['loop'] == true;

  /// A pager that opens on the card at [page].
  PageController _pagesAt(int page) =>
      PageController(initialPage: _loops ? _loopStart + page : page);

  @override
  void initState() {
    super.initState();
    _arm();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextShown =
        !widget.scope.preview && TickerMode.valuesOf(context).enabled;
    if (nextShown != _stageShown) {
      _stageShown = nextShown;
      _arm();
    }
    _share();
  }

  void _share() {
    _shared = PageDotsHost._of(context, widget.card.id)?..turn = _turn;
    _tell();
  }

  /// Gives the heading the page that shows once the frame being built is
  /// done, as the heading may be built already.
  void _tell() {
    if (_shared == null || _shared!.page.value == _page) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _shared?.page.value = _page;
    });
  }

  /// Turns to the card at [page], as a tap on its dot does.
  void _turn(int page) {
    if (!_pages.hasClients) return;
    _pages.animateToPage(
      _loops ? _at + page - _page : page,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  void didUpdateWidget(SwipeCard old) {
    super.didUpdateWidget(old);
    if (old.card.id != widget.card.id) _share();
    if ((old.card.config['loop'] == true) != _loops) {
      // A pager of its own for each, opened on the page that shows. The
      // old one goes once its pages have let go of it.
      final gone = _pages;
      _pages = _pagesAt(_page);
      _at = _pages.initialPage;
      _first = _at - _page;
      WidgetsBinding.instance.addPostFrameCallback((_) => gone.dispose());
    }
    if (old.card.config['autoplay'] != widget.card.config['autoplay']) _arm();
  }

  /// Starts the turn of the pages over, as after a swipe by hand.
  void _arm() {
    _autoplay?.cancel();
    _autoplay = null;
    if (!_stageShown || widget.scope.preview) return;
    final every = widget.card.config['autoplay'];
    if (every is! num || !every.isFinite || every <= 0) return;
    // At least a second a page, at most a day.
    final seconds = every.round().clamp(1, 86400);
    _autoplay = Timer.periodic(Duration(seconds: seconds), (_) {
      if (!mounted || _count < 2 || !_pages.hasClients) return;
      final next = (_page + 1) % _count;
      if (next == 0 && !_loops) {
        _pages.jumpToPage(0);
      } else {
        // A looping card goes on to its first page as to any other.
        _pages.animateToPage(
          _loops ? _at + 1 : next,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  /// A page scrolled up or down by hand is being read: the wait for the
  /// next one starts over.
  bool _pageScrolled(ScrollNotification n) {
    if (n.metrics.axis == Axis.vertical &&
        (n is ScrollStartNotification || n is ScrollEndNotification)) {
      _arm();
    }
    return false;
  }

  @override
  void dispose() {
    _autoplay?.cancel();
    if (_shared?.turn == _turn) _shared?.turn = null;
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ShownCardsBuilder(
    card: widget.card,
    scope: widget.scope,
    builder: _build,
  );

  Widget _build(
    BuildContext context,
    bool Function(Object? visibility)? shows,
  ) {
    final scope = widget.scope, m = scope.metrics, t = scope.theme;
    final pages = _shown(widget.card, shows);
    if (pages.isEmpty) {
      _count = 0;
      return const SizedBox.shrink();
    }
    final loops = _loops;
    if (_page >= pages.length) {
      // The page that showed went: the pager stops at the last one, and a
      // looping one starts over.
      _page = loops ? 0 : pages.length - 1;
      _tell();
    }
    // A page came or went: the one that shows stays where the pager is.
    if (loops && pages.length != _count) _first = _at - _page;
    _count = pages.length;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        return Column(
          children: [
            Expanded(
              // A swipe on it turns the page, never a Compass swipe.
              child: CompassClaimTouches(
                child: NotificationListener<ScrollNotification>(
                  onNotification: _pageScrolled,
                  child: PageView.builder(
                    key: ObjectKey(_pages),
                    controller: _pages,
                    // A looping card has no last page. One page alone has
                    // nothing to turn to.
                    itemCount: loops ? null : pages.length,
                    physics: loops && pages.length < 2
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    onPageChanged: (i) {
                      setState(() {
                        _at = i;
                        _page = loops ? (i - _first) % _count : i;
                      });
                      _shared?.page.value = _page;
                      _arm();
                    },
                    itemBuilder: (context, i) {
                      final page =
                          pages[loops ? (i - _first) % pages.length : i];
                      if (widget.card.scrolls) {
                        return ScrollingCards(
                          place: 'page-${page.id}',
                          builder: () => (
                            height: stackedHeight(page, width, m, shows: shows),
                            child: DashboardCardView(card: page, scope: scope),
                          ),
                        );
                      }
                      return Align(
                        alignment: Alignment.topCenter,
                        child: SizedBox(
                          height: math.min(
                            stackedHeight(page, width, m, shows: shows),
                            box.maxHeight,
                          ),
                          child: DashboardCardView(card: page, scope: scope),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
            // One page alone has no dots and keeps their room.
            if (_dotsBelow(widget.card))
              SizedBox(
                height: _dotsHeight(m),
                child: pages.length < 2
                    ? null
                    : Center(
                        child: _Dots(
                          count: pages.length,
                          page: _page,
                          theme: t,
                          onTap: _turn,
                        ),
                      ),
              ),
          ],
        );
      },
    );
  }
}

/// A row of tabs over its cards, one tab's card at a time. Each tab is
/// one card, such as a stack of several, named by its `tab_name` and
/// `tab_icon`. It opens on `default_tab`, the first unless set. The tabs
/// stand at the start of their row, or in its middle or at its end as
/// `alignment` says, and scroll sideways when they do not fit. With a
/// height of its own and `scroll`, a taller tab's card scrolls under them.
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
  Widget build(BuildContext context) => ShownCardsBuilder(
    card: widget.card,
    scope: widget.scope,
    builder: _build,
  );

  Widget _build(
    BuildContext context,
    bool Function(Object? visibility)? shows,
  ) {
    final scope = widget.scope, m = scope.metrics;
    final tabs = _shown(widget.card, shows);
    if (tabs.isEmpty) return const SizedBox.shrink();
    final at = _tab.clamp(0, tabs.length - 1);
    final bar = tabBarHeight(m);
    final scrolls = widget.card.scrolls;
    return LayoutBuilder(
      builder: (context, box) {
        final card = tabs[at];
        final room = math.max(0.0, box.maxHeight - bar - m.gap);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: bar,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                // As wide as the card at least, so tabs that leave room
                // have a row to stand in the middle or at the end of.
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: box.maxWidth),
                  child: Row(
                    // Each tab as tall as the row, as its list made them.
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisAlignment:
                        switch (widget.card.config['alignment']) {
                          'center' => MainAxisAlignment.center,
                          'end' => MainAxisAlignment.end,
                          _ => MainAxisAlignment.start,
                        },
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
              ),
            ),
            SizedBox(height: m.gap),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  height: scrolls
                      ? room
                      : math.min(
                          stackedHeight(card, box.maxWidth, m, shows: shows),
                          room,
                        ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    // As tall as the tab's card is set to be: a card that
                    // is as tall as what it lists, such as a Calendar or
                    // To-do card, would otherwise shrink to that.
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, ?current],
                    ),
                    child: KeyedSubtree(
                      key: ValueKey(card.id),
                      child: scrolls
                          ? ScrollingCards(
                              place: 'tab-${card.id}',
                              sides: m.sectionGap,
                              builder: () => (
                                height: stackedHeight(
                                  card,
                                  box.maxWidth,
                                  m,
                                  shows: shows,
                                ),
                                child: DashboardCardView(
                                  card: card,
                                  scope: scope,
                                ),
                              ),
                            )
                          : DashboardCardView(card: card, scope: scope),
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
