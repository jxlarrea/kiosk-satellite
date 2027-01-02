import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_container.dart';
import '../core/events.dart';
import '../core/user_authorities.dart';
import '../l10n/messages.dart';
import '../managers/settings/definitions.dart';
import 'ha_client_cert_dialogs.dart';
import 'kit.dart';
import 'settings_search.dart' show SearchLandingTarget;
import 'theme.dart';

/// Server TLS identity and outbound mTLS client certificate management under
/// `Settings > Device > TLS and mTLS`.
class TlsSettingsPanel extends StatefulWidget {
  const TlsSettingsPanel({super.key, required this.container});
  final AppContainer container;
  @override
  State<TlsSettingsPanel> createState() => _TlsSettingsPanelState();
}

class _TlsSettingsPanelState extends State<TlsSettingsPanel> {
  Map? _info;
  Map<String, Object?> _clientInfo = const {'configured': false};
  Map<String, Object?> _caInfo = const {'authorities': <Object>[]};
  String? _error;
  bool _busy = false;
  StreamSubscription<HaClientIdentityChanged>? _clientCertSub;
  StreamSubscription<UserAuthoritiesChanged>? _caSub;
  StreamSubscription<SettingChanged>? _settingsSub;

  String text(String value) => deviceText(context, value);

  @override
  void initState() {
    super.initState();
    _clientInfo = widget.container.settings.clientTls.currentPublicInfo;
    _caInfo = lastUserAuthoritiesStatus;
    _run(_load);
    unawaited(_loadClient());
    unawaited(_loadCa());
    _clientCertSub = widget.container.bus.on<HaClientIdentityChanged>().listen((
      _,
    ) {
      if (!mounted) return;
      setState(() {
        _clientInfo = widget.container.settings.clientTls.currentPublicInfo;
      });
    });
    _caSub = widget.container.bus.on<UserAuthoritiesChanged>().listen((_) {
      unawaited(_loadCa());
    });
    _settingsSub = widget.container.bus.on<SettingChanged>().listen((e) {
      if (!mounted) return;
      if (e.key == haMtlsEnabled.key ||
          e.key == haMtlsUseForHa.key ||
          e.key == haMtlsHosts.key ||
          e.key == haUrl.key) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _clientCertSub?.cancel();
    _caSub?.cancel();
    _settingsSub?.cancel();
    super.dispose();
  }

  Future<Map?> _command(
    String name, [
    Map<String, Object?> params = const {},
  ]) async {
    final result = await widget.container.commands.execute(name, params);
    if (!result.ok) {
      throw StateError(result.error ?? 'Certificate operation failed.');
    }
    return result.data is Map ? result.data as Map : null;
  }

  Future<void> _loadClient() async {
    final clientLoaded = await widget.container.settings.clientTls.load();
    if (!mounted) return;
    setState(() => _clientInfo = clientLoaded);
  }

  Future<void> _loadCa() async {
    final res = await widget.container.commands.execute('caCertificates', {});
    if (!mounted || !res.ok || res.data is! Map) return;
    setState(() {
      _caInfo = Map<String, Object?>.from(res.data as Map);
    });
  }

  Future<void> _load() async {
    final info = await _command('tlsCertificate');
    if (mounted) setState(() => _info = info);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = deviceOperationError(context, '$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _replace() async {
    if (!await showConfirmDialog(
      context,
      title: text('Replace certificate'),
      message: text(
        'Generate a new private key and certificate? Active encrypted connections will close. Browsers may ask you to accept the new certificate.',
      ),
      confirmLabel: text('Replace'),
      destructive: true,
    )) {
      return;
    }
    await _run(() async {
      await _command('replaceTlsIdentity');
      await _load();
    });
  }

  Future<void> _import() async {
    var certificate = '';
    var privateKey = '';
    String? error;
    var pending = false;
    final form = GlobalKey<FormState>();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(text('Import certificate')),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      text(
                        'Paste the PEM certificate chain and its unencrypted private key. They are validated before replacing the current certificate.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    for (final isKey in [false, true]) ...[
                      TextFormField(
                        enabled: !pending,
                        minLines: 3,
                        maxLines: 5,
                        autocorrect: false,
                        enableSuggestions: false,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13.5,
                        ),
                        decoration: InputDecoration(
                          labelText: text(
                            isKey
                                ? 'Private key (PEM)'
                                : 'Certificate chain (PEM)',
                          ),
                          alignLabelWithHint: true,
                        ),
                        onChanged: (value) {
                          if (isKey) {
                            privateKey = value;
                          } else {
                            certificate = value;
                          }
                        },
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? text('This field is required.')
                            : null,
                      ),
                      const SizedBox(height: 16),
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
              onPressed: pending ? null : () => Navigator.pop(context),
              child: Text(text('Cancel')),
            ),
            FilledButton(
              onPressed: pending
                  ? null
                  : () async {
                      if (!form.currentState!.validate()) return;
                      update(() {
                        pending = true;
                        error = null;
                      });
                      try {
                        await _command('importTlsCertificate', {
                          'certificate': certificate,
                          'privateKey': privateKey,
                        });
                        privateKey = '';
                        if (context.mounted) Navigator.pop(context);
                        await _run(_load);
                      } catch (e) {
                        if (context.mounted) {
                          update(() {
                            error = deviceOperationError(context, '$e');
                            pending = false;
                          });
                        }
                      }
                    },
              child: Text(text('Import')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _importClient() async {
    final imported = await showImportHaClientCertDialog(
      context,
      widget.container,
    );
    if (!imported || !mounted) return;
    setState(() {
      _clientInfo = widget.container.settings.clientTls.currentPublicInfo;
    });
  }

  Future<void> _removeClient() async {
    final confirmed = await showConfirmDialog(
      context,
      title: text('Remove client certificate'),
      message: text(
        'Remove this client certificate? Connections to servers that require mTLS will stop working until another certificate is imported.',
      ),
      confirmLabel: l10n(context).commonRemove,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await _run(() async {
      await _command('removeHaClientCertificate');
      if (mounted) {
        setState(() {
          _clientInfo = widget.container.settings.clientTls.currentPublicInfo;
        });
      }
    });
  }

  Future<void> _editAdditionalHosts() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _EditMtlsHostsDialog(container: widget.container),
    );
    if (mounted) setState(() {});
  }

  Future<void> _importCa() async {
    var usePemTab = false;
    Uint8List? fileBytes;
    String? fileName;
    var pemText = '';
    String? error;
    var pending = false;

    final imported =
        await showDialog<bool>(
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
                  payload = {'certificateBase64': base64Encode(fileBytes!)};
                } else {
                  if (pemText.trim().isEmpty) {
                    update(() => error = text('This field is required.'));
                    return;
                  }
                  payload = {'certificate': pemText};
                }
                update(() {
                  pending = true;
                  error = null;
                });
                final res = await widget.container.commands.execute(
                  'importCaCertificate',
                  payload,
                );
                if (!context.mounted) return;
                if (res.ok) {
                  if (res.data is Map && mounted) {
                    setState(() {
                      _caInfo = Map<String, Object?>.from(res.data as Map);
                    });
                  }
                  Navigator.of(context).pop(true);
                  return;
                }
                update(() {
                  pending = false;
                  error = deviceOperationError(
                    context,
                    res.error ?? text('Certificate operation failed.'),
                  );
                });
              }

              return AlertDialog(
                insetPadding: EdgeInsets.symmetric(
                  horizontal: narrow ? 16 : 40,
                  vertical: compact ? 12 : 24,
                ),
                title: Text(text('Import CA certificate')),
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
                                ? text('Paste one or more PEM CA certificates.')
                                : text(
                                    'Select a PEM or DER CA certificate file (.crt, .cer, .pem or .der).',
                                  ),
                            inset: false,
                          ),
                          if (!usePemTab)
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
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            LabeledField(
                              label: text('CA certificate (PEM)'),
                              child: TextField(
                                enabled: !pending,
                                minLines: compact ? 3 : 4,
                                maxLines: compact ? 4 : 6,
                                autocorrect: false,
                                enableSuggestions: false,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 13,
                                ),
                                decoration: const InputDecoration(
                                  hintText: '-----BEGIN CERTIFICATE-----',
                                ),
                                onChanged: (v) {
                                  pemText = v;
                                  if (error != null) update(() => error = null);
                                },
                              ),
                            ),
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
                    onPressed: pending
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: Text(text('Cancel')),
                  ),
                  FilledButton(
                    onPressed: pending ? null : submit,
                    child: Text(text('Import')),
                  ),
                ],
              );
            },
          ),
        ) ??
        false;
    if (imported && mounted) {
      await _loadCa();
    }
  }

  Future<void> _removeCa(Map<Object?, Object?> ca) async {
    final confirmed = await showConfirmDialog(
      context,
      title: text('Remove CA certificate'),
      message: text(
        'Remove this CA certificate? Servers signed by this certificate authority will no longer be trusted.',
      ),
      confirmLabel: l10n(context).commonRemove,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await _run(() async {
      final updated = await _command('removeCaCertificate', {
        'fingerprint': '${ca['fingerprint'] ?? ''}',
      });
      if (mounted && updated != null) {
        setState(() => _caInfo = Map<String, Object?>.from(updated));
      } else {
        await _loadCa();
      }
    });
  }

  Widget _action(
    String title,
    String description,
    IconData icon,
    VoidCallback? action,
  ) => ListTile(
    enabled: action != null,
    title: Text(text(title)),
    subtitle: Text(text(description)),
    trailing: Icon(icon),
    onTap: action,
  );

  String _formatDate(Object? iso) {
    final date = DateTime.tryParse('${iso ?? ''}')?.toLocal();
    if (date == null) return '';
    return MaterialLocalizations.of(context).formatShortDate(date);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final clientConfigured = _clientInfo['configured'] == true;
    final clientExpired = clientConfigured && _clientInfo['expired'] == true;
    final clientExpiringSoon =
        clientConfigured && _clientInfo['expiringSoon'] == true;
    final mtlsEnabled = widget.container.settings.get(haMtlsEnabled);
    final useForHa = widget.container.settings.get(haMtlsUseForHa);
    final hosts = widget.container.settings.get(haMtlsHosts).trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) NoticeBanner(text: _error!, kind: NoticeKind.error),
        if (_busy) const LinearProgressIndicator(),

        // ── Section 1: Server Certificate (inbound HTTPS / TLS) ─────────
        SectionHeading(text('Server Certificate')),
        SettingsCard(
          children: [
            if (_info != null) ...[
              ListTile(
                title: Text(text('Certificate type')),
                trailing: Text(
                  text(_info!['imported'] == true ? 'Imported' : 'Self-signed'),
                ),
              ),
              ListTile(
                title: Text(text('Expires')),
                trailing: Text(_formatDate(_info!['expires'])),
              ),
              if (_info!['expired'] == true)
                WarnRow(
                  text('Certificate expired. Renew or import a replacement.'),
                ),
              Padding(
                padding: const EdgeInsets.all(Ks.inset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      text('SHA-256 fingerprint'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 10),
                    CopyBox(value: '${_info!['fingerprint']}'),
                  ],
                ),
              ),
            ],
            _action(
              'Copy public certificate',
              'Use this certificate in browsers and streaming clients.',
              Icons.copy_outlined,
              _busy || _info == null
                  ? null
                  : () => Clipboard.setData(
                      ClipboardData(text: '${_info!['certificate']}'),
                    ),
            ),
            if (_info?['imported'] != true)
              _action(
                'Renew certificate',
                'Keep the current private key and update the certificate dates.',
                Icons.autorenew,
                _busy
                    ? null
                    : () => _run(() async {
                        await _command('renewTlsCertificate');
                        await _load();
                      }),
              ),
            _action(
              'Import certificate',
              'Use a certificate issued for this device.',
              Icons.file_upload_outlined,
              _busy ? null : _import,
            ),
            _action(
              'Replace certificate',
              'Generate a new private key and self-signed certificate.',
              Icons.restart_alt,
              _busy ? null : _replace,
            ),
          ],
        ),

        // ── Section 2: Client Certificate (outbound mTLS) ───────────────
        SearchLandingTarget(
          id: 'x:mtls_client_cert',
          child: SectionHeading(text('Client Certificate (mTLS)')),
        ),
        SettingsCard(
          children: [
            SwitchListTile(
              title: Text(text('Enable mTLS')),
              subtitle: Text(
                text(
                  'Present the client certificate to configured hosts that request mutual TLS.',
                ),
              ),
              value: mtlsEnabled,
              onChanged: _busy
                  ? null
                  : (next) async {
                      await widget.container.settings.set(haMtlsEnabled, next);
                    },
            ),
            if (mtlsEnabled) ...[
              if (!clientConfigured)
                _action(
                  'Import client certificate',
                  'Import a PKCS#12 (.p12 or .pfx) or PEM certificate issued for this device.',
                  Icons.file_upload_outlined,
                  _busy ? null : _importClient,
                )
              else ...[
                ListTile(
                  title: Text(text('Issued to')),
                  trailing: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: Text(
                      '${_clientInfo['subject'] ?? ''}',
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                ListTile(
                  title: Text(text('Issued by')),
                  trailing: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: Text(
                      '${_clientInfo['issuer'] ?? ''}',
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                ListTile(
                  title: Text(text('Expires')),
                  trailing: Text(
                    _formatDate(_clientInfo['expires']),
                    style: clientExpired
                        ? TextStyle(color: scheme.error)
                        : clientExpiringSoon
                        ? TextStyle(color: scheme.tertiary)
                        : null,
                  ),
                ),
                if (clientExpired)
                  WarnRow(
                    text(
                      'Client certificate expired. Import a renewed certificate to reconnect.',
                    ),
                  )
                else if (clientExpiringSoon)
                  WarnRow(
                    text(
                      'Client certificate expires soon. Import a renewed certificate before it expires.',
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(Ks.inset),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        text('SHA-256 fingerprint'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 10),
                      CopyBox(value: '${_clientInfo['fingerprint'] ?? ''}'),
                    ],
                  ),
                ),
                SwitchListTile(
                  title: Text(text('Use for Home Assistant')),
                  subtitle: Text(
                    text(
                      'Present this certificate when connecting to Home Assistant over HTTPS.',
                    ),
                  ),
                  value: useForHa,
                  onChanged: _busy
                      ? null
                      : (next) async {
                          await widget.container.settings.set(
                            haMtlsUseForHa,
                            next,
                          );
                        },
                ),
                ListTile(
                  enabled: !_busy,
                  title: Text(text('Additional hosts')),
                  subtitle: Text(
                    hosts.isEmpty ? text('None') : hosts,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _busy ? null : _editAdditionalHosts,
                ),
                _action(
                  'Replace client certificate',
                  'Import a renewed or replacement client certificate.',
                  Icons.file_upload_outlined,
                  _busy ? null : _importClient,
                ),
                _action(
                  'Remove client certificate',
                  'Stop presenting a client certificate on outbound connections.',
                  Icons.delete_outline,
                  _busy ? null : _removeClient,
                ),
              ],
            ],
          ],
        ),

        // ── Section 3: Certificate Authorities (private root/intermediate CAs)
        SearchLandingTarget(
          id: 'x:ca_certificates',
          child: SectionHeading(text('Certificate Authorities')),
        ),
        SettingsCard(
          children: [
            for (final ca
                in ((_caInfo['authorities'] as List?) ?? const [])
                    .whereType<Map>()) ...[
              ListTile(
                title: Text(
                  '${ca['subject'] ?? ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  [
                    if ('${ca['expires'] ?? ''}'.isNotEmpty)
                      ca['expired'] == true
                          ? '${text('Expired')} ${_formatDate(ca['expires'])}'
                          : '${text('Expires')} ${_formatDate(ca['expires'])}',
                    if (ca['removable'] == false)
                      text('Managed in Android security settings'),
                  ].join(' · '),
                ),
                trailing: ca['removable'] == false
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: l10n(context).commonRemove,
                        onPressed: _busy ? null : () => _removeCa(ca),
                      ),
              ),
              if (ca['expired'] == true)
                WarnRow(
                  text(
                    'CA certificate expired. Import a renewed CA certificate.',
                  ),
                ),
            ],
            _action(
              'Import CA certificate',
              'Trust servers on your network signed by your own certificate authority.',
              Icons.file_upload_outlined,
              _busy ? null : _importCa,
            ),
          ],
        ),
      ],
    );
  }
}

