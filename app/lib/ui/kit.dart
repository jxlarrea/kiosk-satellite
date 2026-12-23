import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../l10n/messages.dart';
import 'theme.dart';
import 'toast.dart';

/// The shared settings-surface building blocks. Every settings-like page
/// (Settings, Camera, Gestures, Setup) composes these instead of carrying its
/// own copies, so headings, cards, notes and dialogs match everywhere. All
/// insets come from [Ks]; nothing in here hardcodes a spacing value.

/// A line between rows, and never after the last one. Inset from the card
/// edges, One UI style, so the line reads as part of the card rather than a
/// cut through it. The remote admin's `.row` border follows the same
/// no-line-after-the-last rule. A row that [ContinuesRow] has no line above
/// it either.
List<Widget> separatedRows(List<Widget> rows) => [
  for (var i = 0; i < rows.length; i++) ...[
    rows[i],
    if (i < rows.length - 1 && !_continues(rows[i + 1]))
      const Divider(height: 1, indent: Ks.inset, endIndent: Ks.inset),
  ],
];

bool _continues(Widget row) => switch (row) {
  ContinuesRow(:final continuesRow) => continuesRow,
  _ => false,
};

/// A settings row that can belong to the one above it, such as the gradients
/// under Background.
abstract interface class ContinuesRow {
  bool get continuesRow;
}

/// A group of settings rows on one flat, borderless, large-radius card —
/// One UI's rounded section mask. Clips so row ink stays inside the corners.
/// Shape and margin come from the card theme.
class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(children: separatedRows(children)),
  );
}

/// Narrow-screen pages read as a column, not a sheet: capped at a comfortable
/// reading width and centered.
Widget constrainedColumn(Widget child) => Center(
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 760),
    child: child,
  ),
);

/// A section break. The heading is the break; a divider as well says it twice.
/// Sits between cards on the shared column inset, so the label lines up with
/// the row text inside the cards.
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Ks.inset, 6, Ks.inset, 10),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// A line under a [SectionHeading], for a group that needs a word of warning
/// before its first control. Sits between the heading and the card, on the
/// heading's inset, so it reads as part of the heading rather than as a row.
class GroupNote extends StatelessWidget {
  const GroupNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Ks.inset, 0, Ks.inset, 12),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// An informational line inside a card, under the row it explains, or
/// with [inset] off, on the page itself above a card, flush with the
/// card's edge.
class HintRow extends StatelessWidget {
  const HintRow(this.text, {super.key, this.inset = true});

  final String text;

  /// The card's row inset on both sides, the default inside a card; off
  /// for a hint standing on the page, where the inset reads as a gap.
  final bool inset;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final side = inset ? Ks.inset : 0.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(side, 8, side, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: muted),
            ),
          ),
        ],
      ),
    );
  }
}

/// A page's opening row: its glyph on a soft primary tile, a headline and a
/// line or two under it saying what the page is for. The first row of the
/// page's first card. Without a [title] the line stands alone, centered on
/// the tile (an information glyph for a page that only needs a note).
/// Mirrored by the remote admin's introRow (widgets.js).
class IntroRow extends StatelessWidget {
  const IntroRow({super.key, required this.icon, this.title, this.subtitle});

  /// The page's glyph, drawn in the primary color.
  final Widget icon;
  final String? title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final head = title;
    final sub = subtitle;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Ks.inset, vertical: 20),
      child: Row(
        crossAxisAlignment: head == null
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(Ks.radiusRow),
            ),
            alignment: Alignment.center,
            child: IconTheme(
              data: IconThemeData(color: scheme.primary, size: 26),
              child: icon,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (head != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    head,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ],
                if (sub != null && sub.isNotEmpty) ...[
                  if (head != null) const SizedBox(height: 4),
                  Text(
                    sub,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// [HintRow]'s cautionary sibling: same shape, warning color.
class WarnRow extends StatelessWidget {
  const WarnRow(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final warn = Theme.of(context).colorScheme.tertiary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Ks.inset, 8, Ks.inset, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, size: 18, color: warn),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: warn),
            ),
          ),
        ],
      ),
    );
  }
}

/// What a banner says: a failure that blocks the page, or a state that
/// makes a section inert.
enum NoticeKind { error, warning }

