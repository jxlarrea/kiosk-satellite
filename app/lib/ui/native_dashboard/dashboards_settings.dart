import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../app_container.dart';
import '../../core/command_registry.dart';
import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/settings/definitions.dart' as defs;
import '../kit.dart';
import '../mdi_icon.dart';
import '../toast.dart';
import 'fleet_errors.dart';
import 'home_template.dart';
import '../resized_image.dart';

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
            // What native dashboards are, said once at the top.
            SettingsCard(
              children: [
                IntroRow(
                  icon: const Icon(Icons.info_outline),
                  subtitle: l.nativeDashboardsIntro,
                ),
              ],
            ),
            SectionHeading(haText(context, 'Dashboards')),
            SettingsCard(
              children: [
                // The fleet's dashboards change through its leader.
                if (leader != null) WarnRow(l.nativeDashboardsFleetShared),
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
                  subtitle: Text(l.nativeDashboardsFromTemplateEntitiesHint),
                  onTap: () => _fromTemplate(context),
                ),
                SettingsRow(
                  leading: Icon(
                    Icons.file_open_outlined,
                    color: scheme.primary,
                  ),
                  title: Text(l.nativeDashboardsImport),
                  subtitle: Text(l.nativeDashboardsImportFileHint),
                  onTap: () => _importFile(context),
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
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Edits here, on the kiosk.
          IconButton(
            tooltip: l.commonEdit,
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _act(context, d, 'edit'),
          ),
          PopupMenuButton<String>(
            tooltip: MaterialLocalizations.of(context).showMenuTooltip,
            onSelected: (action) => _act(context, d, action),
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'default',
                child: Text(l.nativeDashboardsSetAsDefault),
              ),
              PopupMenuItem(
                value: 'link',
                child: Text(l.nativeDashboardsCopyLink),
              ),
              PopupMenuItem(
                value: 'export',
                child: Text(l.nativeDashboardsExport),
              ),
              PopupMenuItem(
                value: 'replace',
                child: Text(l.nativeDashboardsReplaceFromFile),
              ),
              PopupMenuItem(value: 'duplicate', child: Text(l.fleetDuplicate)),
              PopupMenuItem(value: 'rename', child: Text(l.fleetRename)),
              PopupMenuItem(
                value: 'delete',
                child: Text(
                  l.commonDelete,
                  style: TextStyle(color: scheme.error),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Export as file: asks whether the entity IDs go along, then saves the
  /// file where the system's save screen says.
  Future<void> _export(BuildContext context, NativeDashboard d) async {
    final l = l10n(context);
    final include = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.nativeDashboardsExportTitle),
        content: Text(l.nativeDashboardsExportText),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.nativeDashboardsExportLeaveOut),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.nativeDashboardsExportInclude),
          ),
        ],
      ),
    );
    if (include == null || !context.mounted) return;
    final r = await c.commands.execute('dashboardExport', {
      'id': d.id,
      'entityIds': include,
    });
    if (!context.mounted) return;
    _failed(context, r);
    final data = r.data;
    if (!r.ok || data is! Map) return;
    final bytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(data['file']),
    );
    // saveFile with bytes writes the file itself on Android.
    final saved = await FilePicker.platform.saveFile(
      fileName: '${data['name']}',
      type: FileType.custom,
      allowedExtensions: const ['json'],
      bytes: Uint8List.fromList(bytes),
    );
    if (saved != null && context.mounted) {
      showToast(context, title: l.nativeDashboardsExported);
    }
  }

  /// Import from file: the file, whether to keep its entity IDs when it
  /// has them, the name, then the skin it was made with and the plugins it
  /// needs. With [into], Replace from file: the file takes the place of
  /// that dashboard's views, cards and docks once confirmed, and the
  /// dashboard keeps its name and link.
  Future<void> _importFile(
    BuildContext context, {
    NativeDashboard? into,
  }) async {
    final l = l10n(context);
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
      withData: true,
    );
    final bytes = picked?.files.single.bytes;
    if (bytes == null || !context.mounted) return;
    Object? file;
    try {
      file = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      file = null;
    }
    if (file is! Map || file['format'] != 'kiosk-satellite-dashboard') {
      showToast(
        context,
        title: l.nativeDashboardsImportBadFile,
        kind: ToastKind.error,
      );
      return;
    }
    if (into != null) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l.nativeDashboardsReplaceTitle(into.title)),
          content: Text(l.nativeDashboardsReplaceText),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l.nativeDashboardsReplace),
            ),
          ],
        ),
      );
      if (yes != true || !context.mounted) return;
    }
    var entityIds = false;
    if (file['entities'] == true) {
      final use = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l.nativeDashboardsImportTitle),
          content: Text(l.nativeDashboardsImportText),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(l.commonCancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l.nativeDashboardsImportPick),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l.nativeDashboardsImportUse),
            ),
          ],
        ),
      );
      if (use == null || !context.mounted) return;
      entityIds = use;
    }
    final dashboard = file['dashboard'];
    // A dashboard replaced keeps its own name.
    final name =
        into?.title ??
        await _askName(
          context,
          l.nativeDashboardsImport,
          dashboard is Map ? '${dashboard['title'] ?? ''}' : '',
          l.nativeDashboardsCreate,
        );
    if (name == null || !context.mounted) return;
    final r = await c.commands.execute('dashboardImport', {
      'file': file,
      'title': name,
      'entityIds': entityIds,
      'id': ?into?.id,
    });
    if (!context.mounted) return;
    if (!r.ok) {
      showToast(
        context,
        title: switch (r.error) {
          'bad_file' => l.nativeDashboardsImportBadFile,
          'newer_file' => l.nativeDashboardsImportNewerFile,
          _ => dashboardErrorText(
            context,
            r.error,
            c.nativeDashboards.fleetLeader ?? '',
          ),
        },
        kind: ToastKind.error,
      );
      return;
    }
    final data = r.data;
    if (data is! Map) return;
    if (into != null) showToast(context, title: l.nativeDashboardsReplaced);
    if (data['missingPlugins'] case final List missing
        when missing.isNotEmpty) {
      showToast(
        context,
        title: l.nativeDashboardsImportMissingPlugins(missing.join(', ')),
        kind: ToastKind.warning,
        duration: const Duration(seconds: 8),
      );
    }
    await _offerSkin(context, data);
  }

  /// Offers the skin a new dashboard was made with, when another is worn.
  Future<void> _offerSkin(BuildContext context, Map data) async {
    final l = l10n(context);
    if (data['skin'] is! String || !context.mounted) return;
    final use = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.nativeDashboardsUseTemplateSkin('${data['skinName']}')),
        content: Text(l.nativeDashboardsUseTemplateSkinText),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.nativeDashboardsUseSkin),
          ),
        ],
      ),
    );
    if (use == true) {
      await c.settings.set(defs.nativeDashboardsTheme, data['skin'] as String);
    }
  }

  void _open(BuildContext context, NativeDashboard d) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    unawaited(c.commands.execute('openNativeDashboard', {'path': d.path}));
  }

  Future<void> _create(BuildContext context) async {
    final l = l10n(context);
    final name = await _askName(
      context,
      l.nativeDashboardsNew,
      '',
      l.nativeDashboardsCreate,
    );
    if (name == null || !context.mounted) return;
    final r = await c.commands.execute('dashboardCreate', {'title': name});
    if (context.mounted) _failed(context, r);
  }

  /// Start from template: the template, the name and what to do once the
  /// dashboard is made, one step after the other.
  Future<void> _fromTemplate(BuildContext context) async {
    final l = l10n(context);
    final plan = await showDialog<TemplatePlan>(
      context: context,
      builder: (context) =>
          TemplateWizard(choices: dashboardTemplateChoices(context)),
    );
    if (plan == null || !context.mounted) return;
    final r = await c.commands.execute('dashboardFromTemplate', {
      'title': plan.name,
      'template': plan.template,
    });
    if (!context.mounted) return;
    _failed(context, r);
    final data = r.data;
    if (!r.ok || data is! Map) return;
    // The skin the template is made for, when another one is worn.
    if (data['skin'] is String) {
      final use = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l.nativeDashboardsUseTemplateSkin('${data['skinName']}')),
          content: Text(l.nativeDashboardsUseTemplateSkinText),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l.nativeDashboardsUseSkin),
            ),
          ],
        ),
      );
      if (use == true) {
        await c.settings.set(
          defs.nativeDashboardsTheme,
          data['skin'] as String,
        );
      }
    }
    if (plan.setDefault && context.mounted) {
      final d = c.nativeDashboards.byPath('${data['path']}');
      if (d != null) await _setDefault(context, d);
    }
  }

  /// Makes [d] the dashboard the kiosk shows, and shows it: out of
  /// Settings, as the dashboard is what this was for.
  Future<void> _setDefault(BuildContext context, NativeDashboard d) async {
    final l = l10n(context);
    final r = await c.commands.execute('setDefaultNativeDashboard', {
      'path': d.path,
    });
    if (!context.mounted) return;
    if (!r.ok) {
      showToast(
        context,
        title: r.error == 'compass_full'
            ? l.nativeDashboardsCompassFull
            : dashboardErrorText(
                context,
                r.error,
                c.nativeDashboards.fleetLeader ?? '',
              ),
        kind: ToastKind.error,
      );
      return;
    }
    showToast(context, title: l.nativeDashboardsDefaultSet(d.title));
    Navigator.of(context).popUntil((route) => route.isFirst);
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
      case 'export':
        await _export(context, d);
      case 'replace':
        await _importFile(context, into: d);
      case 'default':
        await _setDefault(context, d);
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
    // A dashboard needs a name: the button waits for one.
    final name = await showDialog<String>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final named = controller.text.trim().isNotEmpty;
          void done() => Navigator.of(context).pop(controller.text.trim());
          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 400,
              child: TextField(
                controller: controller,
                autofocus: true,
                decoration: InputDecoration(labelText: l.calendarEditName),
                onSubmitted: (_) {
                  if (named) done();
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l.commonCancel),
              ),
              FilledButton(
                onPressed: named ? done : null,
                child: Text(confirm),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    return name == null || name.isEmpty ? null : name;
  }
}

