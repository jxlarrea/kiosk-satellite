import 'dart:async';

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'more_info.dart';

/// Home Assistant's cover features, by their `supported_features` bits.
const _open = 1, _close = 2, _setPosition = 4, _stop = 8;
const _setTilt = 128;

/// The controls a Cover card shows, as mushroom-cover-card's
/// `show_buttons_control`, `show_position_control` and
/// `show_tilt_position_control`, kept to what the cover supports.
List<String> coverControls(DashboardCard card, EntityState? s) {
  final features = s?.supportedFeatures;
  bool has(int bit) => features == null || features & bit != 0;
  return [
    if (card.config['show_buttons_control'] == true &&
        (has(_open) || has(_close) || has(_stop)))
      'buttons',
    if (card.config['show_position_control'] == true && has(_setPosition))
      'position',
    if (card.config['show_tilt_position_control'] == true && has(_setTilt))
      'tilt',
  ];
}

/// The height of a Cover card sized to its content: its icon, name and
/// state, and a row of controls when it shows any, as mushroom-cover-card
/// stands. Its icon beside its name is a row of the grid, as a tile's, so
/// the disc stands as far from the card's top as from its side.
double coverHeight(DashboardCard card, DashboardMetrics m) {
  final vertical = card.config['layout'] == 'vertical';
  final info = card.config['secondary_info'] != 'none';
  final controls =
      card.config['show_buttons_control'] == true ||
      card.config['show_position_control'] == true ||
      card.config['show_tilt_position_control'] == true;
  if (!vertical) {
    return m.rowHeight + (controls ? m.featureHeight + m.inset : 0);
  }
  final head = m.disc + m.gap + m.name * 1.35 + (info ? m.state * 1.4 : 0);
  return 2 * m.inset + head + (controls ? m.gap + m.featureHeight : 0);
}

/// The ways a Cover card's `opens` says its cover opens, which Home
/// Assistant does not tell: to one side (`left`, the default, as Home
/// Assistant's more info draws a cover, or `right`), to `both` sides as a
/// pair of curtains, `up` as a blind or `down`.
const coverOpenings = ['left', 'right', 'both', 'up', 'down'];

/// How a cover opens, by a card's `opens`: to the left unless set.
String coverOpens(Object? setting) =>
    coverOpenings.contains(setting) ? setting as String : 'left';

/// The icon of a cover's Open button: sideways for a cover the card's
/// `opens` says opens to a side or both, up or down for one that opens up
/// or down, or Home Assistant's by its device class while that is not set,
/// sideways for those that slide apart.
String coverOpenIcon(EntityState? s, [Object? opens]) => switch (opens) {
  'left' || 'right' || 'both' => 'mdi:arrow-expand-horizontal',
  'up' => 'mdi:arrow-up',
  'down' => 'mdi:arrow-down',
  _ => switch (s?.attributes['device_class']) {
    'awning' || 'curtain' || 'door' || 'gate' => 'mdi:arrow-expand-horizontal',
    _ => 'mdi:arrow-up',
  },
};

/// The icon of a cover's Close button, as [coverOpenIcon]'s.
String coverCloseIcon(EntityState? s, [Object? opens]) => switch (opens) {
  'left' || 'right' || 'both' => 'mdi:arrow-collapse-horizontal',
  'up' => 'mdi:arrow-down',
  'down' => 'mdi:arrow-up',
  _ => switch (s?.attributes['device_class']) {
    'awning' ||
    'curtain' ||
    'door' ||
    'gate' => 'mdi:arrow-collapse-horizontal',
    _ => 'mdi:arrow-down',
  },
};

/// [action] with the card's `opens` for the more info dialog it may open,
/// so the dialog draws the cover the way the card says it opens.
Map<String, Object?>? withCoverOpens(
  Map<String, Object?>? action,
  Object? opens,
) => const {'more-info', 'history'}.contains(action?['action']) && opens != null
    ? {...?action, 'cover_opens': opens}
    : action;

