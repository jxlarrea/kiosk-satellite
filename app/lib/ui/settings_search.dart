import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../managers/settings/definitions.dart';
import '../managers/wake_word/permission_descriptions.dart';

/// Settings search, One UI style: one index over everything the Settings
/// panes can show, built from the declarative definitions plus a short list
/// of hand-built rows the definitions do not cover. The remote admin UI
/// carries the same feature over the same data (it renders from
/// GET /api/settings); its hand-built list mirrors [handBuiltSearchEntries].

/// One searchable row. Definition-backed entries carry their [defKey];
/// hand-built rows and the category pages themselves carry an anchor id (or
/// none, which lands on the top of the category).
class SettingsSearchEntry {
  const SettingsSearchEntry({
    required this.category,
    required this.title,
    required this.description,
    this.defKey,
    this.isPage = false,
    this.anchorId,
    this.subpage,
    this.englishAlias = '',
    this.voiceRuntime,
    this.textCategory,
  });

  /// The definitions category ('Home Assistant'), which is also the pane the
  /// result opens.
  final String category;
  final String title;
  final String description;
  final String englishAlias;

  /// Set for entries backed by a [SettingDef]; lets the landing resolver walk
  /// the dependsOn chain when the row is currently gated off.
  final String? defKey;

  /// The category page itself as a result ("Screensaver"), matching One UI,
  /// where pages are findable alongside their settings.
  final bool isPage;

  /// Where tapping the result scrolls to when the entry is not backed by a
  /// definition; null means the top of the pane. Definition-backed entries
  /// resolve their landing from [defKey] instead (see [resolveSearchAnchor]).
  final String? anchorId;

  /// Set on Voice Satellite's hand-built rows: 'dashboard' for the
  /// integration's live rows, 'native' for the kiosk's own page. Only the
  /// runtime the kiosk is on finds them.
  final String? voiceRuntime;

  /// The catalog the title and description are translated from, when it is
  /// not [category]'s own: a row that moved to another page keeps its words.
  final String? textCategory;

  /// The second-level page this row is on, for hand-built rows that moved
  /// onto one. Definition-backed entries take it from the definition
  /// instead, and page entries leave it null: they land on the entry row,
  /// which is on the page above.
  final String? subpage;
}