/// What Start from template's wizard settles: the template, the name and
/// whether the new dashboard becomes the default.
typedef TemplatePlan = ({String template, String name, bool setDefault});

/// Start from template as one dialog in three steps: choose a template,
/// name the dashboard, then what to do once it is made. Mirrored in the
/// remote admin (native_dashboards.js, templateWizard), which also offers
/// to open the new dashboard in its editor.
class TemplateWizard extends StatefulWidget {
  const TemplateWizard({super.key, required this.choices});

  final List<DashboardTemplateChoice> choices;

  @override
  State<TemplateWizard> createState() => _TemplateWizardState();
}

class _TemplateWizardState extends State<TemplateWizard> {
  int _step = 0;
  String? _template;
  final _name = TextEditingController();
  bool _setDefault = true;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _ready => switch (_step) {
    0 => _template != null,
    1 => _name.text.trim().isNotEmpty,
    _ => true,
  };

  void _next() {
    if (!_ready) return;
    if (_step < 2) {
      setState(() => _step++);
      return;
    }
    Navigator.of(context).pop((
      template: _template!,
      name: _name.text.trim(),
      setDefault: _setDefault,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final choices = widget.choices;
    final title = switch (_step) {
      0 => l.nativeDashboardsChooseTemplate,
      1 => l.nativeDashboardsNameStep,
      _ => l.nativeDashboardsAfterCreating,
    };
    final Widget body = switch (_step) {
      0 => ListView(
        shrinkWrap: true,
        children: [
          for (final (i, t) in choices.indexed) ...[
            // Built-in first, then what plugins offer, each under its
            // heading.
            if (i == 0 || (choices[i - 1].plugin == null) != (t.plugin == null))
              Padding(
                padding: EdgeInsets.fromLTRB(24, i == 0 ? 4 : 14, 24, 4),
                child: Text(
                  t.plugin == null
                      ? l.nativeDashboardsTemplatesBuiltIn
                      : l.nativeDashboardsTemplatesPlugins,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.primary,
                  ),
                ),
              ),
            _templateRow(
              context,
              t,
              selected: _template == t.id,
              onTap: () => setState(() {
                _template = t.id;
                _step = 1;
              }),
            ),
          ],
        ],
      ),
      1 => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: TextField(
          controller: _name,
          autofocus: true,
          decoration: InputDecoration(labelText: l.calendarEditName),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _next(),
        ),
      ),
      _ => CheckboxListTile(
        value: _setDefault,
        onChanged: (v) => setState(() => _setDefault = v ?? false),
        title: Text(l.nativeDashboardsSetDefaultCheck),
        controlAffinity: ListTileControlAffinity.leading,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      ),
    };
    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.faceEnrollStepOf('${_step + 1}', '3'),
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(title),
        ],
      ),
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
      content: SizedBox(width: 480, child: body),
      actions: [
        TextButton(
          onPressed: _step == 0
              ? () => Navigator.of(context).pop()
              : () => setState(() => _step--),
          child: Text(_step == 0 ? l.commonCancel : l.commonBack),
        ),
        if (_step > 0)
          FilledButton(
            onPressed: _ready ? _next : null,
            child: Text(_step < 2 ? l.commonNext : l.nativeDashboardsCreate),
          ),
      ],
    );
  }
}

/// One template in the picker: its picture, name, what it has and the
/// plugin that offers it.
Widget _templateRow(
  BuildContext context,
  DashboardTemplateChoice t, {
  required bool selected,
  required VoidCallback onTap,
}) {
  final l = l10n(context);
  final scheme = Theme.of(context).colorScheme;
  // The one picked, when Back returns to the list.
  return Material(
    color: selected
        ? scheme.primary.withValues(alpha: 0.10)
        : Colors.transparent,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 96,
                height: 60,
                child: t.preview == null
                    ? ColoredBox(
                        color: scheme.primaryContainer,
                        child: Icon(
                          Icons.auto_awesome_mosaic_outlined,
                          color: scheme.onPrimaryContainer,
                        ),
                      )
                    : Image(
                        image: resizedMemoryImage(t.preview!, width: 288),
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            ColoredBox(color: scheme.surfaceContainerHighest),
                      ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.name, style: Theme.of(context).textTheme.titleMedium),
                  if (t.description.isNotEmpty)
                    Text(
                      t.description,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  if (t.plugin case final plugin?)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        children: [
                          Icon(
                            Icons.extension_outlined,
                            size: 14,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              l.nativeDashboardsTemplateFromPlugin(plugin),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.primary),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
