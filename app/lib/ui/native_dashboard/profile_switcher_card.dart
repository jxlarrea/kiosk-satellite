import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/calendar/calendar_model.dart' show parseRgb;
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/dashboard_users.dart';
import '../../managers/users/user_model.dart';
import '../profile_switcher.dart' show localizedRoleName, localizedUserName;
import '../resized_image.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart' show measuredCardHeights;
import 'dashboard_theme.dart';
import 'template_cards.dart' show reportCardHeight;

/// Content height of a [ProfileSwitcherCard] on the Native Dashboard grid:
/// one row in `compact` layout, or the measured height of its wrapped chips
/// (estimating a single row of chips until drawn).
double profileSwitcherCardHeight(
  DashboardCard card,
  double width,
  DashboardMetrics m,
) {
  if (profileSwitcherLayoutOf(card.config) != 'chips') return m.rowHeight;
  final measured = measuredCardHeights.of(card, width);
  if (measured != null) return measured;
  final k = m.rowHeight / 56;
  final showRole = profileSwitcherShowsRole(card.config);
  final chip = (showRole ? 42 * k : 38 * k).roundToDouble();
  final hasTitle = '${card.config['name'] ?? ''}'.trim().isNotEmpty;
  final head = hasTitle ? m.name * 1.3 + m.gap : 0.0;
  return 2 * m.pad + head + chip;
}

/// Native Dashboard card showing the active user (or inline selectable user
/// chips) and opening the full-screen Profile Switcher when tapped.
///
/// Follows the grid metrics, disc insets, type scale and skin rules of
/// [DashboardMetrics] and [DashboardTheme] across Default, Glass, Notebook and
/// Wood skins.
class ProfileSwitcherCard extends StatelessWidget {
  const ProfileSwitcherCard({
    super.key,
    required this.card,
    required this.scope,
  });

