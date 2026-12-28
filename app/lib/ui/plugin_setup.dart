import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/messages.dart';
import '../managers/plugins/plugin_manager.dart';
import 'entity_picker.dart';
import 'kit.dart';
import 'toast.dart';

/// A run on a settings button or a choices refresh, as the host reports it:
/// run, state (running, success or error), message, code, origin and
/// confirm. Null when nothing ran since the plugin started.
Map? pluginSetupRun(PluginManager plugins, String pluginId, String target) =>
    ((plugins.setup.value[pluginId]?['runs'] as Map?)?[target]) as Map?;

/// The choices a plugin listed for a setting or a list row field, by its
/// key or dotted path, as the picker lists them. Null before it listed
/// any. Each list is converted once, however often rows redraw.
PickList? pluginChoiceList(PluginManager plugins, String pluginId, String key) {
  final choices = (plugins.setup.value[pluginId]?['choices'] as Map?)?[key];
  if (choices is! List) return null;
  return _choiceLists[choices] ??= _pickList(choices);
}

final _choiceLists = Expando<PickList>();

/// A choice shows its label, with its detail below and its value on the
/// right, the way an entity shows its state, and its category as a chip.
/// A plain choice with only a label shows its ID below instead. Groups
/// keep the order they first appear in.
PickList _pickList(List choices) {
  final items = [
    for (final choice in choices.whereType<Map>())
      PickItem(
        id: '${choice['id']}',
        name: '${choice['label']}',
        sub: choice['detail'] != null
            ? '${choice['detail']}'
            : choice['label'] == choice['id'] || _rich(choice)
            ? null
            : '${choice['id']}',
        subMono: choice['detail'] == null,
        state: choice['value'] as String?,
        group: '${choice['group'] ?? ''}',
        chip: choice['category'] as String?,
        icon: choice['icon'] as String?,
      ),
  ];
  return PickList(items, groupOrder: {for (final i in items) i.group}.toList());
}

bool _rich(Map choice) => [
  'group',
  'value',
  'category',
  'icon',
].any((field) => choice[field] != null);

/// The picker for the choices at [key], with group headings once any
/// choice has a group and chips once they hold two categories.
PickSpec pluginChoiceSpec(
  BuildContext context,
  PluginManager plugins,
  String pluginId,
  String key, {
  String? emptyText,
}) => PickSpec(
  key: 'pluginChoices:$pluginId:$key',
  // The picker loads the list as it opens, so it starts on the latest. A
  // plugin that has not listed any yet has an empty list, not one that
  // failed to load, so the picker says so instead of blaming Home Assistant.
  loader: () async =>
      pluginChoiceList(plugins, pluginId, key) ?? const PickList([]),
  searchHint: pluginText(context, 'Search'),
  noGroup: '',
  headings:
      pluginChoiceList(
        plugins,
        pluginId,
        key,
      )?.items.any((i) => i.group.isNotEmpty) ??
      false,
  byGroupName: false,
  emptyText: (context) => _emptyText(context, emptyText),
);

/// Starts a run, with the toast every other plugin action shows when the
/// host refuses it.
Future<void> startPluginSetup(
  BuildContext context,
  PluginManager plugins,
  String pluginId, {
  required String target,
  required String key,
}) async {
  try {
    await plugins.runSetup(pluginId, target: target, key: key);
  } catch (error) {
    if (context.mounted) {
      showToast(
        context,
        title: pluginText(context, 'Plugin'),
        message: pluginError(context, '$error'),
        kind: ToastKind.error,
      );
    }
  }
}

/// A run's validated http or https link, or null when the run carries none.
({Uri uri, String url, String? label})? pluginSetupLink(Map? run) {
  if (run == null || run['code'] == 'timeout') return null;
  final raw = run['link'];
  if (raw is! Map) return null;
  final url = raw['url'];
  if (url is! String || url.isEmpty || url.length > 2000) return null;
  if (url.codeUnits.any((c) => c <= 0x20)) return null;
  final schemeEnd = url.indexOf('://');
  if (schemeEnd <= 0) return null;
  final rest = url.substring(schemeEnd + 3);
  final authorityEnd = rest.indexOf(RegExp(r'[/?#]'));
  final authority = authorityEnd < 0 ? rest : rest.substring(0, authorityEnd);
  if (authority.isEmpty || authority.contains('@')) return null;
  final uri = Uri.tryParse(url);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      !uri.hasAuthority ||
      uri.userInfo.isNotEmpty ||
      uri.host.isEmpty ||
      (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
    return null;
  }
  final rawLabel = raw['label'];
  final label = rawLabel is String && !rawLabel.codeUnits.any((c) => c < 0x20)
      ? rawLabel.trim()
      : '';
  final clamped = label.length > 40 ? label.substring(0, 40) : label;
  return (uri: uri, url: url, label: clamped.isEmpty ? null : clamped);
}

