import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/command_registry.dart';
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_editing.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../theme.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';

/// The tallest preview drawn, in logical pixels, so a long view cannot
/// ask for an image without end.
const _maxPreviewHeight = 6000.0;

/// Sits in the kiosk screen, out of sight, and lends its context to
/// `dashboardPreview`: the remote admin's editor gets a view drawn
/// offscreen with the app's theme, language and fonts, at the size it
/// asks, with the place of every card and section. Nothing shows on the
/// kiosk.
class DashboardPreviewHost extends StatefulWidget {
  const DashboardPreviewHost({
    super.key,
    required this.manager,
    required this.commands,
  });

  final NativeDashboardManager manager;
  final CommandRegistry commands;

  @override
  State<DashboardPreviewHost> createState() => _DashboardPreviewHostState();
}

/// The host on screen now, which the command draws with.
_DashboardPreviewHostState? _host;
bool _registered = false;

/// Renders run one at a time, and only the newest of those waiting runs.
Future<void>? _running;
int _asked = 0;

class _DashboardPreviewHostState extends State<DashboardPreviewHost> {
  @override
  void initState() {
    super.initState();
    _host = this;
    if (!_registered) {
      _registered = true;
      widget.commands.register(
        Command(
          name: 'dashboardPreview',
          description:
              'A native dashboard view drawn offscreen as a PNG, with the '
              'place of every card and section, for the remote editor.',
          params: const {
            'id': 'the dashboard id',
            'view': 'optional: the view path',
            'width': 'logical width',
            'height': 'logical height of the screen',
            'dark': 'optional: true or false for the app theme',
            'ratio': 'optional: pixels per logical pixel, 1 to 2',
          },
          quiet: true,
          handler: (p) async {
            final host = _host;
            if (host == null || !host.mounted) {
              return const CommandResult.fail('the kiosk screen is not up');
            }
            final ticket = ++_asked;
            while (_running != null) {
              await _running;
              // A newer request replaced this one while it waited.
              if (ticket != _asked) {
                return const CommandResult.fail('superseded');
              }
            }
            final done = Completer<void>();
            _running = done.future;
            try {
              return await host._render(p);
            } catch (e) {
              return CommandResult.fail('$e');
            } finally {
              _running = null;
              done.complete();
            }
          },
        ),
      );
    }
  }

