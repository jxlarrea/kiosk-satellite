import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../app_container.dart';
import '../core/events.dart';
import '../l10n/messages.dart';
import '../managers/settings/definitions.dart' as defs;
import 'kit.dart';
import 'theme.dart';

/// Row and optional expiration notice for the mTLS client certificate on
/// `SetupScreen` Step 2.
class HaClientCertTile extends StatefulWidget {
  const HaClientCertTile({
    super.key,
    required this.container,
    this.isSetup = false,
    this.urlOverride,
    this.onChanged,
  });

  final AppContainer container;
  final bool isSetup;
  final String? urlOverride;
  final VoidCallback? onChanged;

  @override
  State<HaClientCertTile> createState() => _HaClientCertTileState();
}

class _HaClientCertTileState extends State<HaClientCertTile> {
  StreamSubscription<HaClientIdentityChanged>? _certSub;
  StreamSubscription<SettingChanged>? _settingsSub;
  Map<String, Object?> _info = const {'configured': false};

  @override
  void initState() {
    super.initState();
    _info = widget.container.settings.clientTls.currentPublicInfo;
    unawaited(_refresh());
    _certSub = widget.container.bus.on<HaClientIdentityChanged>().listen((_) {
      if (!mounted) return;
      setState(() {
        _info = widget.container.settings.clientTls.currentPublicInfo;
      });
      widget.onChanged?.call();
    });
    _settingsSub = widget.container.bus.on<SettingChanged>().listen((e) {
      if (!mounted) return;
      if (e.key == defs.haUrl.key || e.key == defs.haMtlsHosts.key) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _certSub?.cancel();
    _settingsSub?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final loaded = await widget.container.settings.clientTls.load();
    if (!mounted) return;
    setState(() => _info = loaded);
  }

  String _formatDate(Object? iso) {
    final parsed = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    if (parsed == null) return '';
    return MaterialLocalizations.of(context).formatShortDate(parsed);
  }

  Future<void> _open() async {
    if (_info['configured'] == true) {
      await showManageHaClientCertDialog(context, widget.container);
    } else {
      await showImportHaClientCertDialog(context, widget.container);
    }
    if (!mounted) return;
    setState(() {
      _info = widget.container.settings.clientTls.currentPublicInfo;
    });
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final strings = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final configured = _info['configured'] == true;
    final expired = configured && _info['expired'] == true;
    final expiringSoon = configured && _info['expiringSoon'] == true;
    final rawUrl =
        (widget.urlOverride ??
                widget.container.settings.get<String>(defs.haUrl))
            .trim();
    final uri = Uri.tryParse(rawUrl);
    final isPlainHttp = !configured && uri != null && uri.scheme == 'http';
    final enabled = configured || !isPlainHttp || widget.isSetup;

    final dateText = configured ? _formatDate(_info['expires']) : '';
    final subject = '${_info['subject'] ?? ''}'.trim();
    final displaySubject = subject.isEmpty ? strings.haClientCert : subject;

    final String subtitle;
    if (configured) {
      subtitle = expired
          ? strings.haClientCertExpiredSummary(displaySubject, dateText)
          : strings.haClientCertSummary(displaySubject, dateText);
    } else if (widget.isSetup) {
      subtitle = strings.haClientCertOptional;
    } else if (isPlainHttp) {
      subtitle = strings.haClientCertHttpsOnly;
    } else {
      subtitle = strings.haClientCertNone;
    }

    final actionLabel = configured
        ? (widget.isSetup
              ? strings.haClientCertChange
              : strings.haClientCertManage)
        : strings.commonImport;

    final warning = !configured
        ? null
        : expired
        ? strings.haClientCertExpiredNotice(dateText)
        : expiringSoon
        ? strings.haClientCertExpiringNotice(dateText)
        : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRow(
          enabled: enabled,
          title: Text(strings.haClientCert),
          subtitle: Text(
            subtitle,
            style: expired
                ? TextStyle(color: scheme.error)
                : expiringSoon
                ? TextStyle(color: scheme.tertiary)
                : null,
          ),
          trailing: OutlinedButton(
            onPressed: enabled ? _open : null,
            child: Text(actionLabel),
          ),
          onTap: enabled ? _open : null,
        ),
        if (warning != null) WarnRow(warning),
      ],
    );
  }
}

