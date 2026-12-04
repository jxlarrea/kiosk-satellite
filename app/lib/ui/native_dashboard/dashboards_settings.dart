import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../app_container.dart';
import '../../core/events.dart';
import '../../l10n/messages.dart';
import '../../managers/kiosk/kiosk_link.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/settings/definitions.dart' as defs;
import '../kit.dart';
import '../mdi_icon.dart';
import '../toast.dart';

/// Settings > Native Dashboards: the dashboards on this kiosk, each with
/// its link, and the ways to make one: blank, from Home Assistant's areas,
/// or imported from a Home Assistant dashboard. Mirrored on the remote's
/// page (native_dashboards.js).
class NativeDashboardsPanel extends StatefulWidget {
  const NativeDashboardsPanel({super.key, required this.container});

  final AppContainer container;

  @override
  State<NativeDashboardsPanel> createState() => _NativeDashboardsPanelState();
}

class _NativeDashboardsPanelState extends State<NativeDashboardsPanel> {
  StreamSubscription<SettingChanged>? _settings;

  AppContainer get c => widget.container;

  @override
  void initState() {
    super.initState();
    // The start dashboard's tag follows the start URL.
    _settings = c.bus.on<SettingChanged>().listen((e) {
      if (e.key == defs.startUrl.key && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    unawaited(_settings?.cancel());
    super.dispose();
  }

  /// The path of the native dashboard the kiosk starts on, or null.
  String? get _startPath {
    final link = kioskLinkAction(c.settings.get(defs.startUrl));
    return link?['type'] == 'native_dashboard' ? link!['path'] as String : null;
  }

  Future<CommandResultLike> _run(String name, Map<String, Object?> p) async {
    final r = await c.commands.execute(name, p);
    return (ok: r.ok, data: r.data, error: r.error);
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    return ValueListenableBuilder<Map<String, NativeDashboard>>(
      valueListenable: c.nativeDashboards.dashboards,
      builder: (context, all, _) {
        final list = all.values.toList()
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
        final start = _startPath;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(haText(context, 'Dashboards')),
            SettingsCard(
              children: [
                if (list.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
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
                          style: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                for (final d in list) _row(context, d, d.path == start),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => _create(context),
                    icon: const Icon(Icons.add),
                    label: Text(l.nativeDashboardsNew),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _import(context),
                    icon: const Icon(Icons.download_outlined),
                    label: Text(l.nativeDashboardsImport),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _row(BuildContext context, NativeDashboard d, bool isStart) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final views = d.views.length;
    final link = 'ks://dashboard/${d.path}';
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
      title: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(d.title),
          if (isStart)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(100),
              ),
              child: Text(
                l.nativeDashboardsStart,
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ),
        ],
      ),
      subtitle: Text(
        '$link · ${views == 1 ? haText(context, '1 view') : l.dashboardPickerViewCount('$views')}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _open(context, d),
      trailing: PopupMenuButton<String>(
        tooltip: MaterialLocalizations.of(context).showMenuTooltip,
        onSelected: (action) => _act(context, d, action),
        itemBuilder: (context) => [
          PopupMenuItem(value: 'open', child: Text(l.kioskOpen)),
          PopupMenuItem(value: 'link', child: Text(l.nativeDashboardsCopyLink)),
          PopupMenuItem(value: 'duplicate', child: Text(l.fleetDuplicate)),
          if (!isStart)
            PopupMenuItem(value: 'start', child: Text(l.nativeDashboardsStart)),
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

  Future<void> _act(
    BuildContext context,
    NativeDashboard d,
    String action,
  ) async {
    final l = l10n(context);
    switch (action) {
      case 'open':
        _open(context, d);
      case 'link':
        await Clipboard.setData(
          ClipboardData(text: 'ks://dashboard/${d.path}'),
        );
        if (context.mounted) {
          showToast(context, title: l.nativeDashboardsLinkCopied);
        }
      case 'duplicate':
        final name = await _askName(context, l.fleetDuplicate, '${d.title} 2');
        if (name != null) {
          await _run('dashboardDuplicate', {'id': d.id, 'title': name});
        }
      case 'start':
        await c.settings.setFromJson(
          defs.startUrl.key,
          'ks://dashboard/${d.path}',
        );
      case 'rename':
        final name = await _askName(context, l.fleetRename, d.title);
        if (name != null && name != d.title) {
          await _run('dashboardRename', {'id': d.id, 'title': name});
        }
      case 'delete':
        final sure = await showConfirmDialog(
          context,
          title: l.nativeDashboardsDeleteTitle(d.title),
          message: l.nativeDashboardsDeleteText,
          confirmLabel: l.commonDelete,
          destructive: true,
        );
        if (sure) await _run('dashboardDelete', {'id': d.id});
    }
  }

  /// A name, or null when cancelled.
  Future<String?> _askName(
    BuildContext context,
    String title,
    String initial,
  ) async {
    final l = l10n(context);
    final controller = TextEditingController(text: initial);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: l.calendarEditName),
          onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(l.commonSave),
          ),
        ],
      ),
    );
    controller.dispose();
    return name == null || name.isEmpty ? null : name;
  }

  Future<void> _create(BuildContext context) async {
    final made = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _NewDashboardDialog(run: _run),
    );
    if (made == null) return;
    await _run('dashboardCreate', made);
  }

  Future<void> _import(BuildContext context) async {
    final l = l10n(context);
    final picked = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _ImportDialog(run: _run),
    );
    if (picked == null) return;
    final r = await _run('dashboardImport', picked);
    if (!context.mounted) return;
    if (!r.ok) {
      showToast(
        context,
        title: r.error == 'builds its own views'
            ? l.nativeDashboardsOwnViews
            : haText(context, 'Could not reach Home Assistant'),
        kind: ToastKind.error,
      );
      return;
    }
    final missing = (r.data as Map?)?['unsupported'];
    if (missing is Map && missing.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('${picked['title']}'),
          content: Text(l.nativeDashboardsUnsupported(missing.keys.join(', '))),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l.commonOk),
            ),
          ],
        ),
      );
    }
  }
}