/// Rows both UIs hand-build outside the definitions, so a search for
/// "permissions" or "export" still lands somewhere. Mirrored in the remote
/// admin's SEARCH_EXTRAS; keep the two lists in step.
const List<SettingsSearchEntry> handBuiltSearchEntries = [
  // No setting draws Custom Pages, so the page and its rows are listed
  // here (remote: DEFLESS_SUBPAGES and SEARCH_EXTRAS).
  SettingsSearchEntry(
    category: 'Home Assistant',
    title: 'Custom Pages',
    description: 'Your custom HTML pages served as a dashboard',
    anchorId: 'sub:Custom Pages',
    isPage: true,
  ),
  SettingsSearchEntry(
    category: 'Home Assistant',
    title: 'Share Home Assistant connection',
    description:
        "Custom pages talk to Home Assistant through the kiosk's connection, "
        'with no token in the page.',
    subpage: 'Custom Pages',
    anchorId: 'ha.custom_pages_socket',
  ),
  SettingsSearchEntry(
    category: 'Home Assistant',
    title: 'Add page',
    description:
        'Add HTML pages from the Home Assistant www folder or another server '
        'to pick them like a dashboard.',
    subpage: 'Custom Pages',
    anchorId: 'x:custom_pages',
  ),
  SettingsSearchEntry(
    category: 'Home Assistant',
    title: 'Custom page guide',
    description: 'How to build a page that talks to Home Assistant.',
    subpage: 'Custom Pages',
    anchorId: 'x:custom_pages_docs',
  ),
  // No setting draws the URL Filter either (remote: DEFLESS_SUBPAGES and
  // SEARCH_EXTRAS).
  SettingsSearchEntry(
    category: 'Browser',
    title: 'URL Filter',
    description:
        'Block or allow pages by address pattern or regular expression',
    anchorId: 'sub:URL Filter',
    isPage: true,
  ),
  SettingsSearchEntry(
    category: 'Browser',
    title: 'Add rule',
    description:
        "Links or pages that match a Block rule don't load. Add an Allow only rule to load only the pages it matches.",
    subpage: 'URL Filter',
    anchorId: 'x:url_filter',
  ),
  SettingsSearchEntry(
    category: 'Browser',
    title: 'Show blocked page notice',
    description:
        "Show a short notice with the rule's name when a page is blocked.",
    subpage: 'URL Filter',
    anchorId: 'browser.url_filter_notice',
  ),
  SettingsSearchEntry(
    category: 'Device',
    title: 'TLS',
    description: 'Connection encryption and certificates',
    subpage: 'TLS',
  ),
  SettingsSearchEntry(
    category: "Plugins",
    title: "Enable Plugins",
    description:
        "Plugins add additional community developed features to Kiosk Satellite.",
    anchorId: "x:plugins:master",
  ),
  SettingsSearchEntry(
    category: "Plugins",
    title: "Browse plugins",
    description: "Find plugins made by the community",
    anchorId: "x:plugins:browse",
  ),
  SettingsSearchEntry(
    category: "Plugins",
    title: "Add plugin",
    description: "Install from a GitHub repository",
    anchorId: "x:plugins:add",
  ),
  SettingsSearchEntry(
    category: "Plugins",
    title: "Install from ZIP",
    description: "For developers only: test a local build",
    anchorId: "x:plugins:zip",
  ),
  SettingsSearchEntry(
    category: "Plugins",
    title: "Create a plugin",
    description:
        "Learn how to create plugins with the Hello World template and documentation.",
    anchorId: "x:plugins:create",
  ),
  SettingsSearchEntry(
    category: "To-do",
    title: "Open To-do",
    description: "Show the lists on this kiosk.",
    anchorId: "x:todo_open",
  ),
  SettingsSearchEntry(
    category: "To-do",
    title: "Manage to-do lists using Voice Satellite",
    description:
        "Needs the Kiosk Satellite to-do blueprint and an LLM conversation "
        "agent in Home Assistant.",
    anchorId: "x:todo_voice",
  ),
  SettingsSearchEntry(
    category: "Calendar",
    title: "Open calendar",
    description: "Show the calendar on this kiosk.",
    anchorId: "x:calendar_open",
  ),
  SettingsSearchEntry(
    category: "Calendar",
    title: "Add a calendar",
    description:
        "Add the Home Assistant calendars to show in Settings > Calendar.",
    anchorId: "x:calendar_add",
  ),
  SettingsSearchEntry(
    category: "Calendar",
    title: "Manage the calendar using Voice Satellite",
    description:
        "Needs the Kiosk Satellite calendar blueprint and an LLM conversation "
        "agent in Home Assistant.",
    anchorId: "x:calendar_voice",
  ),
  SettingsSearchEntry(
    category: "Alarms",
    title: "Manage alarms using Voice Satellite",
    description:
        "Needs the Kiosk Satellite alarms blueprint and an LLM conversation "
        "agent in Home Assistant.",
    anchorId: "x:alarms_voice",
  ),
  SettingsSearchEntry(
    category: "Timers",
    title: "Manage timers",
    description: "Set a timer",
    anchorId: "x:timers_manage",
  ),
  SettingsSearchEntry(
    category: "Timers",
    title: "Manage timers using Voice Satellite",
    description: "Works without a blueprint or an LLM conversation agent.",
    anchorId: "x:timers_voice",
  ),
  SettingsSearchEntry(
    category: "Sendspin",
    title: "Manage music using Voice Satellite",
    description:
        "Needs the Kiosk Satellite music blueprint and an LLM conversation "
        "agent in Home Assistant.",
    subpage: "Music Library",
    anchorId: "x:library_voice",
  ),
  SettingsSearchEntry(
    category: "Device",
    title: "Battery Saver Mode guide",
    description:
        "Read how each lock and background option behaves across Android "
        "manufacturers.",
    subpage: "Battery Saver Mode",
    anchorId: "x:battery_saver_docs",
  ),
  SettingsSearchEntry(
    category: "Device",
    title: "Learn how we process your data",
    description:
        "What Kiosk Satellite Analytics sends and what it never sends.",
    subpage: "Kiosk Satellite Analytics",
    anchorId: "x:analytics_docs",
  ),
  SettingsSearchEntry(
    category: "Device",
    title: "Install from file",
    description:
        "Upload a Kiosk Satellite APK through the remote admin and install it.",
    subpage: "Updates",
    anchorId: "x:update_upload",
  ),
  SettingsSearchEntry(
    category: "Device",
    title: "Custom repository guide",
    description:
        "How to host the releases file and the APKs on your own network.",
    subpage: "Updates",
    anchorId: "x:update_docs",
  ),
  SettingsSearchEntry(
    category: "Device",
    title: "Shizuku access",
    description: "Checking availability",
    subpage: "Shizuku",
    anchorId: "x:shizuku:permission",
  ),
  SettingsSearchEntry(
    category: "Device",
    title: "Test connection",
    description: "Read the process identity without changing the device.",
    subpage: "Shizuku",
    anchorId: "x:shizuku:identity",
  ),
  SettingsSearchEntry(
    category: "Device",
    title: "Grant all permissions",
    description:
        "Grant all permissions used by KS, including features that are currently off.",
    subpage: "Shizuku",
    anchorId: "x:shizuku:grantAll",
  ),
  SettingsSearchEntry(
    category: "Device",
    title: "Set up Shizuku",
    description: "Read installation and startup instructions.",
    subpage: "Shizuku",
    anchorId: "x:shizuku:setup",
  ),
  // Fleet Management: the hand-built cards on the leader's page.
  SettingsSearchEntry(
    category: 'Fleet',
    title: 'Followers',
    description: 'The kiosks this one leads, their state and a way to add one.',
    anchorId: 'x:fleet_followers',
  ),
  SettingsSearchEntry(
    category: 'Fleet',
    title: 'Profiles',
    description:
        'The named lists a follower can be given: categories, credentials, '
        'the dashboard and the settings left out.',
    anchorId: 'x:fleet_default',
  ),
  SettingsSearchEntry(
    category: 'Fleet',
    title: 'Update the fleet',
    description: 'Install the release offered to each follower, then here.',
    anchorId: 'x:fleet_update',
  ),
  // Intercom: the hand-built roster card.
  SettingsSearchEntry(
    category: 'Intercom',
    title: 'Kiosks',
    description: 'Known kiosks and whether each can take a call.',
    anchorId: 'x:intercom_kiosks',
  ),
  SettingsSearchEntry(
    category: 'Home Assistant',
    title: 'Validate connection',
    description: 'Check the URL and token against your Home Assistant.',
    anchorId: 'x:ha_validate',
  ),
  SettingsSearchEntry(
    category: 'Home Assistant',
    title: 'Secure context proxy',
    description:
        'Serve a plain-http Home Assistant through a secure proxy inside '
        'the app.',
    anchorId: 'x:secure_proxy',
  ),
  // On Settings > Navigation, with its words from the Home Assistant
  // catalog that the dashboard picker uses.
  SettingsSearchEntry(
    category: 'Navigation',
    textCategory: 'Home Assistant',
    title: 'Default dashboard',
    description: 'The view the kiosk shows when it starts.',
    anchorId: 'x:dashboard_picker',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Assigned satellite',
    description:
        'The assist_satellite entity this kiosk identifies as in Home '
        'Assistant.',
    anchorId: 'x:assigned_satellite',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Auto start',
    description: 'Auto start Voice Satellite on dashboard load.',
    anchorId: 'x:assigned_satellite',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Assist pipeline 1',
    description: 'The Assist pipeline voice commands run through.',
    anchorId: 'x:assigned_satellite',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Assist pipeline 2',
    description: 'The pipeline used when the second wake word triggers.',
    anchorId: 'x:assigned_satellite',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Engine',
    description: 'Start or Stop the Voice Satellite engine.',
    anchorId: 'x:assigned_satellite',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Mute',
    description: 'Stop listening for wake words.',
    anchorId: 'x:assigned_satellite',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Finished speaking detection',
    description: 'How long a pause ends a voice command.',
    anchorId: 'x:assigned_satellite',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Disable muted microphone warning',
    description:
        'Hide the muted microphone warning at startup and whenever '
        'the satellite microphone is muted.',
    anchorId: 'x:assigned_satellite',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Debug logging',
    description: 'Show Voice Satellite debug info in the browser console.',
    anchorId: 'x:assigned_satellite',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Voice Satellite version',
    description: 'The integration version installed in Home Assistant.',
    anchorId: 'x:assigned_satellite',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Wake word engine',
    description: 'Where detection runs and which engine listens.',
    anchorId: 'x:vs_wake',
    subpage: 'Wake Word',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Wake word sensitivity',
    description: 'How easily the wake word triggers.',
    anchorId: 'x:vs_wake',
    subpage: 'Wake Word',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Wake word noise gate',
    description:
        'Skip local wake word inference while the room is quiet, saving CPU.',
    anchorId: 'x:vs_wake',
    subpage: 'Wake Word',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Stop word interruption',
    description: 'Say the stop word to interrupt responses.',
    anchorId: 'x:vs_wake',
    subpage: 'Wake Word',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Wake word 1',
    description: 'The word that starts a voice command.',
    anchorId: 'x:vs_wake',
    subpage: 'Wake Word',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Wake word 2',
    description: 'A second wake word, answered by Assist pipeline 2.',
    anchorId: 'x:vs_wake',
    subpage: 'Wake Word',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Cached models',
    description:
        'Re-download from Home Assistant. Use after re-publishing a model.',
    anchorId: 'x:vs_wake',
    subpage: 'Wake Word',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Skin',
    description: 'The look of the voice assistant overlay.',
    anchorId: 'x:vs_appearance',
    subpage: 'Appearance',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Theme mode',
    description: 'Light or dark rendering of the overlay.',
    anchorId: 'x:vs_appearance',
    subpage: 'Appearance',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Reactive activity bar',
    description:
        'The activity bar reacts to audio. NOT RECOMMENDED for low-power devices like the Echo Show.',
    anchorId: 'x:vs_appearance',
    subpage: 'Appearance',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Reactive bar update rate',
    description:
        'How often the activity bar redraws. Higher is smoother and uses '
        'more CPU.',
    anchorId: 'x:vs_appearance',
    subpage: 'Appearance',
    voiceRuntime: 'dashboard',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Text scale',
    description: 'The size of the overlay text.',
    anchorId: 'x:vs_appearance',
    subpage: 'Appearance',
    voiceRuntime: 'dashboard',
  ),
  // Native Voice Satellite's hand-built rows (voice_settings.dart).
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Status',
    description:
        'Whether Voice Satellite is listening and how Home Assistant knows '
        'this kiosk.',
    anchorId: 'x:vs_status',
    voiceRuntime: 'native',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Assistant 1',
    description: 'Answers wake word 1.',
    anchorId: 'x:vs_pipelines',
    subpage: 'Assistant',
    voiceRuntime: 'native',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Assistant 2',
    description: 'Answers wake word 2.',
    anchorId: 'x:vs_pipelines',
    subpage: 'Assistant',
    voiceRuntime: 'native',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Finished speaking detection',
    description: 'How long a pause ends a voice command.',
    anchorId: 'x:vs_pipelines',
    subpage: 'Assistant',
    voiceRuntime: 'native',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Wake word 1',
    description: 'The word that starts a voice command.',
    anchorId: 'x:vs_wake',
    subpage: 'Wake Word',
    voiceRuntime: 'native',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Custom Models',
    description: 'Add your own wake word models for any engine.',
    anchorId: 'x:vs_custom_models',
    subpage: 'Wake Word',
    voiceRuntime: 'native',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Wake word 2',
    description: 'A second wake word, answered by Assistant 2.',
    anchorId: 'x:vs_wake',
    subpage: 'Wake Word',
    voiceRuntime: 'native',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Run from the dashboard again',
    description:
        'Go back to the Voice Satellite integration. Nothing set here is '
        'lost.',
    anchorId: 'x:vs_rollback',
    voiceRuntime: 'native',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Wake Word Tester',
    description: 'A live look at what the engine hears and scores.',
    anchorId: 'x:wake_word_tester',
  ),
  SettingsSearchEntry(
    category: 'Gestures',
    title: 'Hand Gesture Tester',
    description: 'A live look at the fingers the camera reads.',
    anchorId: 'x:hand_gesture_tester',
  ),
  SettingsSearchEntry(
    category: 'Voice Satellite',
    title: 'Required system permissions',
    description: 'Microphone and the other grants wake word detection needs.',
    anchorId: 'x:vs_permissions',
  ),
  SettingsSearchEntry(
    category: 'Kiosk',
    title: 'Required system permissions',
    description: 'The grants the kiosk and lockdown protections lean on.',
    anchorId: 'x:kiosk_permissions',
  ),
  SettingsSearchEntry(
    category: 'Kiosk',
    title: 'Lockdown Mode',
    description:
        'Remote-only touch shield. Set it up from the Remote Admin UI; its '
        'grants live under Required system permissions.',
    anchorId: 'x:kiosk_permissions',
  ),
  SettingsSearchEntry(
    category: 'Launcher',
    title: 'Required system permissions',
    description: 'The grants Return automatically leans on.',
    anchorId: 'x:launcher_permissions',
  ),
  SettingsSearchEntry(
    category: 'Home',
    title: 'Home screen status',
    description:
        'Whether Kiosk Satellite is the device home screen, and where to '
        'finish setting it as the default.',
    anchorId: 'x:home_role',
  ),
  SettingsSearchEntry(
    category: 'Screen & Audio',
    title: 'Master volume',
    description:
        'The device volume the media and assistant faders scale '
        'under.',
    anchorId: 'x:master_volume',
  ),
  // The small clock is a Widgets entry now, but "clock" is still what
  // people search for.
  SettingsSearchEntry(
    category: 'Screensaver',
    title: 'Small clock',
    description: 'A clock widget in a corner of the screensaver.',
    defKey: 'screensaver.widgets',
  ),
  SettingsSearchEntry(
    category: 'Screensaver',
    title: 'Battery',
    description:
        'A battery widget in a corner of the screensaver: this device\'s '
        'own charge.',
    defKey: 'screensaver.widgets',
  ),
  SettingsSearchEntry(
    category: 'Screensaver',
    title: 'Weather forecast',
    description:
        'A forecast widget in a corner of the screensaver: the coming days, '
        'with their highs and lows.',
    defKey: 'screensaver.widgets',
  ),
  SettingsSearchEntry(
    category: 'Device',
    title: 'Permissions Manager',
    description:
        'Every Android grant the app can use, with its status: microphone, '
        'camera, notifications, unrestricted battery, display over other '
        'apps, modify system settings, system UI guard, device admin, all '
        'files access, usage access and location.',
    anchorId: 'x:device_permissions',
  ),
  SettingsSearchEntry(
    category: 'Device',
    title: 'Export configuration',
    description:
        "Save every setting, the page's local storage and the native dashboards to a file.",
    anchorId: 'x:export_config',
  ),
  SettingsSearchEntry(
    category: 'Device',
    title: 'Import configuration',
    description: "Replace this device's settings from an exported file.",
    anchorId: 'x:import_config',
  ),
  SettingsSearchEntry(
    category: 'ESPHome',
    title: 'Test notification',
    description:
        'The Home Assistant action that sends notifications, and a button '
        'to show one.',
    anchorId: 'x:notification_test',
    subpage: 'Notifications',
  ),
  SettingsSearchEntry(
    category: 'ESPHome',
    title: 'Required system permissions',
    description: 'The Location grant the location sensors need.',
    anchorId: 'x:location_permissions',
    subpage: 'GPS Sensor',
  ),
  // Only where the device has a person sensor: filtered out with its page
  // where the page is hidden (deviceHiddenKeys).
  SettingsSearchEntry(
    category: 'Screensaver',
    title: 'Required system permissions',
    description: "The Log access grant the device's person sensor needs.",
    anchorId: 'x:person_log_access',
    subpage: 'Person Detection',
  ),
  SettingsSearchEntry(
    category: 'Camera',
    title: 'Required system permissions',
    description: "The Log access grant the device's person sensor needs.",
    anchorId: 'x:person_sensor_log_access',
    subpage: 'Person Sensor',
  ),
  SettingsSearchEntry(
    category: 'ESPHome',
    title: 'Nearby devices',
    description:
        'The Bluetooth devices this kiosk hears, with names where known.',
    anchorId: 'x:btproxy_nearby',
    subpage: 'Bluetooth Proxy',
  ),
  SettingsSearchEntry(
    category: 'ESPHome',
    title: 'Required system permissions',
    description: 'The Nearby devices grant the Bluetooth proxy needs to scan.',
    anchorId: 'x:btproxy_permissions',
    subpage: 'Bluetooth Proxy',
  ),
  SettingsSearchEntry(
    category: 'Device',
    title: 'Service status',
    description:
        'Whether the Kiosk Satellite Service is running and what it is '
        'keeping alive.',
    anchorId: 'x:service_status',
    subpage: 'Kiosk Satellite Service',
  ),
  SettingsSearchEntry(
    category: 'Sendspin',
    title: 'Speakers',
    description:
        'The Sonos speakers this device knows, a search of the network '
        'and an address field.',
    anchorId: 'x:sonos_speakers',
    subpage: 'Sonos',
  ),
  SettingsSearchEntry(
    category: 'Sendspin',
    title: 'Pairing token',
    description:
        'Paste into Reconfigure Player in Music Assistant to pair this '
        'player.',
    anchorId: 'x:sendspin_pairing_token',
    subpage: 'Sendspin Player',
  ),
  SettingsSearchEntry(
    category: 'Device',
    title: 'Required system permissions',
    description: 'The grants the Kiosk Satellite Service needs.',
    anchorId: 'x:service_permissions',
    subpage: 'Kiosk Satellite Service',
  ),
];