/// Modal dialog for importing an mTLS client certificate from either a
/// `.p12` / `.pfx` / `.pem` file or pasted PEM blocks.
Future<bool> showImportHaClientCertDialog(
  BuildContext context,
  AppContainer container,
) async {
  var usePemTab = false;
  Uint8List? fileBytes;
  String? fileName;
  var filePassword = '';
  var pemCert = '';
  var pemKey = '';
  var pemPassword = '';
  String? error;
  var pending = false;

  final imported = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, update) {
        final strings = l10n(context);
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final size = MediaQuery.sizeOf(context);
        final compact = size.height <= 430;
        final narrow = size.width < 440;

        Future<void> pickFile() async {
          final picked = await FilePicker.platform.pickFiles(
            type: FileType.any,
            withData: true,
          );
          final file = picked?.files.singleOrNull;
          if (file == null || file.bytes == null) return;
          update(() {
            fileBytes = file.bytes;
            fileName = file.name;
            error = null;
          });
        }

        Future<void> submit() async {
          if (pending) return;
          Map<String, Object?> payload;
          if (!usePemTab) {
            if (fileBytes == null) {
              update(() => error = strings.haClientCertSelectFileRequired);
              return;
            }
            payload = {
              'pkcs12': base64Encode(fileBytes!),
              if (filePassword.isNotEmpty) 'password': filePassword,
            };
          } else {
            if (pemCert.trim().isEmpty || pemKey.trim().isEmpty) {
              update(() => error = strings.tlsThisFieldIsRequired);
              return;
            }
            payload = {
              'certificate': pemCert,
              'privateKey': pemKey,
              if (pemPassword.isNotEmpty) 'password': pemPassword,
            };
          }
          update(() {
            pending = true;
            error = null;
          });
          final result = await container.commands.execute(
            'importHaClientCertificate',
            payload,
          );
          if (!context.mounted) return;
          if (result.ok) {
            Navigator.of(context).pop(true);
            return;
          }
          update(() {
            pending = false;
            error = deviceOperationError(
              context,
              result.error ?? strings.tlsCertificateOperationFailed,
            );
          });
        }

        return AlertDialog(
          insetPadding: EdgeInsets.symmetric(
            horizontal: narrow ? 16 : 40,
            vertical: compact ? 12 : 24,
          ),
          title: Text(strings.haClientCertImportTitle),
          content: SizedBox(
            width: 560,
            child: EdgeFade(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ScrollingSegments(
                        child: SegmentedButton<bool>(
                          showSelectedIcon: false,
                          segments: [
                            ButtonSegment<bool>(
                              value: false,
                              label: Text(strings.haClientCertTabFile),
                            ),
                            ButtonSegment<bool>(
                              value: true,
                              label: Text(strings.haClientCertTabPem),
                            ),
                          ],
                          selected: {usePemTab},
                          onSelectionChanged: pending
                              ? null
                              : (sel) => update(() {
                                  usePemTab = sel.first;
                                  error = null;
                                }),
                        ),
                      ),
                    ),
                    HintRow(
                      usePemTab
                          ? strings.haClientCertPemLead
                          : strings.haClientCertFileLead,
                      inset: false,
                    ),
                    if (!usePemTab) ...[
                      ControlBox(
                        onTap: pending ? null : pickFile,
                        child: Row(
                          children: [
                            Icon(
                              Icons.upload_file_outlined,
                              size: 20,
                              color: fileBytes != null
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                fileName ?? strings.haClientCertChooseFile,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: fileBytes != null
                                      ? scheme.onSurface
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      LabeledField(
                        label: strings.haClientCertPassword,
                        child: TextField(
                          key: const ValueKey('mtls-file-password'),
                          enabled: !pending,
                          obscureText: true,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(
                            hintText: strings.haClientCertPasswordHint,
                          ),
                          onChanged: (v) => filePassword = v,
                        ),
                      ),
                    ] else ...[
                      LabeledField(
                        label: strings.tlsCertificateChainPEM,
                        child: TextField(
                          key: const ValueKey('mtls-pem-cert'),
                          enabled: !pending,
                          minLines: compact ? 2 : 3,
                          maxLines: compact ? 3 : 5,
                          autocorrect: false,
                          enableSuggestions: false,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13.5,
                          ),
                          decoration: const InputDecoration(),
                          onChanged: (v) => pemCert = v,
                        ),
                      ),
                      LabeledField(
                        label: strings.tlsPrivateKeyPEM,
                        child: TextField(
                          key: const ValueKey('mtls-pem-key'),
                          enabled: !pending,
                          minLines: compact ? 2 : 3,
                          maxLines: compact ? 3 : 5,
                          autocorrect: false,
                          enableSuggestions: false,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13.5,
                          ),
                          decoration: const InputDecoration(),
                          onChanged: (v) => pemKey = v,
                        ),
                      ),
                      LabeledField(
                        label: strings.haClientCertKeyPassword,
                        child: TextField(
                          key: const ValueKey('mtls-pem-password'),
                          enabled: !pending,
                          obscureText: true,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(
                            hintText: strings.haClientCertPasswordHint,
                          ),
                          onChanged: (v) => pemPassword = v,
                        ),
                      ),
                    ],
                    if (error != null)
                      NoticeBanner(text: error!, kind: NoticeKind.error),
                    if (pending) const LinearProgressIndicator(),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: pending ? null : () => Navigator.of(context).pop(false),
              child: Text(strings.commonCancel),
            ),
            FilledButton(
              onPressed: pending ? null : submit,
              child: Text(strings.commonImport),
            ),
          ],
        );
      },
    ),
  );
  return imported == true;
}

