import 'dart:async';

import 'package:flutter/material.dart';

import '../app_container.dart';
import '../core/events.dart';
import '../l10n/messages.dart';
import '../managers/ground_control/ground_control_manager.dart';
import '../managers/settings/definitions.dart' as defs;
import 'kit.dart';

/// The Ground Control page's status rows, under Enable Ground Control:
/// whether the kiosk found and signed in to Kiosk Satellite Ground Control,
/// who is enrolled there, Open for its app and its version, architecture and
/// whether it runs on the CPU or with CUDA. Mirrored in the remote admin
/// (ground_control.js).
class GroundControlStatusRow extends StatefulWidget {
  const GroundControlStatusRow({super.key, required this.container});

  final AppContainer container;

  @override
  State<GroundControlStatusRow> createState() => _GroundControlStatusRowState();
}

class _GroundControlStatusRowState extends State<GroundControlStatusRow> {
  StreamSubscription<Object?>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.container.bus.on<RemoteStatusChanged>().listen((e) {
      if (e.topic == 'ground-control' && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.container;
    if (!c.settings.get(defs.groundControlEnabled)) {
      return const SizedBox.shrink();
    }
    final scheme = Theme.of(context).colorScheme;
    final m = c.groundControl;
    final names = [
      for (final p in m.people) '${p['name'] ?? ''}',
    ].where((n) => n.isNotEmpty).toList();
    final (String word, Color color, String detail) = switch (m.status) {
      'connected' => (
        voiceText(context, 'Connected'),
        scheme.primary,
        names.isEmpty
            ? voiceText(context, 'Nobody is enrolled yet.')
            : names.join(', '),
      ),
      'connecting' => (
        voiceText(context, 'Connecting'),
        scheme.onSurfaceVariant,
        m.baseUrl ?? '',
      ),
      'unreachable' => (
        voiceText(context, 'Not reachable'),
        scheme.tertiary,
        m.baseUrl ?? '',
      ),
      'waiting_ha' => (
        voiceText(context, 'Waiting for Home Assistant'),
        scheme.tertiary,
        voiceText(
          context,
          "Ground Control can't connect to Home Assistant. The kiosk keeps trying.",
        ),
      ),
      'refused' => (
        voiceText(context, 'Sign-in refused'),
        scheme.tertiary,
        voiceText(context, "Home Assistant refused this kiosk's token."),
      ),
      'pending' => (
        voiceText(context, 'Waiting for approval'),
        scheme.tertiary,
        voiceText(
          context,
          'Approve this kiosk on the Kiosks page of the Ground Control app.',
        ),
      ),
      'declined' => (
        voiceText(context, 'Declined'),
        scheme.tertiary,
        voiceText(
          context,
          'This kiosk was declined in the Ground Control app. Approve it on the Kiosks page.',
        ),
      ),
      'unsigned' => (
        voiceText(context, 'Not accepted'),
        scheme.tertiary,
        voiceText(
          context,
          "This build of Kiosk Satellite can't connect to Ground Control.",
        ),
      ),
      _ => (
        voiceText(context, 'Searching'),
        scheme.onSurfaceVariant,
        voiceText(context, 'Looking for Ground Control on the network.'),
      ),
    };
    final status = SettingsRow(
      title: Text(voiceText(context, 'Ground Control')),
      subtitle: detail.isEmpty ? null : Text(detail),
      trailing: Text(
        word,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: color,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
    final app = m.appUrl;
    if (app == null) return status;
    final valueStyle = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    Widget value(String title, String text) => SettingsRow(
      title: Text(voiceText(context, title)),
      trailing: Text(text, style: valueStyle),
    );
    final arch = '${m.install['arch'] ?? ''}';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: separatedRows([
        status,
        // The app's page in Home Assistant, or the container's own page,
        // over the dashboard like a tapped dashboard link.
        SettingsRow(
          title: Text(voiceText(context, 'Ground Control app')),
          subtitle: Text(
            voiceText(context, 'People, enrollment, sessions and settings.'),
          ),
          trailing: TextButton(
            onPressed: () {
              Navigator.of(context).popUntil((route) => route.isFirst);
              c.browser.showLinkOverlay(app);
            },
            child: Text(voiceText(context, 'Open')),
          ),
        ),
        // What the service said about itself when the kiosk connected. An
        // older Ground Control only gives its version.
        if (m.version.isNotEmpty) value('Version', m.version),
        if (arch.isNotEmpty) value('Architecture', arch),
        if (m.install.isNotEmpty)
          value('Runs on', GroundControlManager.runsOn(m.install)),
      ]),
    );
  }
}

/// Under Enable Face Recognition: Enroll a face picks a person from Ground
/// Control, or a new one, and starts the guided capture on this kiosk. The
/// settings close so the capture fills the screen.
class FaceEnrollRow extends StatelessWidget {
  const FaceEnrollRow({super.key, required this.container});

  final AppContainer container;

  Future<void> _start(BuildContext context) async {
    final t = l10n(context);
    final people = container.groundControl.people;
    final picked = await showRadioPicker<String>(
      context,
      title: t.faceEnrollPickTitle,
      options: [
        for (final p in people)
          if ('${p['id'] ?? ''}'.isNotEmpty)
            PickerOption(
              '${p['id']}',
              '${p['name'] ?? ''}',
              detail: p['has_face'] == true ? t.faceEnrollEnrolled : null,
            ),
        PickerOption('', t.faceEnrollNewPerson),
      ],
    );
    if (picked == null || !context.mounted) return;
    String? id = picked.isEmpty ? null : picked;
    var name = id == null
        ? ''
        : '${people.firstWhere((p) => p['id'] == id)['name'] ?? ''}';
    String? color = id == null
        ? null
        : people.firstWhere((p) => p['id'] == id)['color'] as String?;
    if (id == null) {
      name = await _askName(context) ?? '';
      if (name.isEmpty || !context.mounted) return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
    container.bus.publish(
      FaceEnrollRequested(personId: id, name: name, color: color),
    );
  }

  Future<String?> _askName(BuildContext context) {
    final t = l10n(context);
    final field = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t.faceEnrollNewPerson),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: TextField(
            controller: field,
            autofocus: true,
            maxLength: 40,
            decoration: InputDecoration(labelText: t.faceEnrollNameLabel),
            onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(t.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(field.text.trim()),
            child: Text(t.faceEnrollStart),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = l10n(context);
    final connected = container.groundControl.status == 'connected';
    return SettingsRow(
      leading: const Icon(Icons.face_retouching_natural),
      title: Text(t.faceEnrollRowTitle),
      subtitle: Text(t.faceEnrollRowDescription),
      enabled: connected,
      trailing: const Icon(Icons.chevron_right),
      onTap: connected ? () => unawaited(_start(context)) : null,
    );
  }
}