/// The full index: the category pages, every non-hidden definition whose
/// category has a pane here and the hand-built rows. Rebuilt when the screen's
/// message locale changes so translated labels remain searchable.
List<SettingsSearchEntry> buildSettingsSearchIndex(
  List<(String category, String title, String subtitle)> pages, {
  String Function(String)? pageText,
  String Function(String)? deviceTextFor,
  String Function(String)? haTextFor,
  String Function(String)? screenAudioTextFor,
  String Function(String)? screensaverTextFor,
  String Function(String)? launcherTextFor,
  String Function(String)? kioskTextFor,
  String Function(String)? esphomeTextFor,
  String Function(String)? voiceTextFor,
  String Function(String)? gestureTextFor,
  String Function(String)? fleetTextFor,
  String Function(String)? pluginTextFor,
  String Function(String)? intercomTextFor,
  String Function(String)? alarmsTextFor,
  String Function(String)? timersTextFor,
  String Function(String)? calendarTextFor,
  String Function(String)? todoTextFor,
  String Function(String)? mediaTextFor,
  String Function(String)? cameraStreamsTextFor,
  String Function(String)? cameraTextFor,
  String Function(String)? browserTextFor,
  String Function(SettingDef<Object>)? titleFor,
  String Function(SettingDef<Object>)? descriptionFor,
}) {
  final categories = {for (final p in pages) p.$1};
  return [
    for (final (category, title, subtitle) in pages)
      SettingsSearchEntry(
        category: category,
        title: pageText?.call(title) ?? title,
        description: pageText?.call(subtitle) ?? subtitle,
        englishAlias: '$title $subtitle',
        isPage: true,
      ),
    // The second-level pages, findable like the category pages above; a
    // tapped result lands on the entry row that opens them.
    for (final subpage in {
      for (final def in allSettings)
        if (!def.hidden &&
            !deviceHiddenKeys.contains(def.key) &&
            def.subpage != null &&
            categories.contains(def.category))
          (def.category, def.subpage!),
    })
      SettingsSearchEntry(
        category: subpage.$1,
        title: subpage.$2,
        description: subpageHintFor(subpage.$1, subpage.$2) ?? '',
        anchorId: 'sub:${subpage.$2}',
        isPage: true,
      ),
    for (final def in allSettings)
      if (!def.hidden &&
          !deviceHiddenKeys.contains(def.key) &&
          categories.contains(def.category))
        SettingsSearchEntry(
          category: def.category,
          title: titleFor?.call(def) ?? def.title,
          description: descriptionFor?.call(def) ?? def.description,
          englishAlias: '${def.title} ${def.description}',
          defKey: def.key,
        ),
    if (categories.contains('Device'))
      for (final permission in devicePermissionDescriptions.entries)
        SettingsSearchEntry(
          category: 'Device',
          subpage: 'Shizuku',
          title: permission.value.title,
          description: permission.value.description,
          anchorId: 'x:shizuku:${permission.key}',
        ),
    for (final entry in handBuiltSearchEntries)
      if (categories.contains(entry.category) &&
          // The grant goes with its page (deviceHiddenKeys).
          !(entry.anchorId == 'x:person_log_access' &&
              deviceHiddenKeys.contains(screensaverDismissOnPerson.key)) &&
          !(entry.anchorId == 'x:person_sensor_log_access' &&
              deviceHiddenKeys.contains(personSensorEnabled.key)))
        entry,
  ].map((entry) {
    final textCategory = entry.textCategory ?? entry.category;
    final translate = textCategory == 'Device'
        ? deviceTextFor
        : textCategory == 'Home Assistant'
        ? haTextFor
        : textCategory == 'Screen & Audio'
        ? screenAudioTextFor
        : textCategory == 'Screensaver'
        ? screensaverTextFor
        : textCategory == 'Voice Satellite'
        ? voiceTextFor
        : textCategory == 'ESPHome'
        ? esphomeTextFor
        : ['Kiosk', 'Home', 'Lockdown'].contains(textCategory)
        ? kioskTextFor
        : textCategory == 'Launcher'
        ? launcherTextFor
        : textCategory == 'Gestures'
        ? gestureTextFor
        : textCategory == 'Fleet'
        ? fleetTextFor
        : textCategory == 'Plugins'
        ? pluginTextFor
        : textCategory == 'Intercom'
        ? intercomTextFor
        : textCategory == 'Alarms'
        ? alarmsTextFor
        : textCategory == 'Timers'
        ? timersTextFor
        : textCategory == 'Calendar'
        ? calendarTextFor
        : textCategory == 'To-do'
        ? todoTextFor
        : textCategory == 'Sendspin'
        ? mediaTextFor
        : textCategory == 'Cameras'
        ? cameraStreamsTextFor
        : textCategory == 'Camera'
        ? cameraTextFor
        : textCategory == 'Browser'
        ? browserTextFor
        : null;
    if (translate == null) return entry;
    return SettingsSearchEntry(
      category: entry.category,
      title: translate(entry.title),
      description: translate(entry.description),
      englishAlias: '${entry.englishAlias} ${entry.title} ${entry.description}',
      defKey: entry.defKey,
      isPage: entry.isPage,
      anchorId: entry.anchorId,
      subpage: entry.subpage,
      voiceRuntime: entry.voiceRuntime,
      textCategory: entry.textCategory,
    );
  }).toList();
}