/// A tinted container above the rows it affects: 20 radius, 16 by 18
/// padding, a 20 icon and the text in the container's ink. Error container
/// for a failure that blocks the page (the setup wizard's connection
/// errors), tertiary container for a state that makes a section inert
/// (Bluetooth off). Banners are the only tinted surfaces on a page. The
/// remote admin's .banner is the same shape.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({
    super.key,
    required this.text,
    this.kind = NoticeKind.warning,
    this.title,
  });

  final String text;
  final NoticeKind kind;

  /// An optional bold first line, for a failure that has a name and an
  /// explanation.
  final String? title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = kind == NoticeKind.error;
    final bg = error ? scheme.errorContainer : scheme.tertiaryContainer;
    final fg = error ? scheme.onErrorContainer : scheme.onTertiaryContainer;
    final body = theme.textTheme.bodySmall?.copyWith(
      fontSize: 13.5,
      height: 1.45,
      color: fg,
    );
    return Container(
      margin: const EdgeInsets.only(bottom: Ks.cardGap),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            error ? Icons.error_outline : Icons.warning_amber_rounded,
            size: 20,
            color: fg,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: title == null
                ? Text(text, style: body)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title!,
                        style: body?.copyWith(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(text, style: body),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Fades overflowing content out at the edge it disappears under. Wraps a
/// vertical scrollable (the widget with the viewport, never the content
/// inside it) and paints a [Ks.fadeEdge]-tall gradient of the backing
/// surface's color over the top and bottom — but only on an edge that
/// still hides content, so a list at rest shows a crisp first row and a
/// soft hint of more below, and the hints slide in and out with the
/// scroll instead of permanently dimming the ends. The remote admin's
/// .edge-fade containers carry the same treatment.
///
/// Painting the surface color over the content, rather than masking the
/// content to transparent, is deliberate: it reads identically on the
/// app's solid surfaces but costs two small gradient quads, where a
/// ShaderMask re-renders the entire list into an offscreen saveLayer on
/// every scrolled frame. The trade is that the fade color must match what
/// the list sits on — resolved from the nearest [Material], which is the
/// scaffold behind a settings pane, the sheet behind a dialog body, the
/// card behind a log box.
class EdgeFade extends StatefulWidget {
  const EdgeFade({super.key, required this.child, this.axis = Axis.vertical});

  final Widget child;

  /// The scrollable's direction. Horizontal fades the left and right 28px
  /// instead (a segmented pill that does not fit the pane).
  final Axis axis;

  @override
  State<EdgeFade> createState() => _EdgeFadeState();
}

class _EdgeFadeState extends State<EdgeFade> {
  bool _top = false;
  bool _bottom = false;

  /// Whether the scrollable has reported its extent yet. Its first answer
  /// applies at once: a list that comes up already overflowing (a page
  /// opened with its content cached, a swipe landing on it) would
  /// otherwise fade its mask in over the first 200ms, a flicker right as
  /// the page appears. Changes after that animate as before.
  bool _known = false;

  /// Test hooks: the two decisions that drive the overlays, which is what
  /// the widget tests pin down rather than the painted gradients.
  @visibleForTesting
  bool get debugTop => _top;
  @visibleForTesting
  bool get debugBottom => _bottom;

  void _update(ScrollMetrics metrics) {
    if (metrics.axis != widget.axis || !metrics.hasContentDimensions) {
      return;
    }
    // A reversed list (the log boxes) grows upward: extentBefore is the
    // content hidden below the viewport, not above it.
    final reversed =
        metrics.axisDirection == AxisDirection.up ||
        metrics.axisDirection == AxisDirection.left;
    final top = (reversed ? metrics.extentAfter : metrics.extentBefore) > 1;
    final bottom = (reversed ? metrics.extentBefore : metrics.extentAfter) > 1;
    if (!_known || top != _top || bottom != _bottom) {
      setState(() {
        _known = true;
        _top = top;
        _bottom = bottom;
      });
    }
  }

  /// One edge's overlay: a surface-colored gradient strip whose alpha
  /// animates with the edge's state, gone from the tree entirely once the
  /// animation settles at off so an idle list paints nothing extra.
  Widget _edge(Color surface, {required bool show, required bool top}) {
    final vertical = widget.axis == Axis.vertical;
    return Positioned(
      left: vertical || top ? 0 : null,
      right: vertical || !top ? 0 : null,
      top: vertical && !top ? null : 0,
      bottom: vertical && top ? null : 0,
      height: vertical ? Ks.fadeEdge : null,
      width: vertical ? null : Ks.fadeEdge,
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          // A fresh builder starts at its end value, so the first answer
          // shows without a fade-in.
          key: ValueKey(_known),
          tween: Tween(end: show ? 1.0 : 0.0),
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          builder: (context, t, _) => t == 0
              ? const SizedBox.shrink()
              : DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: vertical
                          ? (top ? Alignment.topCenter : Alignment.bottomCenter)
                          : (top
                                ? Alignment.centerLeft
                                : Alignment.centerRight),
                      end: vertical
                          ? (top ? Alignment.bottomCenter : Alignment.topCenter)
                          : (top
                                ? Alignment.centerRight
                                : Alignment.centerLeft),
                      colors: [
                        surface.withValues(alpha: t),
                        surface.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final surface =
        context.findAncestorWidgetOfExactType<Material>()?.color ??
        Theme.of(context).scaffoldBackgroundColor;
    // Both notification kinds matter: metrics notifications cover layout
    // and content-size changes (including the very first frame, which is
    // what turns the bottom hint on before any touch), scroll
    // notifications cover the scrolling itself.
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        if (n.depth == 0) _update(n.metrics);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.depth == 0) _update(n.metrics);
          return false;
        },
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            _edge(surface, show: _top, top: true),
            _edge(surface, show: _bottom, top: false),
          ],
        ),
      ),
    );
  }
}

/// A segmented pill that never wraps: when it does not fit the pane it
/// scrolls sideways under the edge fade, the active segment in view. Four
/// or more choices are a dropdown, not a pill. The remote's .seg-scroll is
/// the same.
class ScrollingSegments extends StatelessWidget {
  const ScrollingSegments({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => EdgeFade(
    axis: Axis.horizontal,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: child,
    ),
  );
}

/// The move up, move down and remove actions at the end of an orderable
/// list row, 2 apart, so a tablet can reorder without a drag. The first
/// row's up and the last row's down are disabled, not hidden. Remove is
/// always last. The remote's rows carry the same three.
class OrderActions extends StatelessWidget {
  const OrderActions({
    super.key,
    required this.first,
    required this.last,
    required this.onUp,
    required this.onDown,
    this.onRemove,
  });

