import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app_container.dart';
import '../core/app_locales.dart';
import '../l10n/messages.dart';
import '../core/events.dart';
import '../managers/camera/models.dart';
import '../managers/settings/definitions.dart' as defs;
import 'entity_picker.dart';
import 'kit.dart';
import 'toast.dart';
import 'settings_search.dart';

class CameraSettingsPanel extends StatefulWidget {
  const CameraSettingsPanel({super.key, required this.container});

  final AppContainer container;

  @override
  State<CameraSettingsPanel> createState() => _CameraSettingsPanelState();
}

class _CameraSettingsPanelState extends State<CameraSettingsPanel> {
  StreamSubscription<CameraConfigurationChanged>? _subscription;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _subscription = widget.container.bus
        .on<CameraConfigurationChanged>()
        .listen((_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _message(
    String title, {
    String? message,
    ToastKind kind = ToastKind.info,
  }) {
    if (!mounted) return;
    showToast(
      context,
      title: title,
      message: message == null ? null : cameraStreamsError(context, message),
      kind: kind,
    );
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.container.camera.config;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading('Home Assistant'),
        SettingsCard(
          children: [
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: Text(
                cameraStreamsText(
                  context,
                  'Import cameras from Home Assistant',
                ),
              ),
              subtitle: Text(
                cameraStreamsText(
                  context,
                  'Add every camera of the connected Home Assistant, playing '
                  'over WebRTC, HLS or MJPEG. Importing again merges new '
                  'cameras.',
                ),
              ),
              onTap: _busy ? null : _importHomeAssistant,
            ),
          ],
        ),
        SectionHeading(cameraStreamsText(context, 'Go2RTC servers')),
        SettingsCard(
          children: [
            for (final server in config.servers)
              SettingsRow(
                leading: const Icon(Icons.dns_outlined),
                title: Text(server.name),
                subtitle: Text(server.baseUrl),
                onTap: () => _editServer(server),
                trailing: Wrap(
                  spacing: 2,
                  children: [
                    IconButton(
                      tooltip: cameraStreamsText(context, 'Import streams'),
                      icon: const Icon(Icons.download_outlined),
                      onPressed: _busy ? null : () => _import(server),
                    ),
                    IconButton(
                      tooltip: cameraStreamsText(context, 'Delete server'),
                      icon: const Icon(Icons.delete_outline),
                      onPressed: _busy ? null : () => _deleteServer(server),
                    ),
                  ],
                ),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(cameraStreamsText(context, 'Add Go2RTC server')),
              subtitle: Text(
                cameraStreamsText(
                  context,
                  'Connect to a server and import its streams.',
                ),
              ),
              onTap: _busy ? null : () => _editServer(null),
            ),
          ],
        ),
        SectionHeading(cameraStreamsText(context, 'Cameras')),
        SettingsCard(
          children: [
            if (config.cameras.isEmpty)
              ListTile(
                leading: Icon(Icons.videocam_off_outlined),
                title: Text(
                  cameraStreamsText(context, 'No cameras configured'),
                ),
                subtitle: Text(
                  cameraStreamsText(
                    context,
                    'Import cameras from Home Assistant or Go2RTC, or add one '
                    'manually.',
                  ),
                ),
              ),
            for (final camera in config.cameras)
              ListTile(
                leading: Icon(
                  camera.missing
                      ? Icons.link_off_outlined
                      : Icons.videocam_outlined,
                ),
                title: Text(camera.name),
                subtitle: Text(_cameraSubtitle(camera, config)),
                onTap: () => _editCamera(camera),
                trailing: IconButton(
                  tooltip: cameraStreamsText(context, 'Delete camera'),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _busy ? null : () => _deleteCamera(camera),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(cameraStreamsText(context, 'Add camera manually')),
              subtitle: Text(
                cameraStreamsText(
                  context,
                  'Use a Go2RTC stream name, a WHEP URL or a Home Assistant '
                  'camera entity.',
                ),
              ),
              onTap: _busy ? null : () => _editCamera(null),
            ),
            if (config.unusedCameras.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.delete_sweep_outlined),
                title: Text(
                  cameraStreamsText(context, 'Delete unused cameras'),
                ),
                subtitle: Text(_unusedText(config.unusedCameras.length)),
                onTap: _busy ? null : _deleteUnused,
              ),
          ],
        ),
        SectionHeading(cameraStreamsText(context, 'Views')),
        SettingsCard(
          children: [
            for (final view in config.views)
              SettingsRow(
                leading: Icon(
                  view.isDefault
                      ? Icons.star_outline
                      : Icons.grid_view_outlined,
                ),
                title: Text(view.name),
                subtitle: Text(
                  view.cameraIds.isEmpty
                      ? cameraStreamsText(context, 'No cameras yet')
                      : '${(view.cameraIds.length == 1 ? l10n(context).cameraStreamsOneCamera : l10n(context).cameraStreamsManyCameras)('${view.cameraIds.length}')} · ${cameraStreamsText(context, view.showCameraNames ? 'Names shown' : 'Names hidden')}',
                ),
                onTap: () => _editView(view),
                trailing: Wrap(
                  spacing: 2,
                  children: [
                    IconButton(
                      tooltip: cameraStreamsText(context, 'Show view'),
                      icon: const Icon(Icons.play_arrow),
                      onPressed: view.cameraIds.isEmpty
                          ? null
                          : () => _showView(view),
                    ),
                    // The default view is permanent: emptying it is how it
                    // gets retired, so it carries no delete.
                    if (!view.isDefault)
                      IconButton(
                        tooltip: cameraStreamsText(context, 'Delete view'),
                        icon: const Icon(Icons.delete_outline),
                        onPressed: _busy ? null : () => _deleteView(view),
                      ),
                  ],
                ),
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(cameraStreamsText(context, 'Create camera view')),
              subtitle: Text(
                config.cameras.isEmpty
                    ? cameraStreamsText(context, 'Add a camera first.')
                    : cameraStreamsText(
                        context,
                        'Choose and order up to 12 cameras.',
                      ),
              ),
              enabled: config.cameras.isNotEmpty && !_busy,
              onTap: config.cameras.isEmpty || _busy
                  ? null
                  : () => _editView(null),
            ),
          ],
        ),
        SectionHeading(cameraStreamsText(context, 'Playback')),
        SettingsCard(
          children: [
            SearchLandingTarget(
              id: defs.cameraAllowH265.key,
              child: SwitchListTile(
                title: Text(defs.cameraAllowH265.localizedTitle(context)),
                subtitle: Text(
                  defs.cameraAllowH265.localizedDescription(context),
                ),
                value: widget.container.settings.get(defs.cameraAllowH265),
                onChanged: (value) async {
                  await widget.container.settings.setFromJson(
                    defs.cameraAllowH265.key,
                    value,
                  );
                  if (mounted) setState(() {});
                },
              ),
            ),
            SearchLandingTarget(
              id: defs.cameraPreferMse.key,
              child: SwitchListTile(
                title: Text(defs.cameraPreferMse.localizedTitle(context)),
                subtitle: Text(
                  defs.cameraPreferMse.localizedDescription(context),
                ),
                value: widget.container.settings.get(defs.cameraPreferMse),
                onChanged: (value) async {
                  await widget.container.settings.setFromJson(
                    defs.cameraPreferMse.key,
                    value,
                  );
                  if (mounted) setState(() {});
                },
              ),
            ),
            SearchLandingTarget(
              id: defs.cameraPreferHls.key,
              child: SwitchListTile(
                title: Text(defs.cameraPreferHls.localizedTitle(context)),
                subtitle: Text(
                  defs.cameraPreferHls.localizedDescription(context),
                ),
                value: widget.container.settings.get(defs.cameraPreferHls),
                onChanged: (value) async {
                  await widget.container.settings.setFromJson(
                    defs.cameraPreferHls.key,
                    value,
                  );
                  if (mounted) setState(() {});
                },
              ),
            ),
            SearchLandingTarget(
              id: defs.cameraSnapshotWhileConnecting.key,
              child: SwitchListTile(
                title: Text(
                  defs.cameraSnapshotWhileConnecting.localizedTitle(context),
                ),
                subtitle: Text(
                  defs.cameraSnapshotWhileConnecting.localizedDescription(
                    context,
                  ),
                ),
                value: widget.container.settings.get(
                  defs.cameraSnapshotWhileConnecting,
                ),
                onChanged: (value) async {
                  await widget.container.settings.setFromJson(
                    defs.cameraSnapshotWhileConnecting.key,
                    value,
                  );
                  if (mounted) setState(() {});
                },
              ),
            ),
            SearchLandingTarget(
              id: defs.cameraSingleAudio.key,
              child: SwitchListTile(
                title: Text(defs.cameraSingleAudio.localizedTitle(context)),
                subtitle: Text(
                  defs.cameraSingleAudio.localizedDescription(context),
                ),
                value: widget.container.settings.get(defs.cameraSingleAudio),
                onChanged: (value) async {
                  await widget.container.settings.setFromJson(
                    defs.cameraSingleAudio.key,
                    value,
                  );
                  if (mounted) setState(() {});
                },
              ),
            ),
            SearchLandingTarget(
              id: defs.cameraPinchZoom.key,
              child: SwitchListTile(
                title: Text(defs.cameraPinchZoom.localizedTitle(context)),
                subtitle: Text(
                  defs.cameraPinchZoom.localizedDescription(context),
                ),
                value: widget.container.settings.get(defs.cameraPinchZoom),
                onChanged: (value) async {
                  await widget.container.settings.setFromJson(
                    defs.cameraPinchZoom.key,
                    value,
                  );
                  if (mounted) setState(() {});
                },
              ),
            ),
            SearchLandingTarget(
              id: defs.cameraAutoDismissSeconds.key,
              child: _autoDismissRow(context),
            ),
          ],
        ),
        GroupNote(
          cameraStreamsText(
            context,
            'Grids with several cameras are video-only. For low-power devices, '
            'use lower resolution Go2RTC streams in views and optionally set a '
            'separate fullscreen stream.',
          ),
        ),
      ],
    );
  }

  /// Stop index under the finger mid-drag; null reads the stored setting.
  int? _autoDismissDrag;

  /// The auto-dismiss slider (0 = off, shown as such). Moves through
  /// [defs.cameraAutoDismissStops] so short glances keep 30 s steps and an
  /// hour stays within reach. A stored value between stops sits on the
  /// nearest one.
  Widget _autoDismissRow(BuildContext context) {
    final def = defs.cameraAutoDismissSeconds;
    final stops = defs.cameraAutoDismissStops;
    final stored = widget.container.settings.get(def).toInt();
    var nearest = 0;
    for (var i = 1; i < stops.length; i++) {
      if ((stops[i] - stored).abs() < (stops[nearest] - stored).abs()) {
        nearest = i;
      }
    }
    final index = _autoDismissDrag ?? nearest;
    return Column(
      children: [
        ListTile(
          title: Text(def.localizedTitle(context)),
          subtitle: Text(def.localizedDescription(context)),
          trailing: Text(
            _autoDismissLabel(context, stops[index]),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Slider(
            value: index.toDouble(),
            max: (stops.length - 1).toDouble(),
            divisions: stops.length - 1,
            onChanged: (v) => setState(() => _autoDismissDrag = v.round()),
            onChangeEnd: (v) async {
              setState(() => _autoDismissDrag = null);
              await widget.container.settings.setFromJson(
                def.key,
                stops[v.round()],
              );
              if (mounted) setState(() {});
            },
          ),
        ),
      ],
    );
  }

  /// Under a minute reads as seconds, whole hours as hours and the rest as
  /// minutes, halves included ("1.5 min").
  String _autoDismissLabel(BuildContext context, int seconds) {
    if (seconds <= 0) return cameraStreamsText(context, 'Off');
    if (seconds < 60) return l10n(context).cameraStreamsSeconds('$seconds');
    if (seconds % 3600 == 0) return l10n(context).haHours('${seconds ~/ 3600}');
    final number = NumberFormat('0.#', appLocaleName(context));
    return l10n(context).haMinutes(number.format(seconds / 60));
  }

  Widget _sectionLabel(BuildContext context, String text) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    ),
  );

  String _cameraName(List<CameraSource> cameras, String id) =>
      cameras
          .where((camera) => camera.id == id)
          .map((camera) => camera.name)
          .firstOrNull ??
      cameraStreamsText(context, 'Unknown camera');

  Future<void> _showView(CameraViewConfig view) async {
    final result = await widget.container.camera.showView(view.id);
    if (!mounted) return;
    if (!result.ok) {
      _message(
        cameraStreamsText(context, 'Could not show the view'),
        message: result.error,
        kind: ToastKind.error,
      );
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// The stream formats this camera can play with, for its list row.
  /// Mirrored in remote-ui/static/cameras.js.
  String _cameraFormats(CameraSource camera) {
    switch (camera.kind) {
      case 'go2rtc':
        return 'WebRTC, MSE';
      case 'ha':
        // MJPEG is always on the list: every Home Assistant camera
        // entity serves the camera proxy stream, stills-only ones
        // exclusively so.
        final types = camera.streamTypes;
        if (types == null) return 'WebRTC, HLS, MJPEG';
        return [
          if (types.contains('web_rtc')) 'WebRTC',
          if (types.contains('hls')) 'HLS',
          'MJPEG',
        ].join(', ');
      default:
        return 'WebRTC';
    }
  }

  String _cameraSubtitle(
    CameraSource camera,
    CameraConfiguration configuration,
  ) {
    final formats = ' · ${_cameraFormats(camera)}';
    if (camera.kind == 'whep') return '${camera.whepUrl ?? 'WHEP'}$formats';
    final status = camera.missing
        ? cameraStreamsText(context, ' (missing)')
        : '';
    if (camera.kind == 'ha') {
      return 'Home Assistant: ${camera.entityId ?? ''}$status$formats';
    }
    final server = configuration.servers
        .where((item) => item.id == camera.serverId)
        .firstOrNull;
    return '${server?.name ?? cameraStreamsText(context, 'Unknown server')}: '
        '${camera.streamName ?? ''}$status$formats';
  }

  Future<void> _import(CameraServer server) => _run(() async {
    final result = await widget.container.commands.execute(
      'cameraImportGo2Rtc',
      {'serverId': server.id},
    );
    if (!mounted) return;
    if (!result.ok) {
      _message(
        cameraStreamsText(context, 'Import failed'),
        message: result.error,
        kind: ToastKind.error,
      );
      return;
    }
    final data = result.data as Map;
    _message(
      cameraStreamsText(context, 'Import complete'),
      message: l10n(
        context,
      ).cameraStreamsImportCounts('${data['added']}', '${data['missing']}'),
      kind: ToastKind.success,
    );
  });

  Future<void> _importHomeAssistant() => _run(() async {
    final result = await widget.container.commands.execute(
      'cameraImportHomeAssistant',
      const {},
    );
    if (!mounted) return;
    if (!result.ok) {
      _message(
        cameraStreamsText(context, 'Import failed'),
        message: result.error,
        kind: ToastKind.error,
      );
      return;
    }
    final data = result.data as Map;
    _message(
      cameraStreamsText(context, 'Import complete'),
      message: l10n(
        context,
      ).cameraStreamsImportCounts('${data['added']}', '${data['missing']}'),
      kind: ToastKind.success,
    );
  });

  Future<void> _editServer(CameraServer? server) async {
    final name = TextEditingController(text: server?.name ?? 'Go2RTC');
    final url = TextEditingController(text: server?.baseUrl ?? '');
    final username = TextEditingController(text: server?.username ?? '');
    final password = TextEditingController();
    var invalidCertificate = server?.allowInvalidCertificate ?? false;
    final submitted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            server == null
                ? cameraStreamsText(context, 'Add Go2RTC server')
                : cameraStreamsText(context, 'Edit server'),
          ),
          content: SizedBox(
            width: 480,
            child: EdgeFade(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 16,
                  children: [
                    LabeledField(
                      label: cameraStreamsText(context, 'Name'),
                      child: TextField(
                        controller: name,
                        decoration: const InputDecoration(),
                      ),
                    ),
                    LabeledField(
                      label: cameraStreamsText(context, 'Base URL'),
                      child: TextField(
                        controller: url,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(
                          hintText: 'http://192.168.1.10:1984',
                        ),
                      ),
                    ),
                    LabeledField(
                      label: cameraStreamsText(context, 'Username (optional)'),
                      child: TextField(
                        controller: username,
                        decoration: const InputDecoration(),
                      ),
                    ),
                    LabeledField(
                      label: server?.password.isNotEmpty == true
                          ? cameraStreamsText(
                              context,
                              'New password (leave blank to keep)',
                            )
                          : cameraStreamsText(context, 'Password (optional)'),
                      child: TextField(
                        controller: password,
                        obscureText: true,
                        decoration: InputDecoration(),
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        cameraStreamsText(
                          context,
                          'Allow invalid TLS certificate',
                        ),
                      ),
                      value: invalidCertificate,
                      onChanged: (value) =>
                          setDialogState(() => invalidCertificate = value),
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(cameraStreamsText(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(cameraStreamsText(context, 'Save')),
            ),
          ],
        ),
      ),
    );
    if (submitted != true) return;
    await _run(() async {
      final params = <String, Object?>{
        'id': server?.id ?? '',
        'name': name.text,
        'baseUrl': url.text,
        'username': username.text,
        'allowInvalidCertificate': invalidCertificate,
        if (password.text.isNotEmpty || server == null)
          'password': password.text,
      };
      final result = await widget.container.commands.execute(
        'cameraPutServer',
        params,
      );
      if (!mounted) return;
      if (!result.ok) {
        _message(
          cameraStreamsText(context, 'Could not save the server'),
          message: result.error,
          kind: ToastKind.error,
        );
      }
    });
  }

  Future<void> _editCamera(CameraSource? camera) async {
    final config = widget.container.camera.config;
    final name = TextEditingController(text: camera?.name ?? '');
    final stream = TextEditingController(text: camera?.streamName ?? '');
    final whep = TextEditingController(text: camera?.whepUrl ?? '');
    final entity = TextEditingController(text: camera?.entityId ?? '');
    final fullscreen = TextEditingController(
      text: camera?.fullscreenStreamName ?? '',
    );
    var kind = camera?.kind ?? 'go2rtc';
    var preferredProtocol = camera?.preferredProtocol ?? 'auto';
    var snapshotSource = camera?.snapshotSource ?? 'auto';
    final snapshotEntity = TextEditingController(
      text: camera?.snapshotEntityId ?? '',
    );
    final snapshotUrl = TextEditingController(text: camera?.snapshotUrl ?? '');
    // A WHEP camera has no picture of its own: Auto means none there.
    String shownSnapshot() =>
        kind == 'whep' && snapshotSource == 'auto' ? 'off' : snapshotSource;
    var serverId =
        camera?.serverId ??
        (config.servers.isEmpty ? '' : config.servers.first.id);
    final submitted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            camera == null
                ? cameraStreamsText(context, 'Add camera')
                : cameraStreamsText(context, 'Edit camera'),
          ),
          content: SizedBox(
            width: 480,
            child: EdgeFade(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 16,
                  children: [
                    LabeledField(
                      label: cameraStreamsText(context, 'Name'),
                      child: TextField(
                        controller: name,
                        decoration: const InputDecoration(),
                      ),
                    ),
                    LabeledField(
                      label: cameraStreamsText(context, 'Type'),
                      child: DropdownButtonFormField<String>(
                        initialValue: kind,
                        decoration: const InputDecoration(),
                        items: [
                          DropdownMenuItem(
                            value: 'go2rtc',
                            child: Text(
                              cameraStreamsText(context, 'Go2RTC stream'),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'whep',
                            child: Text(
                              cameraStreamsText(context, 'Direct WHEP URL'),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'ha',
                            child: Text(
                              cameraStreamsText(
                                context,
                                'Home Assistant camera',
                              ),
                            ),
                          ),
                        ],
                        onChanged: (value) =>
                            setDialogState(() => kind = value ?? kind),
                      ),
                    ),
                    if (kind == 'ha') ...[
                      // Picked from Home Assistant's cameras, not typed.
                      LabeledField(
                        label: cameraStreamsText(context, 'Camera entity'),
                        child: PickFieldBox(
                          spec: entitySpec(
                            context,
                            widget.container.commands,
                            domains: const ['camera'],
                          ),
                          value: entity.text,
                          onTap: () async {
                            final picked = await showEntityPicker(
                              context,
                              widget.container,
                              title: cameraStreamsText(
                                context,
                                'Camera entity',
                              ),
                              selected: entity.text,
                              domains: const ['camera'],
                            );
                            final id = picked?.id;
                            if (id == null) return;
                            setDialogState(() {
                              entity.text = id;
                              // A new camera takes the entity's name.
                              if (name.text.trim().isEmpty) {
                                name.text =
                                    PickCatalog.of(
                                      'entities',
                                    ).value?.find(id)?.name ??
                                    '';
                              }
                            });
                          },
                        ),
                      ),
                      LabeledField(
                        label: cameraStreamsText(context, 'Preferred protocol'),
                        child: DropdownButtonFormField<String>(
                          initialValue: preferredProtocol,
                          decoration: const InputDecoration(),
                          items: [
                            for (final entry
                                in CameraSource.preferredProtocols.entries)
                              DropdownMenuItem(
                                value: entry.key,
                                child: Text(
                                  cameraStreamsText(context, entry.value),
                                ),
                              ),
                          ],
                          onChanged: (value) => setDialogState(
                            () => preferredProtocol = value ?? 'auto',
                          ),
                        ),
                      ),
                    ] else if (kind == 'go2rtc') ...[
                      LabeledField(
                        label: cameraStreamsText(context, 'Server'),
                        child: DropdownButtonFormField<String>(
                          initialValue:
                              config.servers.any(
                                (server) => server.id == serverId,
                              )
                              ? serverId
                              : null,
                          decoration: const InputDecoration(),
                          items: [
                            for (final server in config.servers)
                              DropdownMenuItem(
                                value: server.id,
                                child: Text(server.name),
                              ),
                          ],
                          onChanged: (value) =>
                              setDialogState(() => serverId = value ?? ''),
                        ),
                      ),
                      LabeledField(
                        label: cameraStreamsText(context, 'Stream name'),
                        child: TextField(
                          controller: stream,
                          decoration: const InputDecoration(),
                        ),
                      ),
                      LabeledField(
                        label: cameraStreamsText(
                          context,
                          'Fullscreen stream (optional)',
                        ),
                        child: TextField(
                          controller: fullscreen,
                          decoration: const InputDecoration(),
                        ),
                      ),
                    ] else
                      LabeledField(
                        label: cameraStreamsText(context, 'WHEP URL'),
                        child: TextField(
                          controller: whep,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(),
                        ),
                      ),
                    // The picture shown until the live stream starts
                    // (issue #1663). Its choices follow the type, so the
                    // field is rebuilt when the type changes.
                    LabeledField(
                      label: cameraStreamsText(
                        context,
                        'Snapshot while connecting',
                      ),
                      child: DropdownButtonFormField<String>(
                        key: ValueKey('snapshot-$kind'),
                        initialValue: shownSnapshot(),
                        // Translations run long: fit the field and
                        // ellipsize rather than overflow the dialog.
                        isExpanded: true,
                        decoration: const InputDecoration(),
                        items: [
                          if (kind != 'whep')
                            DropdownMenuItem(
                              value: 'auto',
                              child: Text(
                                cameraStreamsText(
                                  context,
                                  kind == 'ha'
                                      ? 'From this camera'
                                      : 'From Go2RTC',
                                ),
                              ),
                            ),
                          DropdownMenuItem(
                            value: 'entity',
                            child: Text(
                              cameraStreamsText(
                                context,
                                'From a Home Assistant camera',
                              ),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'url',
                            child: Text(
                              cameraStreamsText(context, 'From a URL'),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'off',
                            child: Text(cameraStreamsText(context, 'Off')),
                          ),
                        ],
                        onChanged: (value) => setDialogState(
                          () => snapshotSource = value ?? snapshotSource,
                        ),
                      ),
                    ),
                    if (shownSnapshot() == 'entity')
                      LabeledField(
                        label: cameraStreamsText(context, 'Snapshot camera'),
                        child: PickFieldBox(
                          spec: entitySpec(
                            context,
                            widget.container.commands,
                            domains: const ['camera'],
                          ),
                          value: snapshotEntity.text,
                          onTap: () async {
                            final picked = await showEntityPicker(
                              context,
                              widget.container,
                              title: cameraStreamsText(
                                context,
                                'Snapshot camera',
                              ),
                              selected: snapshotEntity.text,
                              domains: const ['camera'],
                            );
                            final id = picked?.id;
                            if (id == null) return;
                            setDialogState(() => snapshotEntity.text = id);
                          },
                        ),
                      ),
                    if (shownSnapshot() == 'url')
                      LabeledField(
                        label: cameraStreamsText(context, 'Snapshot URL'),
                        child: TextField(
                          controller: snapshotUrl,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(cameraStreamsText(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(cameraStreamsText(context, 'Save')),
            ),
          ],
        ),
      ),
    );
    if (submitted != true) return;
    await _run(() async {
      final result = await widget.container.commands
          .execute('cameraPutSource', {
            'id': camera?.id ?? '',
            'name': name.text,
            'kind': kind,
            'serverId': serverId,
            'streamName': stream.text,
            'whepUrl': whep.text,
            'entityId': entity.text,
            if (kind == 'ha') 'preferredProtocol': preferredProtocol,
            'fullscreenStreamName': fullscreen.text,
            'snapshotSource': shownSnapshot(),
            'snapshotEntityId': snapshotEntity.text,
            'snapshotUrl': snapshotUrl.text,
          });
      if (!mounted) return;
      if (!result.ok) {
        _message(
          cameraStreamsText(context, 'Could not save the camera'),
          message: result.error,
          kind: ToastKind.error,
        );
      }
    });
  }

  Future<void> _editView(CameraViewConfig? view) async {
    final cameras = widget.container.camera.config.cameras;
    final name = TextEditingController(text: view?.name ?? '');
    final selected = [...?view?.cameraIds];
    var showCameraNames = view?.showCameraNames ?? true;
    int? grid = view?.grid;
    final submitted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            view == null
                ? cameraStreamsText(context, 'Create camera view')
                : cameraStreamsText(context, 'Edit view'),
          ),
          content: SizedBox(
            width: 640,
            child: EdgeFade(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LabeledField(
                      label: cameraStreamsText(context, 'Name'),
                      child: TextField(
                        controller: name,
                        decoration: const InputDecoration(),
                      ),
                    ),
                    // What ks://camera/<id> links and automations take.
                    // Unlike the name, it survives a rename.
                    if (view != null) ...[
                      const SizedBox(height: 12),
                      LabeledField(
                        label: cameraStreamsText(context, 'View ID'),
                        child: CopyBox(value: view.id),
                      ),
                    ],
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        cameraStreamsText(context, 'Show camera names'),
                      ),
                      value: showCameraNames,
                      onChanged: (value) =>
                          setDialogState(() => showCameraNames = value),
                    ),
                    const SizedBox(height: 12),
                    // Order is the grid order, so the chosen cameras get their
                    // own list you can drag: reading position off a checkbox
                    // list meant re-ticking everything to move one tile.
                    if (selected.isNotEmpty) ...[
                      _sectionLabel(
                        context,
                        cameraStreamsText(context, 'Grid'),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 8),
                        child: KsDropdown<int>(
                          expand: true,
                          value: (grid ?? selected.length).clamp(
                            selected.length,
                            12,
                          ),
                          items: [
                            for (var size = selected.length; size <= 12; size++)
                              DropdownMenuItem(
                                value: size,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CameraGridPreview(
                                      count: size,
                                      width: 34,
                                      height: 22,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      (size == 1
                                          ? l10n(context).cameraStreamsOneCamera
                                          : l10n(
                                              context,
                                            ).cameraStreamsManyCameras)(
                                        '$size',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              setDialogState(() => grid = value),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 12),
                        child: CameraGridPreview(
                          count: (grid ?? selected.length).clamp(
                            selected.length,
                            12,
                          ),
                          filled: selected.length,
                        ),
                      ),
                      _sectionLabel(
                        context,
                        cameraStreamsText(context, 'In this view'),
                      ),
                      ReorderableListView(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        // onReorderItem: newIndex is already adjusted for the
                        // removal, unlike the deprecated onReorder.
                        onReorderItem: (oldIndex, newIndex) =>
                            setDialogState(() {
                              selected.insert(
                                newIndex,
                                selected.removeAt(oldIndex),
                              );
                            }),
                        children: [
                          for (final (index, id) in selected.indexed)
                            SettingsRow(
                              key: ValueKey(id),
                              contentPadding: EdgeInsets.zero,
                              leading: ReorderableDragStartListener(
                                index: index,
                                child: const Icon(Icons.drag_handle),
                              ),
                              title: Text(_cameraName(cameras, id)),
                              subtitle: Text(
                                l10n(
                                  context,
                                ).cameraStreamsPosition('${index + 1}'),
                              ),
                              // A tablet has no drag: the same reordering,
                              // one step at a time.
                              trailing: OrderActions(
                                first: index == 0,
                                last: index == selected.length - 1,
                                onUp: () => setDialogState(
                                  () => selected.insert(
                                    index - 1,
                                    selected.removeAt(index),
                                  ),
                                ),
                                onDown: () => setDialogState(
                                  () => selected.insert(
                                    index + 1,
                                    selected.removeAt(index),
                                  ),
                                ),
                                onRemove: () =>
                                    setDialogState(() => selected.remove(id)),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (cameras.any((c) => !selected.contains(c.id))) ...[
                      _sectionLabel(
                        context,
                        cameraStreamsText(context, 'Available'),
                      ),
                      for (final camera in cameras)
                        if (!selected.contains(camera.id))
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              camera.missing
                                  ? Icons.link_off_outlined
                                  : Icons.videocam_outlined,
                            ),
                            title: Text(camera.name),
                            subtitle: camera.missing
                                ? Text(
                                    cameraStreamsText(
                                      context,
                                      'Missing from Go2RTC',
                                    ),
                                  )
                                : null,
                            trailing: const Icon(Icons.add_circle_outline),
                            enabled: selected.length < 12,
                            onTap: selected.length >= 12
                                ? null
                                : () => setDialogState(() {
                                    selected.add(camera.id);
                                    if (grid != null &&
                                        grid! < selected.length) {
                                      grid = selected.length;
                                    }
                                  }),
                          ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(cameraStreamsText(context, 'Cancel')),
            ),
            FilledButton(
              // The default view may be saved empty — that is how it is
              // retired, since it cannot be deleted.
              onPressed: selected.isEmpty && view?.isDefault != true
                  ? null
                  : () => Navigator.pop(context, true),
              child: Text(cameraStreamsText(context, 'Save')),
            ),
          ],
        ),
      ),
    );
    if (submitted != true) return;
    await _run(() async {
      final result = await widget.container.commands.execute('cameraPutView', {
        'id': view?.id ?? '',
        'name': name.text,
        'cameraIds': selected,
        'showCameraNames': showCameraNames,
        if (selected.isNotEmpty)
          'grid': (grid ?? selected.length).clamp(selected.length, 12),
      });
      if (!mounted) return;
      if (!result.ok) {
        _message(
          cameraStreamsText(context, 'Could not save the view'),
          message: result.error,
          kind: ToastKind.error,
        );
      }
    });
  }

  Future<bool> _confirm(String title, String message) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(cameraStreamsText(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(cameraStreamsText(context, 'Delete')),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _deleteServer(CameraServer server) async {
    if (!await _confirm(
      l10n(context).cameraStreamsDeleteNamed(server.name),
      cameraStreamsText(
        context,
        'Its cameras will be removed from every view.',
      ),
    )) {
      return;
    }
    await _run(() async {
      await widget.container.commands.execute('cameraDeleteServer', {
        'id': server.id,
      });
    });
  }

  Future<void> _deleteCamera(CameraSource camera) async {
    if (!await _confirm(
      l10n(context).cameraStreamsDeleteNamed(camera.name),
      cameraStreamsText(context, 'It will be removed from every view.'),
    )) {
      return;
    }
    await _run(() async {
      await widget.container.commands.execute('cameraDeleteSource', {
        'id': camera.id,
      });
    });
  }

  String _unusedText(int count) => (count == 1
      ? l10n(context).cameraStreamsOneUnusedCamera
      : l10n(context).cameraStreamsManyUnusedCameras)('$count');

  /// Clears what an import left behind in one go (issue #1467): every
  /// camera no view holds.
  Future<void> _deleteUnused() async {
    final count = widget.container.camera.config.unusedCameras.length;
    if (count == 0) return;
    if (!await _confirm(
      cameraStreamsText(context, 'Delete unused cameras?'),
      _unusedText(count),
    )) {
      return;
    }
    await _run(() async {
      await widget.container.commands.execute('cameraDeleteUnused', const {});
    });
  }

  Future<void> _deleteView(CameraViewConfig view) async {
    if (!await _confirm(
      l10n(context).cameraStreamsDeleteNamed(view.name),
      cameraStreamsText(context, 'This cannot be undone.'),
    )) {
      return;
    }
    await _run(() async {
      await widget.container.commands.execute('cameraDeleteView', {
        'id': view.id,
      });
    });
  }
}

/// A miniature of a camera grid: the UniFi Protect layout for [count]
/// slots, numbered in view order up to [filled]. Cameras fill the largest
/// tiles first, matching the live view, so number one always sits on the
/// biggest tile and unfilled slots are the smallest. Small sizes drop the
/// numbers and serve as the dropdown's layout icons. The layout tables
/// mirror assets/camera-view/camera-view.js and the remote UI preview.
class CameraGridPreview extends StatelessWidget {
  const CameraGridPreview({
    super.key,
    required this.count,
    this.filled,
    this.width = 210,
    this.height = 126,
  });

  final int count;

  /// Slots holding a camera; the rest render as empty cells. Defaults to
  /// every slot.
  final int? filled;

  final double width;
  final double height;

  /// [columns, rows] in layout units per grid size.
  static const _grids = <int, List<int>>{
    1: [1, 1],
    2: [2, 1],
    3: [2, 2],
    4: [2, 2],
    5: [4, 2],
    6: [3, 3],
    7: [4, 4],
    8: [3, 4],
    9: [3, 3],
    10: [4, 4],
    11: [5, 4],
    12: [6, 6],
  };

  /// [columnSpan, rowSpan] of the leading tiles that cover several units;
  /// every other tile is a single unit placed in reading order.
  static const _spans = <int, List<List<int>>>{
    3: [
      [1, 2],
    ],
    5: [
      [2, 2],
    ],
    6: [
      [2, 2],
    ],
    7: [
      [2, 2],
      [2, 2],
      [2, 2],
    ],
    8: [
      [1, 2],
      [1, 2],
      [1, 1],
      [1, 1],
      [1, 2],
      [1, 2],
    ],
    10: [
      [2, 2],
      [1, 1],
      [1, 1],
      [1, 1],
      [1, 1],
      [2, 2],
    ],
    11: [
      [2, 2],
      [2, 2],
      [1, 1],
      [1, 1],
      [2, 2],
    ],
    12: [
      [3, 3],
      [3, 3],
      [3, 3],
    ],
  };

  @override
  Widget build(BuildContext context) {
    final grid = _grids[count];
    if (grid == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final columns = grid[0];
    final rows = grid[1];
    final cameras = filled ?? count;
    final numbered = height >= 60;
    final inset = height >= 60 ? 1.5 : 0.7;
    final spans = _spans[count] ?? const <List<int>>[];
    final tiles = _place(count, columns, rows, spans);
    // Cameras take the largest tiles first, exactly like the live view:
    // rank[slot] is which camera (by view order) sits in that slot.
    int area(int slot) =>
        slot < spans.length ? spans[slot][0] * spans[slot][1] : 1;
    final priority = [for (var slot = 0; slot < count; slot++) slot]
      ..sort((a, b) {
        final byArea = area(b) - area(a);
        return byArea != 0 ? byArea : a - b;
      });
    final rank = List<int>.filled(count, 0);
    for (var position = 0; position < count; position++) {
      rank[priority[position]] = position;
    }
    return Center(
      child: SizedBox(
        width: width,
        height: height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final cellWidth = constraints.maxWidth / columns;
            final cellHeight = constraints.maxHeight / rows;
            return Stack(
              children: [
                for (final (index, tile) in tiles.indexed)
                  Positioned(
                    left: tile[0] * cellWidth,
                    top: tile[1] * cellHeight,
                    width: tile[2] * cellWidth,
                    height: tile[3] * cellHeight,
                    child: Padding(
                      padding: EdgeInsets.all(inset),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: rank[index] < cameras
                              ? scheme.surfaceContainerHighest
                              : null,
                          border: Border.all(
                            color: rank[index] < cameras
                                ? scheme.outline
                                : scheme.outlineVariant,
                          ),
                          borderRadius: BorderRadius.circular(
                            numbered ? 4 : 1.5,
                          ),
                        ),
                        child: numbered && rank[index] < cameras
                            ? Center(
                                child: Text(
                                  '${rank[index] + 1}',
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Reading-order auto-placement, the rule CSS grid auto-flow applies in
  /// the live view. Returns [column, row, columnSpan, rowSpan] per tile.
  static List<List<int>> _place(
    int count,
    int columns,
    int rows,
    List<List<int>> spans,
  ) {
    final occupied = [
      for (var row = 0; row < rows; row++) List.filled(columns, false),
    ];
    final tiles = <List<int>>[];
    for (var index = 0; index < count; index++) {
      final span = index < spans.length ? spans[index] : const [1, 1];
      search:
      for (var row = 0; row + span[1] <= rows; row++) {
        for (var col = 0; col + span[0] <= columns; col++) {
          var free = true;
          for (var r = row; r < row + span[1] && free; r++) {
            for (var c = col; c < col + span[0]; c++) {
              if (occupied[r][c]) {
                free = false;
                break;
              }
            }
          }
          if (!free) continue;
          for (var r = row; r < row + span[1]; r++) {
            for (var c = col; c < col + span[0]; c++) {
              occupied[r][c] = true;
            }
          }
          tiles.add([col, row, span[0], span[1]]);
          break search;
        }
      }
    }
    return tiles;
  }
}