/// Modal dialog showing the active mTLS client certificate's details, optional
/// additional mTLS hosts, replacement and removal.
Future<void> showManageHaClientCertDialog(
  BuildContext context,
  AppContainer container,
) async {
  final info = container.settings.clientTls.currentPublicInfo;
  if (info['configured'] != true) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _ManageHaClientCertDialog(
      container: container,
      initialInfo: info,
    ),
  );
}

class _ManageHaClientCertDialog extends StatefulWidget {
  final AppContainer container;
  final Map<String, Object?> initialInfo;

  const _ManageHaClientCertDialog({
    required this.container,
    required this.initialInfo,
  });

  @override
  State<_ManageHaClientCertDialog> createState() =>
      _ManageHaClientCertDialogState();
}

class _ManageHaClientCertDialogState extends State<_ManageHaClientCertDialog> {
  late Map<String, Object?> _info = widget.initialInfo;
  late final TextEditingController _hostsCtrl = TextEditingController(
    text: widget.container.settings.get<String>(defs.haMtlsHosts),
  );
  String? _error;
  bool _pending = false;

  @override
  void dispose() {
    _hostsCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveAndClose() async {
    final strings = l10n(context);
    final rawHosts = _hostsCtrl.text.trim();
    final invalid = defs.validateMtlsHosts(rawHosts);
    if (invalid != null) {
      setState(() => _error = strings.haClientCertAdditionalHostsInvalid);
      return;
    }
    setState(() {
      _pending = true;
      _error = null;
    });
    await widget.container.settings.set(defs.haMtlsHosts, rawHosts);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _removeCert() async {
    final strings = l10n(context);
    final confirmed = await showConfirmDialog(
      context,
      title: strings.haClientCertRemoveTitle,
      message: strings.haClientCertRemoveConfirm,
      confirmLabel: strings.commonRemove,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _pending = true;
      _error = null;
    });
    final res = await widget.container.commands.execute(
      'removeHaClientCertificate',
      const {},
    );
    if (!mounted) return;
    if (res.ok) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _pending = false;
      _error = deviceOperationError(
        context,
        res.error ?? strings.tlsCertificateOperationFailed,
      );
    });
  }

  Future<void> _replaceCert() async {
    final replaced = await showImportHaClientCertDialog(
      context,
      widget.container,
    );
    if (!replaced || !mounted) return;
    setState(() {
      _info = widget.container.settings.clientTls.currentPublicInfo;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = l10n(context);
    final scheme = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final compact = size.height <= 430;
    final narrow = size.width < 440;
    final expiresDate =
        DateTime.tryParse('${_info['expires'] ?? ''}')?.toLocal();
    final expiresLabel = expiresDate == null
        ? ''
        : MaterialLocalizations.of(context).formatShortDate(expiresDate);
    final expired = _info['expired'] == true;
    final expiringSoon = _info['expiringSoon'] == true;

    return AlertDialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: narrow ? 16 : 40,
        vertical: compact ? 12 : 24,
      ),
      title: Text(strings.haClientCert),
      content: SizedBox(
        width: 520,
        child: EdgeFade(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                SettingsCard(
                  children: [
                    ListTile(
                      title: Text(strings.haClientCertIssuedTo),
                      trailing: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 200),
                        child: Text(
                          '${_info['subject'] ?? ''}',
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    ListTile(
                      title: Text(strings.haClientCertIssuedBy),
                      trailing: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 200),
                        child: Text(
                          '${_info['issuer'] ?? ''}',
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    ListTile(
                      title: Text(strings.tlsExpires),
                      trailing: Text(
                        expiresLabel,
                        style: expired
                            ? TextStyle(color: scheme.error)
                            : expiringSoon
                            ? TextStyle(color: scheme.tertiary)
                            : null,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(Ks.inset),
                      child: LabeledField(
                        label: strings.tlsSHA256Fingerprint,
                        child: CopyBox(value: '${_info['fingerprint'] ?? ''}'),
                      ),
                    ),
                  ],
                ),
                LabeledField(
                  label: strings.haClientCertAdditionalHosts,
                  helper: strings.haClientCertAdditionalHostsHelp,
                  child: TextField(
                    controller: _hostsCtrl,
                    enabled: !_pending,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      hintText: '*.example.com, ma.example.com',
                    ),
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                  ),
                ),
                if (_error != null)
                  NoticeBanner(text: _error!, kind: NoticeKind.error),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _pending ? null : _removeCert,
          style: TextButton.styleFrom(foregroundColor: scheme.error),
          child: Text(strings.commonRemove),
        ),
        OutlinedButton(
          onPressed: _pending ? null : _replaceCert,
          child: Text(strings.tlsReplace),
        ),
        FilledButton(
          onPressed: _pending ? null : _saveAndClose,
          child: Text(strings.dashboardPickerDone),
        ),
      ],
    );
  }
}
