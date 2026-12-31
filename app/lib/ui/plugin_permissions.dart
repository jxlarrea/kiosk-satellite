import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/lifecycle.dart';
import '../core/permissions.dart';
import '../l10n/messages.dart';
import 'kit.dart';
import 'settings_search.dart';

/// Required system permissions at the end of a plugin's page: what a plugin
/// that declares overlay.system needs to show its overlays over other apps.
class PluginPermissionsGroup extends StatefulWidget {
  const PluginPermissionsGroup({super.key, required this.id});
  final String id;

  @override
  State<PluginPermissionsGroup> createState() => _PluginPermissionsGroupState();
}

class _PluginPermissionsGroupState extends State<PluginPermissionsGroup>
    with WidgetsBindingObserver {
  bool? _granted;
  final _returned = ReturnWatch();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The grant is given on an OS screen that reports nothing back.
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    bool? granted;
    try {
      granted = await Permission.systemAlertWindow.isGranted;
    } catch (_) {}
    if (mounted) setState(() => _granted = granted);
  }

  @override
  Widget build(BuildContext context) {
    final granted = _granted == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(pluginText(context, 'Required system permissions')),
        SettingsCard(
          children: [
            SearchLandingTarget(
              id: 'plugin:${widget.id}:permissions',
              child: SettingsRow(
                leading: Icon(
                  granted
                      ? Icons.check_circle_outline
                      : Icons.open_in_new_off_outlined,
                  color: granted ? null : Theme.of(context).colorScheme.error,
                ),
                title: Text(pluginText(context, 'Display over other apps')),
                subtitle: Text(
                  pluginText(
                    context,
                    granted
                        ? 'The plugin can show its overlays over other apps.'
                        : 'Without this the plugin cannot show its overlays over other apps.',
                  ),
                ),
                trailing: granted
                    ? null
                    : TextButton(
                        onPressed: () async {
                          await requestOsPermission(
                            Permission.systemAlertWindow,
                          );
                          await _refresh();
                        },
                        child: Text(pluginText(context, 'Grant')),
                      ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
