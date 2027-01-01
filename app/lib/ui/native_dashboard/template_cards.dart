import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart';
import 'dashboard_theme.dart';
import '../resized_image.dart';
import 'card_picture.dart';

/// Builds with [fields] rendered: each one that holds a Jinja template as
/// Home Assistant renders it with [variables], kept current, and the rest
/// as written. Plain words never reach Home Assistant. [builder] also gets
/// the first error Home Assistant reported, for edit mode to show.
///
/// Home Assistant renders a template that reads the time once a minute.
/// With [refreshSeconds] above 0 those are rendered again that often
/// while the card shows, for a countdown that moves each second.
class TemplatedBuilder extends StatefulWidget {
  const TemplatedBuilder({
    super.key,
    required this.manager,
    required this.fields,
    required this.variables,
    this.refreshSeconds = 0,
    required this.builder,
  });

  final NativeDashboardManager manager;
  final Map<String, String> fields;
  final Map<String, Object?> variables;
  final int refreshSeconds;
  final Widget Function(
    BuildContext context,
    Map<String, String> values,
    String? error,
  )
  builder;

  @override
  State<TemplatedBuilder> createState() => _TemplatedBuilderState();
}

class _TemplatedBuilderState extends State<TemplatedBuilder> {
  /// Each templated field's key and result.
  final _watched =
      <String, ({String key, ValueListenable<TemplateResult?> value})>{};
  String _variables = '';

  /// Asks for the templates again, every [TemplatedBuilder.refreshSeconds]
  /// while the card shows.
  Timer? _refresh;
  bool _shown = true;

  @override
  void initState() {
    super.initState();
    _watch();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = TickerMode.valuesOf(context).enabled;
    _pace();
  }

  @override
  void didUpdateWidget(TemplatedBuilder old) {
    super.didUpdateWidget(old);
    final nextVars = jsonEncode(widget.variables);
    if (!mapEquals(old.fields, widget.fields) || nextVars != _variables) {
      _release();
      _watch(nextVars);
    }
    if (old.refreshSeconds != widget.refreshSeconds) {
      _refresh?.cancel();
      _refresh = null;
    }
    _pace();
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _release();
    super.dispose();
  }

  /// Runs the refresh while the card shows, has an interval and holds a
  /// template, and stops it otherwise.
  void _pace() {
    final seconds = widget.refreshSeconds;
    if (!_shown || seconds <= 0 || _watched.isEmpty) {
      _refresh?.cancel();
      _refresh = null;
      return;
    }
    _refresh ??= Timer.periodic(Duration(seconds: seconds), (_) {
      // Once each: two fields of a card can hold the same template.
      for (final key in {for (final w in _watched.values) w.key}) {
        widget.manager.refreshTemplate(key);
      }
    });
  }

  void _watch([String? encodedVars]) {
    _variables = encodedVars ?? jsonEncode(widget.variables);
    for (final MapEntry(key: field, value: raw) in widget.fields.entries) {
      if (!isTemplate(raw)) continue;
      final key = NativeDashboardManager.templateKey(raw, widget.variables);
      final value = widget.manager.watchTemplate(raw, widget.variables);
      value.addListener(_changed);
      _watched[field] = (key: key, value: value);
    }
  }

  void _release() {
    for (final w in _watched.values) {
      w.value.removeListener(_changed);
      widget.manager.releaseTemplate(w.key);
    }
    _watched.clear();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    String? error;
    final values = <String, String>{};
    for (final MapEntry(key: field, value: raw) in widget.fields.entries) {
      final watched = _watched[field];
      if (watched == null) {
        values[field] = raw;
        continue;
      }
      final r = watched.value.value;
      values[field] = r?.text ?? '';
      error ??= r?.error;
    }
    return widget.builder(context, values, error);
  }
}

/// Whether a card's edit mode is on, where a template's error shows.
bool cardEditing(CardScope scope) =>
    scope.preview || scope.manager.editor.value != null;

/// Home Assistant's Markdown card: an optional `title` over `content`,
/// Markdown whose Jinja templates Home Assistant renders, as in Home
/// Assistant. `text_only` leaves out the card's box. It is as tall as its
/// text unless it sets its rows: Home Assistant renders the text, so the
/// card measures itself once drawn and the view lays out around it.
/// `<ha-icon icon="mdi:…">` draws the icon in the text, and a link to a
/// view or a `ks://` link opens it.
class MarkdownCard extends StatelessWidget {
  const MarkdownCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  static final _haIcon = RegExp(
    r'''<ha-icon\s+icon\s*=\s*["']([^"']+)["']\s*/?>(\s*</ha-icon>)?''',
  );