  @override
  void dispose() {
    if (_host == this) _host = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();

  Future<CommandResult> _render(Map<String, Object?> p) async {
    final manager = widget.manager;
    final d =
        manager.dashboards.value['${p['id']}'] ??
        manager.byPath('${p['path']}');
    if (d == null) return const CommandResult.fail('no such dashboard');
    final view = d.view(p['view'] as String?);
    final viewIndex = d.views.indexOf(view);
    double size(String key, double fallback, double min, double max) =>
        switch (p[key]) {
          final num n => n.toDouble().clamp(min, max),
          _ => fallback,
        };
    // The kiosk's own screen unless another size is asked.
    final own = MediaQuery.sizeOf(context);
    final width = size('width', own.width, 240, 3840);
    final screenHeight = size('height', own.height, 240, 2160);
    final ratio = size('ratio', 1, 1, 2);
    final hostContext = context;
    final base = Theme.of(hostContext);
    final dark = switch (p['dark']) {
      final bool b => b,
      _ => base.brightness == Brightness.dark,
    };
    final m0 = DashboardMetrics.of(screenClassOf(Size(width, screenHeight)));
    // The theme's shape: its corners and page margin, the same in light and
    // dark. The page takes its colors in the brightness asked.
    final theme = DashboardTheme.of(hostContext, id: manager.themeId.value);
    final cardRadius = theme.cardRadius;
    final m = cardRadius == null ? m0 : m0.withRadius(cardRadius);
    final inset = theme.pageInset(width);
    // Every card shows, as in edit mode, and the hidden ones say so.
    final layout = layoutView(view, width - inset, m);
    final inputs = manager.visibilityInputs(width);
    final top = m.edge(view, 'top');
    final height = math.min(
      math.max(screenHeight, top + layout.height),
      _maxPreviewHeight,
    );
    final page = _PreviewPage(
      manager: manager,
      metrics: m,
      layout: layout,
      top: top,
      left: inset,
    );
    final image = await _paint(
      hostContext,
      page,
      Size(width, height),
      ratio,
      dark,
    );
    // Where each card and section is, from the view's own order.
    CardAt? atOf(DashboardCard card) {
      for (final (s, section) in [
        (headerSection, view.header),
        (footerSection, view.footer),
        ...view.sections.indexed,
      ]) {
        final i = section?.cards.indexOf(card) ?? -1;
        if (i >= 0) return (view: viewIndex, section: s, card: i);
      }
      return null;
    }

    Map<String, Object?> box(Rect r) => {
      'x': r.left + inset,
      'y': r.top + top,
      'w': r.width,
      'h': r.height,
    };
    final shownSections = [
      for (final (i, s) in view.sections.indexed)
        if (s.cards.isNotEmpty) (i, s),
    ];
    return CommandResult.ok({
      'image': base64Encode(image),
      'width': width,
      'height': height,
      'ratio': ratio,
      'rev': NativeDashboardManager.dashboardRev(d),
      'view': view.path,
      'views': [
        for (final v in d.views) {'path': v.path, 'title': v.title},
      ],
      'cards': [
        for (final c in layout.cards)
          if (atOf(c.card) case final at?)
            {
              'id': c.card.id,
              'type': c.card.type,
              'view': at.view,
              'section': at.section,
              'card': at.card,
              ...box(c.rect),
              if (!visibilityMet(c.card.config['visibility'], inputs) ||
                  !visibilityMet(switch (at.section) {
                    headerSection => view.header?.raw['visibility'],
                    footerSection => view.footer?.raw['visibility'],
                    final i => view.sections[i].raw['visibility'],
                  }, inputs))
                'hidden': true,
            },
      ],
      'sections': [
        for (final (k, r) in layout.sections.indexed)
          if (k < shownSections.length)
            {'section': shownSections[k].$1, ...box(r)},
      ],
      if (layout.header case final r?) 'header': box(r),
      if (layout.footer case final r?) 'footer': box(r),
      'columns': [
        for (var c = 0; c < layout.columns; c++)
          {
            'x': layout.columnLefts[c] + inset,
            'w': layout.columnWidths[c],
            'bottom': layout.columnBottoms[c] + top,
          },
      ],
    });
  }

  /// Draws [page] at [size] into a PNG, in a pipeline of its own, with the
  /// host's theme, language and media settings. Pictures and icons that
  /// load later are given a moment and drawn again.
  Future<List<int>> _paint(
    BuildContext host,
    Widget page,
    Size size,
    double ratio,
    bool dark,
  ) async {
    final boundary = RenderRepaintBoundary();
    final view = View.of(host);
    final renderView = RenderView(
      view: view,
      child: RenderPositionedBox(child: boundary),
      configuration: ViewConfiguration(
        logicalConstraints: BoxConstraints.tight(size),
        physicalConstraints: BoxConstraints.tight(size * ratio),
        devicePixelRatio: ratio,
      ),
    );
    final pipeline = PipelineOwner()..rootNode = renderView;
    renderView.prepareInitialFrame();
    final build = BuildOwner(focusManager: FocusManager());
    final media = MediaQuery.of(host).copyWith(
      size: size,
      devicePixelRatio: ratio,
      padding: EdgeInsets.zero,
      viewPadding: EdgeInsets.zero,
      viewInsets: EdgeInsets.zero,
      platformBrightness: dark ? Brightness.dark : Brightness.light,
      disableAnimations: true,
    );
    final brightness = dark ? Brightness.dark : Brightness.light;
    final themed = Theme.of(host).brightness == brightness
        ? Theme.of(host)
        : buildTheme(brightness);
    final tree = InheritedTheme.captureAll(
      host,
      Localizations.override(
        context: host,
        child: MediaQuery(
          data: media,
          child: Theme(
            data: themed,
            child: TickerMode(enabled: false, child: page),
          ),
        ),
      ),
    );
    final root = RenderObjectToWidgetAdapter<RenderBox>(
      container: boundary,
      child: tree,
    ).attachToRenderTree(build);
    void frame() {
      build.buildScope(root);
      build.finalizeTree();
      pipeline
        ..flushLayout()
        ..flushCompositingBits()
        ..flushPaint();
    }

    try {
      frame();
      // Pictures, icons, graphs and the forecast arrive a little later.
      for (var i = 0; i < 3; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        frame();
      }
      final image = await boundary.toImage(pixelRatio: ratio);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        return bytes!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      // Unmounts the cards, so their subscriptions and timers end.
      RenderObjectToWidgetAdapter<RenderBox>(
        container: boundary,
      ).attachToRenderTree(build, root);
      build.finalizeTree();
    }
  }
}

/// A view as the dashboard draws it, every card in its place over the
/// theme's background.
class _PreviewPage extends StatelessWidget {
  const _PreviewPage({
    required this.manager,
    required this.metrics,
    required this.layout,
    required this.top,
    required this.left,
  });

  final NativeDashboardManager manager;
  final DashboardMetrics metrics;
  final ViewLayout layout;
  final double top;
  final double left;

  @override
  Widget build(BuildContext context) {
    final theme = DashboardTheme.of(context, id: manager.themeId.value);
    final scope = CardScope(manager, theme, metrics, preview: true);
    final background = manager.background.value;
    return Theme(
      data: dashboardMaterialTheme(
        theme.glass ? buildTheme(Brightness.dark) : Theme.of(context),
        theme,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          DashboardBackdrop(theme: theme, own: background),
          Material(
            color: Colors.transparent,
            textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: theme.text,
              shadows: theme.textShadows,
              fontFamily: theme.fontFamily,
            ),
            child: Stack(
              children: [
                for (final p in layout.cards)
                  Positioned.fromRect(
                    rect: p.rect.shift(Offset(left, top)),
                    child: DashboardCardView(card: p.card, scope: scope),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