  final DashboardCard card;
  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final feed = scope.manager.users;
    final layout = profileSwitcherLayoutOf(card.config);
    if (feed == null) {
      final body = _buildCompactBody(
        context,
        active: KioskUser.guest,
        role: KioskRole.builtInGuest,
        feed: null,
      );
      return CardShell(scope: scope, child: body);
    }
    return ListenableBuilder(
      listenable: feed.changes,
      builder: (context, _) {
        if (layout == 'chips') {
          return CardShell(
            scope: scope,
            child: reportCardHeight(card, _buildChipsBody(context, feed)),
          );
        }
        return CardShell(
          scope: scope,
          child: _buildCompactBody(
            context,
            active: feed.activeUser,
            role: feed.activeRole,
            feed: feed,
          ),
        );
      },
    );
  }

  Widget _buildCompactBody(
    BuildContext context, {
    required KioskUser active,
    required KioskRole role,
    required DashboardUsers? feed,
  }) {
    final t = scope.theme;
    final m = scope.metrics;
    final showRole = profileSwitcherShowsRole(card.config);
    final customTitle = '${card.config['name'] ?? ''}'.trim();
    final pic = feed != null && active.personEntity.isNotEmpty
        ? feed.picture(active.personEntity)
        : null;
    final canSwitch = feed == null || feed.canSwitch;
    final canTap = !scope.preview && feed != null && canSwitch;

    // A one-row tile carries at most two lines so the 36px disc keeps its
    // 10px inset on top, bottom and start without squeezing the text.
    final secondParts = <String>[
      if (customTitle.isNotEmpty) customTitle,
      if (showRole) localizedRoleName(context, role),
    ];
    final secondLine = secondParts.join(' · ');

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(m.radius),
        onTap: canTap ? scope.tapped(() => feed.openSwitcher()) : null,
        child: Padding(
          // The disc keeps m.inset from start, top and bottom, and the
          // trailing side keeps m.pad, matching TileCard and TodoCard.
          padding: EdgeInsetsDirectional.only(start: m.inset, end: m.pad),
          child: Row(
            children: [
              _DashboardUserDisc(
                scope: scope,
                user: active,
                picture: pic,
                size: m.disc,
              ),
              SizedBox(width: m.inset),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      localizedUserName(context, active),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: scope.titleText,
                    ),
                    if (secondLine.isNotEmpty)
                      Text(
                        secondLine,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: scope.secondaryText,
                      ),
                  ],
                ),
              ),
              if (canSwitch) ...[
                SizedBox(width: m.gap),
                Icon(
                  Icons.unfold_more_rounded,
                  size: m.rowHeight < 56 ? 18 : 20,
                  color: t.muted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChipsBody(BuildContext context, DashboardUsers feed) {
    final m = scope.metrics;
    final k = m.rowHeight / 56;
    final showRole = profileSwitcherShowsRole(card.config);
    final customTitle = '${card.config['name'] ?? ''}'.trim();
    final activeId = feed.activeUser.id;
    final users = feed.selectableUsers;
    final chipHeight = (showRole ? 42 * k : 38 * k).roundToDouble();
    final discSize = chipHeight - 8;
    final radius = BorderRadius.circular(chipHeight / 2);

    return Padding(
      padding: EdgeInsets.all(m.pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (customTitle.isNotEmpty) ...[
            Text(
              customTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: scope.titleText,
            ),
            SizedBox(height: m.gap),
          ],
          Wrap(
            spacing: m.gap,
            runSpacing: m.gap,
            children: [
              for (final user in users)
                _buildChip(
                  context,
                  feed: feed,
                  user: user,
                  active: user.id == activeId,
                  showRole: showRole,
                  chipHeight: chipHeight,
                  discSize: discSize,
                  radius: radius,
                ),
            ],
          ),
          if (users.length <= 1) ...[
            SizedBox(height: m.gap),
            Text(
              l10n(context).usersCardAddHint,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: scope.secondaryText,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildChip(
    BuildContext context, {
    required DashboardUsers feed,
    required KioskUser user,
    required bool active,
    required bool showRole,
    required double chipHeight,
    required double discSize,
    required BorderRadius radius,
  }) {
    final t = scope.theme;
    final m = scope.metrics;
    final role = feed.roleOf(user);
    final locked = !active && feed.requiresPin(user);
    final pic = user.personEntity.isEmpty
        ? null
        : feed.picture(user.personEntity);
    final userName = localizedUserName(context, user);
    final roleName = localizedRoleName(context, role);

    // Mirrors TodoCard._listChip across Default, Glass, Notebook and Wood:
    // inactive chips sit on t.box, and the active chip takes a stronger
    // primary wash on Glass so it stands apart on translucent frost.
    final Color fill;
    final Border? border;
    if (t.sketch) {
      fill = active
          ? t.primary.withValues(alpha: t.dark ? .34 : .24)
          : Colors.transparent;
      border = Border.all(
        color: active ? t.cardBorder : t.cardBorder.withValues(alpha: .5),
        width: active ? 1.4 : 1,
      );
    } else if (active) {
      fill = t.primary.withValues(
        alpha: t.glass
            ? .36
            : t.dark
            ? .22
            : .12,
      );
      border = Border.all(
        color: t.glass
            ? Colors.white.withValues(alpha: .36)
            : t.primary.withValues(alpha: t.dark ? .45 : .32),
      );
    } else {
      fill = t.box;
      border = null;
    }

    return Semantics(
      button: feed.canSwitch,
      selected: active,
      label: userName,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: scope.preview || !feed.canSwitch
              ? null
              : scope.tapped(() => feed.openSwitcher(userId: user.id)),
          child: Container(
            height: chipHeight,
            padding: const EdgeInsetsDirectional.only(start: 4, end: 12),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: radius,
              border: border,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _DashboardUserDisc(
                  scope: scope,
                  user: user,
                  picture: pic,
                  size: discSize,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: showRole
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              userName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: scope.captionText.copyWith(
                                fontWeight: active
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                height: 1.12,
                              ),
                            ),
                            Text(
                              roleName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: scope.secondaryText.copyWith(
                                fontSize: m.state * .88,
                                height: 1.12,
                              ),
                            ),
                          ],
                        )
                      : Text(
                          userName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: scope.titleText.copyWith(
                            fontWeight: active
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                ),
                if (locked) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.lock_outline, size: m.state, color: t.muted),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Circular user disc scaled with [SizedImage.network] and adapting its
/// fallback fill to [DashboardTheme] (translucent frost on Glass, darkened
/// accent on Default).
class _DashboardUserDisc extends StatelessWidget {
  const _DashboardUserDisc({
    required this.scope,
    required this.user,
    required this.picture,
    required this.size,
  });

  final CardScope scope;
  final KioskUser user;
  final ({String url, Map<String, String> headers})? picture;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final (r, g, b) = parseRgb(user.color) ?? (107, 114, 128);
    final rawAccent = Color.fromARGB(255, r, g, b);
    final ringColor = t.dark
        ? Color.lerp(rawAccent, Colors.white, .16)!
        : rawAccent;
    final ringWidth = size < 30 ? 1.6 : 2.0;
    final gap = size < 30 ? 1.0 : 1.4;
    final innerSize = (size - 2 * (ringWidth + gap)).clamp(4.0, size);
    final bg = t.glass
        ? (user.isGuest
              ? Colors.white.withValues(alpha: .22)
              : t.soft(rawAccent, .26))
        : Color.fromARGB(
            255,
            (r * .82).round(),
            (g * .82).round(),
            (b * .82).round(),
          );

    final trimmed = user.name.trim();
    final initial = trimmed.isEmpty
        ? '?'
        : String.fromCharCode(trimmed.runes.first).toUpperCase();

    Widget fallback() => ColoredBox(
      color: bg,
      child: Center(
        child: user.isGuest
            ? Icon(
                Icons.person_outline,
                size: innerSize * .56,
                color: Colors.white,
              )
            : Text(
                initial,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: innerSize * .44,
                  fontWeight: FontWeight.w600,
                  height: 1,
                  shadows: const [],
                ),
              ),
      ),
    );

    final req = picture;
    final px = (innerSize * MediaQuery.devicePixelRatioOf(context)).ceil();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ringColor, width: ringWidth),
      ),
      child: ClipOval(
        child: SizedBox(
          width: innerSize,
          height: innerSize,
          child: req == null
              ? fallback()
              : ColoredBox(
                  color: bg,
                  child: Image(
                    image: SizedImage.network(
                      req.url,
                      headers: req.headers,
                      width: px,
                      height: px,
                    ),
                    width: innerSize,
                    height: innerSize,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => fallback(),
                  ),
                ),
        ),
      ),
    );
  }
}