  @override
  Widget build(BuildContext context) {
    final config = card.config;
    final title = config['title'] is String ? config['title'] as String : '';
    final m = scope.metrics;
    return TemplatedBuilder(
      manager: scope.manager,
      fields: {'content': '${config['content'] ?? ''}'},
      variables: {'config': config},
      refreshSeconds: scope.preview ? 0 : templateRefreshSeconds(config),
      builder: (context, values, error) {
        // An icon tag becomes an inline image of the mdi scheme, which
        // the image builder draws as the icon. Blank lines around the text
        // go, as Home Assistant drops them from what a template renders:
        // with soft line breaks each would be an empty line (#1782).
        final text = markdownText(
          values['content']!,
        ).replaceAllMapped(_haIcon, (match) => '![](${match[1]})');
        final body = Padding(
          padding: EdgeInsets.all(m.pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title.isNotEmpty) ...[
                Text(title, style: scope.titleText.copyWith(fontSize: m.title)),
                SizedBox(height: m.gap),
              ],
              MarkdownBody(
                data: text,
                styleSheet: markdownStyle(context, scope),
                softLineBreak: true,
                onTapLink: (_, href, _) {
                  if (href == null || href.isEmpty) return;
                  scope.feedback(TouchFeedback.tap);
                  scope.run({'action': 'navigate', 'navigation_path': href});
                },
                imageBuilder: (uri, _, alt) => _image(uri, alt),
              ),
              if (error != null && cardEditing(scope)) ...[
                SizedBox(height: m.gap),
                Text(
                  error,
                  style: scope.secondaryText.copyWith(
                    color: const Color(0xFFE5484D),
                  ),
                ),
              ],
            ],
          ),
        );
        final measured = reportCardHeight(card, body);
        if (config['text_only'] == true) return measured;
        return CardShell(scope: scope, child: measured);
      },
    );
  }

  Widget _image(Uri uri, String? alt) {
    final size = scope.metrics.name * 1.25;
    if (uri.scheme == 'mdi') {
      return MdiIcon(
        name: 'mdi:${uri.path}',
        size: size,
        color: scope.theme.text,
        fallback: Icons.circle_outlined,
      );
    }
    final at = scope.manager.haImage(uri.toString());
    if (at == null) return Text(alt ?? '');
    // Decoded no larger than the screen, whatever its own size.
    return Builder(
      builder: (context) {
        final ratio = MediaQuery.devicePixelRatioOf(context);
        final screen = MediaQuery.sizeOf(context) * ratio;
        return allowAnimatedImage(
          context,
          Image(
            image: SizedImage.network(
              at.uri.toString(),
              headers: at.headers,
              width: screen.width.ceil(),
              height: screen.height.ceil(),
              cover: false,
            ),
            errorBuilder: (_, _, _) => Text(alt ?? ''),
          ),
        );
      },
    );
  }
}

/// Markdown in the skin's own words: its text and secondary colors, the
/// card's type scale and the theme's primary color for links.
MarkdownStyleSheet markdownStyle(BuildContext context, CardScope scope) {
  final t = scope.theme, m = scope.metrics;
  final body = TextStyle(
    fontSize: m.name,
    height: 1.4,
    color: t.text,
    fontFamily: t.fontFamily,
  );
  TextStyle heading(double size) =>
      body.copyWith(fontSize: size, fontWeight: FontWeight.w600, height: 1.25);
  return MarkdownStyleSheet(
    p: body,
    a: body.copyWith(color: t.primary),
    strong: const TextStyle(fontWeight: FontWeight.w700),
    em: const TextStyle(fontStyle: FontStyle.italic),
    code: body.copyWith(
      fontFamily: 'monospace',
      fontSize: m.name * .9,
      backgroundColor: t.box,
    ),
    h1: heading(m.title * 1.5),
    h2: heading(m.title * 1.25),
    h3: heading(m.title),
    h4: heading(m.name * 1.1),
    h5: heading(m.name),
    h6: heading(m.name),
    listBullet: body,
    blockquote: body.copyWith(color: t.muted),
    blockquoteDecoration: BoxDecoration(
      border: Border(left: BorderSide(color: t.cardBorder, width: 3)),
    ),
    blockquotePadding: const EdgeInsets.only(left: 12),
    tableHead: body.copyWith(fontWeight: FontWeight.w600),
    tableBody: body,
    tableBorder: TableBorder.all(color: t.cardBorder, width: 1),
    horizontalRuleDecoration: BoxDecoration(
      border: Border(top: BorderSide(color: t.cardBorder, width: 1)),
    ),
    codeblockDecoration: BoxDecoration(
      color: t.box,
      borderRadius: BorderRadius.circular(6),
    ),
  );
}