/// Whether [entry] belongs to the Voice Satellite page the kiosk draws:
/// the integration's rows on the dashboard runtime, the kiosk's own
/// settings and rows when [native].
bool matchesVoiceRuntime(SettingsSearchEntry entry, {required bool native}) {
  final runtime = entry.voiceRuntime;
  if (runtime != null) return runtime == (native ? 'native' : 'dashboard');
  return native || !(entry.defKey?.startsWith('voice.') ?? false);
}

/// Installed plugin controls use their current manifest instead of global definitions.
List<SettingsSearchEntry> pluginSettingsSearchEntries(
  List<Map<String, Object?>> plugins, {
  String Function(String)? textFor,
}) => [
  for (final plugin in plugins) ...[
    SettingsSearchEntry(
      category: 'Plugins',
      title: '${plugin['name']}',
      description: '${plugin['description'] ?? ''}',
      subpage: '${plugin['id']}',
      anchorId: 'plugin:${plugin['id']}:intro',
    ),
    if ((plugin['capabilities'] as List? ?? const []).contains('shizuku'))
      SettingsSearchEntry(
        category: 'Plugins',
        title: textFor?.call('Shizuku access') ?? 'Shizuku access',
        englishAlias: 'Shizuku access',
        description: '',
        subpage: '${plugin['id']}',
        anchorId: 'plugin:${plugin['id']}:shizuku',
      ),
    for (final raw
        in (plugin['settings'] as List? ?? const []).whereType<Map>())
      SettingsSearchEntry(
        category: 'Plugins',
        title: '${raw['title']}',
        description: '${raw['description'] ?? ''}',
        subpage: '${plugin['id']}',
        anchorId: 'plugin:${plugin['id']}:setting:${raw['key']}',
      ),
    for (final raw in (plugin['buttons'] as List? ?? const []).whereType<Map>())
      SettingsSearchEntry(
        category: 'Plugins',
        title: '${raw['title']}',
        description: '${raw['description'] ?? ''}',
        subpage: '${plugin['id']}',
        anchorId: 'plugin:${plugin['id']}:button:${raw['id']}',
      ),
    for (final raw
        in (plugin['commands'] as List? ?? const []).whereType<Map>())
      SettingsSearchEntry(
        category: 'Plugins',
        title: '${raw['title']}',
        description: [
          (textFor?.call('Gestures') ?? 'Gestures'),
          if (((plugin['actionOptions'] as Map?)?[raw['id']]
                  as Map?)?['drawer'] ==
              true)
            (textFor?.call('Kiosk drawer') ?? 'Kiosk drawer'),
          if (((plugin['actionOptions'] as Map?)?[raw['id']]
                  as Map?)?['homeAssistant'] ==
              true)
            (textFor?.call('Home Assistant') ?? 'Home Assistant'),
        ].join(' · '),
        subpage: '${plugin['id']}',
        anchorId: 'plugin:${plugin['id']}:action:${raw['id']}',
      ),
  ],
];

