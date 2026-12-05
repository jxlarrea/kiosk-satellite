import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../app_container.dart';
import '../../core/command_registry.dart';
import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../kit.dart';
import '../mdi_icon.dart';
import '../toast.dart';
import 'fleet_errors.dart';

/// Settings > Native Dashboards: the dashboards on this kiosk, each with
/// its link and a menu, and a row at the end that makes a new one. Mirrored
/// on the remote's page (native_dashboards.js).
class NativeDashboardsPanel extends StatelessWidget {
  const NativeDashboardsPanel({super.key, required this.container});

  final AppContainer container;

  AppContainer get c => container;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final manager = c.nativeDashboards;
    return ListenableBuilder(
      listenable: Listenable.merge([manager.dashboards, manager.fleetChanges]),
      builder: (context, _) {
        final all = manager.dashboards.value;
        final leader = manager.fleetLeader;
        final list = all.values.toList()
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(haText(context, 'Dashboards')),
            SettingsCard(
              children: [
                // The fleet's dashboards change through its leader.
                if (leader != null)
                  SettingsRow(
                    leading: Icon(Icons.hub_outlined, color: scheme.primary),
                    title: Text(l.nativeDashboardsFleetShared(leader)),
                  ),
                if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.nativeDashboardsEmptyTitle,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l.nativeDashboardsEmptyText,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                for (final d in list) _row(context, d),
                SettingsRow(
                  leading: Icon(Icons.add, color: scheme.primary),
                  title: Text(l.nativeDashboardsNew),
                  subtitle: Text(l.nativeDashboardsNewHint),
                  onTap: () => _create(context),
                ),
                SettingsRow(
                  leading: Icon(
                    Icons.auto_awesome_mosaic_outlined,
                    color: scheme.primary,
                  ),
                  title: Text(l.nativeDashboardsFromTemplate),
                  subtitle: Text(l.nativeDashboardsFromTemplateHint),
                  onTap: () => _create(context, template: true),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _row(BuildContext context, NativeDashboard d) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final views = d.views.length;
    return SettingsRow(
      leading: SizedBox.square(
        dimension: 24,
        child: d.icon == null
            ? SvgPicture.asset(
                'assets/svg/kiosk-satellite.svg',
                colorFilter: ColorFilter.mode(scheme.primary, BlendMode.srcIn),
              )
            : MdiIcon(
                name: d.icon!,
                size: 24,
                color: scheme.primary,
                fallback: Icons.dashboard_outlined,
              ),
      ),
      title: Text(d.title),
      subtitle: Text(
        'ks://dashboard/${d.path} · '
        '${views == 1 ? haText(context, '1 view') : l.dashboardPickerViewCount('$views')}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _open(context, d),
      trailing: PopupMenuButton<String>(
        tooltip: MaterialLocalizations.of(context).showMenuTooltip,
        onSelected: (action) => _act(context, d, action),
        itemBuilder: (context) => [
          PopupMenuItem(value: 'open', child: Text(l.kioskOpen)),
          PopupMenuItem(value: 'edit', child: Text(l.commonEdit)),
          PopupMenuItem(value: 'link', child: Text(l.nativeDashboardsCopyLink)),
          PopupMenuItem(value: 'duplicate', child: Text(l.fleetDuplicate)),
          PopupMenuItem(value: 'rename', child: Text(l.fleetRename)),
          PopupMenuItem(
            value: 'delete',
            child: Text(l.commonDelete, style: TextStyle(color: scheme.error)),
          ),
        ],
      ),
    );
  }

  void _open(BuildContext context, NativeDashboard d) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    unawaited(c.commands.execute('openNativeDashboard', {'path': d.path}));
  }

  Future<void> _create(BuildContext context, {bool template = false}) async {
    final l = l10n(context);
    final name = await _askName(
      context,
      template ? l.nativeDashboardsFromTemplate : l.nativeDashboardsNew,
      '',
      l.nativeDashboardsCreate,
    );
    if (name == null) return;
    final r = await c.commands.execute(
      template ? 'dashboardFromTemplate' : 'dashboardCreate',
      {'title': name},
    );
    if (context.mounted) _failed(context, r);
  }

  /// Says why a command failed, when it did.
  void _failed(BuildContext context, CommandResult r) {
    if (r.ok || !context.mounted) return;
    showToast(
      context,
      title: dashboardErrorText(
        context,
        r.error,
        c.nativeDashboards.fleetLeader ?? '',
      ),
      kind: ToastKind.error,
    );
  }

  Future<void> _act(
    BuildContext context,
    NativeDashboard d,
    String action,
  ) async {
    final l = l10n(context);
    switch (action) {
      case 'open':
        _open(context, d);
      case 'edit':
        // The fleet's dashboards change only while its leader answers.
        final why = await c.nativeDashboards.whyReadOnly();
        if (!context.mounted) return;
        if (why != null) {
          _failed(context, CommandResult.fail(why.message));
          return;
        }
        Navigator.of(context).popUntil((route) => route.isFirst);
        unawaited(c.commands.execute('editNativeDashboard', {'path': d.path}));
      case 'link':
        await Clipboard.setData(
          ClipboardData(text: 'ks://dashboard/${d.path}'),
        );
        if (context.mounted) {
          showToast(context, title: l.nativeDashboardsLinkCopied);
        }
      case 'duplicate':
        final name = await _askName(
          context,
          l.fleetDuplicate,
          '${d.title} 2',
          l.commonSave,
        );
        if (name != null) {
          final r = await c.commands.execute('dashboardDuplicate', {
            'id': d.id,
            'title': name,
          });
          if (context.mounted) _failed(context, r);
        }
      case 'rename':
        final name = await _askName(
          context,
          l.fleetRename,
          d.title,
          l.commonSave,
        );
        if (name != null && name != d.title) {
          final r = await c.commands.execute('dashboardRename', {
            'id': d.id,
            'title': name,
          });
          if (context.mounted) _failed(context, r);
        }
      case 'delete':
        final sure = await showConfirmDialog(
          context,
          title: l.nativeDashboardsDeleteTitle(d.title),
          message: l.nativeDashboardsDeleteText,
          confirmLabel: l.commonDelete,
          destructive: true,
        );
        if (sure) {
          final r = await c.commands.execute('dashboardDelete', {'id': d.id});
          if (context.mounted) _failed(context, r);
        }
    }
  }

  /// A name, or null when cancelled or left empty.
  Future<String?> _askName(
    BuildContext context,
    String title,
    String initial,
    String confirm,
  ) async {
    final l = l10n(context);
    final controller = TextEditingController(text: initial);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 400,
          child: TextField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(labelText: l.calendarEditName),
            onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(confirm),
          ),
        ],
      ),
    );
    controller.dispose();
    return name == null || name.isEmpty ? null : name;
  }
}