/// Lays [child] out as tall as it wants, whatever room it has, and tells
/// [onHeight] (or [onMeasured] with the laid-out width) that height after
/// each layout that changed it, and again once [measure] changes: a card
/// whose settings changed is measured under a new key, even when it stands
/// as tall as before.
class ReportHeight extends SingleChildRenderObjectWidget {
  const ReportHeight({
    super.key,
    this.onHeight,
    this.onMeasured,
    this.measure,
    required super.child,
  });

  final ValueChanged<double>? onHeight;
  final void Function(double width, double height)? onMeasured;

  /// What the height is reported for, such as a card's settings.
  final Object? measure;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderReportHeight(onHeight, onMeasured, measure);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderReportHeight)
        ..onHeight = onHeight
        ..onMeasured = onMeasured
        ..measure = measure;
}

/// Reports [card]'s height at the width it is laid out at to
/// [measuredCardHeights], for a card sized to its content, directly from
/// layout constraints without an extra LayoutBuilder pass. [part] says what
/// the card shows now when that can be less than its settings name.
Widget reportCardHeight(DashboardCard card, Widget child, {int part = 0}) =>
    ReportHeight(
      measure: (measureKey(card), part),
      onMeasured: (w, h) => measuredCardHeights.report(card, w, h, part: part),
      child: child,
    );

final _leadingBlankLines = RegExp(r'^(?:[ \t]*\r?\n)+');

class _RenderReportHeight extends RenderProxyBox {
  _RenderReportHeight(this.onHeight, this.onMeasured, this._measure);

  ValueChanged<double>? onHeight;
  void Function(double width, double height)? onMeasured;
  double? _told;
  int? _toldWidth;
  final _clipLayer = LayerHandle<ClipRectLayer>();

  Object? _measure;
  set measure(Object? value) {
    if (value == _measure) return;
    _measure = value;
    _told = null;
    _toldWidth = null;
    markNeedsLayout();
  }

  @override
  void dispose() {
    _clipLayer.layer = null;
    super.dispose();
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    final widthKey = onMeasured != null ? constraints.maxWidth.round() : null;
    if (widthKey != _toldWidth) {
      _toldWidth = widthKey;
      _told = null;
    }
    child.layout(
      constraints.copyWith(minHeight: 0, maxHeight: double.infinity),
      parentUsesSize: true,
    );
    size = constraints.constrain(child.size);
    final h = child.size.height;
    if (_told != h) {
      _told = h;
      onHeight?.call(h);
      onMeasured?.call(constraints.maxWidth, h);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) {
      _clipLayer.layer = null;
      return;
    }
    // Only clip while the grid has not yet grown to the reported height.
    if (child.size.height > size.height + .5) {
      _clipLayer.layer = context.pushClipRect(
        needsCompositing,
        offset,
        Offset.zero & size,
        super.paint,
        oldLayer: _clipLayer.layer,
      );
    } else {
      _clipLayer.layer = null;
      super.paint(context, offset);
    }
  }
}

/// A Markdown card's text without the blank lines before it and the
/// whitespace after it. Spaces at its start stay: they can open a code
/// block.
String markdownText(String content) =>
    content.replaceFirst(_leadingBlankLines, '').trimRight();

/// The height a Markdown card takes sized to its text: what it measured
/// once drawn, or before that a guess from the lines it was given.
double markdownCardHeight(
  DashboardCard card,
  double width,
  DashboardMetrics m,
) {
  final measured = measuredCardHeights.of(card, width);
  if (measured != null) return measured;
  final content = markdownText('${card.config['content'] ?? ''}');
  final lines = content.isEmpty ? 1 : '\n'.allMatches(content).length + 1;
  final title = card.config['title'] is String ? m.title + m.gap : 0.0;
  return 2 * m.pad + title + lines * m.name * 1.4;
}