/// Match [query] against the index. Every whitespace-separated term must
/// appear in the entry's title or description; results come back grouped in
/// [categoryOrder] and, within a category, titles that start with the query
/// before titles that contain it before description-only matches.
List<SettingsSearchEntry> searchSettings(
  String query,
  List<SettingsSearchEntry> index,
  List<String> categoryOrder,
) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  final terms = q.split(RegExp(r'\s+'));

  int? score(SettingsSearchEntry e) {
    final title = e.title.toLowerCase();
    final description = e.description.toLowerCase();
    final haystack = '$title $description ${e.englishAlias.toLowerCase()}';
    for (final term in terms) {
      if (!haystack.contains(term)) return null;
    }
    if (title.startsWith(q)) return 0;
    if (terms.every(title.contains)) return 1;
    return 2;
  }

  final scored =
      <(int categoryRank, int score, int order, SettingsSearchEntry)>[];
  for (final (order, entry) in index.indexed) {
    final s = score(entry);
    if (s == null) continue;
    final rank = categoryOrder.indexOf(entry.category);
    scored.add((rank < 0 ? categoryOrder.length : rank, s, order, entry));
  }
  scored.sort((a, b) {
    if (a.$1 != b.$1) return a.$1 - b.$1;
    if (a.$2 != b.$2) return a.$2 - b.$2;
    return a.$3 - b.$3;
  });
  return [for (final s in scored) s.$4];
}

