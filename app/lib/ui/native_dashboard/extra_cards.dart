import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/locale_dates.dart';
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart' show measuredCardHeights;
import 'dashboard_theme.dart';
import 'holder_cards.dart' show VisibilityGate;
import 'settings_schema.dart';
import 'card_picture.dart';
import 'template_cards.dart' show reportCardHeight;
import 'wood_material.dart';

/// Home Assistant's Glance, Picture and entity badge cards.

/// How many entities a Glance card shows on a line at [width]: its
/// `columns`, else as many as it has up to five, and never more than fit
/// at [glanceItemWidth] each, so a narrow card takes more lines instead of
/// cutting every name short.
int glanceColumns(DashboardCard card, double width, DashboardMetrics m) {
  final asked = switch (card.config['columns']) {
    final int n when n >= 1 && n <= 8 => n,
    _ => card.entityRows.length.clamp(1, 5),
  };
  final room = ((width - 2 * glanceEdge(m)) / glanceItemWidth(m)).floor();
  return math.max(1, math.min(asked, room));
}

/// The narrowest a Glance entity gets: room for a short name, and for its
/// icon at the most its card's own Icon scale makes it.
double glanceItemWidth(DashboardMetrics m) => m.rowHeight * 2.2;

/// A Glance card's height at [width]: its title and a line of entities for
/// every [glanceColumns] of them.
double glanceHeight(DashboardCard card, double width, DashboardMetrics m) {
  final title = card.config['title'];
  final lines = (card.entityRows.length / glanceColumns(card, width, m))
      .ceil()
      .clamp(1, 40);
  return (title is String && title.trim().isNotEmpty ? m.rowHeight * .7 : 0) +
      lines * glanceItemHeight(card, m) +
      2 * glanceEdge(m);
}

/// The room a Glance card keeps around its entities: with what each
/// keeps around its own words, they stand as far from the card's edge as
/// the words of any card.
double glanceEdge(DashboardMetrics m) => m.pad - _glanceAround / 2;

/// The room a Glance entity has over and under what it shows, half of it
/// each.
const _glanceAround = 14.0;

/// A line of Glance text: the secondary size at its line height.
double _glanceLine(DashboardMetrics m) => (m.state * 1.3).ceilToDouble();

/// The room between a Glance entity's name and what is under it, more
/// than between its icon and state, which belong together.
const _glanceNameGap = 12.0;
const _glanceGap = 6.0;

/// A Glance entity's icon, at the card's own Icon scale.
double glanceIconSize(DashboardMetrics m) => 24 * m.iconScale;

/// One entity of a Glance card, as tall as what it shows.
double glanceItemHeight(DashboardCard card, DashboardMetrics m) {
  final name = card.config['show_name'] != false;
  final parts = [
    if (name) _glanceLine(m),
    if (card.config['show_icon'] != false) glanceIconSize(m),
    if (card.config['show_state'] != false) _glanceLine(m),
  ];
  final gaps = math.max(0, parts.length - 1);
  return parts.fold(0.0, (a, b) => a + b) +
      (name && gaps > 0
          ? _glanceNameGap + (gaps - 1) * _glanceGap
          : gaps * _glanceGap) +
      _glanceAround;
}

/// The icon color of an entity row of an Entities, Glance or Badges
/// [card]: the row's own color while the entity is on, else the state's.
/// While it is off the icon is muted, unless the card's
/// `color_when_off` keeps the row's own color then too. An entity that is
/// neither on nor off, such as a sensor, shows the row's own color
/// whatever it reads ([entityTurnsOnAndOff]). A lock and a
/// battery are never muted: they wear their state's color off as well
/// (see [wearsStateColor]). [ruled] is the color the card's color rules
/// give the row, which shows whatever the state.
///
/// Either color can name one of the skin's, as [DashboardTheme.skinColor]
/// reads them. `disabled` is the muted color a row's icon has while its
/// entity is off, so a row a rule turns off looks like the off rows
/// around it.
Color rowIconColor(
  DashboardTheme t,
  Map<String, Object?> card,
  Map<String, Object?> row,
  EntityState? s, {
  String? ruled,
}) {
  Color? named(Object? name) =>
      name == 'disabled' ? t.muted : t.skinColor(name) ?? settingColor(name);
  final held = named(ruled);
  if (held != null) return held;
  final own = named(row['color']);
  if (entityIsActive(s)) return own ?? t.domainColor(s);
  if (own != null && card['color_when_off'] == true) return own;
  // A sensor has no off for its color to wait out.
  if (own != null && s != null && !s.unavailable && !entityTurnsOnAndOff(s)) {
    return own;
  }
  // A locked lock and a battery wear their state's color, on or not.
  return wearsStateColor(s) ? t.domainColor(s) : t.muted;
}

