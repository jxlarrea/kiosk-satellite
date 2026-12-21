import 'dart:async';

import 'package:flutter/material.dart';

import '../app_container.dart';
import '../core/command_registry.dart';
import '../core/events.dart';
import '../core/headless.dart';
import '../l10n/messages.dart';
import '../managers/calendar/calendar_model.dart'
    show calendarPalette, parseRgb;
import '../managers/launcher/app_launcher_manager.dart'
    show LauncherApp, decodeLauncherApps;
import '../managers/music_library/library_hidden.dart' show decodeLibraryHidden;
import '../managers/settings/definitions.dart' as defs;
import '../managers/users/user_model.dart';
import 'color_picker.dart';
import 'dashboard_view_picker.dart';
import 'entity_picker.dart';
import 'kit.dart';
import 'music_picker.dart';
import 'profile_switcher.dart';
import 'settings_screen.dart'
    show
        SettingTile,
        closeSettingsSubpage,
        openSettingsSubpage,
        showLibraryHiddenDialog;
import 'settings_search.dart' show SearchLandingTarget;
import 'theme.dart';
import 'toast.dart';

/// Second-level subpage slug under Users & Roles for creating a new user.
const userAddSubpage = '_add';

/// Second-level subpage slug under Users & Roles for creating a new role.
const roleAddSubpage = 'role__add';

/// Prefix for role subpage slugs (`role_<roleId>`).
const roleSubpagePrefix = 'role_';

bool isRoleSubpage(String subpage) => subpage.startsWith(roleSubpagePrefix);

String roleSubpageKey([String? roleId]) =>
    roleId == null ? roleAddSubpage : '$roleSubpagePrefix$roleId';

String? roleIdFromSubpage(String subpage) =>
    subpage == roleAddSubpage || !isRoleSubpage(subpage)
    ? null
    : subpage.substring(roleSubpagePrefix.length);

IconData usersSubpageIcon(String subpage) {
  if (subpage == userAddSubpage) return Icons.person_add_alt_1_outlined;
  if (subpage == roleAddSubpage) return Icons.add_moderator_outlined;
  if (isRoleSubpage(subpage)) {
    return roleIdFromSubpage(subpage) == adminRoleId
        ? Icons.admin_panel_settings_outlined
        : Icons.badge_outlined;
  }
  return Icons.person_outline;
}

/// Settings > Users & Roles: manage local users, account links, customizable
/// roles and per-kiosk default and allowed user profiles. Mirrored 1-for-1 in
/// the remote admin (users.js).
class UsersSettingsPanel extends StatefulWidget {
  const UsersSettingsPanel({super.key, required this.container});

  final AppContainer container;

  @override
  State<UsersSettingsPanel> createState() => _UsersSettingsPanelState();
}

class _UsersSettingsPanelState extends State<UsersSettingsPanel> {
  AppContainer get c => widget.container;