/// The height of a Template card sized to its content at [width]: what it
/// measured once drawn, or an estimate from its layout and lines before
/// then.
double templateCardHeight(
  DashboardCard card,
  double width,
  DashboardMetrics m,
) {
  final measured = measuredCardHeights.of(card, width);
  if (measured != null) return measured;
  final c = card.config;
  final vertical = c['layout'] == 'vertical';
  final hasArt =
      (textOf(c['icon'])?.trim().isNotEmpty ?? false) ||
      (textOf(c['picture'])?.trim().isNotEmpty ?? false);
  final hasPrimary = textOf(c['primary'])?.trim().isNotEmpty ?? false;
  final hasSecondary = textOf(c['secondary'])?.trim().isNotEmpty ?? false;
  var disc = hasArt ? m.disc * m.iconScale : 0.0;
  if (disc > m.disc) {
    final room = vertical ? width - 2 * m.inset : (width - 2 * m.inset) / 2;
    disc = math.max(m.disc, math.min(disc, room));
  }
  if (!vertical) {
    return math.max(m.rowHeight, disc + 2 * m.inset);
  }
  final lines =
      (hasPrimary ? m.name * 1.25 : 0.0) +
      (hasSecondary ? m.state * 1.25 : 0.0);
  return math.max(
    m.rowHeight,
    2 * m.inset + disc + (hasArt && lines > 0 ? m.gap : 0) + lines,
  );
}

/// Mushroom's Template card: an icon, a primary and a secondary line, an
/// icon color and a badge, each a Jinja template Home Assistant renders,
/// or a picture in place of the icon, with tap, hold and double tap
/// actions. `entity` is what its actions and templates are about.
/// `layout` lays it out as a row (default), a row filling its cell
/// (horizontal) or the icon over centered lines (vertical).
/// `multiline_secondary` lets the second line wrap.
class TemplateCard extends StatelessWidget {
  const TemplateCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  static const fieldNames = [
    'icon',
    'icon_color',
    'primary',
    'secondary',
    'badge_icon',
    'badge_color',
    'picture',
  ];