/// Several entities at a glance, as Home Assistant's Glance card: a grid
/// of each one's name, icon and state, a tap on one opening its more info
/// dialog.
class GlanceCard extends StatelessWidget {
  const GlanceCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final m = scope.metrics;
    final title = card.config['title'];
    final rows = card.entityRows;
    final names = card.config['show_name'] != false;
    final icons = card.config['show_icon'] != false;
    final states = card.config['show_state'] != false;
    final item = glanceItemHeight(card, m);
    return CardShell(
      scope: scope,
      child: LayoutBuilder(
        builder: (context, box) {
          final columns = glanceColumns(card, box.maxWidth, m);
          return Padding(
            padding: EdgeInsets.all(glanceEdge(m)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (title is String && title.trim().isNotEmpty)
                  SizedBox(
                    height: m.rowHeight * .7,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: _glanceAround / 2),
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: scope.titleText,
                        ),
                      ),
                    ),
                  ),
                for (var line = 0; line * columns < rows.length; line++)
                  SizedBox(
                    height: item,
                    child: Row(
                      children: [
                        for (
                          var i = line * columns;
                          i < (line + 1) * columns;
                          i++
                        )
                          Expanded(
                            child: i >= rows.length
                                ? const SizedBox.shrink()
                                : _GlanceItem(
                                    card: card,
                                    row: rows[i],
                                    scope: scope,
                                    names: names,
                                    icons: icons,
                                    states: states,
                                  ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _GlanceItem extends StatelessWidget {
  const _GlanceItem({
    required this.card,
    required this.row,
    required this.scope,
    required this.names,
    required this.icons,
    required this.states,
  });

  final DashboardCard card;
  final Map<String, Object?> row;
  final CardScope scope;
  final bool names;
  final bool icons;
  final bool states;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final id = row['entity'] as String;
    final size = glanceIconSize(scope.metrics);
    return ValueListenableBuilder<EntityState?>(
      valueListenable: scope.manager.entities.watch(id),
      builder: (context, s, _) {
        // What the card's color rules give this entity.
        final ruled = scope.rowColors(context, card, id);
        return Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: runCardAction(
              scope,
              row['tap_action'] is Map
                  ? (row['tap_action'] as Map).cast<String, Object?>()
                  : const {'action': 'more-info'},
              id,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final (i, part) in [
                    if (names)
                      Text(
                        textOf(row['name']) ?? scope.nameOf(s) ?? id,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: scope.secondaryText.copyWith(
                          color: t.text,
                          height: 1.3,
                        ),
                      ),
                    if (icons)
                      // A person's photo in place of the icon, as Home
                      // Assistant's glance, unless the entity has an icon
                      // of its own or a color rule gives it one.
                      FlashSlot(
                        spec: ruled.iconFlash,
                        preview: scope.preview,
                        child:
                            row['icon'] == null &&
                                ruled.icon == null &&
                                entityPictureOf(s) != null
                            ? EntityPicture(
                                scope: scope,
                                picture: entityPictureOf(s)!,
                                size: size,
                                fallback: MdiIcon(
                                  name: s?.icon ?? domainIcon(s),
                                  size: size,
                                  color: rowIconColor(
                                    scope.theme,
                                    card.config,
                                    row,
                                    s,
                                    ruled: ruled.color,
                                  ),
                                  fallback: Icons.circle_outlined,
                                ),
                              )
                            : MdiIcon(
                                name:
                                    ruled.icon ??
                                    textOf(row['icon']) ??
                                    s?.icon ??
                                    domainIcon(s),
                                size: size,
                                color: rowIconColor(
                                  scope.theme,
                                  card.config,
                                  row,
                                  s,
                                  ruled: ruled.color,
                                ),
                                fallback: Icons.circle_outlined,
                              ),
                      ),
                    if (states)
                      Text(
                        stateText(scope, s),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: scope.secondaryText.copyWith(height: 1.3),
                      ),
                  ].indexed) ...[
                    if (i > 0)
                      SizedBox(
                        height: i == 1 && names ? _glanceNameGap : _glanceGap,
                      ),
                    part,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A picture, as Home Assistant's Picture card: an image from a URL or a
/// Home Assistant path such as `/local/plan.png` (`image`), or the picture
/// of an entity (`image_entity`), filling the card, with a tap action.
/// With an `entity` it is Home Assistant's Picture entity card: a band
/// across the picture's foot has the entity's name and state, unless
/// `show_name` and `show_state` turn them off, with the date and time it
/// was last updated under them where `show_last_updated` asks for it, and
/// a tap opens its more info. A tap or a hold set to `fullscreen` opens the
/// picture over the whole screen ([showFullscreenPicture]).
class PictureCard extends StatelessWidget {
  const PictureCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final entity = textOf(card.config['image_entity']);
    Widget picture(String? src) {
      final at = scope.manager.haImage(src);
      if (at == null) {
        return Center(
          child: Icon(Icons.image_outlined, size: 40, color: t.muted),
        );
      }
      return CardPicture(
        url: at.uri.toString(),
        headers: at.headers,
        fit: switch (card.config['fit_mode']) {
          'contain' => BoxFit.contain,
          'fill' => BoxFit.fill,
          _ => BoxFit.cover,
        },
        errorBuilder: (_, _, _) => Center(
          child: Icon(Icons.broken_image_outlined, size: 40, color: t.muted),
        ),
      );
    }

    // The entity whose name and state the card shows, and the one its
    // actions are about: that one, else the one the picture is of.
    final shown = card.entity;
    final about = shown ?? entity;
    final showName = shown != null && card.config['show_name'] != false;
    final showState = shown != null && card.config['show_state'] != false;
    final showUpdated =
        shown != null && card.config['show_last_updated'] == true;
    final image = SizedBox.expand(
      child: entity == null
          ? picture(textOf(card.config['image']))
          : ValueListenableBuilder<EntityState?>(
              valueListenable: scope.manager.entities.watch(entity),
              builder: (context, s, _) => picture(
                s?.entityPicture ??
                    textOf(card.config['image']),
              ),
            ),
    );
    // The picture over the whole screen is the card's own to open: the
    // other actions are the manager's.
    VoidCallback? act(Map<String, Object?>? action) =>
        action?['action'] == 'fullscreen'
        ? scope.tapped(
            () => unawaited(
              showFullscreenPicture(
                context,
                scope,
                entity: entity,
                image: textOf(card.config['image']),
              ),
            ),
          )
        : runCardAction(scope, action, about);
    return CardShell(
      scope: scope,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: act(tapAction(card, shown)),
          onLongPress: act(holdAction(card, shown)),
          child: showName || showState || showUpdated
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    image,
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _PictureFooter(
                        card: card,
                        scope: scope,
                        entity: shown,
                        showName: showName,
                        showState: showState,
                        showUpdated: showUpdated,
                      ),
                    ),
                  ],
                )
              : image,
        ),
      ),
    );
  }
}

/// A Picture card's picture over the whole screen, on black: the picture
/// of [entity], which follows it as it changes, as a vacuum's map does
/// while it cleans, else the one at [image]. Pinch or double tap to zoom
/// and drag to pan. The button and back close it.
Future<void> showFullscreenPicture(
  BuildContext context,
  CardScope scope, {
  String? entity,
  String? image,
}) => Navigator.of(context, rootNavigator: true).push<void>(
  PageRouteBuilder<void>(
    // The picture covers the dashboard, which is not drawn under it.
    opaque: true,
    transitionDuration: const Duration(milliseconds: 180),
    reverseTransitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (route, _, _) =>
        _FullscreenPicture(scope: scope, entity: entity, image: image),
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  ),
);

class _FullscreenPicture extends StatefulWidget {
  const _FullscreenPicture({required this.scope, this.entity, this.image});

  final CardScope scope;
  final String? entity;
  final String? image;

  @override
  State<_FullscreenPicture> createState() => _FullscreenPictureState();
}

class _FullscreenPictureState extends State<_FullscreenPicture> {
  final _zoom = TransformationController();
  Offset _at = Offset.zero;

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  /// A double tap zooms in on where it landed, or back out.
  void _toggleZoom() {
    if (_zoom.value.getMaxScaleOnAxis() > 1.01) {
      _zoom.value = Matrix4.identity();
      return;
    }
    const scale = 2.5;
    _zoom.value = Matrix4.identity()
      ..translateByDouble(-_at.dx * (scale - 1), -_at.dy * (scale - 1), 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  Widget _picture(String? src) {
    final at = widget.scope.manager.haImage(src);
    const missing = Center(
      child: Icon(Icons.broken_image_outlined, size: 48, color: Colors.white54),
    );
    if (at == null) return missing;
    // At its own size, so a zoom shows what the picture has.
    return allowAnimatedImage(
      context,
      Image.network(
        at.uri.toString(),
        headers: at.headers,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => missing,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entity = widget.entity;
    return Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onDoubleTapDown: (d) => _at = d.localPosition,
            onDoubleTap: _toggleZoom,
            child: InteractiveViewer(
              transformationController: _zoom,
              minScale: 1,
              maxScale: 8,
              child: SizedBox.expand(
                child: entity == null
                    ? _picture(widget.image)
                    : ValueListenableBuilder<EntityState?>(
                        valueListenable: widget.scope.manager.entities.watch(
                          entity,
                        ),
                        builder: (context, s, _) => _picture(
                          s?.entityPicture ??
                              widget.image,
                        ),
                      ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Material(
                  color: const Color(0x99000000),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: IconButton(
                    key: const ValueKey('picture-close'),
                    tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                    icon: const Icon(Icons.close, color: Colors.white),
                    iconSize: 26,
                    padding: const EdgeInsets.all(11),
                    onPressed: widget.scope.tapped(
                      () => Navigator.of(context).maybePop(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The band across a picture's foot with its entity's name and state, as
/// Home Assistant's Picture entity card draws it: the name at the start
/// and the state at the end, or the one of them shown in the middle. When
/// the entity was last updated goes on a line of its own under them.
class _PictureFooter extends StatelessWidget {
  const _PictureFooter({
    required this.card,
    required this.scope,
    required this.entity,
    required this.showName,
    required this.showState,
    required this.showUpdated,
  });

  final DashboardCard card;
  final CardScope scope;
  final String entity;
  final bool showName;
  final bool showState;
  final bool showUpdated;

  /// The time to show for [s]. An image entity's state is the time of its
  /// picture, where its last update is only when Home Assistant renewed its
  /// access token. An unavailable entity has none: a camera that is gone
  /// still gets a new token every five minutes.
  DateTime? _updated(EntityState? s) {
    if (s == null || s.unavailable) return null;
    final at = s.domain == 'image'
        ? DateTime.tryParse(s.state)
        : scope.manager.entities.watchUpdated(entity).value;
    return at?.toLocal();
  }

  @override
  Widget build(BuildContext context) {
    final m = scope.metrics;
    final entities = scope.manager.entities;
    final states = entities.watch(entity);
    return ListenableBuilder(
      // An update that leaves the state alone only matters for its time.
      listenable: showUpdated
          ? Listenable.merge([states, entities.watchUpdated(entity)])
          : states,
      builder: (context, _) {
        final s = states.value;
        final name = card.name ?? scope.nameOf(s) ?? entity;
        final state = s == null ? '' : stateText(scope, s);
        final at = showUpdated ? _updated(s) : null;
        if (!showName && !showState && at == null) {
          return const SizedBox.shrink();
        }
        final both = showName && showState;
        final line = both
            ? Row(
                children: [
                  Expanded(child: Text(name)),
                  const SizedBox(width: 12),
                  Text(state),
                ],
              )
            : showName || showState
            ? Text(showName ? name : state, textAlign: TextAlign.center)
            : null;
        return Container(
          color: const Color(0x4D000000),
          padding: EdgeInsets.symmetric(horizontal: m.pad, vertical: 10),
          child: DefaultTextStyle.merge(
            style: TextStyle(
              fontSize: m.name,
              color: Colors.white,
              shadows: const [],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            child: at == null
                ? line!
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ?line,
                      if (line != null) const SizedBox(height: 2),
                      Text(
                        dateAndTime(
                          at,
                          h24: MediaQuery.alwaysUse24HourFormatOf(context),
                        ),
                        textAlign: both ? TextAlign.start : TextAlign.center,
                        style: TextStyle(fontSize: m.state),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

/// Which of a Badges card's badges [rows] are, for its measured height: the
/// editor shows every badge while the dashboard can hide some, and each has
/// a height of its own. 0 is all of them.
int _badgesPart(DashboardCard card, List<Map<String, Object?>> rows) {
  final all = card.entityRows;
  if (rows.length == all.length) return 0;
  return Object.hashAll([
    for (final (i, row) in all.indexed)
      if (rows.any((r) => identical(r, row))) i,
  ]);
}

/// The height of a Badges card's chips at [width]: the lines the badges
/// [shows] leaves took once drawn, and until then as many as badges of the
/// usual width need.
double badgesHeight(
  DashboardCard card,
  double width,
  DashboardMetrics m, {
  bool Function(Object? visibility)? shows,
}) {
  final rows = card.shownBadges(shows);
  final measured = measuredCardHeights.of(
    card,
    width,
    part: _badgesPart(card, rows),
  );
  if (measured != null) return measured;
  // A badge with no name and no state is a circle around its icon, and
  // many more of those fit on a line. With no background a badge is as
  // wide as its icon and its text.
  final chips = badgesShowBackground(card.config);
  final h = chips ? badgeHeight(m) : plainBadgeHeight(m);
  final gap = chips ? 8.0 : plainBadgeSpacing;
  var lines = 1;
  var used = 0.0;
  for (final row in rows) {
    final names = badgeShowsName(card.config, row);
    final states = badgeShowsState(card.config, row);
    final slot =
        (chips
            ? (names || states ? badgeWidth(m) : h)
            : badgeIconSize(m) +
                  (names && states
                      ? 180
                      : names || states
                      ? 110
                      : 0)) +
        gap;
    if (used > 0 && used + slot > width) {
      lines++;
      used = 0;
    }
    used += slot;
  }
  return lines * h + (lines - 1) * (chips ? 8 : plainBadgeRunSpacing) + 4;
}

/// A badge with no background: a line as tall as a Heading card's, less
/// the room the card keeps above and below it, so a line of badges next
/// to a heading in a horizontal stack is as tall as the heading.
double plainBadgeHeight(DashboardMetrics m) =>
    m.headingHeight - 4 + _badgeGrowth(m);
const plainBadgeSpacing = 16.0;
const plainBadgeRunSpacing = 4.0;

/// A badge's icon and the picture that can take its place, at the card's
/// own Icon scale.
double badgeIconSize(DashboardMetrics m) =>
    (m.rowHeight < 56 ? 20 : 22) * m.iconScale;
double badgePictureSize(DashboardMetrics m) =>
    (m.rowHeight < 56 ? 26 : 30) * m.iconScale;

/// What an Icon scale over 100% adds to a badge's height and width, so a
/// larger icon or picture keeps the room it had around it. A smaller one
/// leaves the badge its size.
double _badgeGrowth(DashboardMetrics m) =>
    math.max(0, m.iconScale - 1) * (m.rowHeight < 56 ? 26 : 30);

double badgeHeight(DashboardMetrics m) =>
    (m.rowHeight < 56 ? 38 : 44) + _badgeGrowth(m);
double badgeWidth(DashboardMetrics m) =>
    (m.rowHeight < 56 ? 140 : 170) + _badgeGrowth(m);

/// A row of Home Assistant's entity badges: chips with an entity's icon
/// and its state (and name when asked), wrapping onto more lines when they
/// do not fit, left, centered or right. A badge with no name and no state
/// is a circle around its icon or picture. Made for a view's header. Each
/// badge can set what it shows, its own tap and hold actions and its own
/// visibility conditions, else it takes the card's. A badge can have a
/// background color of its own too, over the card's. A tap opens more info
/// unless one of them says otherwise. The editor shows every badge. With
/// `show_background` off a badge is its icon and its text with no chip, to
/// sit next to a Heading card in a horizontal stack.
class BadgesCard extends StatelessWidget {
  const BadgesCard({
    super.key,
    required this.card,
    required this.scope,
    this.plain,
  });

  final DashboardCard card;
  final CardScope scope;

  /// The theme before the card's own background color was put on it,
  /// which a badge's own background color starts from. [scope]'s when
  /// null.
  final DashboardTheme? plain;

  @override
  Widget build(BuildContext context) {
    final manager = scope.manager;
    final editing = scope.preview || manager.editor.value != null;
    if (editing) return _chips(context, card.entityRows);
    // Badges come and go as what their conditions read changes.
    final width = MediaQuery.sizeOf(context).width;
    return VisibilityGate(
      manager: manager,
      width: width,
      enabled: true,
      watchKey: card,
      conditions: [for (final row in card.entityRows) row['visibility']],
      builder: (context, inputs) {
        final effective = inputs ?? manager.visibilityInputs(width);
        return _chips(
          context,
          card.shownBadges((v) => visibilityMet(v, effective)),
        );
      },
    );
  }

  Widget _chips(BuildContext context, List<Map<String, Object?>> rows) {
    final chips = badgesShowBackground(card.config);
    // Sized to its content, the card is as tall as the lines its badges
    // take. One with no badges keeps its place in the editor.
    final fits = card.autoHeight && rows.isNotEmpty;
    final body = Align(
      alignment: switch (card.config['alignment']) {
        'start' => Alignment.topLeft,
        'end' => Alignment.topRight,
        _ => Alignment.topCenter,
      },
      child: Padding(
        padding: EdgeInsets.only(top: 2, bottom: fits ? 2 : 0),
        child: Wrap(
          spacing: chips ? 8 : plainBadgeSpacing,
          runSpacing: chips ? 8 : plainBadgeRunSpacing,
          alignment: switch (card.config['alignment']) {
            'start' => WrapAlignment.start,
            'end' => WrapAlignment.end,
            _ => WrapAlignment.center,
          },
          children: [
            for (final row in rows)
              _Badge(
                row: row,
                card: card,
                scope: scope,
                plain: plain ?? scope.theme,
              ),
          ],
        ),
      ),
    );
    return fits
        ? reportCardHeight(card, body, part: _badgesPart(card, rows))
        : body;
  }
}

class _Badge extends StatefulWidget {
  const _Badge({
    required this.row,
    required this.card,
    required this.scope,
    required this.plain,
  });

  final Map<String, Object?> row;
  final DashboardCard card;

  /// The card's scope, and the theme before the card's own background
  /// color was put on it.
  final CardScope scope;
  final DashboardTheme plain;

  @override
  State<_Badge> createState() => _BadgeState();
}

class _BadgeState extends State<_Badge> {
  late List<Map<String, Object?>> _ownRules = colorRulesOf(
    widget.row['color_rules'],
  );
  late Listenable _watched = _buildWatched();

  Map<String, Object?> get row => widget.row;
  DashboardCard get card => widget.card;
  CardScope get scope => widget.scope;
  DashboardTheme get plain => widget.plain;

  Listenable _buildWatched() {
    final id = row['entity'] as String;
    final manager = scope.manager;
    final entityListenable = manager.entities.watch(id);
    if (_ownRules.isEmpty) return entityListenable;
    return Listenable.merge([
      entityListenable,
      // What the badge's own rules read besides its entity.
      manager.conditionChanges([
        for (final rule in _ownRules) rule['conditions'],
      ], subject: id),
    ]);
  }

  @override
  void didUpdateWidget(_Badge old) {
    super.didUpdateWidget(old);
    if (!identical(old.row, widget.row) ||
        old.scope.manager != widget.scope.manager) {
      _ownRules = colorRulesOf(widget.row['color_rules']);
      _watched = _buildWatched();
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = row['entity'] as String;
    final manager = scope.manager;
    final hasCardRules = card.colorRules.isNotEmpty;
    return ListenableBuilder(
      listenable: _watched,
      builder: (context, _) {
        final s = manager.entities[id];
        final cardsFromScope = hasCardRules
            ? scope.rowColors(context, card, id)
            : unruled;
        final RuledColors ruled;
        if (_ownRules.isEmpty) {
          ruled = cardsFromScope;
        } else {
          final mine = ruledColors(
            _ownRules,
            id,
            manager.visibilityInputs(MediaQuery.sizeOf(context).width),
          );
          final mineOwnsIconFlash =
              mine.color != null ||
              mine.iconFlash != null ||
              (cardsFromScope.color == null && mine.icon != null);
          final mineOwnsBgFlash =
              mine.background != null || mine.backgroundFlash != null;
          ruled = (
            color: mine.color ?? cardsFromScope.color,
            background: mine.background ?? cardsFromScope.background,
            icon: mine.icon ?? cardsFromScope.icon,
            iconFlash: mineOwnsIconFlash
                ? mine.iconFlash
                : cardsFromScope.iconFlash,
            backgroundFlash: mineOwnsBgFlash
                ? mine.backgroundFlash
                : cardsFromScope.backgroundFlash,
          );
        }
        return _draw(context, s, ruled);
      },
    );
  }

  Widget _draw(BuildContext context, EntityState? s, RuledColors ruled) {
    final chips = badgesShowBackground(card.config);
    final bgSpec = !chips || this.scope.preview ? null : ruled.backgroundFlash;
    if (bgSpec != null) {
      final baseFill = plain.namedColor(row['background_color']);
      final baseTheme = baseFill == null
          ? this.scope.theme
          : plain.onCard(baseFill);
      final alertColor =
          plain.namedColor(ruled.background) ?? baseFill ?? plain.primary;
      final alertTheme = plain.onCard(alertColor);
      final samePolarity = baseTheme.dark == alertTheme.dark || plain.glass;
      if (bgSpec.style == FlashStyle.blink && !samePolarity) {
        return FlashBlinkStepBuilder(
          periodMs: bgSpec.periodMs,
          preview: this.scope.preview,
          builder: (context, on) => _drawWithScope(
            s,
            ruled,
            chips: true,
            scope: this.scope.withTheme(on ? alertTheme : baseTheme),
          ),
        );
      }
      return _drawWithScope(
        s,
        ruled,
        chips: true,
        scope: this.scope.withTheme(baseTheme.overFlashingCard()),
        bgFlash: (
          spec: bgSpec,
          color: alertColor,
          alertTheme: alertTheme,
          samePolarity: samePolarity,
        ),
      );
    }
    // The badge's own background color over the card's, or the one a color
    // rule gives it, with text and an icon that read on it. With no
    // background the badge lies on the page in the theme the card was
    // given, and no background color reaches it.
    final fill = chips
        ? plain.namedColor(ruled.background ?? row['background_color'])
        : null;
    final scope = !chips
        ? this.scope.withTheme(plain)
        : fill == null
        ? this.scope
        : this.scope.withTheme(plain.onCard(fill));
    return _drawWithScope(s, ruled, chips: chips, scope: scope);
  }

  Widget _drawWithScope(
    EntityState? s,
    RuledColors ruled, {
    required bool chips,
    required CardScope scope,
    CardBackgroundFlash? bgFlash,
  }) {
    final m = scope.metrics, t = scope.theme;
    final id = row['entity'] as String;
    // The badge's own, else the card's.
    bool own(String key, bool card) =>
        row[key] is bool ? row[key] as bool : card;
    final names = badgeShowsName(card.config, row);
    final states = badgeShowsState(card.config, row);
    final icons = badgeShowsIcon(card.config, row);
    final text = names || states;
    // Show entity picture: a person's photo in place of the icon, unless
    // the badge has an icon of its own.
    final pictures = own(
      'show_entity_picture',
      card.config['show_entity_picture'] == true,
    );
    Map<String, Object?>? action(String key) =>
        switch (row[key] ?? card.config[key]) {
          final Map a => a.cast<String, Object?>(),
          _ => key == 'tap_action' ? const {'action': 'more-info'} : null,
        };
    final h = badgeHeight(m);
    final name = textOf(row['name']) ?? scope.nameOf(s) ?? id;
    final state = stateText(scope, s);
    final glyphSize = badgeIconSize(m);
    final pictureSize = badgePictureSize(m);
    final glyph = MdiIcon(
      name: ruled.icon ?? textOf(row['icon']) ?? s?.icon ?? domainIcon(s),
      size: glyphSize,
      color: rowIconColor(
        scope.theme,
        card.config,
        row,
        s,
        ruled: ruled.color,
      ),
      fallback: Icons.circle_outlined,
    );
    // A color rule's icon shows in place of the photo too.
    final picture = pictures && row['icon'] == null && ruled.icon == null
        ? entityPictureOf(s)
        : null;
    Widget iconWidget() => FlashSlot(
      spec: ruled.iconFlash,
      preview: scope.preview,
      child: picture != null
          ? EntityPicture(
              scope: scope,
              picture: picture,
              size: pictureSize,
              fallback: glyph,
            )
          : glyph,
    );
    if (!chips) {
      return _plain(
        scope,
        icon: icons ? iconWidget() : null,
        // The name and the state on one line, as Home Assistant joins
        // a heading badge's.
        name: names ? name : null,
        state: states ? state : null,
        onTap: runCardAction(scope, action('tap_action'), id),
        onLongPress: runCardAction(scope, action('hold_action'), id),
      );
    }
    // With no name and no state the chip is a circle around its icon
    // or picture.
    final around = (h - (picture != null ? pictureSize : glyphSize)) / 2;
    Widget body = Material(
      type: MaterialType.transparency,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: runCardAction(scope, action('tap_action'), id),
        onLongPress: runCardAction(scope, action('hold_action'), id),
        child: SizedBox(
          height: h,
          child: Padding(
            padding: icons && !text
                ? EdgeInsets.symmetric(horizontal: around)
                : EdgeInsets.only(
                    left: picture != null && icons ? 6 : (icons ? 12 : 16),
                    right: 16,
                  ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icons) ...[
                  iconWidget(),
                  if (text) const SizedBox(width: 8),
                ],
                if (text)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // The name over the state, or either alone.
                        if (names && states)
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: scope.secondaryText.copyWith(height: 1.15),
                          ),
                        Text(
                          states ? state : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: scope.bodyText.copyWith(
                            fontWeight: FontWeight.w600,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (bgFlash != null) {
      final radius = h / 2;
      final Widget flashLayer = t.wood
          ? ColoredBox(
              color: bgFlash.color.withValues(
                alpha:
                    bgFlash.color.a *
                    (bgFlash.samePolarity ? WoodBody.stainStrength : .38),
              ),
            )
          : t.sketch
          ? CustomPaint(
              painter: SketchFillPainter(
                color: bgFlash.samePolarity
                    ? bgFlash.color
                    : bgFlash.color.withValues(alpha: bgFlash.color.a * .58),
                paperIsLight: t.background.computeLuminance() > .4,
              ),
            )
          : DecoratedBox(
              decoration: bgFlash.samePolarity
                  ? bgFlash.alertTheme.cardDecoration(radius)
                  : BoxDecoration(
                      color: bgFlash.color.withValues(
                        alpha: bgFlash.color.a * .36,
                      ),
                      borderRadius: BorderRadius.circular(radius),
                      border: Border.all(
                        color: bgFlash.color.withValues(
                          alpha: bgFlash.color.a * .85,
                        ),
                        width: 1.5,
                      ),
                    ),
            );
      body = Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: FlashSlot(
                spec: bgFlash.spec,
                preview: scope.preview,
                pulseFloor: 0,
                blinkOff: 0,
                child: flashLayer,
              ),
            ),
          ),
          body,
        ],
      );
    }
    final chip = DecoratedBox(decoration: t.cardDecoration(h / 2), child: body);
    // On Wood a badge of a color is a small panel stained with it, as
    // a card of a color is. One with no color lies on the page.
    if (t.wood && (t.ownFill != null || bgFlash != null)) {
      return WoodBody(
        dark: !t.daylight,
        radius: BorderRadius.circular(h / 2),
        stain: t.ownFill,
        child: chip,
      );
    }
    // On Notebook the chip is an ink outline, and a color of its own
    // is marker inside it, as a card's is.
    return t.sketch
        ? CustomPaint(
            painter: t.card.a == 0
                ? null
                : SketchFillPainter(
                    color: t.card,
                    paperIsLight: t.background.computeLuminance() > .4,
                  ),
            foregroundPainter: SketchBoxPainter(color: t.cardBorder),
            child: chip,
          )
        : chip;
  }

  /// A badge with no background: its icon and its text on the page, in
  /// the muted color a Heading card's subtitle has.
  Widget _plain(
    CardScope scope, {
    required Widget? icon,
    required String? name,
    required String? state,
    required VoidCallback? onTap,
    required VoidCallback? onLongPress,
  }) {
    final m = scope.metrics;
    final style = TextStyle(
      fontSize: m.name,
      fontWeight: FontWeight.w500,
      color: scope.theme.headingColor(subtitle: true),
    );
    final text = name != null || state != null;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          height: plainBadgeHeight(m),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?icon,
                if (icon != null && text) const SizedBox(width: 6),
                // A long name is cut short and the state after it stays.
                if (text)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (name != null)
                          Flexible(
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: style,
                            ),
                          ),
                        if (state != null)
                          Text(
                            name != null ? ' · $state' : state,
                            maxLines: 1,
                            style: style,
                          ),
                      ],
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