/// Where a tapped result should land. A definition row that is currently
/// gated off (its dependsOn chain does not hold) has no row to scroll to, so
/// the landing walks up the chain to the nearest setting that is actually on
/// screen — the parent that turns the found one on, One UI's behavior.
/// Returns null to land on the top of the category pane.
String? resolveSearchAnchor(
  SettingsSearchEntry entry,
  bool Function(SettingDef<Object> def) isVisible, {
  bool pluginsEnabled = true,
}) {
  if (entry.category == 'Plugins' && !pluginsEnabled) return 'x:plugins:master';
  if (entry.defKey == null) return entry.anchorId;
  final byKey = {for (final d in allSettings) d.key: d};
  var def = byKey[entry.defKey];
  // A realtime provider's settings live in its dialog: land on its row.
  for (final list in realtimeProviderSettings.values) {
    if (list.any((d) => d.key == entry.defKey)) def = byKey[list.first.key];
  }
  // Hidden gates (bookkeeping flags like media_is_folder) never render, so
  // the walk skips them the same as an unsatisfied dependency.
  while (def != null && (def.hidden || !isVisible(def))) {
    def = def.dependsOn == null ? null : byKey[def.dependsOn!];
  }
  return def?.key;
}

/// Tells the settings panes which row a search result landed on. The pane
/// wraps its scrollable in this; every [SearchLandingTarget] below checks
/// whether it is the one being looked for. The epoch makes tapping the same
/// result twice land twice.
class SearchLandingScope extends InheritedWidget {
  const SearchLandingScope({
    super.key,
    required this.target,
    required this.epoch,
    required super.child,
  });