/// The line under a run's row: its progress or outcome, in error color
/// when it failed, plus any validated link actions. Null while there is
/// nothing to say.
Widget? pluginSetupStatus(BuildContext context, Map? run) {
  if (run == null) return null;
  final timeout = run['code'] == 'timeout';
  final text = timeout
      ? pluginText(context, 'The plugin did not answer in time.')
      : '${run['message'] ?? ''}';
  final link = pluginSetupLink(run);
  if (text.isEmpty && link == null) return null;
  final line = text.isEmpty
      ? null
      : Text(
          text,
          style: run['state'] == 'error'
              ? TextStyle(color: Theme.of(context).colorScheme.error)
              : null,
        );
  if (link == null) return line;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      ?line,
      Padding(
        padding: EdgeInsets.only(top: line == null ? 4 : 8),
        child: _PluginSetupLinkActions(
          uri: link.uri,
          url: link.url,
          label: link.label,
        ),
      ),
    ],
  );
}

class _PluginSetupLinkActions extends StatefulWidget {
  const _PluginSetupLinkActions({
    required this.uri,
    required this.url,
    required this.label,
  });

  final Uri uri;
  final String url;
  final String? label;

  @override
  State<_PluginSetupLinkActions> createState() =>
      _PluginSetupLinkActionsState();
}

class _PluginSetupLinkActionsState extends State<_PluginSetupLinkActions> {
  bool _copied = false;
  Timer? _reset;