  Map<String, Object?>? _status;
  StreamSubscription<RemoteStatusChanged>? _sub;
  StreamSubscription<SettingChanged>? _settingSub;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_warmPickers());
    _sub = c.bus.on<RemoteStatusChanged>().listen((e) {
      if ((e.topic == 'users' || e.topic == 'ground-control') && mounted) {
        unawaited(_load());
      }
    });
    _settingSub = c.bus.on<SettingChanged>().listen((e) {
      if (e.key.startsWith('users.') && mounted) {
        setState(() {});
      } else if ((e.key == defs.sendspinMaUrl.key ||
              e.key == defs.sendspinMaToken.key) &&
          mounted) {
        unawaited(_warmPickers(refreshMa: true));
      }
    });
  }

  Future<void> _warmPickers({bool refreshMa = false}) async {
    for (final domain in const ['person', 'calendar', 'todo']) {
      unawaited(
        PickCatalog.load(
          'entities:$domain',
          () => _loadDomainEntities(c.commands, domain),
        ),
      );
    }
    unawaited(
      c.commands.execute('usersMaUsers', {
        if (refreshMa) 'refresh': true,
      }),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _settingSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final r = await c.commands.execute('usersStatus', const {});
    if (!mounted || !r.ok || r.data is! Map) return;
    setState(() => _status = (r.data as Map).cast<String, Object?>());
  }

  Future<CommandResult> _exec(
    String command,
    Map<String, Object?> params,
  ) async {
    setState(() => _busy = true);
    final r = await c.commands.execute(command, params);
    if (!mounted) return r;
    setState(() => _busy = false);
    if (!r.ok) {
      showToast(
        context,
        title: l10n(context).usersTitle,
        message: r.error,
        kind: ToastKind.error,
      );
    } else if (r.data is Map) {
      setState(() => _status = (r.data as Map).cast<String, Object?>());
    } else {
      await _load();
    }
    return r;
  }

  String _roleSummary(BuildContext context, KioskRole role) {
    final s = l10n(context);
    if (role.permissions.admin) {
      return s.usersPermSummaryAdmin;
    }
    final p = role.permissions;
    final parts = <String>[
      if (p.switchProfiles) s.usersPermSwitchProfilesShort,
      if (p.dashboards) s.usersPermDashboardsShort,
      if (p.media) s.usersPermMediaShort,
      if (p.alarmsTimers) s.usersPermAlarmsTimersShort,
      if (p.calendarTodo) s.usersPermCalendarTodoShort,
      if (p.cameras) s.usersPermCamerasShort,
      if (p.intercom) s.usersPermIntercomShort,
      if (p.apps) s.usersPermAppsShort,
      if (p.pluginViews) s.usersPermPluginViewsShort,
      if (p.unlockLockdown) s.usersPermLockdownShort,
    ];
    return parts.isEmpty ? s.usersPermSummaryNone : parts.join(', ');
  }

  String _userSubtitle(BuildContext context, KioskUser user) {
    final role = c.users.roleOf(user);
    final parts = <String>[localizedRoleName(context, role)];
    if (user.personEntity.isNotEmpty) parts.add(user.personEntity);
    return parts.join(' · ');
  }

  void _moveUser(int from, int to) {
    final current = [...c.users.users.value];
    if (from < 0 ||
        from >= current.length ||
        to < 0 ||
        to >= current.length ||
        from == to) {
      return;
    }
    current.insert(to, current.removeAt(from));
    unawaited(
      _exec('usersReorderUsers', {
        'ids': [for (final u in current) u.id],
      }),
    );
  }

  Future<void> _confirmDeleteUser(KioskUser user) async {
    final s = l10n(context);
    final ok = await showConfirmDialog(
      context,
      title: s.usersDeleteTitle(user.name),
      message: s.usersDeleteUserBody(user.name),
      confirmLabel: s.commonRemove,
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _exec('usersDeleteUser', {'id': user.id});
  }

  Future<void> _confirmDeleteRole(KioskRole role) async {
    if (!role.removable) return;
    final s = l10n(context);
    final label = localizedRoleName(context, role);
    final ok = await showConfirmDialog(
      context,
      title: s.usersDeleteTitle(label),
      message: s.usersDeleteRoleBody(label),
      confirmLabel: s.commonRemove,
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _exec('usersDeleteRole', {'id': role.id});
  }

  Set<String> _preferredImportAdmins(
    List<Map<String, Object?>> list, {
    required bool needsAdmin,
  }) {
    if (list.isEmpty) return const <String>{};
    if (!needsAdmin) {
      return {
        for (final p in list)
          if (p['isTokenOwner'] == true || p['isHaAdmin'] == true)
            '${p['entity']}',
      };
    }
    final tokenOwners = <String>{
      for (final p in list)
        if (p['isTokenOwner'] == true) '${p['entity']}',
    };
    if (tokenOwners.isNotEmpty) return tokenOwners;
    final haAdmins = <String>{
      for (final p in list)
        if (p['isHaAdmin'] == true) '${p['entity']}',
    };
    if (haAdmins.isNotEmpty) return haAdmins;
    if (list.length == 1) return {'${list.first['entity']}'};
    return const <String>{};
  }

  Future<void> _openImportDialog() async {
    final s = l10n(context);
    setState(() => _busy = true);
    final r = await c.commands.execute('usersHaPersons', const {});
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok || r.data is! Map) {
      showToast(
        context,
        title: s.usersImportHa,
        message: r.error ?? s.usersImportNone,
        kind: ToastKind.warning,
      );
      return;
    }
    final data = r.data as Map;
    final needsAdmin = data['needsAdmin'] == true;
    final rawList = data['persons'];
    final persons = [
      if (rawList is List)
        for (final item in rawList)
          if (item is Map) item.cast<String, Object?>(),
    ];
    final unlinked = persons.where((p) => p['linkedUserId'] == null).toList();
    if (unlinked.isEmpty) {
      showToast(
        context,
        title: s.usersImportHa,
        message: persons.isEmpty ? s.usersImportNone : s.usersImportAllLinked,
        kind: ToastKind.info,
      );
      return;
    }

    final rolesList = c.users.roles.value;
    final adminRole =
        rolesList.where((role) => role.id == adminRoleId).firstOrNull ??
        KioskRole.defaultRoles.first;
    final nonAdminRole =
        rolesList.where((role) => role.id == householdRoleId).firstOrNull ??
        rolesList
            .where((role) => !role.isGuestRole && !role.permissions.admin)
            .firstOrNull ??
        KioskRole.defaultRoles[1];
    final preferredAdmins = _preferredImportAdmins(
      unlinked,
      needsAdmin: needsAdmin,
    );
    final selectedRoles = <String, String>{
      for (final p in unlinked)
        '${p['entity']}': preferredAdmins.contains('${p['entity']}')
            ? adminRole.id
            : nonAdminRole.id,
    };

    final chosen = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final ds = l10n(dialogContext);
          final theme = Theme.of(dialogContext);
          final scheme = theme.colorScheme;
          final size = MediaQuery.sizeOf(dialogContext);
          final compact = size.width < 420;
          final hasAdmin = selectedRoles.values.contains(adminRole.id);
          final missingAdmin =
              needsAdmin && selectedRoles.isNotEmpty && !hasAdmin;

          void togglePerson(String entity) {
            setDialogState(() {
              if (selectedRoles.containsKey(entity)) {
                selectedRoles.remove(entity);
              } else {
                selectedRoles[entity] = preferredAdmins.contains(entity)
                    ? adminRole.id
                    : nonAdminRole.id;
              }
            });
          }

          void toggleRole(String entity) {
            final cur = selectedRoles[entity];
            if (cur == null) return;
            setDialogState(() {
              selectedRoles[entity] = cur == adminRole.id
                  ? nonAdminRole.id
                  : adminRole.id;
            });
          }

          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            title: Text(ds.usersImportHa),
            content: SizedBox(
              width: 500,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: size.height * 0.62),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      child: EdgeFade(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final (i, p) in unlinked.indexed) ...[
                                if (i > 0) const Divider(height: 1),
                                Builder(
                                  builder: (ctx) {
                                    final entity = '${p['entity']}';
                                    final name = '${p['name'] ?? entity}';
                                    final roleId = selectedRoles[entity];
                                    final checked = roleId != null;
                                    final isAdmin = roleId == adminRole.id;
                                    final color = normalizeUserColor(
                                      p['color'] is String
                                          ? p['color'] as String
                                          : null,
                                      index: i,
                                    );
                                    final previewUser = KioskUser(
                                      id: entity,
                                      name: name,
                                      roleId: roleId ?? nonAdminRole.id,
                                      color: color,
                                      personEntity: entity,
                                    );
                                    final pic = p['picture'] == true
                                        ? c.users.pictureRequest(entity)
                                        : null;
                                    final subParts = <String>[
                                      entity,
                                      if (p['maMatched'] == true)
                                        'Music Assistant',
                                      if (p['groundControlId'] != null)
                                        ds.usersBadgeGroundControl,
                                    ];
                                    return InkWell(
                                      onTap: () => togglePerson(entity),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                        child: Row(
                                          children: [
                                            UserAvatar(
                                              user: previewUser,
                                              picture: pic,
                                              size: compact ? 32 : 36,
                                            ),
                                            SizedBox(width: compact ? 8 : 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: theme
                                                        .textTheme
                                                        .bodyLarge,
                                                  ),
                                                  Text(
                                                    subParts.join(' · '),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: theme
                                                        .textTheme
                                                        .bodySmall
                                                        ?.copyWith(
                                                          color: scheme
                                                              .onSurfaceVariant,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            SizedBox(width: compact ? 6 : 8),
                                            if (checked) ...[
                                              ActionChip(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                backgroundColor: isAdmin
                                                    ? scheme.secondaryContainer
                                                    : scheme
                                                          .surfaceContainerHighest,
                                                side: BorderSide(
                                                  color: isAdmin
                                                      ? scheme.primary
                                                      : scheme.outlineVariant,
                                                ),
                                                label: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Text(
                                                      localizedRoleName(
                                                        ctx,
                                                        isAdmin
                                                            ? adminRole
                                                            : nonAdminRole,
                                                      ),
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: isAdmin
                                                            ? scheme
                                                                  .onSecondaryContainer
                                                            : scheme.onSurface,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 2),
                                                    Icon(
                                                      Icons.arrow_drop_down,
                                                      size: 16,
                                                      color: isAdmin
                                                          ? scheme
                                                                .onSecondaryContainer
                                                          : scheme
                                                                .onSurfaceVariant,
                                                    ),
                                                  ],
                                                ),
                                                onPressed: () =>
                                                    toggleRole(entity),
                                              ),
                                              SizedBox(width: compact ? 4 : 8),
                                            ],
                                            Switch(
                                              value: checked,
                                              onChanged: (_) =>
                                                  togglePerson(entity),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (missingAdmin)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: NoticeBanner(
                          text: ds.usersImportChooseAdmin,
                          kind: NoticeKind.warning,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(ds.commonCancel),
              ),
              FilledButton(
                onPressed: selectedRoles.isEmpty || missingAdmin
                    ? null
                    : () => Navigator.pop(
                        dialogContext,
                        Map<String, String>.from(selectedRoles),
                      ),
                child: Text(ds.usersImportAction),
              ),
            ],
          );
        },
      ),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    await _exec('usersImportHaPersons', {
      'entities': chosen.keys.toList(),
      'roles': chosen,
    });
  }

  void _openUserSubpage([KioskUser? existing]) {
    openSettingsSubpage(
      context,
      c,
      'Users & Roles',
      existing?.id ?? userAddSubpage,
    );
  }

  void _openRoleSubpage([KioskRole? existing]) {
    openSettingsSubpage(
      context,
      c,
      'Users & Roles',
      roleSubpageKey(existing?.id),
    );
  }

  Future<void> _pickAllowedUsers() async {
    final stored = (_status?['allowedProfiles'] as List?)
            ?.map((e) => '$e')
            .toSet() ??
        <String>{};
    var allowAll = stored.isEmpty;
    final selected = <String>{
      if (allowAll)
        for (final u in c.users.allUsers) u.id
      else
        ...stored,
    };

    final saved = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final ds = l10n(dialogContext);
          return AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 16,
            ),
            title: Text(ds.usersAllowedOnKiosk),
            content: SizedBox(
              width: 440,
              child: EdgeFade(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: allowAll,
                        title: Text(ds.usersAllUsers),
                        subtitle: Text(ds.usersAllUsersHint),
                        onChanged: (on) => setDialogState(() => allowAll = on),
                      ),
                      if (!allowAll)
                        for (final u in c.users.allUsers) ...[
                          const Divider(height: 1),
                          Builder(
                            builder: (ctx) {
                              final role = c.users.roleOf(u);
                              final isAdmin = role.permissions.admin;
                              final pic = u.personEntity.isEmpty
                                  ? null
                                  : c.users.pictureRequest(u.personEntity);
                              return SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                secondary: UserAvatar(
                                  user: u,
                                  picture: pic,
                                  size: 34,
                                ),
                                value: isAdmin || selected.contains(u.id),
                                title: Text(localizedUserName(ctx, u)),
                                subtitle: Text(localizedRoleName(ctx, role)),
                                onChanged: isAdmin
                                    ? null
                                    : (on) => setDialogState(() {
                                        if (on) {
                                          selected.add(u.id);
                                        } else {
                                          selected.remove(u.id);
                                        }
                                      }),
                              );
                            },
                          ),
                        ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(ds.commonCancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(
                  dialogContext,
                  allowAll ? const <String>[] : selected.toList(),
                ),
                child: Text(ds.commonSave),
              ),
            ],
          );
        },
      ),
    );
    if (saved == null || !mounted) return;
    await _exec('usersSetKioskProfiles', {'allowedProfiles': saved});
  }

  Widget _buildUserRow(
    BuildContext context, {
    required KioskUser user,
    required Map<String, Object?> meta,
    required int index,
    required int total,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = l10n(context);
    final orderable = total > 1;
    final tight = tightPane(context);
    final pic = user.personEntity.isEmpty
        ? null
        : c.users.pictureRequest(user.personEntity);
    final hasPin = meta['hasPin'] == true;

    return InkWell(
      onTap: _busy ? null : () => _openUserSubpage(user),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          orderable ? 8 : Ks.inset,
          10,
          Ks.inset - 6,
          10,
        ),
        child: Row(
          children: [
            if (orderable) ...[
              ReorderableDragStartListener(
                index: index,
                child: SizedBox(
                  width: 36,
                  height: 44,
                  child: Icon(Icons.drag_handle, color: scheme.outline),
                ),
              ),
              const SizedBox(width: 6),
            ],
            UserAvatar(user: user, picture: pic, size: 38),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          user.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (hasPin) ...[
                        const SizedBox(width: 6),
                        Icon(
                          Icons.lock_outline,
                          size: 15,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ],
                  ),
                  Text(
                    _userSubtitle(context, user),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (orderable && !tight)
              OrderActions(
                first: index == 0,
                last: index == total - 1,
                onUp: () => _moveUser(index, index - 1),
                onDown: () => _moveUser(index, index + 1),
                onRemove: c.users.isSoleAdmin(user)
                    ? null
                    : () => unawaited(_confirmDeleteUser(user)),
              )
            else if (!c.users.isSoleAdmin(user))
              IconButton(
                tooltip: s.commonRemove,
                icon: const Icon(Icons.delete_outline),
                onPressed: _busy
                    ? null
                    : () => unawaited(_confirmDeleteUser(user)),
              )
            else
              Icon(
                Icons.chevron_right,
                color: scheme.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      c.users.users,
      c.users.roles,
      c.users.activeUser,
      c.users.revision,
      c.users.pictures,
    ]),
    builder: (context, _) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final s = l10n(context);
      final users = c.users.users.value;
      final roles = c.users.roles.value;
      final active = c.users.activeUser.value;
      final activeRole = c.users.roleOf(active);
      final activePic = active.personEntity.isEmpty
          ? null
          : c.users.pictureRequest(active.personEntity);

      final metaById = <String, Map<String, Object?>>{
        if (_status?['users'] is List)
          for (final item in _status!['users'] as List)
            if (item is Map && item['id'] != null)
              '${item['id']}': item.cast<String, Object?>(),
      };
      final roleCounts = <String, int>{
        for (final r in roles)
          r.id: r.isGuestRole
              ? 1
              : users.where((u) => c.users.roleOf(u).id == r.id).length,
      };
      final storedAllowed = (_status?['allowedProfiles'] as List?)
              ?.map((e) => '$e')
              .toList() ??
          const <String>[];
      final allowedSummary = storedAllowed.isEmpty
          ? s.usersAllUsers
          : [
              for (final u in c.users.selectableUsers)
                localizedUserName(context, u),
            ].join(', ');

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!Headless.active && users.isNotEmpty)
            SettingsCard(
              children: [
                SettingsRow(
                  leading: UserAvatar(
                    user: active,
                    picture: activePic,
                    size: 40,
                  ),
                  title: Text(localizedUserName(context, active)),
                  subtitle: Text(
                    '${s.usersActiveNow} · '
                    '${localizedRoleName(context, activeRole)}',
                  ),
                  trailing: c.users.selectableUsers.length > 1
                      ? OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => unawaited(
                                  showProfileSwitcherDialog(
                                    context,
                                    c,
                                    allowLockedRole: true,
                                    onSwitched: () {
                                      if (!c.users.activeRole.permissions.admin &&
                                          mounted) {
                                        Navigator.of(
                                          context,
                                        ).popUntil((route) => route.isFirst);
                                      }
                                    },
                                  ),
                                ),
                          child: Text(s.usersSwitchUser),
                        )
                      : null,
                ),
              ],
            ),
          SectionHeading(s.usersSectionUsers),
          SettingsCard(
            children: [
              if (users.isNotEmpty)
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: users.length,
                  onReorderItem: _moveUser,
                  itemBuilder: (context, index) {
                    final u = users[index];
                    return Column(
                      key: ValueKey(u.id),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (index > 0)
                          const Divider(
                            height: 1,
                            indent: Ks.inset,
                            endIndent: Ks.inset,
                          ),
                        _buildUserRow(
                          context,
                          user: u,
                          meta: metaById[u.id] ?? const {},
                          index: index,
                          total: users.length,
                        ),
                      ],
                    );
                  },
                ),
              SettingsRow(
                leading: const UserAvatar(user: KioskUser.guest, size: 38),
                title: Text(s.usersGuestName),
                subtitle: Text(s.usersGuestSubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: _busy
                    ? null
                    : () => _openUserSubpage(c.users.guestUser),
              ),
              SettingsRow(
                leading: Icon(Icons.add, color: scheme.primary),
                title: Text(s.usersAddUser),
                subtitle: Text(s.usersAddUserHint),
                trailing: const Icon(Icons.chevron_right),
                onTap: _busy ? null : _openUserSubpage,
              ),
              SettingsRow(
                leading: const Icon(Icons.download_outlined),
                title: Text(s.usersImportHa),
                subtitle: Text(s.usersImportHaHint),
                onTap: _busy ? null : _openImportDialog,
              ),
            ],
          ),
          SectionHeading(s.usersSectionRoles),
          SettingsCard(
            children: [
              for (final role in roles)
                SettingsRow(
                  leading: Icon(
                    role.isAdminRole
                        ? Icons.admin_panel_settings_outlined
                        : Icons.badge_outlined,
                  ),
                  title: Text(localizedRoleName(context, role)),
                  subtitle: Text(
                    _roleSummary(context, role),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${roleCounts[role.id] ?? 0}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 4),
                      if (role.removable)
                        IconButton(
                          tooltip: s.commonRemove,
                          icon: const Icon(Icons.delete_outline),
                          onPressed: _busy
                              ? null
                              : () => unawaited(_confirmDeleteRole(role)),
                        )
                      else
                        SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(
                            Icons.chevron_right,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  onTap: _busy ? null : () => _openRoleSubpage(role),
                ),
              SettingsRow(
                leading: Icon(Icons.add, color: scheme.primary),
                title: Text(s.usersAddRole),
                subtitle: Text(s.usersAddRoleHint),
                trailing: const Icon(Icons.chevron_right),
                onTap: _busy ? null : _openRoleSubpage,
              ),
            ],
          ),
          if (!Headless.active && users.isNotEmpty) ...[
            SectionHeading(s.usersSectionThisKiosk),
            SettingsCard(
              children: [
                DropdownRow<String>(
                  title: s.usersDefaultOnKiosk,
                  description: s.usersDefaultOnKioskHint,
                  value: c.users.defaultUser.id,
                  options: [
                    for (final u in c.users.allUsers)
                      (u.id, localizedUserName(context, u)),
                  ],
                  onChanged: _busy
                      ? null
                      : (picked) {
                          if (picked == null) return;
                          unawaited(
                            _exec('usersSetKioskProfiles', {
                              'defaultProfile': picked,
                            }),
                          );
                        },
                ),
                SettingsRow(
                  title: Text(s.usersAllowedOnKiosk),
                  subtitle: Text(allowedSummary),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _busy ? null : _pickAllowedUsers,
                ),
                SearchLandingTarget(
                  id: defs.usersShowInDrawer.key,
                  child: SettingTile(
                    container: c,
                    def: defs.usersShowInDrawer,
                    onChanged: () => setState(() {}),
                  ),
                ),
                SearchLandingTarget(
                  id: defs.usersIdleRevertMinutes.key,
                  child: SettingTile(
                    container: c,
                    def: defs.usersIdleRevertMinutes,
                    onChanged: () => setState(() {}),
                  ),
                ),
                if (c.settings.visible(defs.usersVisionSwitch))
                  SearchLandingTarget(
                    id: defs.usersVisionSwitch.key,
                    child: SettingTile(
                      container: c,
                      def: defs.usersVisionSwitch,
                      onChanged: () => setState(() {}),
                    ),
                  ),
                if (c.settings.visible(defs.usersVisionSwitchPin) &&
                    c.users.anyUserRequiresPinToSwitch)
                  SearchLandingTarget(
                    id: defs.usersVisionSwitchPin.key,
                    child: SettingTile(
                      container: c,
                      def: defs.usersVisionSwitchPin,
                      onChanged: () => setState(() {}),
                    ),
                  ),
                if (c.settings.visible(defs.usersVoiceSwitch))
                  SearchLandingTarget(
                    id: defs.usersVoiceSwitch.key,
                    child: SettingTile(
                      container: c,
                      def: defs.usersVoiceSwitch,
                      onChanged: () => setState(() {}),
                    ),
                  ),
                if (c.settings.visible(defs.usersVoiceSwitchPin) &&
                    c.users.anyUserRequiresPinToSwitch)
                  SearchLandingTarget(
                    id: defs.usersVoiceSwitchPin.key,
                    child: SettingTile(
                      container: c,
                      def: defs.usersVoiceSwitchPin,
                      onChanged: () => setState(() {}),
                    ),
                  ),
              ],
            ),
          ],
        ],
      );
    },
  );
}