  final bool first;
  final bool last;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 2,
    children: [
      IconButton(
        tooltip: l10n(context).commonMoveUp,
        icon: const Icon(Icons.arrow_upward),
        onPressed: first ? null : onUp,
      ),
      IconButton(
        tooltip: l10n(context).commonMoveDown,
        icon: const Icon(Icons.arrow_downward),
        onPressed: last ? null : onDown,
      ),
      if (onRemove != null)
        IconButton(
          tooltip: l10n(context).commonRemove,
          icon: const Icon(Icons.delete_outline),
          onPressed: onRemove,
        ),
    ],
  );
}

/// A labeled field inside an editor: the label above the control in 12.5
/// muted, 6 apart, an optional helper line beneath in the same style. No
/// floating label inside the field's border: the remote admin's forms put
/// the label above, and this is the same shape. Fields stack 16 apart.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.child,
    this.helper,
  });

  final String label;
  final Widget child;
  final String? helper;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12.5,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: note),
        const SizedBox(height: 6),
        child,
        if (helper != null) ...[
          const SizedBox(height: 6),
          Text(helper!, style: note),
        ],
      ],
    );
  }
}

/// The one control box: what every picked value sits in at rest. 44 high,
/// surface 2 fill, hairline border, control radius, 12 side padding. The
/// dropdown, the time box and the copy box are this box with their content
/// inside; the remote admin's row inputs follow the same shape.
class ControlBox extends StatelessWidget {
  const ControlBox({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 12),
    this.borderColor,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  /// Replaces the hairline, 1.5 wide: the error color for a stored value
  /// that no longer resolves.
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(Ks.radiusControl);
    final box = Container(
      height: 44,
      padding: padding,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        border: borderColor == null
            ? Border.all(color: scheme.outlineVariant)
            : Border.all(color: borderColor!, width: 1.5),
        borderRadius: radius,
      ),
      child: child,
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(borderRadius: radius, onTap: onTap, child: box),
    );
  }
}

/// A time of day at rest: the control box showing the value with a 20
/// clock glyph. Tapping opens the time picker (showKsTimePicker). Empty
/// reads Not set in muted text. The remote's .time-box is the same.
class TimeBox extends StatelessWidget {
  const TimeBox({
    super.key,
    required this.value,
    required this.onTap,
    this.expand = false,
  });

  /// "HH:mm", or empty for not set.
  final String value;
  final VoidCallback onTap;