/// A command's outcome, for the dialogs.
typedef CommandResultLike = ({bool ok, Object? data, String? error});

typedef _Run =
    Future<CommandResultLike> Function(String name, Map<String, Object?> p);

/// New dashboard: a name, and blank or generated from the areas picked.
/// Pops the dashboardCreate parameters, or null.
class _NewDashboardDialog extends StatefulWidget {
  const _NewDashboardDialog({required this.run});

  final _Run run;

  @override
  State<_NewDashboardDialog> createState() => _NewDashboardDialogState();
}

class _NewDashboardDialogState extends State<_NewDashboardDialog> {
  final _name = TextEditingController();
  String _from = 'blank';

  /// The areas with something to place, null while they load, and whether
  /// they could not be read.
  List<({String id, String name, int count})>? _areas;
  bool _failed = false;
  final _picked = <String>{};

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _loadAreas() async {
    final r = await widget.run('dashboardAreas', const {});
    if (!mounted) return;
    final list = (r.data as Map?)?['areas'];
    setState(() {
      _failed = !r.ok || list is! List;
      _areas = [
        if (list is List)
          for (final a in list)
            if (a is Map)
              (
                id: '${a['id']}',
                name: '${a['name']}',
                count: (a['count'] as num?)?.toInt() ?? 0,
              ),
      ];
      _picked
        ..clear()
        ..addAll(_areas!.map((a) => a.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(color: scheme.onSurfaceVariant, fontSize: 13);
    final ready =
        _name.text.trim().isNotEmpty &&
        (_from == 'blank' || _picked.isNotEmpty);
    Widget choice(String value, String title, String hint) =>
        RadioListTile<String>(
          contentPadding: EdgeInsets.zero,
          value: value,
          title: Text(title),
          subtitle: Text(hint),
        );
    return AlertDialog(
      title: Text(l.nativeDashboardsNew),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                decoration: InputDecoration(labelText: l.calendarEditName),
              ),
              const SizedBox(height: 16),
              Text(l.nativeDashboardsStartFrom, style: muted),
              RadioGroup<String>(
                groupValue: _from,
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _from = v);
                  if (v == 'areas' && _areas == null) unawaited(_loadAreas());
                },
                child: Column(
                  children: [
                    choice(
                      'blank',
                      l.nativeDashboardsBlank,
                      l.nativeDashboardsBlankHint,
                    ),
                    choice(
                      'areas',
                      l.nativeDashboardsAreas,
                      l.nativeDashboardsAreasHint,
                    ),
                  ],
                ),
              ),
              if (_from == 'areas') ...[
                if (_areas == null)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_failed)
                  Text(
                    haText(context, 'Could not reach Home Assistant'),
                    style: muted,
                  )
                else if (_areas!.isEmpty)
                  Text(l.nativeDashboardsNoAreas, style: muted)
                else ...[
                  for (final a in _areas!)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: _picked.contains(a.id),
                      title: Text(a.name),
                      secondary: Text('${a.count}', style: muted),
                      onChanged: (on) => setState(
                        () => on == true
                            ? _picked.add(a.id)
                            : _picked.remove(a.id),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(l.nativeDashboardsAreasHelp, style: muted),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: ready
              ? () => Navigator.of(context).pop({
                  'title': _name.text.trim(),
                  'from': _from,
                  if (_from == 'areas')
                    'areas': [
                      for (final a in _areas!)
                        if (_picked.contains(a.id)) a.id,
                    ],
                  'sensors_title': l.nativeDashboardsSensors,
                })
              : null,
          child: Text(l.nativeDashboardsCreate),
        ),
      ],
    );
  }
}

/// Import from Home Assistant: one of its dashboards and the copy's name.
/// Pops the dashboardImport parameters, or null.
class _ImportDialog extends StatefulWidget {
  const _ImportDialog({required this.run});