/// Second-level settings subpage for adding or editing a user, grouped into
/// feature sections: Profile, Security, Dashboards, Home Assistant, Calendar &
/// To-do, Music Assistant and Ground Control. Mirrored 1-for-1 in users.js.
class UserEditSubpage extends StatefulWidget {
  const UserEditSubpage({
    super.key,
    required this.container,
    this.userId,
  });

  final AppContainer container;
  final String? userId;

  @override
  State<UserEditSubpage> createState() => _UserEditSubpageState();
}

class _UserEditSubpageState extends State<UserEditSubpage> {
  AppContainer get c => widget.container;

  KioskUser? get _existing =>
      widget.userId == null ? null : c.users.userById(widget.userId!);

  final _nameRowKey = GlobalKey();
  final _pinRowKey = GlobalKey();
  final _nameFocus = FocusNode();
  final _pinFocus = FocusNode();
  final _haTokenFocus = FocusNode();
  final _maTokenFocus = FocusNode();

  late final TextEditingController _name;
  late String _lastValidSavedName;
  Timer? _nameSaveTimer;
  Future<void> _liveSaveChain = Future<void>.value();
  late final TextEditingController _pin = TextEditingController();
  late final TextEditingController _haToken = TextEditingController();
  late final TextEditingController _maToken = TextEditingController();

  late String _roleId;
  late String _color;
  late String _personEntity;
  late String _calendar;
  late String _todoList;
  late String _musicAssistantUserId;
  late String _playlist;
  late String _groundControlId;
  late String _dashboard;
  late bool _requirePin;
  late bool _privateCalendarTodo;
  late bool _usePersonalHaToken;
  late bool _useManualMaToken;