  /// Fill the available width, for a labeled field inside an editor.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = Text(
      value.isEmpty ? 'Not set' : value,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: value.isEmpty ? scheme.onSurfaceVariant : scheme.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return ControlBox(
      onTap: onTap,
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (expand) Expanded(child: text) else text,
          const SizedBox(width: 10),
          Icon(
            Icons.schedule_outlined,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

/// A calendar date at rest: the control box showing the value with a 20
/// calendar glyph, the TimeBox in every other respect. Tapping opens the
/// date picker. Empty reads [placeholder] in muted text, which says what
/// no date means here (Any time, Today) rather than Not set. The remote's
/// .date-box is the same (issue #383).
class DateBox extends StatelessWidget {
  const DateBox({
    super.key,
    required this.value,
    required this.onTap,
    this.placeholder = 'Not set',
    this.expand = false,
  });

  /// "YYYY-MM-DD", or empty for no date.
  final String value;
  final VoidCallback onTap;
  final String placeholder;

  /// Fill the available width, for a labeled field inside an editor.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = Text(
      value.isEmpty ? placeholder : value,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: value.isEmpty ? scheme.onSurfaceVariant : scheme.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return ControlBox(
      onTap: onTap,
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (expand) Expanded(child: text) else text,
          const SizedBox(width: 10),
          Icon(Icons.event_outlined, size: 20, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

/// A value the user takes elsewhere (the ESPHome encryption key): the
/// control box, read only, the value in mono, with a 36 copy disc inside
/// its end. Tapping anywhere on the box copies; the disc turns to a
/// primary check for two seconds and a toast says Copied. Never a bare
/// selectable string: a double tap stops at the + / = a base64 key is
/// full of, and a partial key pasted into Home Assistant fails with a
/// generic error. 260 wide at the end of a row; stacked under the name on
/// a tight pane it fills the row. The remote's .copy-box is the same.
class CopyBox extends StatefulWidget {
  const CopyBox({
    super.key,
    required this.value,
    this.placeholder = 'Not set',
    this.multiline = false,
  });

  final String value;
  final bool multiline;

  /// Shown in muted text while [value] is empty. Nothing to copy then.
  final String placeholder;

  @override
  State<CopyBox> createState() => _CopyBoxState();
}

class _CopyBoxState extends State<CopyBox> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    if (widget.value.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: widget.value));
    if (!mounted) return;
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
    showToast(
      context,
      title: l10n(context).logsCopied,
      kind: ToastKind.success,
      duration: const Duration(seconds: 2),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final empty = widget.value.isEmpty;
    return SizedBox(
      width: 260,
      child: ControlBox(
        onTap: empty ? null : _copy,
        padding: const EdgeInsets.only(left: 12, right: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                empty ? widget.placeholder : widget.value,
                maxLines: widget.multiline ? null : 1,
                overflow: widget.multiline
                    ? TextOverflow.visible
                    : TextOverflow.ellipsis,
                style: empty
                    ? theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      )
                    : TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13.5,
                        color: scheme.onSurface,
                      ),
              ),
            ),
            SizedBox(
              width: 36,
              height: 36,
              child: IconButton(
                tooltip: l10n(context).commonCopy,
                padding: EdgeInsets.zero,
                iconSize: 22,
                color: _copied ? scheme.primary : scheme.onSurfaceVariant,
                icon: Icon(_copied ? Icons.check : Icons.copy_outlined),
                onPressed: empty ? null : _copy,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The one dropdown control: the remote admin's select translated to
/// Flutter — value and chevron on a bordered surface box, same tokens
/// (surface-2 fill, border, control radius). A bare DropdownButton is just
/// text with a caret, which next to a row title reads as another title.
class KsDropdown<T> extends StatelessWidget {
  const KsDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.expand = false,
    this.loading = false,
  });

  final T? value;
  final List<DropdownMenuItem<T>> items;

  /// Null renders the control disabled, box and all.
  final ValueChanged<T?>? onChanged;

  /// Fill the available width instead of hugging the value.
  final bool expand;

  /// The choices are on their way: disabled, a spinner and Loading… in
  /// place of the value. The items stay, so the box keeps its width. The
  /// remote admin's twin is selectLoading in widgets.js.
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Dpad/arrow traversal (issue #377) focuses the DropdownButton inside,
    // whose own focus tint is invisible against the box: the one control
    // whose row showed nothing while every other row lit up. The wrapper
    // watches the inner button's focus and lights the box the way an
    // InkWell row lights — a gray wash and a firmer outline, no ring.
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      child: Builder(
        builder: (context) {
          final focused = Focus.of(context).hasFocus;
          return Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: focused
                  ? Color.alphaBlend(
                      scheme.onSurface.withValues(alpha: 0.10),
                      scheme.surfaceContainerHighest,
                    )
                  : scheme.surfaceContainerHighest,
              border: Border.all(
                color: focused ? scheme.outline : scheme.outlineVariant,
              ),
              borderRadius: BorderRadius.circular(Ks.radiusControl),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: loading ? null : value,
                isExpanded: expand,
                borderRadius: BorderRadius.circular(Ks.radiusControl),
                focusColor: Colors.transparent,
                iconEnabledColor: scheme.onSurfaceVariant,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurface,
                ),
                items: items,
                onChanged: loading ? null : onChanged,
                disabledHint: loading
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: scheme.primary,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(l10n(context).commonLoading),
                        ],
                      )
                    : null,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Whether the pane a row lives in is too narrow for a name, a description
/// and a wide control side by side. The settings split view keeps a rail
/// on screens 720 and up (same constants as the settings screen); below
/// that the page is full width. Under 640 rows reflow: a short control
/// shares the first line with the name, a wide one stacks under it, the
/// description goes beneath. LayoutBuilder cannot answer this inside a
/// ListTile (it measures intrinsics), so the pane width is derived from
/// the screen instead. The remote admin reflows at the same 640.
bool tightPane(BuildContext context) {
  final screen = MediaQuery.sizeOf(context).width;
  final pane = screen >= 720
      ? screen - (screen * 0.4).clamp(320.0, 430.0)
      : screen;
  return pane < 640;
}

/// A settings row that reflows on a tight pane instead of squeezing its
/// text beside the control. On a roomy pane it is a plain [ListTile], so
/// it matches every other row to the pixel. Under 640 (see [tightPane])
/// the name and a short [trailing] share the first line, the name keeping
/// at least 40% of the row and wrapping first, and the [subtitle] spans
/// the full width beneath. A control too wide for the name line passes
/// [stack]: it takes the next line and stretches across the row. With a
/// [leading] icon the stacked control and the subtitle indent to the
/// name, never under the icon.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.stack = false,
    this.contentPadding,
  });

  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;

  /// Rows inside a dialog pass zero: the dialog's padding is the inset.
  final EdgeInsetsGeometry? contentPadding;

  /// The control is wider than a switch, a number or a single text button:
  /// stack it under the name on a tight pane.
  final bool stack;

  /// The leading icon's width plus the gap to the name: what the stacked
  /// control and the subtitle indent by so they line up with the name.
  static const double _indent = 24 + 12;

  @override
  Widget build(BuildContext context) {
    if (!tightPane(context)) {
      return ListTile(
        leading: leading,
        title: title,
        subtitle: subtitle,
        trailing: trailing,
        onTap: onTap,
        enabled: enabled,
        contentPadding: contentPadding,
      );
    }
    final theme = Theme.of(context);
    final tiles = theme.listTileTheme;
    final scheme = theme.colorScheme;
    final titleStyle = (tiles.titleTextStyle ?? theme.textTheme.bodyLarge!)
        .copyWith(
          color: enabled ? null : scheme.onSurface.withValues(alpha: 0.38),
        );
    final subtitleStyle =
        (tiles.subtitleTextStyle ?? theme.textTheme.bodyMedium!).copyWith(
          color: enabled
              ? null
              : scheme.onSurfaceVariant.withValues(alpha: 0.38),
        );
    final indent = leading == null ? 0.0 : _indent;
    final control = trailing;
    final side = contentPadding?.horizontal ?? 2 * Ks.inset;
    return InkWell(
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: EdgeInsets.fromLTRB(side / 2, 13, side / 2, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (leading != null) ...[
                  IconTheme.merge(
                    data: IconThemeData(
                      color: tiles.iconColor ?? scheme.onSurfaceVariant,
                      size: 24,
                    ),
                    child: leading!,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: DefaultTextStyle.merge(
                    style: titleStyle,
                    child: title,
                  ),
                ),
                if (control != null && !stack) ...[
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    // The name keeps at least 40% of the row and wraps
                    // first: a control never squeezes it into a sliver.
                    constraints: BoxConstraints(
                      maxWidth:
                          (MediaQuery.sizeOf(context).width - side - indent) *
                          0.6,
                    ),
                    child: control,
                  ),
                ],
              ],
            ),
            if (control != null && stack)
              Padding(
                padding: EdgeInsets.only(left: indent, top: 6),
                child: SizedBox(width: double.infinity, child: control),
              ),
            if (subtitle != null)
              Padding(
                padding: EdgeInsets.only(left: indent, top: 4),
                child: DefaultTextStyle.merge(
                  style: subtitleStyle,
                  child: subtitle!,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A settings row with a dropdown control that never starves the text. A
/// dropdown in ListTile.trailing demands the width of its widest option,
/// which on a phone squeezes the title and description into a
/// one-word-per-line sliver. On a roomy pane the dropdown keeps its natural
/// trailing spot; on a narrow one the row stacks instead: title, then the
/// dropdown across the full row, then the description beneath it.
class DropdownRow<T> extends StatelessWidget {
  const DropdownRow({
    super.key,
    required this.title,
    required this.description,
    required this.value,
    required this.options,
    required this.onChanged,
    this.loading = false,
    this.titleWidget,
  });

  final String title;

  /// Drawn in place of [title], such as a title with the GC tag.
  final Widget? titleWidget;

  /// Null leaves the row without a description line.
  final String? description;
  final T? value;

  /// (value, label) pairs; labels are built with single-line ellipsis so a
  /// long device name truncates instead of wrapping inside the menu.
  final List<(T, String)> options;

  /// Null disables the dropdown.
  final ValueChanged<T?>? onChanged;

  /// The options are still loading (see [KsDropdown.loading]).
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final tight = tightPane(context);
    final description = this.description;
    final dropdown = KsDropdown<T>(
      value: value,
      expand: tight,
      items: [
        for (final (v, label) in options)
          DropdownMenuItem(
            value: v,
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
      loading: loading,
    );
    if (!tight) {
      return ListTile(
        title: titleWidget ?? Text(title),
        subtitle: description == null ? null : Text(description),
        trailing: dropdown,
      );
    }
    return ListTile(
      title: titleWidget ?? Text(title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          dropdown,
          if (description != null) ...[
            const SizedBox(height: 8),
            Text(description),
          ],
        ],
      ),
    );
  }
}

/// The one confirmation dialog. Cancel is quiet, the confirming action is a
/// filled pill; [destructive] paints it in the error color. The confirm label
/// is a short verb ("Exit", "Log out"), never a restatement of the title.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final scheme = Theme.of(context).colorScheme;
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Text(message),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n(context).commonCancel),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// One choice in a [showRadioPicker] dialog: a value, its label, and an
/// optional quieter detail line under the label.
class PickerOption<T> {
  const PickerOption(this.value, this.label, {this.detail});

  final T value;
  final String label;
  final String? detail;
}

/// The one single-choice picker dialog: real radio rows, current value
/// checked, tap selects and closes. Returns null when dismissed.
Future<T?> showRadioPicker<T>(
  BuildContext context, {
  required String title,
  required List<PickerOption<T>> options,
  T? selected,
}) => showDialog<T>(
  context: context,
  builder: (context) => SimpleDialog(
    title: Text(title),
    contentPadding: const EdgeInsets.fromLTRB(0, 12, 0, 16),
    children: [
      RadioGroup<T>(
        groupValue: selected,
        onChanged: (v) => Navigator.of(context).pop(v),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final option in options)
              RadioListTile<T>(
                value: option.value,
                title: Text(option.label),
                subtitle: option.detail == null ? null : Text(option.detail!),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              ),
          ],
        ),
      ),
    ],
  ),
);

/// Snapshot of the active profile and the other selectable profiles shown
/// inside [KsEyebrow]'s connected shade.
class KsEyebrowProfileSummary {
  const KsEyebrowProfileSummary({
    required this.activeName,
    required this.activeAvatar,
    required this.otherAvatars,
  });

  final String activeName;
  final Widget Function(BuildContext context, double size) activeAvatar;
  final List<Widget Function(BuildContext context, double size)> otherAvatars;
}

/// Supplies active user state and profile switching to [KsEyebrow] across
/// full-screen views without coupling [kit.dart] to [AppContainer].
class KsEyebrowProfileScope extends InheritedWidget {
  const KsEyebrowProfileScope({
    super.key,
    required this.changes,
    required this.canSwitch,
    required this.activeUserId,
    required this.summary,
    required this.onOpenSwitcher,
    this.onTouch,
    required super.child,
  });

  final Listenable changes;
  final bool Function() canSwitch;
  final String Function() activeUserId;
  final KsEyebrowProfileSummary Function(BuildContext context) summary;
  final void Function(BuildContext context) onOpenSwitcher;
  final VoidCallback? onTouch;

  static KsEyebrowProfileScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KsEyebrowProfileScope>();

  @override
  bool updateShouldNotify(KsEyebrowProfileScope old) =>
      changes != old.changes || canSwitch != old.canSwitch;
}

/// The mark and a screen's name in small caps, top left of a full screen
/// overlay (the app launcher, the intercom), with an optional word after a
/// dot (the intercom's talk mode). The caps sit a touch below the mark's
/// center line so they read level with the house.
///
/// When [KsEyebrowProfileScope] reports that profile switching is available
/// (and [allowProfileSwitch] is true with no [trail]), a down chevron sits
/// beside the label and tapping unfolds a connected card revealing the active
/// user and a Switch user action.
class KsEyebrow extends StatefulWidget {
  const KsEyebrow({
    super.key,
    required this.label,
    this.trail,
    this.compact = false,
    this.scale = 1,
    this.color,
    this.allowProfileSwitch = true,
  });

  final String label;
  final String? trail;
  final bool compact;

  /// The text color where the theme's would not read, over video.
  final Color? color;

  /// Grows the mark and the caps together, for a screen with a text scale
  /// of its own.
  final double scale;

  /// Whether this eyebrow may offer the profile switcher chevron when
  /// multiple users are available. Disabled on the profile switcher itself,
  /// screensavers and active intercom calls.
  final bool allowProfileSwitch;

  @override
  State<KsEyebrow> createState() => _KsEyebrowState();
}

class _KsEyebrowState extends State<KsEyebrow>
    with SingleTickerProviderStateMixin {
  final _anchorKey = GlobalKey();
  AnimationController? _controller;
  OverlayEntry? _entry;
  Timer? _autoClose;
  KsEyebrowProfileScope? _scope;
  String? _openedUserId;
  bool _closing = false;

  static const _autoCloseDelay = Duration(seconds: 6);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = KsEyebrowProfileScope.maybeOf(context);
    if (!identical(next, _scope)) {
      _scope?.changes.removeListener(_onScopeChanged);
      _scope = next;
      _scope?.changes.addListener(_onScopeChanged);
    }
  }

  @override
  void didUpdateWidget(KsEyebrow old) {
    super.didUpdateWidget(old);
    if (_entry != null && (!widget.allowProfileSwitch || widget.trail != null)) {
      _removeEntry();
    } else {
      _entry?.markNeedsBuild();
    }
  }

  @override
  void deactivate() {
    _removeEntry();
    super.deactivate();
  }

  @override
  void dispose() {
    _removeEntry();
    _scope?.changes.removeListener(_onScopeChanged);
    _controller?.dispose();
    super.dispose();
  }

  bool get _interactive {
    if (!widget.allowProfileSwitch || widget.trail != null) return false;
    final scope = _scope;
    return scope != null && scope.canSwitch();
  }

  void _onScopeChanged() {
    if (!mounted) return;
    if (_entry != null) {
      final scope = _scope;
      if (scope == null ||
          !scope.canSwitch() ||
          (_openedUserId != null && scope.activeUserId() != _openedUserId)) {
        _removeEntry();
      } else {
        _entry?.markNeedsBuild();
      }
    }
    setState(() {});
  }

  void _armAutoClose() {
    _autoClose?.cancel();
    _autoClose = Timer(_autoCloseDelay, () {
      if (mounted && _entry != null) _collapse();
    });
  }

  void _openShade() {
    final scope = _scope;
    if (scope == null || !scope.canSwitch()) return;
    scope.onTouch?.call();
    if (_entry != null) {
      _collapse();
      return;
    }
    final anchorBox =
        _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final overlayBox = overlay?.context.findRenderObject() as RenderBox?;
    if (anchorBox == null ||
        !anchorBox.hasSize ||
        overlay == null ||
        overlayBox == null ||
        !overlayBox.hasSize) {
      return;
    }
    final origin = anchorBox.localToGlobal(Offset.zero, ancestor: overlayBox);
    final rightEdge = anchorBox.localToGlobal(
      Offset(anchorBox.size.width, 0),
      ancestor: overlayBox,
    );
    final fittedScale = anchorBox.size.width > 0
        ? (rightEdge.dx - origin.dx) / anchorBox.size.width
        : 1.0;
    final effectiveScale = widget.scale * (fittedScale > 0 ? fittedScale : 1.0);
    final overlaySize = overlayBox.size;

    final cardLeft = math.max(4.0, origin.dx - 12.0);
    final cardTop = math.max(4.0, origin.dy - 10.0);
    final headerPadLeft = math.max(8.0, origin.dx - cardLeft - 1.0);
    final headerPadTop = math.max(7.0, origin.dy - cardTop - 1.0);
    final maxCardWidth = math.max(
      220.0,
      math.min(328.0, overlaySize.width - cardLeft - 12.0),
    );
    final minCardWidth = math.min(
      maxCardWidth,
      widget.compact ? 252.0 : 272.0,
    );

    final controller = _controller ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 165),
      reverseDuration: const Duration(milliseconds: 125),
    );
    _closing = false;
    _openedUserId = scope.activeUserId();
    final capturedTheme = Theme.of(context);
    final entry = OverlayEntry(
      builder: (overlayContext) => Theme(
        data: capturedTheme,
        child: ListenableBuilder(
          listenable: scope.changes,
          builder: (overlayInnerContext, _) => _KsEyebrowShadeOverlay(
            controller: controller,
            label: widget.label,
            compact: widget.compact,
            scale: effectiveScale,
            color: widget.color,
            cardLeft: cardLeft,
            cardTop: cardTop,
            headerPadLeft: headerPadLeft,
            headerPadTop: headerPadTop,
            minCardWidth: minCardWidth,
            maxCardWidth: maxCardWidth,
            scope: scope,
            onCollapse: _collapse,
            onOpenSwitcher: () {
              scope.onTouch?.call();
              final targetCtx = mounted ? context : overlayInnerContext;
              _removeEntry();
              if (mounted) setState(() {});
              scope.onOpenSwitcher(targetCtx);
            },
          ),
        ),
      ),
    );
    _entry = entry;
    overlay.insert(entry);
    setState(() {});
    controller.forward(from: 0);
    _armAutoClose();
  }

