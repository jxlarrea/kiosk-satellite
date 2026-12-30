import 'package:flutter/material.dart';

import '../../managers/native_dashboards/entity_store.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';

/// The entities in a group, as Home Assistant's more info lists them: from
/// the group's entity registry [entry] when it names them, else from its
/// `entity_id` attribute. None for an entity that is not a group.
List<String> groupMembers(EntityState? s, Map<String, Object?>? entry) {
  final ids = switch (entry?['capabilities']) {
    {'group_entities': final List list} => list,
    _ => s?.attributes['group_entities'] ?? s?.attributes['entity_id'],
  };
  if (ids is! List) return const [];
  final seen = <String>{?s?.entityId};
  return [
    for (final id in ids)
      if (id is String && seen.add(id)) id,
  ];
}

/// The members of a group, one under the other, as Home Assistant's more
/// info lists them under the group's own controls.
class GroupMemberList extends StatelessWidget {
  const GroupMemberList({super.key, required this.members, required this.row});

  final List<String> members;

  /// The row of a member, by its entity.
  final Widget Function(String id) row;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, id) in members.indexed)
        Padding(
          key: ValueKey(id),
          padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
          child: row(id),
        ),
    ],
  );
}

/// What a tap on the icon of a [GroupMemberRow] does, and its name for a
/// screen reader.
typedef GroupMemberIconTap = ({String label, VoidCallback? onTap});

/// A member of a group in its more info: its icon, its name and state and
/// a control at the end. A tap on the row opens the member's own more
/// info.
class GroupMemberRow extends StatelessWidget {
  const GroupMemberRow({
    super.key,
    required this.scope,
    required this.id,
    required this.control,
    this.iconTap,
  });

  final CardScope scope;
  final String id;

  /// The control at the end of the row, given the member's state, its color
  /// and the width a slider takes, or null for none.
  final Widget? Function(EntityState? s, Color color, double width) control;

  /// What a tap on the icon does, or null when it opens more info as the
  /// rest of the row does.
  final GroupMemberIconTap Function(EntityState? s)? iconTap;

  @override
  Widget build(BuildContext context) {
    final m = scope.manager, t = scope.theme;
    return ValueListenableBuilder<EntityState?>(
      valueListenable: m.entities.watch(id),
      builder: (context, s, _) {
        final color = t.domainColor(s);
        final tap = iconTap?.call(s);
        final disc = CardDisc(
          scope: scope,
          icon: s?.icon ?? domainIcon(s, fallbackDomain: id.split('.').first),
          color: color,
          active: entityIsActive(s),
        );
        // An outline, not a fill: the slider's own track shows on the
        // dialog's color.
        return Material(
          type: MaterialType.transparency,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: t.text.withValues(alpha: .12)),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: scope.tapped(() => m.showMoreInfoMember(id)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: LayoutBuilder(
                builder: (context, box) {
                  final end = control(
                    s,
                    color,
                    (box.maxWidth * .4).clamp(96, 160).toDouble(),
                  );
                  return Row(
                    children: [
                      if (tap == null)
                        disc
                      else
                        Semantics(
                          button: true,
                          label: tap.label,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: scope.tapped(tap.onTap),
                            child: disc,
                          ),
                        ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              scope.nameOf(s) ?? id,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: t.text,
                              ),
                            ),
                            if (s != null)
                              Text(
                                stateText(scope, s),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: t.muted),
                              ),
                          ],
                        ),
                      ),
                      if (end != null) ...[const SizedBox(width: 12), end],
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The slider at the end of a [GroupMemberRow], faded while its entity is
/// unavailable.
class GroupMemberSlider extends StatelessWidget {
  const GroupMemberSlider({
    super.key,
    required this.width,
    required this.enabled,
    required this.child,
  });

  final double width;
  final bool enabled;
  final FeatureSlider child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !enabled,
    child: Opacity(
      opacity: enabled ? 1 : .4,
      child: SizedBox(width: width, height: 40, child: child),
    ),
  );
}