  List<Map<String, Object?>> _maUsers = const [];
  bool _clearPin = false;
  bool _clearHaToken = false;
  bool _clearMaToken = false;
  bool _saving = false;
  String? _nameError;
  String? _pinError;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController();
    _loadExistingFields();

    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus) _scheduleNameLiveSave(immediate: true);
    });
    _pinFocus.addListener(() {
      if (!_pinFocus.hasFocus) _commitLivePin();
    });
    _haTokenFocus.addListener(() {
      if (!_haTokenFocus.hasFocus) _commitLiveToken(ha: true);
    });
    _maTokenFocus.addListener(() {
      if (!_maTokenFocus.hasFocus) _commitLiveToken(ha: false);
    });

    unawaited(_loadRemoteLists());
  }

  @override
  void didUpdateWidget(covariant UserEditSubpage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _nameSaveTimer?.cancel();
      _loadExistingFields();
    }
  }

  void _loadExistingFields() {
    final ex = _existing;
    _name.text = ex?.name ?? '';
    _lastValidSavedName = ex?.name ?? '';
    _dashboard = ex?.dashboard ?? '';
    _playlist = ex?.playlist ?? '';
    _roleId =
        ex?.roleId ?? (c.users.hasAdminUser ? householdRoleId : adminRoleId);
    _color =
        ex?.color ??
        calendarPalette[c.users.users.value.length % calendarPalette.length]
            .rgb;
    _personEntity = ex?.personEntity ?? '';
    _calendar = (ex != null && ex.calendars.isNotEmpty)
        ? ex.calendars.first
        : '';
    _todoList = ex?.todoList ?? '';
    _musicAssistantUserId = ex?.musicAssistantUserId ?? '';
    _groundControlId = ex?.groundControlId ?? '';
    _requirePin = ex?.requirePinToSwitch ?? (_roleId == adminRoleId);
    _privateCalendarTodo = ex?.privateCalendarTodo ?? false;
    _usePersonalHaToken = ex != null && c.users.hasHaToken(ex.id);
    _useManualMaToken =
        ex != null &&
        c.users.hasMaToken(ex.id) &&
        ex.musicAssistantUserId.isEmpty;
    _pin.clear();
    _haToken.clear();
    _maToken.clear();
    _clearPin = false;
    _clearHaToken = false;
    _clearMaToken = false;
    _nameError = null;
    _pinError = null;
  }

  Future<void> _loadRemoteLists() async {
    for (final domain in const ['person', 'calendar', 'todo']) {
      unawaited(
        PickCatalog.load(
          'entities:$domain',
          () => _loadDomainEntities(c.commands, domain),
        ),
      );
    }
    if (!c.users.maConfigured) return;

    final usersRes = await c.commands.execute('usersMaUsers', const {});
    if (!mounted) return;
    if (usersRes.ok && usersRes.data is Map) {
      final raw = (usersRes.data as Map)['users'];
      if (raw is List) {
        setState(() {
          _maUsers = [
            for (final item in raw)
              if (item is Map) item.cast<String, Object?>(),
          ];
        });
      }
    }
  }

  @override
  void dispose() {
    _nameSaveTimer?.cancel();
    _nameFocus.dispose();
    _pinFocus.dispose();
    _haTokenFocus.dispose();
    _maTokenFocus.dispose();
    _name.dispose();
    _pin.dispose();
    _haToken.dispose();
    _maToken.dispose();
    super.dispose();
  }

  bool get _isEdit => widget.userId != null;

  bool get _isGuest => widget.userId == guestUserId;

  void _saveLive([Map<String, Object?> extra = const {}]) {
    if (!_isEdit) return;
    final userId = widget.userId!;
    _liveSaveChain = _liveSaveChain.then((_) async {
      if (!mounted) return;
      final Map<String, Object?> payload;
      if (_isGuest) {
        payload = <String, Object?>{
          'id': guestUserId,
          'musicAssistantUserId': _musicAssistantUserId,
          'dashboard': _dashboard.trim(),
          ...extra,
        };
      } else {
        final typedName = _name.text.trim();
        if (typedName.isEmpty) {
          setState(() => _nameError = l10n(context).usersErrorNameRequired);
        } else {
          if (_nameError != null) setState(() => _nameError = null);
          _lastValidSavedName = typedName;
        }
        final effectiveName = typedName.isNotEmpty
            ? typedName
            : _lastValidSavedName;
        if (effectiveName.isEmpty) return;

        payload = <String, Object?>{
          'id': userId,
          'name': effectiveName,
          'roleId': _roleId,
          'color': _color,
          'personEntity': _personEntity,
          'calendar': _calendar,
          'todoList': _todoList,
          'musicAssistantUserId': _musicAssistantUserId,
          'playlist': _playlist.trim(),
          'groundControlId': _groundControlId,
          'dashboard': _dashboard.trim(),
          'requirePinToSwitch': _requirePin,
          'privateCalendarTodo': _privateCalendarTodo,
          ...extra,
        };
      }
      final r = await c.commands.execute('usersSaveUser', payload);
      if (!mounted) return;
      if (!r.ok) {
        showToast(
          context,
          title: l10n(context).usersTitle,
          message: r.error,
          kind: ToastKind.error,
        );
        return;
      }
      if (extra.containsKey('pin') || extra['clearPin'] == true) {
        setState(() {
          _pin.clear();
          _clearPin = false;
          _pinError = null;
        });
      }
      if (extra.containsKey('haToken') || extra['clearHaToken'] == true) {
        setState(() {
          _haToken.clear();
          _clearHaToken = false;
        });
      }
      if (extra.containsKey('maToken') || extra['clearMaToken'] == true) {
        setState(() {
          _maToken.clear();
          _clearMaToken = false;
        });
      }
    });
  }

  void _scheduleNameLiveSave({bool immediate = false}) {
    if (!_isEdit) return;
    _nameSaveTimer?.cancel();
    if (immediate) {
      _saveLive();
      return;
    }
    _nameSaveTimer = Timer(const Duration(milliseconds: 450), _saveLive);
  }

  void _commitLivePin() {
    if (!_isEdit || !mounted) return;
    final pinText = _pin.text.trim();
    if (pinText.isEmpty) return;
    if (!RegExp(r'^\d{4,8}$').hasMatch(pinText)) {
      setState(() => _pinError = l10n(context).usersErrorPinInvalid);
      return;
    }
    if (_pinError != null) setState(() => _pinError = null);
    _saveLive({'pin': pinText});
  }

  void _commitLiveToken({required bool ha}) {
    if (!_isEdit || !mounted) return;
    final ctrl = ha ? _haToken : _maToken;
    final text = ctrl.text.trim();
    if (text.isEmpty) return;
    _saveLive({ha ? 'haToken' : 'maToken': text});
  }

  Color _rgb(String raw) {
    final rgb = parseRgb(raw);
    return rgb == null
        ? Colors.grey
        : Color.fromARGB(255, rgb.$1, rgb.$2, rgb.$3);
  }

  String _colorName(BuildContext context, String name) {
    final s = l10n(context);
    return switch (name) {
      'Teal' => s.calendarColorTeal,
      'Rust' => s.calendarColorRust,
      'Blue' => s.calendarColorBlue,
      'Plum' => s.calendarColorPlum,
      'Ochre' => s.calendarColorOchre,
      'Sage' => s.calendarColorSage,
      'Rose' => s.calendarColorRose,
      'Slate' => s.calendarColorSlate,
      _ => name,
    };
  }

  Widget _swatch(Color color, bool on, String label, VoidCallback onTap) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: Semantics(
        selected: on,
        button: true,
        label: label,
        child: InkResponse(
          onTap: onTap,
          radius: 20,
          child: Container(
            width: 34,
            height: 34,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: on ? color : Colors.transparent,
                width: 2,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: scheme.outlineVariant),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _savedBadge(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        l10n(context).usersSavedBadge,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: scheme.primary,
        ),
      ),
    );
  }

  Widget _fieldBox(BuildContext context, Widget child) =>
      tightPane(context) ? child : SizedBox(width: 300, child: child);

  InputDecoration _inputDecoration(
    BuildContext context, {
    String? hintText,
    bool hasError = false,
  }) {
    if (!hasError) return InputDecoration(hintText: hintText);
    final errorColor = Theme.of(context).colorScheme.error;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(Ks.radiusControl),
      borderSide: BorderSide(color: errorColor, width: 1.5),
    );
    return InputDecoration(
      hintText: hintText,
      enabledBorder: border,
      focusedBorder: border,
    );
  }

  void _scrollToField(GlobalKey rowKey, FocusNode focusNode) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = rowKey.currentContext;
      if (ctx != null) {
        unawaited(
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: 0.25,
          ),
        );
      }
      focusNode.requestFocus();
    });
  }

  Future<void> _pickPlaylist() async {
    final s = l10n(context);
    final selectedMaUser = _maUsers
        .where((m) => '${m['userId'] ?? ''}' == _musicAssistantUserId)
        .firstOrNull;
    final maUserDisplay = selectedMaUser == null
        ? ''
        : _maUserLabel(selectedMaUser);
    final pillLabel = maUserDisplay.isEmpty
        ? s.librarySourceMa
        : '${s.librarySourceMa} · $maUserDisplay';
    final picked = await showMusicPicker(
      context,
      c,
      playlistsOnly: true,
      initialTitle: _playlist,
      sourcePillLabel: pillLabel,
      customSourceBuilder: () => c.musicLibrary.scopedMaPickerSource(
        userId: widget.userId,
        maUserId: _musicAssistantUserId,
        maToken: _maToken.text.trim(),
        clearMaToken: _clearMaToken,
      ),
    );
    if (picked == null || picked.item == null || !mounted) return;
    setState(() => _playlist = picked.item!.title.trim());
    _saveLive();
  }

  Future<void> _confirmRemove() async {
    final existing = _existing;
    if (existing == null || _saving) return;
    final s = l10n(context);
    final ok = await showConfirmDialog(
      context,
      title: s.usersDeleteTitle(existing.name),
      message: s.usersDeleteUserBody(existing.name),
      confirmLabel: s.commonRemove,
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    final r = await c.commands.execute('usersDeleteUser', {'id': existing.id});
    if (!mounted) return;
    setState(() => _saving = false);
    if (!r.ok) {
      showToast(
        context,
        title: s.usersTitle,
        message: r.error,
        kind: ToastKind.error,
      );
      return;
    }
    closeSettingsSubpage(context);
  }

  Future<void> _save() async {
    if (_saving) return;
    final s = l10n(context);
    final trimmed = _name.text.trim();
    final pinText = _pin.text.trim();
    final badName = trimmed.isEmpty;
    final badPin =
        pinText.isNotEmpty && !RegExp(r'^\d{4,8}$').hasMatch(pinText);
    if (badName || badPin) {
      setState(() {
        _nameError = badName ? s.usersErrorNameRequired : null;
        _pinError = badPin ? s.usersErrorPinInvalid : null;
      });
      if (badName) {
        _scrollToField(_nameRowKey, _nameFocus);
      } else {
        _scrollToField(_pinRowKey, _pinFocus);
      }
      return;
    }
    final payload = <String, Object?>{
      if (widget.userId != null) 'id': widget.userId,
      'name': trimmed,
      'roleId': _roleId,
      'color': _color,
      'personEntity': _personEntity,
      'calendar': _calendar,
      'todoList': _todoList,
      'musicAssistantUserId': _musicAssistantUserId,
      'playlist': _playlist.trim(),
      'groundControlId': _groundControlId,
      'dashboard': _dashboard.trim(),
      'requirePinToSwitch': _requirePin,
      'privateCalendarTodo': _privateCalendarTodo,
    };
    if (pinText.isNotEmpty) {
      payload['pin'] = pinText;
    } else if (_clearPin) {
      payload['clearPin'] = true;
    }
    if (_haToken.text.trim().isNotEmpty) {
      payload['haToken'] = _haToken.text.trim();
    } else if (_clearHaToken) {
      payload['clearHaToken'] = true;
    }
    if (_maToken.text.trim().isNotEmpty) {
      payload['maToken'] = _maToken.text.trim();
    } else if (_clearMaToken) {
      payload['clearMaToken'] = true;
    }

    setState(() {
      _saving = true;
      _nameError = null;
      _pinError = null;
    });
    final r = await c.commands.execute('usersSaveUser', payload);
    if (!mounted) return;
    setState(() => _saving = false);
    if (!r.ok) {
      showToast(
        context,
        title: l10n(context).usersTitle,
        message: r.error,
        kind: ToastKind.error,
      );
      return;
    }
    closeSettingsSubpage(context);
  }

  Widget _secretRow({
    required BuildContext context,
    required String title,
    required String description,
    required TextEditingController controller,
    required bool hasSaved,
    required VoidCallback onClear,
    bool numeric = false,
    FocusNode? focusNode,
    String? errorText,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
  }) {
    final s = l10n(context);
    final row = SettingsRow(
      stack: true,
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(title)),
          if (hasSaved) ...[
            const SizedBox(width: 8),
            _savedBadge(context),
          ],
        ],
      ),
      subtitle: Text(description),
      trailing: _fieldBox(
        context,
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: numeric ? TextInputType.number : null,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                decoration: _inputDecoration(
                  context,
                  hintText: hasSaved ? s.usersSecretSetHint : s.usersOptional,
                  hasError: errorText != null,
                ),
              ),
            ),
            if (hasSaved) ...[
              const SizedBox(width: 8),
              TextButton(
                onPressed: _saving ? null : onClear,
                child: Text(s.usersClear),
              ),
            ],
          ],
        ),
      ),
    );
    if (errorText == null) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [row, _fieldErrorRow(context, errorText)],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      c.users.roles,
      c.users.pictures,
      c.users.revision,
    ]),
    builder: (context, _) {
      final s = l10n(context);
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final existing = _existing;
      final isGuest = _isGuest;
      final guestRole = c.users.roles.value.firstWhere(
        (r) => r.isGuestRole,
        orElse: () => KioskRole.builtInGuest,
      );
      final roles = [
        for (final r in c.users.roles.value)
          if (!r.isGuestRole) r,
      ];
      if (!isGuest && !roles.any((r) => r.id == _roleId) && roles.isNotEmpty) {
        _roleId = roles.first.id;
      }
      final roleObj = isGuest
          ? guestRole
          : roles.firstWhere(
              (r) => r.id == _roleId,
              orElse: () => KioskRole.seededHousehold,
            );
      final inPalette = calendarPalette.any((p) => p.rgb == _color);

      final hadPin =
          !isGuest &&
          existing != null &&
          c.users.hasPin(existing.id) &&
          !_clearPin;
      final hadHa =
          existing != null && c.users.hasHaToken(existing.id) && !_clearHaToken;
      final hadMa =
          existing != null && c.users.hasMaToken(existing.id) && !_clearMaToken;

      final gcPeople = [
        for (final p in c.groundControl.people)
          if ('${p['id'] ?? ''}'.trim().isNotEmpty) p,
      ];
      final gcIds = {for (final p in gcPeople) '${p['id']}'.trim()};
      final effectiveGcValue =
          _groundControlId.isNotEmpty && gcIds.contains(_groundControlId)
          ? _groundControlId
          : '';

      final maIds = {
        for (final mu in _maUsers)
          if ('${mu['userId'] ?? ''}'.isNotEmpty) '${mu['userId']}',
      };
      final effectiveMaValue =
          _musicAssistantUserId.isNotEmpty &&
              maIds.contains(_musicAssistantUserId)
          ? _musicAssistantUserId
          : '';

      final showMaSection =
          c.users.maConfigured ||
          _maUsers.isNotEmpty ||
          _musicAssistantUserId.isNotEmpty ||
          (!isGuest && _playlist.isNotEmpty) ||
          hadMa ||
          _useManualMaToken;
      final showGcSection =
          !isGuest &&
          (c.settings.get(defs.groundControlEnabled) ||
              gcPeople.isNotEmpty ||
              _groundControlId.isNotEmpty);

      final previewName = isGuest
          ? s.usersGuestName
          : (_name.text.trim().isEmpty
                ? s.usersNewUserPlaceholder
                : _name.text.trim());
      final previewUser = isGuest
          ? c.users.guestUser
          : KioskUser(
              id: existing?.id ?? 'preview',
              name: _name.text.trim().isEmpty ? '?' : _name.text.trim(),
              roleId: _roleId,
              color: _color,
              personEntity: _personEntity,
            );
      final previewPic = isGuest || _personEntity.isEmpty
          ? null
          : c.users.pictureRequest(_personEntity);

      final summaryBadges = isGuest
          ? <String>[s.usersGuestSubtitle]
          : <String>[
              localizedRoleName(context, roleObj),
              if (_personEntity.isNotEmpty) _personEntity,
            ];

      final Widget? actionButtons = _isEdit
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => closeSettingsSubpage(context),
                  child: Text(s.commonCancel),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _saving ? null : () => unawaited(_save()),
                  child: Text(s.usersCreateUser),
                ),
              ],
            );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeading(s.usersSectionProfile),
          SettingsCard(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Ks.inset,
                  vertical: 14,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final narrowBanner = constraints.maxWidth < 460;
                    final identityBlock = Row(
                      children: [
                        UserAvatar(
                          user: previewUser,
                          picture: previewPic,
                          size: narrowBanner ? 46 : 52,
                        ),
                        SizedBox(width: narrowBanner ? 12 : 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                previewName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                summaryBadges.join(' · '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                    if (actionButtons == null) {
                      return identityBlock;
                    }
                    if (narrowBanner) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          identityBlock,
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerRight,
                            child: actionButtons,
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: identityBlock),
                        const SizedBox(width: 16),
                        actionButtons,
                      ],
                    );
                  },
                ),
              ),
              if (isGuest)
                SettingsRow(
                  title: Text(s.usersFieldRole),
                  subtitle: Text(s.usersFieldRoleHint),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        localizedRoleName(context, guestRole),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                  onTap: () => openSettingsSubpage(
                    context,
                    c,
                    'Users & Roles',
                    roleSubpageKey(guestRoleId),
                  ),
                )
              else ...[
                Column(
                  key: _nameRowKey,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SettingsRow(
                      stack: true,
                      title: Text(s.usersFieldName),
                      subtitle: Text(s.usersFieldNameHint),
                      trailing: _fieldBox(
                        context,
                        TextField(
                          controller: _name,
                          focusNode: _nameFocus,
                          textCapitalization: TextCapitalization.words,
                          onChanged: (_) {
                            setState(() => _nameError = null);
                            _scheduleNameLiveSave();
                          },
                          onSubmitted: (_) =>
                              _scheduleNameLiveSave(immediate: true),
                          decoration: _inputDecoration(
                            context,
                            hintText: s.usersFieldName,
                            hasError: _nameError != null,
                          ),
                        ),
                      ),
                    ),
                    if (_nameError != null) _fieldErrorRow(context, _nameError!),
                  ],
                ),
                DropdownRow<String>(
                  title: s.usersFieldRole,
                  description: s.usersFieldRoleHint,
                  value: _roleId,
                  options: [
                    for (final r in roles)
                      if (existing == null ||
                          !c.users.isSoleAdmin(existing) ||
                          r.permissions.admin)
                        (r.id, localizedRoleName(context, r)),
                  ],
                  onChanged: _saving
                      ? null
                      : (picked) {
                          if (picked != null) {
                            setState(() => _roleId = picked);
                            _saveLive();
                          }
                        },
                ),
                SettingsRow(
                  stack: true,
                  title: Text(s.usersFieldColor),
                  subtitle: Text(s.usersFieldColorHint),
                  trailing: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final p in calendarPalette)
                        _swatch(
                          _rgb(p.rgb),
                          p.rgb == _color,
                          _colorName(context, p.name),
                          () {
                            setState(() => _color = p.rgb);
                            _saveLive();
                          },
                        ),
                      Tooltip(
                        message: s.calendarColorCustom,
                        child: InkResponse(
                          radius: 20,
                          onTap: () async {
                            final picked = await pickColor(
                              context,
                              initial: _color,
                              title: s.calendarColorCustom,
                            );
                            if (picked != null && mounted) {
                              setState(() => _color = picked);
                              _saveLive();
                            }
                          },
                          child: Container(
                            width: 34,
                            height: 34,
                            padding: const EdgeInsets.all(2.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: inPalette
                                    ? Colors.transparent
                                    : _rgb(_color),
                                width: 2,
                              ),
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: inPalette ? null : _rgb(_color),
                                border: Border.all(color: scheme.outline),
                              ),
                              child: Icon(
                                Icons.palette_outlined,
                                size: 16,
                                color: inPalette
                                    ? scheme.onSurfaceVariant
                                    : Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),

          if (!isGuest) ...[
            SectionHeading(s.usersSectionSecurity),
            SettingsCard(
              children: [
                KeyedSubtree(
                  key: _pinRowKey,
                  child: _secretRow(
                    context: context,
                    title: s.usersFieldPin,
                    description: s.usersFieldPinHint,
                    controller: _pin,
                    hasSaved: hadPin,
                    numeric: true,
                    focusNode: _pinFocus,
                    errorText: _pinError,
                    onChanged: (_) {
                      setState(() => _pinError = null);
                    },
                    onSubmitted: (_) => _commitLivePin(),
                    onClear: () {
                      setState(() {
                        _clearPin = true;
                        _pinError = null;
                        _pin.clear();
                      });
                      if (_isEdit) _saveLive({'clearPin': true});
                    },
                  ),
                ),
                if (hadPin || _pin.text.trim().isNotEmpty)
                  SettingsRow(
                    title: Text(s.usersRequirePinSwitch),
                    subtitle: Text(s.usersRequirePinSwitchHint),
                    trailing: Switch(
                      value: _requirePin,
                      onChanged: _saving
                          ? null
                          : (v) {
                              setState(() => _requirePin = v);
                              _saveLive();
                            },
                    ),
                    onTap: _saving
                        ? null
                        : () {
                            setState(() => _requirePin = !_requirePin);
                            _saveLive();
                          },
                  ),
              ],
            ),
          ],

          SectionHeading(s.usersSectionDashboards),
          SettingsCard(
            children: [
              DashboardViewRow(
                container: c,
                title: s.usersFieldDashboard,
                pickerTitle: s.usersPickDashboard,
                placeholder: s.usersFieldDashboardHint,
                description: s.usersFieldDashboardDesc,
                value: _dashboard,
                native: true,
                allowClear: true,
                onPick: (picked) {
                  setState(() => _dashboard = picked);
                  _saveLive();
                },
              ),
            ],
          ),

          SectionHeading(s.usersSectionHomeAssistant),
          SettingsCard(
            children: [
              if (!isGuest)
                PickRow(
                  title: s.usersFieldHaPerson,
                  description: s.usersFieldHaPersonHint,
                  dialogTitle: s.usersPickHaPerson,
                  spec: _domainEntitySpec(context, c.commands, 'person'),
                  value: _personEntity,
                  placeholder: s.usersNone,
                  allowClear: true,
                  onPick: (picked) async {
                    final entityId = picked ?? '';
                    setState(() => _personEntity = entityId);
                    if (entityId.isNotEmpty &&
                        (_name.text.trim().isEmpty ||
                            _groundControlId.isEmpty)) {
                      final catalog = await PickCatalog.load(
                        'entities:person',
                        () => _loadDomainEntities(c.commands, 'person'),
                      );
                      final friendly = catalog?.items
                          .where((item) => item.id == entityId)
                          .map((item) => item.name)
                          .firstOrNull;
                      if (mounted) {
                        setState(() {
                          if (_name.text.trim().isEmpty &&
                              friendly != null &&
                              friendly.isNotEmpty) {
                            _name.text = friendly;
                            _nameError = null;
                          }
                          if (_groundControlId.isEmpty) {
                            final matchedGc = _matchUnlinkedGcPersonId(
                              c: c,
                              editingUserId: existing?.id,
                              personEntity: entityId,
                              friendlyName: friendly ?? _name.text,
                            );
                            if (matchedGc.isNotEmpty) {
                              _groundControlId = matchedGc;
                            }
                          }
                        });
                      }
                    }
                    _saveLive();
                  },
                ),
              SettingsRow(
                title: Text(s.usersUsePersonalHaToken),
                subtitle: Text(s.usersUsePersonalHaTokenHint),
                trailing: Switch(
                  value:
                      _usePersonalHaToken ||
                      hadHa ||
                      _haToken.text.trim().isNotEmpty,
                  onChanged: _saving
                      ? null
                      : (v) {
                          setState(() {
                            _usePersonalHaToken = v;
                            if (!v) {
                              _haToken.clear();
                              if (hadHa) _clearHaToken = true;
                            }
                          });
                          if (!v && hadHa && _isEdit) {
                            _saveLive({'clearHaToken': true});
                          }
                        },
                ),
                onTap: _saving
                    ? null
                    : () {
                        final cur =
                            _usePersonalHaToken ||
                            hadHa ||
                            _haToken.text.trim().isNotEmpty;
                        final next = !cur;
                        setState(() {
                          _usePersonalHaToken = next;
                          if (!next) {
                            _haToken.clear();
                            if (hadHa) _clearHaToken = true;
                          }
                        });
                        if (!next && hadHa && _isEdit) {
                          _saveLive({'clearHaToken': true});
                        }
                      },
              ),
              if (_usePersonalHaToken ||
                  hadHa ||
                  _haToken.text.trim().isNotEmpty)
                _secretRow(
                  context: context,
                  title: s.usersFieldHaToken,
                  description: s.usersFieldHaTokenHint,
                  controller: _haToken,
                  focusNode: _haTokenFocus,
                  hasSaved: hadHa,
                  onSubmitted: (_) => _commitLiveToken(ha: true),
                  onClear: () {
                    setState(() {
                      _clearHaToken = true;
                      _haToken.clear();
                    });
                    if (_isEdit) _saveLive({'clearHaToken': true});
                  },
                ),
            ],
          ),

          if (!isGuest) ...[
            SectionHeading(s.usersSectionCalendarTodo),
            SettingsCard(
              children: [
                PickRow(
                  title: s.usersFieldCalendar,
                  description: s.usersFieldCalendarHint,
                  dialogTitle: s.usersPickCalendar,
                  spec: _domainEntitySpec(context, c.commands, 'calendar'),
                  value: _calendar,
                  placeholder: s.usersNone,
                  allowClear: true,
                  onPick: (picked) {
                    setState(() => _calendar = (picked ?? '').trim());
                    _saveLive();
                  },
                ),
                PickRow(
                  title: s.usersFieldTodoList,
                  description: s.usersFieldTodoListHint,
                  dialogTitle: s.usersPickTodoList,
                  spec: _domainEntitySpec(context, c.commands, 'todo'),
                  value: _todoList,
                  placeholder: s.usersNone,
                  allowClear: true,
                  onPick: (picked) {
                    setState(() => _todoList = (picked ?? '').trim());
                    _saveLive();
                  },
                ),
                if (_calendar.isNotEmpty ||
                    _todoList.isNotEmpty ||
                    _privateCalendarTodo)
                  SettingsRow(
                    title: Text(s.usersKeepCalendarTodoPrivate),
                    subtitle: Text(s.usersKeepCalendarTodoPrivateHint),
                    trailing: Switch(
                      value: _privateCalendarTodo,
                      onChanged: _saving
                          ? null
                          : (v) {
                              setState(() => _privateCalendarTodo = v);
                              _saveLive();
                            },
                    ),
                    onTap: _saving
                        ? null
                        : () {
                            setState(
                              () => _privateCalendarTodo = !_privateCalendarTodo,
                            );
                            _saveLive();
                          },
                  ),
              ],
            ),
          ],

          if (showMaSection) ...[
            SectionHeading(s.usersSectionMusicAssistant),
            SettingsCard(
              children: [
                if (_maUsers.isNotEmpty || _musicAssistantUserId.isNotEmpty)
                  DropdownRow<String>(
                    title: s.usersFieldMaUser,
                    description: s.usersFieldMaUserHint,
                    value: effectiveMaValue,
                    options: [
                      ('', s.usersNotLinked),
                      for (final mu in _maUsers)
                        if ('${mu['userId'] ?? ''}'.isNotEmpty)
                          ('${mu['userId']}', _maUserLabel(mu)),
                    ],
                    onChanged: _saving
                        ? null
                        : (picked) {
                            final id = picked ?? '';
                            setState(() {
                              _musicAssistantUserId = id;
                              if (!isGuest &&
                                  _name.text.trim().isEmpty &&
                                  id.isNotEmpty) {
                                final match = _maUsers
                                    .where((m) => '${m['userId']}' == id)
                                    .firstOrNull;
                                final display =
                                    '${match?['displayName'] ?? ''}'.trim();
                                if (display.isNotEmpty) {
                                  _name.text = display;
                                  _nameError = null;
                                }
                              }
                            });
                            _saveLive();
                          },
                  ),
                if (!isGuest)
                  SettingsRow(
                    title: Text(s.usersFieldPlaylist),
                    subtitle: Text(s.usersFieldPlaylistHint),
                    stack: true,
                    trailing: SizedBox(
                      width: tightPane(context) ? double.infinity : 300,
                      child: Row(
                        children: [
                          Expanded(
                            child: MusicPickField(
                              label: _playlist.isEmpty ? s.usersNone : _playlist,
                              picked: _playlist.isNotEmpty,
                              onTap: _saving
                                  ? () {}
                                  : () => unawaited(_pickPlaylist()),
                            ),
                          ),
                          if (_playlist.isNotEmpty) ...[
                            const SizedBox(width: 4),
                            IconButton(
                              tooltip: s.commonClear,
                              icon: const Icon(Icons.close),
                              onPressed: _saving
                                  ? null
                                  : () {
                                      setState(() => _playlist = '');
                                      _saveLive();
                                    },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                SettingsRow(
                  title: Text(s.usersUseManualMaToken),
                  subtitle: Text(s.usersUseManualMaTokenHint),
                  trailing: Switch(
                    value:
                        _useManualMaToken ||
                        (hadMa && _musicAssistantUserId.isEmpty) ||
                        _maToken.text.trim().isNotEmpty,
                    onChanged: _saving
                        ? null
                        : (v) {
                            setState(() {
                              _useManualMaToken = v;
                              if (!v) {
                                _maToken.clear();
                                if (hadMa) _clearMaToken = true;
                              }
                            });
                            if (!v && hadMa && _isEdit) {
                              _saveLive({'clearMaToken': true});
                            }
                          },
                  ),
                  onTap: _saving
                      ? null
                      : () {
                          final cur =
                              _useManualMaToken ||
                              (hadMa && _musicAssistantUserId.isEmpty) ||
                              _maToken.text.trim().isNotEmpty;
                          final next = !cur;
                          setState(() {
                            _useManualMaToken = next;
                            if (!next) {
                              _maToken.clear();
                              if (hadMa) _clearMaToken = true;
                            }
                          });
                          if (!next && hadMa && _isEdit) {
                            _saveLive({'clearMaToken': true});
                          }
                        },
                ),
                if (_useManualMaToken ||
                    (hadMa && _musicAssistantUserId.isEmpty) ||
                    _maToken.text.trim().isNotEmpty)
                  _secretRow(
                    context: context,
                    title: s.usersFieldMaToken,
                    description: s.usersFieldMaTokenHint,
                    controller: _maToken,
                    focusNode: _maTokenFocus,
                    hasSaved: hadMa,
                    onSubmitted: (_) => _commitLiveToken(ha: false),
                    onClear: () {
                      setState(() {
                        _clearMaToken = true;
                        _maToken.clear();
                      });
                      if (_isEdit) _saveLive({'clearMaToken': true});
                    },
                  ),
              ],
            ),
          ],

          if (showGcSection) ...[
            SectionHeading(s.usersSectionGroundControl),
            SettingsCard(
              children: [
                DropdownRow<String>(
                  title: s.usersFieldGroundControl,
                  description: s.usersFieldGroundControlHint,
                  value: effectiveGcValue,
                  options: [
                    ('', s.usersNotLinked),
                    for (final g in gcPeople)
                      ('${g['id']}'.trim(), '${g['name'] ?? g['id']}'.trim()),
                  ],
                  onChanged: _saving
                      ? null
                      : (picked) {
                          setState(() => _groundControlId = picked ?? '');
                          _saveLive();
                        },
                ),
              ],
            ),
          ],

          if (!isGuest && existing != null && !c.users.isSoleAdmin(existing)) ...[
            const SizedBox(height: 16),
            SettingsCard(
              children: [
                SettingsRow(
                  leading: Icon(Icons.delete_outline, color: scheme.error),
                  title: Text(
                    s.usersRemoveUserRow(existing.name),
                    style: TextStyle(
                      color: scheme.error,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(s.usersRemoveUserRowHint),
                  onTap: _saving ? null : () => unawaited(_confirmRemove()),
                ),
              ],
            ),
          ],

          if (actionButtons != null)
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 8),
              child: Align(
                alignment: Alignment.centerRight,
                child: actionButtons,
              ),
            ),
        ],
      );
    },
  );
}

String _matchUnlinkedGcPersonId({
  required AppContainer c,
  required String? editingUserId,
  required String personEntity,
  required String friendlyName,
}) {
  final taken = {
    for (final u in c.users.users.value)
      if (u.id != editingUserId && u.groundControlId.isNotEmpty)
        u.groundControlId,
  };
  final nameLower = friendlyName.trim().toLowerCase();
  final slugLower = personEntity.startsWith('person.')
      ? personEntity.substring('person.'.length).trim().toLowerCase()
      : '';
  if (nameLower.isEmpty && slugLower.isEmpty) return '';
  for (final gp in c.groundControl.people) {
    final pid = '${gp['id'] ?? ''}'.trim();
    if (pid.isEmpty || taken.contains(pid)) continue;
    final gpName = '${gp['name'] ?? ''}'.trim().toLowerCase();
    if (gpName.isEmpty) continue;
    if ((nameLower.isNotEmpty && gpName == nameLower) ||
        (slugLower.isNotEmpty && gpName == slugLower)) {
      return pid;
    }
  }
  return '';
}

/// Second-level settings subpage for adding or editing a role, grouped by
/// feature section with 3-state capability overrides. Mirrored 1-for-1 in
/// users.js.
class RoleEditSubpage extends StatefulWidget {
  const RoleEditSubpage({
    super.key,
    required this.container,
    this.roleId,
  });

  final AppContainer container;
  final String? roleId;

  @override
  State<RoleEditSubpage> createState() => _RoleEditSubpageState();
}

class _RoleEditSubpageState extends State<RoleEditSubpage> {
  AppContainer get c => widget.container;

  KioskRole? get _existing {
    final id = widget.roleId;
    if (id == null) return null;
    for (final r in c.users.roles.value) {
      if (r.id == id) return r;
    }
    return null;
  }

  bool get _isEdit => widget.roleId != null;

  final _nameRowKey = GlobalKey();
  final _nameFocus = FocusNode();
  late TextEditingController _name;
  late String _lastValidSavedName;
  late RolePermissions _perms;
  late RolePermissions _nonAdminSnapshot;
  Timer? _nameSaveTimer;
  Future<void> _liveSaveChain = Future<void>.value();
  bool _saving = false;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    _loadRoleState();
    _nameFocus.addListener(() {
      if (!_nameFocus.hasFocus && _isEdit) {
        _scheduleNameLiveSave(immediate: true);
      }
    });
  }

  @override
  void didUpdateWidget(covariant RoleEditSubpage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roleId != widget.roleId) {
      _nameSaveTimer?.cancel();
      _name.dispose();
      _loadRoleState();
    }
  }

  void _loadRoleState() {
    final ex = _existing;
    final initialName = ex == null
        ? ''
        : ex.isAdminRole
        ? 'Admin'
        : ex.isGuestRole
        ? 'Guest'
        : ex.name;
    _name = TextEditingController(text: initialName);
    _lastValidSavedName = initialName.trim();
    _perms = ex?.permissions ?? RolePermissions.householdDefault;
    _nonAdminSnapshot = _perms.admin
        ? RolePermissions.householdDefault
        : _perms;
    _nameError = null;
  }

  @override
  void dispose() {
    _nameSaveTimer?.cancel();
    _nameFocus.dispose();
    _name.dispose();
    super.dispose();
  }

  void _saveLive() {
    if (!_isEdit) return;
    final ex = _existing;
    if (ex == null) return;
    final trimmed = ex.isAdminRole
        ? 'Admin'
        : ex.isGuestRole
        ? 'Guest'
        : _name.text.trim();
    if (!ex.isAdminRole && !ex.isGuestRole) {
      if (trimmed.isEmpty) {
        if (_nameError == null && mounted) {
          setState(() => _nameError = l10n(context).usersErrorNameRequired);
        }
        return;
      }
      _lastValidSavedName = trimmed;
    }
    final nameToSave = trimmed.isEmpty ? _lastValidSavedName : trimmed;
    final payload = <String, Object?>{
      'id': ex.id,
      'name': nameToSave,
      'permissions': _perms.toJson(),
    };
    _liveSaveChain = _liveSaveChain.then((_) async {
      final r = await c.commands.execute('usersSaveRole', payload);
      if (!mounted) return;
      if (!r.ok) {
        showToast(
          context,
          title: l10n(context).usersTitle,
          message: r.error,
          kind: ToastKind.error,
        );
      }
    });
  }

  void _scheduleNameLiveSave({bool immediate = false}) {
    if (!_isEdit) return;
    _nameSaveTimer?.cancel();
    if (immediate) {
      _saveLive();
      return;
    }
    _nameSaveTimer = Timer(const Duration(milliseconds: 450), _saveLive);
  }

  void _updatePerms(RolePermissions next) {
    setState(() {
      _perms = next;
      if (!next.admin) _nonAdminSnapshot = next;
    });
    _saveLive();
  }

  void _toggleAdmin(bool v) {
    if (v) {
      if (!_perms.admin) _nonAdminSnapshot = _perms;
      _updatePerms(RolePermissions.all);
    } else {
      _updatePerms(_nonAdminSnapshot.copyWith(admin: false));
    }
  }

  void _scrollToName() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _nameRowKey.currentContext;
      if (ctx != null) {
        unawaited(
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: 0.25,
          ),
        );
      }
      _nameFocus.requestFocus();
    });
  }

  Future<void> _createRole() async {
    if (_saving) return;
    final s = l10n(context);
    final trimmed = _name.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _nameError = s.usersErrorNameRequired);
      _scrollToName();
      return;
    }
    setState(() {
      _saving = true;
      _nameError = null;
    });
    final r = await c.commands.execute('usersSaveRole', {
      'name': trimmed,
      'permissions': _perms.toJson(),
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!r.ok) {
      showToast(
        context,
        title: s.usersTitle,
        message: r.error,
        kind: ToastKind.error,
      );
      return;
    }
    closeSettingsSubpage(context);
  }

  Future<void> _confirmRemove() async {
    final existing = _existing;
    if (existing == null || !existing.removable || _saving) return;
    final s = l10n(context);
    final label = localizedRoleName(context, existing);
    final ok = await showConfirmDialog(
      context,
      title: s.usersDeleteTitle(label),
      message: s.usersDeleteRoleBody(label),
      confirmLabel: s.commonRemove,
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    final r = await c.commands.execute('usersDeleteRole', {'id': existing.id});
    if (!mounted) return;
    setState(() => _saving = false);
    if (!r.ok) {
      showToast(
        context,
        title: s.usersTitle,
        message: r.error,
        kind: ToastKind.error,
      );
      return;
    }
    closeSettingsSubpage(context);
  }

  Future<void> _pickLibraryHidden() async {
    final s = l10n(context);
    final String initial =
        _perms.libraryHidden ?? c.settings.get(defs.libraryHidden);
    final picked = await showLibraryHiddenDialog(
      context,
      container: c,
      title: Text(s.usersPermLibraryHiddenTitle),
      initialValue: initial,
      resetLabel: _perms.libraryHidden != null
          ? s.usersOverrideKioskSetting
          : null,
    );
    if (picked == null || !mounted) return;
    _updatePerms(
      _perms.copyWith(libraryHidden: picked == 'default' ? null : picked),
    );
  }

  Widget _fieldBox(BuildContext context, Widget child) =>
      tightPane(context) ? child : SizedBox(width: 260, child: child);

  InputDecoration _inputDecoration(
    BuildContext context, {
    bool hasError = false,
  }) {
    if (!hasError) return const InputDecoration();
    final errorColor = Theme.of(context).colorScheme.error;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(Ks.radiusControl),
      borderSide: BorderSide(color: errorColor, width: 1.5),
    );
    return InputDecoration(
      enabledBorder: border,
      focusedBorder: border,
    );
  }

  Widget _switchRow({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) => SettingsRow(
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: Switch(value: value, onChanged: onChanged),
    onTap: onChanged == null ? null : () => onChanged(!value),
  );

  Widget _overrideRow({
    Key? key,
    required BuildContext context,
    required String title,
    required String subtitle,
    required RoleOverride value,
    required ValueChanged<RoleOverride>? onChanged,
  }) {
    final s = l10n(context);
    final dropdown = DropdownButtonFormField<String>(
      key: key,
      initialValue: value.jsonValue,
      isExpanded: true,
      items: [
        DropdownMenuItem(
          value: RoleOverride.inherit.jsonValue,
          child: Text(s.usersOverrideKioskSetting),
        ),
        DropdownMenuItem(
          value: RoleOverride.allow.jsonValue,
          child: Text(s.usersOverrideAllow),
        ),
        DropdownMenuItem(
          value: RoleOverride.block.jsonValue,
          child: Text(s.usersOverrideBlock),
        ),
      ],
      onChanged: onChanged == null
          ? null
          : (picked) {
              if (picked == null) return;
              onChanged(RoleOverride.fromJson(picked));
            },
    );
    return SettingsRow(
      stack: true,
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: _fieldBox(context, dropdown),
    );
  }

  Widget _haKioskModeRow(BuildContext context) {
    final s = l10n(context);
    final dropdown = DropdownButtonFormField<String>(
      key: ValueKey('ha-kiosk-${_perms.haKioskMode.jsonValue}'),
      initialValue: _perms.haKioskMode.jsonValue,
      isExpanded: true,
      items: [
        DropdownMenuItem(
          value: RoleHaKioskMode.inherit.jsonValue,
          child: Text(s.usersOverrideKioskSetting),
        ),
        DropdownMenuItem(
          value: RoleHaKioskMode.enabled.jsonValue,
          child: Text(s.usersOverrideEnabled),
        ),
        DropdownMenuItem(
          value: RoleHaKioskMode.disabled.jsonValue,
          child: Text(s.usersOverrideDisabled),
        ),
      ],
      onChanged: _saving
          ? null
          : (picked) {
              if (picked == null) return;
              _updatePerms(
                _perms.copyWith(haKioskMode: RoleHaKioskMode.fromJson(picked)),
              );
            },
    );
    return SettingsRow(
      stack: true,
      title: Text(s.usersPermHaKioskTitle),
      subtitle: Text(s.usersPermHaKioskDesc),
      trailing: _fieldBox(context, dropdown),
    );
  }

  Widget _libraryHiddenRow(BuildContext context) {
    final s = l10n(context);
    final override = _perms.libraryHidden;
    final String summary;
    if (override == null) {
      summary = s.usersOverrideKioskSetting;
    } else {
      final count = decodeLibraryHidden(
        override,
      ).values.fold(0, (sum, ids) => sum + ids.length);
      summary = count == 0
          ? deviceText(context, 'All')
          : s.libraryHiddenCount('$count');
    }
    final box = ChoiceBox(
      text: summary,
      onTap: _saving ? null : _pickLibraryHidden,
    );
    return SettingsRow(
      stack: true,
      title: Text(s.usersPermLibraryHiddenTitle),
      subtitle: Text(s.usersPermLibraryHiddenDesc),
      trailing: _fieldBox(context, box),
    );
  }

  List<Widget> _buildAllowedAppsRows(BuildContext context) {
    final s = l10n(context);
    final configuredApps = c.settings.get(defs.launcherEnabled)
        ? decodeLauncherApps(c.settings.get(defs.launcherApps))
        : const <LauncherApp>[];
    final allowAll = _perms.allowedApps == null;
    final rows = <Widget>[
      _switchRow(
        title: s.usersPermAllAppsTitle,
        subtitle: s.usersPermAllAppsDesc,
        value: allowAll,
        onChanged: _saving
            ? null
            : (v) {
                if (v) {
                  _updatePerms(_perms.copyWith(allowedApps: null));
                } else {
                  _updatePerms(
                    _perms.copyWith(
                      allowedApps: [
                        for (final app in configuredApps) app.package,
                      ],
                    ),
                  );
                }
              },
      ),
    ];
    if (!allowAll) {
      if (configuredApps.isEmpty) {
        rows.add(
          SettingsRow(
            title: Text(
              s.usersPermAppsEmptyHint,
              style: TextStyle(
                fontSize: 13.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      } else {
        final allowedSet = _perms.allowedApps!.toSet();
        for (final app in configuredApps) {
          rows.add(
            _switchRow(
              title: app.label,
              subtitle: app.package,
              value: allowedSet.contains(app.package),
              onChanged: _saving
                  ? null
                  : (on) {
                      final next = {...allowedSet};
                      on ? next.add(app.package) : next.remove(app.package);
                      _updatePerms(
                        _perms.copyWith(
                          allowedApps: [
                            for (final a in configuredApps)
                              if (next.contains(a.package)) a.package,
                            for (final pkg in _perms.allowedApps!)
                              if (!configuredApps.any((a) => a.package == pkg) &&
                                  next.contains(pkg))
                                pkg,
                          ],
                        ),
                      );
                    },
            ),
          );
        }
      }
    }
    return rows;
  }

  List<Widget> _buildAllowedPluginViewsRows(BuildContext context) {
    final s = l10n(context);
    final configuredViews = c.pluginViews.all;
    final allowAll = _perms.allowedPluginViews == null;
    final rows = <Widget>[
      _switchRow(
        title: s.usersPermAllPluginViewsTitle,
        subtitle: s.usersPermAllPluginViewsDesc,
        value: allowAll,
        onChanged: _saving
            ? null
            : (v) {
                if (v) {
                  _updatePerms(_perms.copyWith(allowedPluginViews: null));
                } else {
                  _updatePerms(
                    _perms.copyWith(
                      allowedPluginViews: [
                        for (final view in configuredViews) view.id,
                      ],
                    ),
                  );
                }
              },
      ),
    ];
    if (!allowAll) {
      if (configuredViews.isEmpty) {
        rows.add(
          SettingsRow(
            title: Text(
              s.usersPermPluginViewsEmptyHint,
              style: TextStyle(
                fontSize: 13.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      } else {
        final allowedSet = _perms.allowedPluginViews!.toSet();
        for (final view in configuredViews) {
          rows.add(
            _switchRow(
              title: view.title,
              subtitle: view.pluginName,
              value: allowedSet.contains(view.id),
              onChanged: _saving
                  ? null
                  : (on) {
                      final next = {...allowedSet};
                      on ? next.add(view.id) : next.remove(view.id);
                      _updatePerms(
                        _perms.copyWith(
                          allowedPluginViews: [
                            for (final item in configuredViews)
                              if (next.contains(item.id)) item.id,
                            for (final id in _perms.allowedPluginViews!)
                              if (!configuredViews.any((v) => v.id == id) &&
                                  next.contains(id))
                                id,
                          ],
                        ),
                      );
                    },
            ),
          );
        }
      }
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final s = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final existing = _existing;
    final isAdminRole = existing?.isAdminRole == true;
    final isGuestRole = existing?.isGuestRole == true;
    final adminOn = isAdminRole || _perms.admin;

    final String nameSubtitle = isAdminRole
        ? s.usersRoleBuiltInAdminHint
        : isGuestRole
        ? s.usersRoleBuiltInGuestHint
        : s.usersRoleAutoSaveHint;

    final displayNameValue = isAdminRole
        ? localizedRoleName(context, KioskRole.builtInAdmin)
        : isGuestRole
        ? localizedRoleName(context, KioskRole.builtInGuest)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(s.usersSectionRole),
        SettingsCard(
          children: [
            Column(
              key: _nameRowKey,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingsRow(
                  stack: true,
                  title: Text(s.usersFieldRoleName),
                  subtitle: Text(nameSubtitle),
                  trailing: _fieldBox(
                    context,
                    displayNameValue != null
                        ? TextFormField(
                            key: ValueKey('fixed-role-name-$displayNameValue'),
                            initialValue: displayNameValue,
                            enabled: false,
                          )
                        : TextField(
                            controller: _name,
                            focusNode: _nameFocus,
                            enabled: !_saving,
                            textCapitalization: TextCapitalization.words,
                            decoration: _inputDecoration(
                              context,
                              hasError: _nameError != null,
                            ),
                            onChanged: (_) {
                              if (_nameError != null) {
                                setState(() => _nameError = null);
                              }
                              _scheduleNameLiveSave();
                            },
                            onSubmitted: (_) =>
                                _scheduleNameLiveSave(immediate: true),
                          ),
                  ),
                ),
                if (_nameError != null) _fieldErrorRow(context, _nameError!),
              ],
            ),
            if (isAdminRole)
              SettingsRow(
                title: Text(
                  s.usersAdminRoleFixedNote,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),

        if (!isAdminRole) ...[
          SectionHeading(s.usersSectionGeneralSecurity),
          SettingsCard(
            children: [
              if (!isGuestRole)
                _switchRow(
                  title: s.usersPermAdminTitle,
                  subtitle: s.usersPermAdminDesc,
                  value: _perms.admin,
                  onChanged: _saving ? null : _toggleAdmin,
                ),
              if (!adminOn) ...[
                _switchRow(
                  title: s.usersPermSwitchProfilesTitle,
                  subtitle: s.usersPermSwitchProfilesDesc,
                  value: _perms.switchProfiles,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(switchProfiles: v)),
                ),
                _switchRow(
                  title: s.usersPermLockdownTitle,
                  subtitle: s.usersPermLockdownDesc,
                  value: _perms.unlockLockdown,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(unlockLockdown: v)),
                ),
                _switchRow(
                  title: s.usersPermControlsTitle,
                  subtitle: s.usersPermControlsDesc,
                  value: _perms.controls,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(controls: v)),
                ),
                _switchRow(
                  title: s.usersPermGesturesTitle,
                  subtitle: s.usersPermGesturesDesc,
                  value: _perms.gestures,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(gestures: v)),
                ),
                _switchRow(
                  title: s.usersPermGlanceTitle,
                  subtitle: s.usersPermGlanceDesc,
                  value: _perms.glanceActions,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(glanceActions: v)),
                ),
              ],
            ],
          ),

          if (!adminOn) ...[
            SectionHeading(s.usersSectionDashboards),
            SettingsCard(
              children: [
                _switchRow(
                  title: s.usersPermDashboardsTitle,
                  subtitle: s.usersPermDashboardsDesc,
                  value: _perms.dashboards,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(dashboards: v)),
                ),
                if (_perms.dashboards) ...[
                  _haKioskModeRow(context),
                  _switchRow(
                    title: s.usersPermOtherDashboardsTitle,
                    subtitle: s.usersPermOtherDashboardsDesc,
                    value: _perms.otherDashboards,
                    onChanged: _saving
                        ? null
                        : (v) =>
                              _updatePerms(_perms.copyWith(otherDashboards: v)),
                  ),
                ],
              ],
            ),

            SectionHeading(s.usersSectionMedia),
            SettingsCard(
              children: [
                _switchRow(
                  title: s.usersPermMediaTitle,
                  subtitle: s.usersPermMediaDesc,
                  value: _perms.media,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(media: v)),
                ),
                if (_perms.media) ...[
                  _switchRow(
                    title: s.usersPermMusicLibraryTitle,
                    subtitle: s.usersPermMusicLibraryDesc,
                    value: _perms.musicLibrary,
                    onChanged: _saving
                        ? null
                        : (v) =>
                              _updatePerms(_perms.copyWith(musicLibrary: v)),
                  ),
                  if (_perms.musicLibrary) ...[
                    _overrideRow(
                      context: context,
                      key: ValueKey(
                        'lib-src-${_perms.librarySource.jsonValue}',
                      ),
                      title: s.usersPermLibrarySourceTitle,
                      subtitle: s.usersPermLibrarySourceDesc,
                      value: _perms.librarySource,
                      onChanged: _saving
                          ? null
                          : (v) =>
                                _updatePerms(_perms.copyWith(librarySource: v)),
                    ),
                    _overrideRow(
                      context: context,
                      key: ValueKey(
                        'lib-spk-${_perms.librarySpeaker.jsonValue}',
                      ),
                      title: s.usersPermLibrarySpeakerTitle,
                      subtitle: s.usersPermLibrarySpeakerDesc,
                      value: _perms.librarySpeaker,
                      onChanged: _saving
                          ? null
                          : (v) => _updatePerms(
                              _perms.copyWith(librarySpeaker: v),
                            ),
                    ),
                    _libraryHiddenRow(context),
                  ],
                  _switchRow(
                    title: s.usersPermMaWebTitle,
                    subtitle: s.usersPermMaWebDesc,
                    value: _perms.musicAssistantWeb,
                    onChanged: _saving
                        ? null
                        : (v) => _updatePerms(
                            _perms.copyWith(musicAssistantWeb: v),
                          ),
                  ),
                  _overrideRow(
                    context: context,
                    key: ValueKey(
                      'np-spk-${_perms.nowPlayingSpeaker.jsonValue}',
                    ),
                    title: s.usersPermNowPlayingSpeakerTitle,
                    subtitle: s.usersPermNowPlayingSpeakerDesc,
                    value: _perms.nowPlayingSpeaker,
                    onChanged: _saving
                        ? null
                        : (v) => _updatePerms(
                            _perms.copyWith(nowPlayingSpeaker: v),
                          ),
                  ),
                ],
              ],
            ),

            SectionHeading(s.usersSectionCalendarTodo),
            SettingsCard(
              children: [
                _switchRow(
                  title: s.usersPermCalendarTodoTitle,
                  subtitle: s.usersPermCalendarTodoDesc,
                  value: _perms.calendarTodo,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(calendarTodo: v)),
                ),
                if (_perms.calendarTodo) ...[
                  _overrideRow(
                    context: context,
                    key: ValueKey('cal-ed-${_perms.calendarEdit.jsonValue}'),
                    title: s.usersPermCalendarEditTitle,
                    subtitle: s.usersPermCalendarEditDesc,
                    value: _perms.calendarEdit,
                    onChanged: _saving
                        ? null
                        : (v) => _updatePerms(_perms.copyWith(calendarEdit: v)),
                  ),
                  _overrideRow(
                    context: context,
                    key: ValueKey('cal-del-${_perms.calendarDelete.jsonValue}'),
                    title: s.usersPermCalendarDeleteTitle,
                    subtitle: s.usersPermCalendarDeleteDesc,
                    value: _perms.calendarDelete,
                    onChanged: _saving
                        ? null
                        : (v) =>
                              _updatePerms(_perms.copyWith(calendarDelete: v)),
                  ),
                  _overrideRow(
                    context: context,
                    key: ValueKey('todo-ed-${_perms.todoEdit.jsonValue}'),
                    title: s.usersPermTodoEditTitle,
                    subtitle: s.usersPermTodoEditDesc,
                    value: _perms.todoEdit,
                    onChanged: _saving
                        ? null
                        : (v) => _updatePerms(_perms.copyWith(todoEdit: v)),
                  ),
                  _overrideRow(
                    context: context,
                    key: ValueKey('todo-del-${_perms.todoDelete.jsonValue}'),
                    title: s.usersPermTodoDeleteTitle,
                    subtitle: s.usersPermTodoDeleteDesc,
                    value: _perms.todoDelete,
                    onChanged: _saving
                        ? null
                        : (v) => _updatePerms(_perms.copyWith(todoDelete: v)),
                  ),
                ],
              ],
            ),

            SectionHeading(s.usersSectionAlarmsTimers),
            SettingsCard(
              children: [
                _switchRow(
                  title: s.usersPermAlarmsTimersTitle,
                  subtitle: s.usersPermAlarmsTimersDesc,
                  value: _perms.alarmsTimers,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(alarmsTimers: v)),
                ),
                if (_perms.alarmsTimers)
                  _switchRow(
                    title: s.usersPermAlarmsManageTitle,
                    subtitle: s.usersPermAlarmsManageDesc,
                    value: _perms.alarmsManage,
                    onChanged: _saving
                        ? null
                        : (v) => _updatePerms(_perms.copyWith(alarmsManage: v)),
                  ),
              ],
            ),

            SectionHeading(s.usersSectionCamerasIntercomApps),
            SettingsCard(
              children: [
                _switchRow(
                  title: s.usersPermCamerasTitle,
                  subtitle: s.usersPermCamerasDesc,
                  value: _perms.cameras,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(cameras: v)),
                ),
                _switchRow(
                  title: s.usersPermIntercomTitle,
                  subtitle: s.usersPermIntercomDesc,
                  value: _perms.intercom,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(intercom: v)),
                ),
                _switchRow(
                  title: s.usersPermAppsTitle,
                  subtitle: s.usersPermAppsDesc,
                  value: _perms.apps,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(apps: v)),
                ),
                if (_perms.apps) ..._buildAllowedAppsRows(context),
                _switchRow(
                  title: s.usersPermPluginViewsTitle,
                  subtitle: s.usersPermPluginViewsDesc,
                  value: _perms.pluginViews,
                  onChanged: _saving
                      ? null
                      : (v) => _updatePerms(_perms.copyWith(pluginViews: v)),
                ),
                if (_perms.pluginViews)
                  ..._buildAllowedPluginViewsRows(context),
              ],
            ),
          ],
        ],

        if (existing != null && existing.removable) ...[
          const SizedBox(height: 16),
          SettingsCard(
            children: [
              SettingsRow(
                leading: Icon(Icons.delete_outline, color: scheme.error),
                title: Text(
                  s.usersRemoveRoleRow(localizedRoleName(context, existing)),
                  style: TextStyle(
                    color: scheme.error,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                subtitle: Text(s.usersRemoveRoleRowHint),
                onTap: _saving ? null : () => unawaited(_confirmRemove()),
              ),
            ],
          ),
        ],

        if (!_isEdit)
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: Align(
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => closeSettingsSubpage(context),
                    child: Text(s.commonCancel),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _saving ? null : _createRole,
                    child: Text(s.usersCreateRole),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

Widget _fieldErrorRow(
  BuildContext context,
  String text, {
  EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(
    Ks.inset,
    2,
    Ks.inset,
    12,
  ),
}) {
  final scheme = Theme.of(context).colorScheme;
  return Padding(
    padding: padding,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.warning_amber_rounded, size: 18, color: scheme.error),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.error),
          ),
        ),
      ],
    ),
  );
}