  Future<void> _collapse() async {
    if (_entry == null || _closing) return;
    _closing = true;
    _autoClose?.cancel();
    _autoClose = null;
    try {
      await _controller?.reverse();
    } catch (_) {
      // Disposed mid-animation.
    }
    _removeEntry();
    if (mounted) setState(() {});
  }

  void _removeEntry() {
    _autoClose?.cancel();
    _autoClose = null;
    _closing = false;
    _openedUserId = null;
    _entry?.remove();
    _entry = null;
  }

  Widget _buildEyebrowRow(
    BuildContext context, {
    required bool showChevron,
    bool highlighted = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final scale = widget.scale;
    final baseColor =
        widget.color ??
        (highlighted ? scheme.onSurface : scheme.onSurfaceVariant);
    final style = TextStyle(
      fontSize: 12.5 * scale,
      fontWeight: FontWeight.w600,
      letterSpacing: .8 * scale,
      color: baseColor,
    );
    final size = (widget.compact ? 24.0 : 28.0) * scale;
    return Row(
      key: _anchorKey,
      mainAxisSize: MainAxisSize.min,
      children: [
        SvgPicture.asset('assets/branding/mark.svg', width: size, height: size),
        SizedBox(width: 10 * scale),
        Flexible(
          child: Padding(
            padding: EdgeInsets.only(top: 3 * scale),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    widget.label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
                if (widget.trail != null) ...[
                  Text('  ·  ', style: style.copyWith(color: scheme.outline)),
                  Flexible(
                    child: Text(
                      widget.trail!.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
                ],
                if (showChevron) ...[
                  SizedBox(width: 4 * scale),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: (widget.compact ? 19.0 : 21.0) * scale,
                    color: baseColor,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final canSwitch = _interactive;
    final row = _buildEyebrowRow(context, showChevron: canSwitch);
    if (!canSwitch) return row;
    final open = _entry != null;
    return Semantics(
      button: true,
      expanded: open,
      label: '${widget.label}, ${l10n(context).usersSwitchUser}',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: const ValueKey('ks-eyebrow-switcher'),
          behavior: HitTestBehavior.opaque,
          onTap: _openShade,
          child: Padding(
            // Extends the touch target slightly around the mark and chevron
            // without shifting the visual position of the eyebrow.
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Visibility(
              visible: !open,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: row,
            ),
          ),
        ),
      ),
    );
  }
}

class _KsEyebrowShadeOverlay extends StatelessWidget {
  const _KsEyebrowShadeOverlay({
    required this.controller,
    required this.label,
    required this.compact,
    required this.scale,
    required this.color,
    required this.cardLeft,
    required this.cardTop,
    required this.headerPadLeft,
    required this.headerPadTop,
    required this.minCardWidth,
    required this.maxCardWidth,
    required this.scope,
    required this.onCollapse,
    required this.onOpenSwitcher,
  });

  final AnimationController controller;
  final String label;
  final bool compact;
  final double scale;
  final Color? color;
  final double cardLeft;
  final double cardTop;
  final double headerPadLeft;
  final double headerPadTop;
  final double minCardWidth;
  final double maxCardWidth;
  final KsEyebrowProfileScope scope;
  final VoidCallback onCollapse;
  final VoidCallback onOpenSwitcher;

  static const _activeDotColor = Color(0xFF3FBF5F);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final cardFill = dark
        ? scheme.surfaceContainerHigh
        : scheme.surfaceContainerLowest;
    final clusterFill = dark
        ? scheme.surfaceContainerHighest
        : scheme.surfaceContainer;
    final markSize = (compact ? 24.0 : 28.0) * scale;
    final avatarSize = compact ? 36.0 : 40.0;
    final miniSize = compact ? 24.0 : 26.0;
    final nameSize = compact ? 15.5 : 16.5;
    final info = scope.summary(context);
    final curved = CurvedAnimation(
      parent: controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          key: const ValueKey('ks-eyebrow-shade-scrim'),
          behavior: HitTestBehavior.translucent,
          onTap: onCollapse,
          child: const SizedBox.expand(),
        ),
        Positioned(
          left: cardLeft,
          top: cardTop,
          child: AnimatedBuilder(
            animation: curved,
            builder: (context, _) {
              final t = curved.value;
              final labelColor = Color.lerp(
                color ?? scheme.onSurfaceVariant,
                scheme.onSurface,
                t,
              )!;
              final headerStyle = TextStyle(
                fontSize: 12.5 * scale,
                fontWeight: FontWeight.w600,
                letterSpacing: .8 * scale,
                color: labelColor,
              );
              return ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: minCardWidth,
                  maxWidth: maxCardWidth,
                ),
                child: IntrinsicWidth(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: cardFill.withValues(alpha: 0.55 + 0.45 * t),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: t),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: (dark ? 0.45 : 0.16) * t,
                          ),
                          blurRadius: 28,
                          offset: Offset(0, 12 * t),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Material(
                        type: MaterialType.transparency,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            InkWell(
                              key: const ValueKey('ks-eyebrow-shade-header'),
                              onTap: onCollapse,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  headerPadLeft,
                                  headerPadTop,
                                  14,
                                  10,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Flexible(
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          SvgPicture.asset(
                                            'assets/branding/mark.svg',
                                            width: markSize,
                                            height: markSize,
                                          ),
                                          SizedBox(width: 10 * scale),
                                          Flexible(
                                            child: Padding(
                                              padding: EdgeInsets.only(
                                                top: 3 * scale,
                                              ),
                                              child: Text(
                                                label.toUpperCase(),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: headerStyle,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Padding(
                                      padding: EdgeInsets.only(top: 2 * scale),
                                      child: Transform.rotate(
                                        angle: math.pi * t,
                                        child: Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          size:
                                              (compact ? 19.0 : 21.0) * scale,
                                          color: labelColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            ClipRect(
                              child: Align(
                                alignment: Alignment.topCenter,
                                heightFactor: t,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Divider(
                                      height: 1,
                                      thickness: 1,
                                      color: scheme.outlineVariant,
                                    ),
                                    InkWell(
                                      key: const ValueKey(
                                        'ks-eyebrow-open-switcher',
                                      ),
                                      onTap: onOpenSwitcher,
                                      child: Padding(
                                        padding: EdgeInsets.fromLTRB(
                                          headerPadLeft,
                                          11,
                                          12,
                                          12,
                                        ),
                                        child: Row(
                                          children: [
                                            SizedBox(
                                              width: avatarSize,
                                              height: avatarSize,
                                              child: Stack(
                                                clipBehavior: Clip.none,
                                                children: [
                                                  info.activeAvatar(
                                                    context,
                                                    avatarSize,
                                                  ),
                                                  Positioned(
                                                    right: -1,
                                                    bottom: -1,
                                                    child: Container(
                                                      width: 12,
                                                      height: 12,
                                                      decoration: BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        color: _activeDotColor,
                                                        border: Border.all(
                                                          color: cardFill,
                                                          width: 2,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Text(
                                                info.activeName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: nameSize,
                                                  fontWeight: FontWeight.w600,
                                                  color: scheme.onSurface,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 14),
                                            _KsOtherProfilesCluster(
                                              others: info.otherAvatars,
                                              miniSize: miniSize,
                                              fill: clusterFill,
                                              border: scheme.outlineVariant,
                                              ink: scheme.onSurfaceVariant,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _KsOtherProfilesCluster extends StatelessWidget {
  const _KsOtherProfilesCluster({
    required this.others,
    required this.miniSize,
    required this.fill,
    required this.border,
    required this.ink,
  });

  final List<Widget Function(BuildContext context, double size)> others;
  final double miniSize;
  final Color fill;
  final Color border;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final extra = others.length > 3 ? others.length - 2 : 0;
    final shownCount = extra > 0 ? 2 : math.min(3, others.length);
    final totalDiscs = shownCount + (extra > 0 ? 1 : 0);
    final ringSize = miniSize + 4;
    final step = miniSize - 6;
    final stackWidth = totalDiscs <= 0
        ? 0.0
        : ringSize + step * (totalDiscs - 1);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(5, 4, 6, 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (totalDiscs > 0) ...[
              SizedBox(
                width: stackWidth,
                height: ringSize,
                child: Stack(
                  children: [
                    for (var i = 0; i < shownCount; i++)
                      Positioned(
                        left: i * step,
                        top: 0,
                        child: Container(
                          width: ringSize,
                          height: ringSize,
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: fill,
                            shape: BoxShape.circle,
                          ),
                          child: others[i](context, miniSize),
                        ),
                      ),
                    if (extra > 0)
                      Positioned(
                        left: shownCount * step,
                        top: 0,
                        child: Container(
                          width: ringSize,
                          height: ringSize,
                          padding: const EdgeInsets.all(2),
                          decoration: BoxDecoration(
                            color: fill,
                            shape: BoxShape.circle,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: border,
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Text(
                                '+$extra',
                                style: TextStyle(
                                  fontSize: miniSize * 0.42,
                                  fontWeight: FontWeight.w700,
                                  color: Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 2),
            ],
            Icon(Icons.chevron_right_rounded, size: 18, color: ink),
          ],
        ),
      ),
    );
  }
}