  @override
  Widget build(BuildContext context) {
    final config = card.config;
    final entity = card.entity;
    return TemplatedBuilder(
      manager: scope.manager,
      fields: {
        for (final f in fieldNames)
          if (config[f] is String && (config[f] as String).isNotEmpty)
            f: config[f] as String,
      },
      variables: {'config': config, 'entity': ?entity},
      refreshSeconds: scope.preview ? 0 : templateRefreshSeconds(config),
      builder: (context, v, error) {
        final m = scope.metrics, t = scope.theme;
        final iconColor = cardColor(t, v['icon_color']);
        final icon = (v['icon'] ?? '').trim();
        final picture = (v['picture'] ?? '').trim();
        final primary = (v['primary'] ?? '').trim();
        final secondary = (v['secondary'] ?? '').trim();
        final vertical = config['layout'] == 'vertical';
        final badgeIcon = (v['badge_icon'] ?? '').trim();
        final badgeColor = cardColor(t, v['badge_color']) ?? t.primary;
        // The icon's disc or the picture in its place, [d] across, with
        // the badge on its corner.
        Widget artAt(double d) {
          final Widget art;
          if (picture.isNotEmpty) {
            final at = scope.manager.haImage(picture);
            art = ClipOval(
              child: SizedBox.square(
                dimension: d,
                child: at == null
                    ? ColoredBox(color: t.box)
                    : CardPicture(
                        url: at.uri.toString(),
                        headers: at.headers,
                        errorBuilder: (_, _, _) => ColoredBox(color: t.box),
                      ),
              ),
            );
          } else if (icon.isNotEmpty) {
            art = CardDisc(
              scope: scope,
              icon: icon,
              color: iconColor ?? t.muted,
              active: iconColor != null,
              size: d,
            );
          } else {
            art = const SizedBox.shrink();
          }
          return badgeIcon.isEmpty || (icon.isEmpty && picture.isEmpty)
              ? art
              : Stack(
                  clipBehavior: Clip.none,
                  children: [
                    art,
                    Positioned(
                      top: -d * .08,
                      right: -d * .08,
                      child: Container(
                        width: d * .42,
                        height: d * .42,
                        decoration: BoxDecoration(
                          color: badgeColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: t.card, width: 1.5),
                        ),
                        alignment: Alignment.center,
                        child: MdiIcon(
                          name: badgeIcon,
                          size: d * .26,
                          color: Colors.white,
                          fallback: Icons.circle,
                        ),
                      ),
                    ),
                  ],
                );
        }

        // The card's own Icon scale: the disc at it, and never past the
        // room the card's rows leave it.
        final scaled = m.iconScale != 1;
        final want = m.disc * m.iconScale;
        final align = vertical ? TextAlign.center : TextAlign.start;
        final lines = <Widget>[
          if (primary.isNotEmpty)
            Text(
              primary,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              style: scope.titleText,
            ),
          if (secondary.isNotEmpty)
            Text(
              secondary,
              maxLines: config['multiline_secondary'] == true ? 3 : 1,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              style: scope.secondaryText,
            ),
          if (error != null && cardEditing(scope))
            Text(
              error,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              style: scope.secondaryText.copyWith(
                color: const Color(0xFFE5484D),
              ),
            ),
        ];
        final hasArt = icon.isNotEmpty || picture.isNotEmpty;
        final auto = card.autoHeight;
        Widget row(double d) => Row(
          children: [
            if (hasArt) artAt(d),
            if (hasArt && lines.isNotEmpty) SizedBox(width: m.inset),
            Expanded(
              child: Column(
                mainAxisSize: auto ? MainAxisSize.min : MainAxisSize.max,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: lines,
              ),
            ),
          ],
        );
        final column = Column(
          mainAxisSize: auto ? MainAxisSize.min : MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (hasArt && scaled)
              auto
                  ? FittedBox(fit: BoxFit.scaleDown, child: artAt(want))
                  : iconInColumn(artAt(want))
            else if (hasArt)
              artAt(m.disc),
            if (hasArt && lines.isNotEmpty) SizedBox(height: m.gap),
            ...lines,
          ],
        );
        final content = auto
            ? (vertical
                  ? SizedBox(width: double.infinity, child: column)
                  : scaled && hasArt
                  ? LayoutBuilder(
                      builder: (context, box) =>
                          row(math.max(0, math.min(want, box.maxWidth / 2))),
                    )
                  : row(m.disc))
            : vertical
            // A scaled disc keeps a little room from the card's edges.
            ? scaled
                  ? Padding(
                      padding: EdgeInsets.symmetric(vertical: m.gap / 2),
                      child: column,
                    )
                  : column
            : scaled && hasArt
            ? LayoutBuilder(
                builder: (context, box) =>
                    row(iconInRow(want, box.maxHeight - m.gap, box.maxWidth)),
              )
            : row(m.disc);
        final body = Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: runCardAction(scope, tapAction(card, entity), entity),
            onLongPress: runCardAction(
              scope,
              holdAction(card, entity),
              entity,
            ),
            onDoubleTap: config['double_tap_action'] is Map
                ? runCardAction(
                    scope,
                    (config['double_tap_action'] as Map)
                        .cast<String, Object?>(),
                    entity,
                  )
                : null,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: auto && !vertical ? m.rowHeight : 0,
              ),
              child: Padding(
                // Words alone keep more room from the card's side than
                // a disc does.
                padding: EdgeInsets.symmetric(
                  horizontal: hasArt ? m.inset : m.pad,
                  vertical: auto ? m.inset : 0,
                ),
                child: content,
              ),
            ),
          ),
        );
        return CardShell(
          scope: scope,
          child: auto ? reportCardHeight(card, body) : body,
        );
      },
    );
  }
}

/// A color a template or a card's settings name: one of Home Assistant's
/// color names, `#rrggbb`, `#rrggbbaa`, `rgb(r, g, b)`, `r,g,b`, or
/// `rgba(r, g, b, a)` and `r,g,b,a` with an opacity from 0 to 1. Null for
/// none.
Color? cardColor(DashboardTheme t, String? raw) {
  final name = raw?.trim() ?? '';
  if (name.isEmpty) return null;
  final named = t.namedColor(name);
  if (named != null) return named;
  final parts = RegExp(r'\d*\.?\d+').allMatches(name);
  final rgb = [for (final m in parts) double.parse(m[0]!)];
  if ((name.startsWith('rgb') || name.contains(',')) && rgb.length >= 3) {
    int channel(double v) => v.round().clamp(0, 255);
    return Color.fromARGB(
      rgb.length > 3 ? (rgb[3].clamp(0, 1) * 255).round() : 255,
      channel(rgb[0]),
      channel(rgb[1]),
      channel(rgb[2]),
    );
  }
  return null;
}
