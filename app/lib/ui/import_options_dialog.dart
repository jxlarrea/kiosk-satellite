import 'package:flutter/material.dart';

import 'kit.dart';
import '../l10n/messages.dart';

/// What a configuration import should do about the two things a backup
/// carries that belong to one specific device (issue #25): its identity
/// (device name + ESPHome node name) and its page data (which includes the
/// Voice Satellite selection). And whether its native dashboards come
/// along, which on a fleet member reach every kiosk of the fleet.
typedef ImportOptions = ({
  bool adoptIdentity,
  bool importLocalStorage,
  bool importDashboards,
});

/// How many native dashboards a configuration file carries.
int backupDashboardCount(Object? config) =>
    config is Map && config['nativeDashboards'] is List
    ? (config['nativeDashboards'] as List).length
    : 0;

/// Ask the two import questions. Returns null when cancelled.
///
/// The defaults track the choice: replacing the original device pulls its
/// dashboard data along, a new device starts with its own, and a touched
/// checkbox stops following. Native dashboards are asked about only when
/// the file has some, and stay off until checked.
Future<ImportOptions?> showImportOptionsDialog(
  BuildContext context, {
  String? backupDeviceName,
  int dashboards = 0,
}) {
  var adopt = false;
  var local = false;
  var localTouched = false;
  var boards = false;
  final replaceLabel =
      (backupDeviceName == null || backupDeviceName.trim().isEmpty)
      ? deviceText(context, 'Replace the original device')
      : l10n(context).deviceReplaceNamed(backupDeviceName.trim());
  return showDialog<ImportOptions>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(deviceText(context, 'Import configuration')),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                deviceText(
                  context,
                  "Replace this device's settings with the file's? The page "
                  'may reload.',
                ),
              ),
              SizedBox(height: 16),
              ScrollingSegments(
                child: SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: Text(deviceText(context, 'Set up as new device')),
                    ),
                    ButtonSegment(value: true, label: Text(replaceLabel)),
                  ],
                  selected: {adopt},
                  onSelectionChanged: (selection) => setState(() {
                    adopt = selection.first;
                    if (!localTouched) local = adopt;
                  }),
                ),
              ),
              SizedBox(height: 4),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  adopt
                      ? deviceText(
                          context,
                          'Keeps the backup\'s name and ESPHome identity; the '
                          'original device must stay offline.',
                        )
                      : deviceText(
                          context,
                          'Assign its own name and ESPHome identity, so both '
                          'devices are unique.',
                        ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: local,
                onChanged: (v) => setState(() {
                  local = v == true;
                  localTouched = true;
                }),
                title: Text(
                  deviceText(context, "Restore Webview's local storage"),
                ),
                subtitle: Text(
                  deviceText(
                    context,
                    'Includes the Home Assistant signed in session and the '
                    'Voice Satellite assist_satellite selection - two devices '
                    'must not share one satellite.',
                  ),
                ),
              ),
              if (dashboards > 0)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: boards,
                  onChanged: (v) => setState(() => boards = v == true),
                  title: Text(deviceText(context, 'Import native dashboards')),
                  // A warning, as the dashboards of a fleet member are the
                  // whole fleet's.
                  subtitle: Text(
                    deviceText(
                      context,
                      'Replaces the dashboards with the same ID on this '
                      'kiosk. If this kiosk is in a fleet that shares native '
                      'dashboards, they are saved on the fleet leader and '
                      'replace its dashboards on every kiosk in the fleet.',
                    ),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(deviceText(context, 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, (
              adoptIdentity: adopt,
              importLocalStorage: local,
              importDashboards: boards,
            )),
            child: Text(deviceText(context, 'Import')),
          ),
        ],
      ),
    ),
  );
}