  @override
  void didUpdateWidget(covariant _PluginSetupLinkActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url && _copied) {
      _reset?.cancel();
      _copied = false;
    }
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _open() async {
    var opened = false;
    try {
      opened = await launchUrl(
        widget.uri,
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!opened && mounted) {
      showToast(
        context,
        title: pluginText(context, 'Plugin'),
        message: pluginText(context, 'Could not open this link.'),
        kind: ToastKind.error,
      );
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.url));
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
    final scheme = Theme.of(context).colorScheme;
    final openLabel = widget.label ?? pluginText(context, 'Open link');
    final copyLabel = pluginText(context, 'Copy link');
    final baseStyle = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final maxLabelWidth = box.maxWidth.isFinite
            ? math.max(40.0, box.maxWidth - 52.0)
            : double.infinity;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Tooltip(
              message: widget.url,
              child: OutlinedButton.icon(
                key: const ValueKey('plugin-setup-open-link'),
                style: baseStyle,
                onPressed: _open,
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxLabelWidth),
                  child: Text(
                    openLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
            OutlinedButton.icon(
              key: const ValueKey('plugin-setup-copy-link'),
              style: _copied
                  ? baseStyle.copyWith(
                      foregroundColor: WidgetStatePropertyAll(scheme.primary),
                      side: WidgetStatePropertyAll(
                        BorderSide(color: scheme.primary),
                      ),
                    )
                  : baseStyle,
              onPressed: _copy,
              icon: Icon(
                _copied ? Icons.check_rounded : Icons.copy_rounded,
                size: 16,
              ),
              label: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxLabelWidth),
                child: Text(
                  copyLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

Widget _spinner() => const SizedBox(
  width: 20,
  height: 20,
  child: CircularProgressIndicator(strokeWidth: 2),
);

/// A manifest button: its title and description, the run's progress or
/// outcome below, and the button, or Cancel while it runs. A button with a
/// confirm block asks first.
class PluginSetupButtonRow extends StatelessWidget {
  const PluginSetupButtonRow({
    super.key,
    required this.plugins,
    required this.pluginId,
    required this.button,
    required this.running,
  });

  final PluginManager plugins;
  final String pluginId;
  final Map button;

  /// The plugin is running, so it can answer.
  final bool running;

  Future<void> _press(BuildContext context) async {
    final confirm = button['confirm'];
    if (confirm is Map) {
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('${confirm['title']}'),
          content: SizedBox(width: 420, child: Text('${confirm['message']}')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(pluginText(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('${confirm['confirmLabel']}'),
            ),
          ],
        ),
      );
      if (go != true || !context.mounted) return;
    }
    await startPluginSetup(
      context,
      plugins,
      pluginId,
      target: 'button',
      key: '${button['id']}',
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: plugins.setup,
    builder: (context, _, _) {
      final run = pluginSetupRun(plugins, pluginId, 'button:${button['id']}');
      final busy = run?['state'] == 'running';
      final status = pluginSetupStatus(context, run);
      final description = button['description'] as String?;
      return SettingsRow(
        title: Text('${button['title']}'),
        enabled: running,
        subtitle: description == null && status == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [if (description != null) Text(description), ?status],
              ),
        trailing: busy
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _spinner(),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: () => unawaited(
                      plugins
                          .cancelSetup(pluginId, '${run!['run']}')
                          .catchError((_) {}),
                    ),
                    child: Text(pluginText(context, 'Cancel')),
                  ),
                ],
              )
            : OutlinedButton(
                onPressed: running ? () => _press(context) : null,
                child: Text('${button['label']}'),
              ),
      );
    },
  );
}

/// What a choices setting says before the plugin lists any: the plugin's own
/// words from the manifest, else that it has none yet.
String _emptyText(BuildContext context, String? text) =>
    text != null && text.isNotEmpty
    ? text
    : pluginText(context, 'No choices yet. Refresh to look for them.');

/// The pieces of a choices control: the picked choice by its label,
/// Refresh to have the plugin look again (a spinner that cancels while it
/// looks), whether the saved choice is no longer listed and the refresh's
/// progress or outcome.
({Widget field, Widget refresh, bool missing, Widget? status}) _choiceParts(
  BuildContext context, {
  required PluginManager plugins,
  required String pluginId,
  required String path,
  required String title,
  required String value,
  required bool running,
  required bool enabled,
  required ValueChanged<String> onPick,
  String? emptyText,
}) {
  final list = pluginChoiceList(plugins, pluginId, path);
  final run = pluginSetupRun(plugins, pluginId, 'choices:$path');
  final busy = run?['state'] == 'running';
  // The plugin turned it off, such as while its device cannot be reached.
  final off =
      (plugins.setup.value[pluginId]?['choicesOff'] as List?)?.contains(path) ??
      false;
  final status =
      pluginSetupStatus(context, run) ??
      (running && (list == null || list.items.isEmpty)
          ? Text(_emptyText(context, emptyText))
          : null);
  final field = PickField(
    value: value,
    list: list,
    placeholder: deviceText(context, 'Not set'),
    enabled: enabled && !off,
    onTap: () async {
      final outcome = await showItemPicker(
        context,
        title: title,
        spec: pluginChoiceSpec(
          context,
          plugins,
          pluginId,
          path,
          emptyText: emptyText,
        ),
        selected: value.isEmpty ? null : value,
        allowClear: true,
      );
      if (outcome != null && (outcome.id ?? '') != value) {
        onPick(outcome.id ?? '');
      }
    },
  );
  final refresh = busy
      ? IconButton(
          tooltip: pluginText(context, 'Cancel'),
          icon: _spinner(),
          onPressed: () => unawaited(
            plugins.cancelSetup(pluginId, '${run!['run']}').catchError((_) {}),
          ),
        )
      : IconButton(
          tooltip: pluginText(context, 'Refresh'),
          icon: const Icon(Icons.refresh),
          onPressed: running && !off
              ? () => startPluginSetup(
                  context,
                  plugins,
                  pluginId,
                  target: 'choices',
                  key: path,
                )
              : null,
        );
  return (
    field: field,
    refresh: refresh,
    missing: PickField.missing(value, list),
    status: status,
  );
}

Widget _noLongerListed(BuildContext context) => Text(
  pluginText(context, 'This choice is no longer listed.'),
  style: TextStyle(color: Theme.of(context).colorScheme.error),
);

/// A text setting whose choices the plugin lists: the picked choice by its
/// label, Refresh to have the plugin look again, and the refresh's
/// progress or outcome below. The setting stores the choice's id.
class PluginChoiceRow extends StatelessWidget {
  const PluginChoiceRow({
    super.key,
    required this.plugins,
    required this.pluginId,
    required this.setting,
    required this.value,
    required this.running,
    required this.enabled,
    required this.onPick,
  });

  final PluginManager plugins;
  final String pluginId;
  final Map setting;
  final String value;
  final bool running;
  final bool enabled;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: plugins.setup,
    builder: (context, _, _) {
      final parts = _choiceParts(
        context,
        plugins: plugins,
        pluginId: pluginId,
        path: '${setting['key']}',
        title: '${setting['title']}',
        value: value,
        running: running,
        enabled: enabled,
        onPick: onPick,
        emptyText: setting['emptyText'] as String?,
      );
      final description = setting['description'] as String?;
      return SettingsRow(
        title: Text('${setting['title']}'),
        stack: true,
        enabled: enabled,
        subtitle: description == null && parts.status == null && !parts.missing
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (parts.missing) _noLongerListed(context),
                  if (description != null) Text(description),
                  ?parts.status,
                ],
              ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            tightPane(context)
                ? Flexible(child: parts.field)
                : SizedBox(width: 300, child: parts.field),
            parts.refresh,
          ],
        ),
      );
    },
  );
}