  final _Run run;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  final _name = TextEditingController();
  List<({String path, String title})>? _dashboards;
  bool _failed = false;
  String? _picked;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
    unawaited(_load());
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final r = await widget.run('haListDashboards', const {});
    if (!mounted) return;
    final list = r.data;
    setState(() {
      _failed = !r.ok || list is! List;
      // Home Assistant's own dashboards: not the native ones, apps, its
      // built-in pages or the custom pages.
      _dashboards = [
        if (list is List)
          for (final d in list)
            if (d is Map &&
                d['native'] != true &&
                d['app'] != true &&
                d['builtIn'] != true &&
                d['custom'] != true)
              (
                path: '${d['url_path']}',
                title: '${d['title'] ?? d['url_path']}',
              ),
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final muted = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 13,
    );
    final list = _dashboards;
    return AlertDialog(
      title: Text(l.nativeDashboardsImport),
      content: SizedBox(
        width: 440,
        child: list == null
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            : _failed
            ? Text(
                haText(context, 'Could not reach Home Assistant'),
                style: muted,
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l.nativeDashboardsPickDashboard, style: muted),
                    RadioGroup<String>(
                      groupValue: _picked,
                      onChanged: (v) => setState(() {
                        _picked = v;
                        _name.text = list.firstWhere((d) => d.path == v).title;
                      }),
                      child: Column(
                        children: [
                          for (final d in list)
                            RadioListTile<String>(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              value: d.path,
                              title: Text(d.title),
                              subtitle: Text('/${d.path}'),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _name,
                      decoration: InputDecoration(
                        labelText: l.calendarEditName,
                      ),
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: _picked != null && _name.text.trim().isNotEmpty
              ? () => Navigator.of(
                  context,
                ).pop({'url_path': _picked, 'title': _name.text.trim()})
              : null,
          child: Text(l.commonImport),
        ),
      ],
    );
  }
}