  final String? target;
  final int epoch;

  static SearchLandingScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SearchLandingScope>();

  @override
  bool updateShouldNotify(SearchLandingScope oldWidget) =>
      target != oldWidget.target || epoch != oldWidget.epoch;
}

/// Marks one row (or card) as landable. When the ambient [SearchLandingScope]
/// names this target's [id], the row scrolls into view and blinks twice —
/// One UI's found-it flash — so the eye finds the setting the search did.
class SearchLandingTarget extends StatefulWidget {
  const SearchLandingTarget({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<SearchLandingTarget> createState() => _SearchLandingTargetState();
}

class _SearchLandingTargetState extends State<SearchLandingTarget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  int _consumedEpoch = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = SearchLandingScope.maybeOf(context);
    if (scope == null ||
        scope.target != widget.id ||
        scope.epoch == _consumedEpoch) {
      return;
    }
    _consumedEpoch = scope.epoch;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  Future<void> _reveal() async {
    if (!mounted) return;
    await Scrollable.ensureVisible(
      context,
      alignment: 0.2,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeInOutCubic,
    );
    if (mounted) _pulse.forward(from: 0);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final highlight = Theme.of(context).colorScheme.primary;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, child) {
        // Two soft blinks over the run: 0.5 - 0.5cos(4πt) peaks at t = ¼ and
        // t = ¾ and rests at both ends.
        final t = _pulse.value;
        final wave = t == 0 || t == 1
            ? 0.0
            : 0.5 - 0.5 * math.cos(t * 4 * math.pi);
        return ColoredBox(
          color: highlight.withValues(alpha: 0.12 * wave),
          child: child,
        );
      },
      child: Material(type: MaterialType.transparency, child: widget.child),
    );
  }
}