/// A list row field whose choices the plugin lists, in the row editor: the
/// same picker and Refresh as [PluginChoiceRow], with the warning and the
/// refresh's progress below. [path] is the field's dotted path, such as
/// `panels.tiles.sensor`.
class PluginChoiceField extends StatelessWidget {
  const PluginChoiceField({
    super.key,
    required this.plugins,
    required this.pluginId,
    required this.path,
    required this.title,
    required this.value,
    required this.running,
    required this.onPick,
    this.emptyText,
  });

  final PluginManager plugins;
  final String pluginId;
  final String path;
  final String title;
  final String value;
  final bool running;
  final ValueChanged<String> onPick;

  /// What the picker says before the plugin lists any choices.
  final String? emptyText;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: plugins.setup,
    builder: (context, _, _) {
      final parts = _choiceParts(
        context,
        plugins: plugins,
        pluginId: pluginId,
        path: path,
        title: title,
        value: value,
        running: running,
        enabled: true,
        onPick: onPick,
        emptyText: emptyText,
      );
      final note = Theme.of(context).textTheme.bodySmall?.copyWith(
        fontSize: 12.5,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(child: parts.field),
              parts.refresh,
            ],
          ),
          if (parts.missing || parts.status != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: DefaultTextStyle.merge(
                style: note,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (parts.missing) _noLongerListed(context),
                    ?parts.status,
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// Asks the questions a plugin poses during runs started on this device,
/// and cancels those runs when the page closes. The remote admin answers
/// its own.
class PluginSetupPrompts {
  PluginSetupPrompts(this.plugins, this.pluginId);

  final PluginManager plugins;
  final String pluginId;
  final _asked = <String>{};
  BuildContext? _context;

  void attach(BuildContext context) {
    _context = context;
    plugins.setup.addListener(_check);
    _check();
  }

  void _check() {
    final context = _context;
    if (context == null || !context.mounted) return;
    final runs = plugins.setup.value[pluginId]?['runs'] as Map? ?? const {};
    for (final run in runs.values.whereType<Map>()) {
      final confirm = run['confirm'];
      if (run['origin'] != 'device' || confirm is! Map) continue;
      // One dialog per question. A run asks again under a new title.
      final id = '${run['run']}/${confirm['title']}/${confirm['message']}';
      if (!_asked.add(id)) continue;
      unawaited(_ask(context, '${run['run']}', confirm));
    }
  }

  Future<void> _ask(BuildContext context, String run, Map confirm) async {
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _PluginSetupQuestion(
        plugins: plugins,
        pluginId: pluginId,
        run: run,
        confirm: confirm,
      ),
    );
    if (accepted == null) return;
    try {
      await plugins.answerSetup(pluginId, run, accepted: accepted);
    } catch (_) {
      // The run ended while the question was open.
    }
  }

  void detach() {
    plugins.setup.removeListener(_check);
    _context = null;
    final runs = plugins.setup.value[pluginId]?['runs'] as Map? ?? const {};
    for (final run in runs.values.whereType<Map>()) {
      if (run['origin'] == 'device' && run['state'] == 'running') {
        unawaited(
          plugins.cancelSetup(pluginId, '${run['run']}').catchError((_) {}),
        );
      }
    }
  }
}

/// The plugin's question, closed without an answer once the run moves on.
class _PluginSetupQuestion extends StatefulWidget {
  const _PluginSetupQuestion({
    required this.plugins,
    required this.pluginId,
    required this.run,
    required this.confirm,
  });

  final PluginManager plugins;
  final String pluginId;
  final String run;
  final Map confirm;

  @override
  State<_PluginSetupQuestion> createState() => _PluginSetupQuestionState();
}

class _PluginSetupQuestionState extends State<_PluginSetupQuestion> {
  var _closed = false;

  @override
  void initState() {
    super.initState();
    widget.plugins.setup.addListener(_check);
  }

  @override
  void dispose() {
    widget.plugins.setup.removeListener(_check);
    super.dispose();
  }

  void _check() {
    final runs =
        widget.plugins.setup.value[widget.pluginId]?['runs'] as Map? ??
        const {};
    final waiting = runs.values.whereType<Map>().any(
      (r) => r['run'] == widget.run && r['confirm'] is Map,
    );
    if (!waiting) _close(null);
  }

  void _close(bool? accepted) {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(accepted);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('${widget.confirm['title']}'),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(child: Text('${widget.confirm['message']}')),
    ),
    actions: [
      TextButton(
        onPressed: () => _close(false),
        child: Text(pluginText(context, 'Cancel')),
      ),
      FilledButton(
        onPressed: () => _close(true),
        child: Text('${widget.confirm['confirmLabel']}'),
      ),
    ],
  );
}