/// A Cover card, as mushroom-cover-card: the cover's icon in a disc tinted
/// by its state, its name and its state or when it last changed (or
/// nothing), and its controls: open, stop and close buttons as the cover
/// supports them, each off while it cannot act, a position slider and a
/// tilt slider, one at a time with a button to pass to the next. `layout`
/// vertical stacks the icon over the name.
class CoverCard extends StatefulWidget {
  const CoverCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<CoverCard> createState() => _CoverCardState();
}

class _CoverCardState extends State<CoverCard> {
  /// The control on show, when the card shows several.
  int _mode = 0;

  DashboardCard get card => widget.card;
  CardScope get scope => widget.scope;

  void _call(String service, [Map<String, Object?>? data]) {
    final id = card.entity;
    if (id == null) return;
    unawaited(
      scope.run({
        'action': 'perform-action',
        'perform_action': 'cover.$service',
        'target': {'entity_id': id},
        'data': ?data,
        // Open and Close ask first when the card says so.
        'confirmation': ?coverConfirmation(
          card.config['confirmation'],
          service,
        ),
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = card.entity;
    final store = scope.manager.entities;
    return ValueListenableBuilder<EntityState?>(
      valueListenable: id == null
          ? ValueNotifier<EntityState?>(null)
          : store.watch(id),
      builder: (context, s, _) => _build(context, s),
    );
  }

  Widget _build(BuildContext context, EntityState? s) {
    final m = scope.metrics, t = scope.theme;
    final id = card.entity;
    final color = t.namedColor(card.config['color']) ?? t.domainColor(s);
    final active = entityIsActive(s);
    final vertical = card.config['layout'] == 'vertical';
    final controls = coverControls(card, s);
    final mode = controls.isEmpty ? null : controls[_mode % controls.length];
    final disc = CardDisc(
      scope: scope,
      icon: card.icon ?? s?.icon ?? domainIcon(s, fallbackDomain: 'cover'),
      color: color,
      // A color rule's color shows whatever the state.
      active: active || card.holdsColor,
    );
    final name = Text(
      card.name ?? scope.nameOf(s) ?? id ?? '',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: vertical ? TextAlign.center : TextAlign.start,
      style: scope.titleText,
    );
    final Widget? info = switch (card.config['secondary_info']) {
      'none' => null,
      'last-changed' => ChangedAgoBuilder(
        since: s?.lastChanged,
        preview: scope.preview,
        builder: (context, ago) => Text(
          ago,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: vertical ? TextAlign.center : TextAlign.start,
          style: scope.secondaryText,
        ),
      ),
      _ => Text(
        stateText(scope, s),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: vertical ? TextAlign.center : TextAlign.start,
        style: scope.secondaryText,
      ),
    };
    final head = vertical
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              disc,
              SizedBox(height: m.gap),
              name,
              ?info,
            ],
          )
        : Row(
            children: [
              disc,
              SizedBox(width: m.inset),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [name, ?info],
                ),
              ),
            ],
          );
    return CardShell(
      scope: scope,
      child: Opacity(
        opacity: s == null || s.unavailable ? .5 : 1,
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            children: [
              // The ink under the whole card, as a tile's: the controls sit
              // above it and take their own taps.
              Positioned.fill(
                child: InkWell(
                  onTap: runCardAction(
                    scope,
                    withCoverOpens(tapAction(card, id), card.config['opens']),
                    id,
                  ),
                  onLongPress: runCardAction(
                    scope,
                    withCoverOpens(holdAction(card, id), card.config['opens']),
                    id,
                  ),
                ),
              ),
              Padding(
                // Beside its name the disc is centered in a row of the
                // grid, which already leaves the card's inset over and
                // under it.
                padding: vertical
                    ? EdgeInsets.all(m.inset)
                    : EdgeInsets.fromLTRB(
                        m.inset,
                        0,
                        m.inset,
                        mode == null ? 0 : m.inset,
                      ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IgnorePointer(
                      child: vertical
                          ? head
                          : ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: m.rowHeight,
                              ),
                              child: head,
                            ),
                    ),
                    if (mode != null) ...[
                      if (vertical) SizedBox(height: m.gap),
                      SizedBox(
                        height: m.featureHeight,
                        child: Row(
                          children: [
                            Expanded(child: _control(mode, s, color)),
                            // Several controls take turns, as in Mushroom.
                            if (controls.length > 1) ...[
                              SizedBox(width: m.gap),
                              _ModeButton(
                                scope: scope,
                                icon: switch (controls[(_mode + 1) %
                                    controls.length]) {
                                  'position' => 'mdi:arrow-up-down',
                                  'tilt' => 'mdi:rotate-right',
                                  _ => 'mdi:gesture-tap-button',
                                },
                                onTap: () => setState(() => _mode++),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _control(String mode, EntityState? s, Color color) {
    final position = switch (s?.attributes['current_position']) {
      final num n => n.toDouble(),
      _ => null,
    };
    final tilt = switch (s?.attributes['current_tilt_position']) {
      final num n => n.toDouble(),
      _ => null,
    };
    switch (mode) {
      case 'position':
        // An inverted slider fills as the cover closes, so the fill is
        // the part of the window it covers. The position sent and read
        // out stays the cover's own.
        final invert = card.config['invert_position'] == true;
        double flip(double v) => invert ? 1 - v : v;
        return FeatureSlider(
          scope: scope,
          value: flip(
            ((position ?? (s?.state == 'open' ? 100 : 0)) / 100).clamp(0, 1),
          ),
          color: color,
          describe: invert ? (v) => '${(flip(v) * 100).round()}%' : null,
          onSet: (v) => _call('set_cover_position', {
            'position': (flip(v) * 100).round(),
          }),
        );
      case 'tilt':
        return FeatureSlider(
          scope: scope,
          value: ((tilt ?? 0) / 100).clamp(0, 1),
          color: color,
          onSet: (v) => _call('set_cover_tilt_position', {
            'tilt_position': (v * 100).round(),
          }),
        );
    }
    final features = s?.supportedFeatures;
    bool has(int bit) => features == null || features & bit != 0;
    final state = s?.state;
    // A button does nothing while its work is done or under way.
    final fullyOpen = position != null ? position >= 100 : state == 'open';
    final fullyClosed = position != null ? position <= 0 : state == 'closed';
    return Row(
      spacing: featureButtonGap,
      children: [
        if (has(_open))
          _CoverButton(
            scope: scope,
            icon: coverOpenIcon(s, card.config['opens']),
            onTap: fullyOpen || state == 'opening'
                ? null
                : () => _call('open_cover'),
          ),
        if (has(_stop))
          _CoverButton(
            scope: scope,
            icon: 'mdi:stop',
            onTap: () => _call('stop_cover'),
          ),
        if (has(_close))
          _CoverButton(
            scope: scope,
            icon: coverCloseIcon(s, card.config['opens']),
            onTap: fullyClosed || state == 'closing'
                ? null
                : () => _call('close_cover'),
          ),
      ],
    );
  }
}

/// One of a Cover card's buttons, in the theme's control look, faded while
/// it cannot act.
class _CoverButton extends StatelessWidget {
  const _CoverButton({
    required this.scope,
    required this.icon,
    required this.onTap,
  });

  final CardScope scope;
  final String icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ctl = scope.theme.controls;
    final size = Size.square(scope.metrics.featureHeight);
    return Expanded(
      child: LiftedControl(
        theme: scope.theme,
        corners: ctl.corners(size),
        child: Material(
          color: ctl.fill,

          shape: ctl.shape(size),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: scope.tapped(onTap),
            child: Center(
              child: MdiIcon(
                name: icon,
                size: 22,
                color: onTap == null
                    ? ctl.mutedIcon.withValues(alpha: .45)
                    : ctl.icon,
                fallback: Icons.circle_outlined,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The button that passes a Cover card to its next control.
class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.scope,
    required this.icon,
    required this.onTap,
  });

  final CardScope scope;
  final String icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ctl = scope.theme.controls;
    final size = Size.square(scope.metrics.featureHeight);
    return SizedBox.fromSize(
      size: size,
      child: LiftedControl(
        theme: scope.theme,
        corners: ctl.corners(size),
        child: Material(
          color: ctl.fill,

          shape: ctl.shape(size),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: scope.tapped(onTap),
            child: Center(
              child: MdiIcon(
                name: icon,
                size: 20,
                color: ctl.icon,
                fallback: Icons.tune,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