class _EditMtlsHostsDialog extends StatefulWidget {
  final AppContainer container;
  const _EditMtlsHostsDialog({required this.container});

  @override
  State<_EditMtlsHostsDialog> createState() => _EditMtlsHostsDialogState();
}

class _EditMtlsHostsDialogState extends State<_EditMtlsHostsDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.container.settings.get(haMtlsHosts),
  );
  String? _error;
  bool _saving = false;

  String text(String value) => deviceText(context, value);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final raw = _ctrl.text.trim();
    final invalid = validateMtlsHosts(raw);
    if (invalid != null) {
      setState(
        () => _error = text(
          'Enter hostnames or wildcard domains such as *.example.com, separated by commas.',
        ),
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    await widget.container.settings.set(haMtlsHosts, raw);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final narrow = size.width < 440;
    final compact = size.height <= 430;
    return AlertDialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: narrow ? 16 : 40,
        vertical: compact ? 12 : 24,
      ),
      title: Text(text('Additional hosts')),
      content: SizedBox(
        width: 480,
        child: EdgeFade(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                LabeledField(
                  label: text('Additional hosts'),
                  helper: text(
                    'Other hosts behind mTLS, such as *.example.com or ma.example.com.',
                  ),
                  child: TextField(
                    controller: _ctrl,
                    enabled: !_saving,
                    autofocus: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      hintText: '*.example.com, ma.example.com',
                    ),
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    onSubmitted: (_) => _save(),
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
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(text('Cancel')),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(l10n(context).dashboardPickerDone),
        ),
      ],
    );
  }
}

Future<bool> confirmRemoteProtocol(
  BuildContext context,
  AppContainer container,
  bool https,
) async {
  final ip = await container.device.ipAddress();
  if (!context.mounted) return false;
  final host = ip ?? '${container.settings.tls.hostname}.local';
  final address = Uri(
    scheme: https ? 'https' : 'http',
    host: host,
    port: container.settings.get(remotePort).toInt(),
  ).toString();
  String text(String value) => deviceText(context, value);
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(text('Change connection protocol')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                text(
                  'The current remote connection will close. Reconnect using the address below. You may need to sign in again.',
                ),
              ),
              const SizedBox(height: 16),
              CopyBox(value: address, multiline: true),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(text('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(text('Confirm')),
            ),
          ],
        ),
      ) ??
      false;
}