String _maUserLabel(Map<String, Object?> mu) {
  final display = '${mu['displayName'] ?? ''}'.trim();
  final username = '${mu['username'] ?? ''}'.trim();
  if (display.isNotEmpty && username.isNotEmpty && display != username) {
    return '$display ($username)';
  }
  return display.isNotEmpty ? display : username;
}

/// Domain-scoped Home Assistant entity picker spec (`person`, `calendar` or
/// `todo`) so picking a personal entity transfers only that domain (~1-2 KB)
/// instead of the full Home Assistant entity catalog.
PickSpec _domainEntitySpec(
  BuildContext context,
  CommandRegistry commands,
  String domain,
) => PickSpec(
  key: 'entities:$domain',
  loader: () => _loadDomainEntities(commands, domain),
  searchHint: haText(context, 'Search entities'),
  noGroup: haText(context, 'No area'),
  chips: false,
);

Future<PickList?> _loadDomainEntities(
  CommandRegistry commands,
  String domain,
) async {
  final result = await commands.execute('haListEntities', {
    'domains': [domain],
  });
  if (!result.ok || result.data is! List) return null;
  return PickList([
    for (final e in (result.data as List).whereType<Map>())
      PickItem(
        id: '${e['entity_id']}',
        name: '${e['name'] ?? e['entity_id']}',
        context: switch (e['device']) {
          final String d when d.isNotEmpty => d,
          _ => null,
        },
        sub: '${e['entity_id']}',
        subMono: true,
        state: e['state'] == null ? null : '${e['state']}',
        icon: e['icon'] as String?,
        group: '${e['area'] ?? ''}',
        chip: e['domain_title'] as String?,
        raw: e.cast<String, Object?>(),
      ),
  ]);
}
