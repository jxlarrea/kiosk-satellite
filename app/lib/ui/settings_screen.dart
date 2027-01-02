import 'alarms_overlay.dart' show AlarmMusicSettingTile, AlarmsManageCard;
import 'calendar_settings.dart';
import 'profile_switcher.dart' show localizedRoleName, localizedUserName;
import 'todo_settings.dart';
import 'users_settings.dart';
import '../l10n/fleet_messages.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import '../app_container.dart';
import '../core/events.dart';
import '../l10n/messages.dart';
import '../l10n/generated/language_codes.dart';
import '../l10n/generated/localization_credits.dart';
import '../core/logging.dart';
import '../managers/btproxy/ble_identity.dart' show rssiTier, sortNearbyJson;
import '../managers/camera/models.dart'
    show decodeCameraViewIds, encodeCameraViewIds;
import '../managers/launcher/app_launcher_manager.dart'
    show LauncherApp, decodeLauncherApps;
import '../managers/screensaver/immich_manager.dart'
    show
        ImmichNamed,
        decodeImmichNamed,
        decodeImmichNamedList,
        immichAllSharedAlbums;
import '../managers/notifications/notification_sounds.dart';
import '../managers/screensaver/screensaver_manager.dart'
    show upsertScheduleEntry;
import '../managers/screensaver/screensaver_widgets.dart';
import '../managers/device/wifi_mac.dart'
    show WifiMacIdentity, WifiMacSource, wifiMacIdentity;
import '../managers/kiosk/drawer_items.dart';
import '../managers/settings/definitions.dart';
import '../managers/person/person_sensor_manager.dart' show LogAccess;
import '../managers/sendspin/session_player.dart' show SessionPlayer;
import '../managers/sendspin/sendspin_manager.dart'
    show SendspinManager, SendspinPairingInfo;
import '../managers/music_library/library_hidden.dart';
import '../managers/music_library/library_model.dart' show LibrarySource;
import '../managers/music_library/music_library_manager.dart'
    show HideableSource;
import '../managers/plugins/plugin_players.dart' show PluginPlayers;
import '../managers/screen/adaptive_light_manager.dart' show followsLightEntity;
import '../managers/screen/brightness_levels.dart';
import '../managers/service/service_manager.dart'
    show
        allFilesAdbHint,
        batteryAdbHint,
        deviceAdminAdbHint,
        notificationAccessAdbHint,
        overlayAdbHint,
        uiGuardAdbHint,
        usageAccessAdbHint,
        writeSettingsAdbHint;
import '../managers/settings/export_filename.dart';
import 'package:permission_handler/permission_handler.dart';
import 'brightness_curve_editor.dart';

import '../core/permissions.dart';
import '../managers/voice/realtime/openai_realtime_backend.dart';
import '../managers/wake_word/background_listening.dart';
import '../managers/wake_word/system_permissions.dart';
import 'color_picker.dart';
import 'celestial_settings.dart';
import 'volume_curve_editor.dart';
import 'weather_mood_settings.dart';
import 'date_picker.dart';
import 'gesture_settings.dart';
import 'entity_picker.dart';
import 'glance_rows.dart';
import 'esphome_entity_picker.dart';
import 'camera_settings.dart';
import 'tls_settings.dart';
import 'companion_settings.dart';
import 'fleet_settings.dart';
import 'camera_views_picker.dart';
import 'dashboard_view_picker.dart';
import 'import_options_dialog.dart';
import 'intercom_settings.dart';
import 'shared_timers_settings.dart';
import 'timers_overlay.dart';
import 'custom_pages_settings.dart';
import 'url_filter_settings.dart';
import 'custom_wake_models.dart';
import 'kit.dart';
import 'music_library_names.dart';
import 'time_picker.dart';
import 'media_picker.dart';
import 'theme.dart';
import 'toast.dart';
import 'voice_settings.dart';
import 'visualizer/visualizer_picker.dart';
import 'ground_control_settings.dart';
import 'ground_control_tag.dart';
import 'mic_level_meter.dart';
import 'settings_search.dart';
import 'subpage_icons.dart';
import 'shizuku_settings.dart';
import '../managers/wake_word/permission_descriptions.dart';
import 'wake_word_tester.dart';
import 'wake_activations.dart';
import 'wake_program.dart';
import 'compass/compass_settings.dart';
import 'update_helper_settings.dart';
import 'native_dashboard/dashboards_settings.dart';
import 'native_dashboard/gradient_field.dart';
import 'plugin_directory.dart';
import 'plugin_settings.dart';
import 'package:kiosk_satellite/core/lifecycle.dart';

/// Render a category's settings as cards: consecutive settings sharing a
/// `section` become one card under one [SectionHeading]; unsectioned runs
/// share an unheaded card. Only visible settings appear.
List<Widget> _sectionedCards(
  AppContainer container,
  List<SettingDef<Object>> defs,
  VoidCallback onChanged, {
  // Extra widgets keyed by setting key, rendered inside the card directly
  // under that setting's row (a permission notice living with the switch
  // that needs it).
  Map<String, Widget> after = const {},
  // Full replacements keyed by setting key: the widget renders instead of
  // the generic tile (the motion switch shown disabled while the Camera
  // section's master switch is off).
  Map<String, Widget> replace = const {},
  // Cards keyed by setting key, placed on their own just ahead of that
  // setting's row or page entry (a plugin screensaver's page entry above
  // Widgets).
  Map<String, Widget> before = const {},
  // The second-level page being rendered, if any. Definitions declaring a
  // *different* subpage collapse into one entry card here (the row that
  // opens their page); definitions declaring *this* subpage render normally.
  String? subpage,
}) {
  final settings = container.settings;
  final visible = [
    for (final d in defs)
      if (settings.visible(d)) d,
  ];
  final out = <Widget>[];
  String? current;
  // Whether the last thing emitted was a page entry. Each one is a
  // destination of its own, so it gets its own card: stacking unrelated
  // destinations in one card reads as a group of related settings.
  var entryRun = false;
  var buffer = <Widget>[];
  void flush() {
    if (buffer.isEmpty) return;
    out.add(SettingsCard(children: buffer));
    buffer = [];
  }

  final subpagesEmitted = <String>{};
  for (final def in visible) {
    if (before[def.key] case final card?) {
      flush();
      current = null;
      entryRun = true;
      out.add(card);
    }
    if (def.subpage != subpage) {
      // Lives on a second-level page: the first def of each subpage puts
      // the entry row where the group used to sit; the rest add nothing.
      if (def.subpage != null && subpagesEmitted.add(def.subpage!)) {
        flush();
        current = null;
        entryRun = true;
        buffer.add(
          _SubpageEntryTile(
            container: container,
            category: def.category,
            subpage: def.subpage!,
          ),
        );
        final tlsAfter = container.settings.visible(batterySaverEnabled)
            ? 'Battery Saver Mode'
            : 'Remote Administration';
        if (def.category == 'Device' && def.subpage == tlsAfter) {
          flush();
          buffer.add(
            _SubpageEntryTile(
              container: container,
              category: 'Device',
              subpage: 'TLS and mTLS',
            ),
          );
        }
      }
      continue;
    }
    if (entryRun || def.section != current) {
      flush();
      entryRun = false;
      current = def.section;
      // A page whose only group repeats its own title says it twice; the
      // bar already carries the name, so the heading goes.
      if (current != null && !(out.isEmpty && current == subpage)) {
        final heading = current;
        out.add(
          (def.category == 'ESPHome' ||
                  def.category == 'Kiosk' ||
                  def.category == 'Device' ||
                  def.category == 'Home Assistant' ||
                  def.category == 'Screen & Audio' ||
                  def.category == 'Screensaver' ||
                  def.category == 'Ground Control' ||
                  def.category == 'Voice Satellite' ||
                  def.category == 'Timers' ||
                  def.category == 'Browser' ||
                  def.category == 'LED Control')
              ? Builder(
                  builder: (context) => SectionHeading(
                    settingsPageText(context, def.category, heading),
                  ),
                )
              : SectionHeading(heading),
        );
      }
    }
    buffer.add(
      replace[def.key] ??
          SettingTile(container: container, def: def, onChanged: onChanged),
    );
    if (after[def.key] != null) buffer.add(after[def.key]!);
  }
  flush();
  return out;
}

/// The Media Player page's opening note: the one thing people ask about
/// whatever the source, said before the source is picked.
const _mediaPlayerIntro =
    'The floating player and Now Playing show only while the picked '
    'player has a track playing or a queue loaded. With nothing playing '
    'or queued, neither appears.';

// The Kiosk Satellite Analytics page opens with this, above its three
// switches, and the docs link says the rest. Mirrored word for word on the
// remote (renderAnalyticsIntro in device.js).
const _analyticsIntro =
    'Share anonymized information from your installation to help make '
    'Kiosk Satellite better and guide which devices and features get '
    'attention.';
const _analyticsDocsUrl = 'https://kiosksatellite.com/docs/analytics/';
const _voiceAlarmsDocsUrl =
    'https://kiosksatellite.com/docs/alarms/#setting-alarms-by-voice';
const _voiceCalendarDocsUrl =
    'https://kiosksatellite.com/docs/calendar/#managing-the-calendar-by-voice';
const _voiceTodoDocsUrl =
    'https://kiosksatellite.com/docs/todo/#managing-lists-by-voice';
const _voiceTimersDocsUrl =
    'https://kiosksatellite.com/docs/timers/#setting-timers-by-voice';
const _voiceMusicDocsUrl =
    'https://kiosksatellite.com/docs/music-library/#playing-music-by-voice';

// The Updates page closes with a link to the custom repository guide: the
// folder layout, the releases file and the APK names live in the docs, not
// in a row description. Mirrored on the remote (renderUpdateSourceDocs in
// device.js).
const _updateDocsUrl =
    'https://kiosksatellite.com/docs/updates/'
    '#custom-repository';
const _batterySaverDocsUrl = 'https://kiosksatellite.com/docs/battery-saver/';

/// (defs category, page title, icon, subtitle)
// The icon is a Material [IconData], or the path of an SVG asset for a
// category named after a product with a mark of its own.
const _categories = <(String, String, Object, String)>[
  // Dashboards the kiosk draws itself: the list of them and how they
  // look and answer a touch.
  (
    'Native Dashboards',
    'Native Dashboards',
    Icons.space_dashboard_outlined,
    'Dashboards and user interface',
  ),
  (
    'Navigation',
    'Navigation',
    Icons.explore_outlined,
    'Compass layout and Quick Controls',
  ),
  // Kiosk Satellite Ground Control and its features. It
  // wears the Kiosk Satellite mark, as the Ground Control app does.
  (
    'Ground Control',
    'Ground Control',
    'assets/svg/kiosk-satellite.svg',
    'Voice Match, Vision Match, fleet',
  ),
  (
    'Users & Roles',
    'Users & Roles',
    Icons.people_outline,
    'Local users, roles and account links',
  ),
  (
    'Home Assistant',
    'Home Assistant',
    'assets/svg/home-assistant.svg',
    'Connection, dashboard, kiosk mode',
  ),
  // ESPHome first: native Voice Satellite runs on its device.
  (
    'ESPHome',
    'ESPHome',
    // Another product-named category (like Music Assistant): it wears the
    // ESPHome mark, not a Material glyph.
    'assets/svg/esphome.svg',
    'Native entities and Bluetooth proxy',
  ),
  (
    'Voice Satellite',
    'Voice Satellite',
    Icons.graphic_eq_outlined,
    'Wake word, background listening',
  ),
  (
    'Screen & Audio',
    'Screen & Audio',
    Icons.brightness_6_outlined,
    'Brightness, volume, microphone',
  ),
  (
    'Screensaver',
    'Screensaver',
    Icons.dark_mode_outlined,
    'Idle timeout, modes, motion wake',
  ),
  ('Browser', 'Web Browsing', Icons.public, 'Cache, SSL, Zoom level'),
  (
    'Sendspin',
    'Media Player',
    Icons.play_circle_outline,
    'Music Assistant, Sendspin, Sonos',
  ),
  (
    'DLNA',
    'DLNA Renderer',
    Icons.cast_outlined,
    'Play images, videos and audio remotely',
  ),
  (
    'Camera',
    'Camera',
    Icons.photo_camera_outlined,
    'Device camera, motion, streaming',
  ),
  (
    'Cameras',
    'Camera Streams',
    Icons.videocam_outlined,
    'Go2RTC and Home Assistant cameras',
  ),
  ('Intercom', 'Intercom', Icons.speaker_phone_outlined, 'Talk between kiosks'),
  ('Alarms', 'Alarms', Icons.alarm, 'Set alarms, tone, snooze, sunrise'),
  (
    'Calendar',
    'Calendar',
    Icons.calendar_month_outlined,
    'Family calendars from Home Assistant',
  ),
  (
    'To-do',
    'To-do',
    Icons.checklist_rounded,
    'To-do lists from Home Assistant',
  ),
  (
    'Timers',
    'Timers',
    Icons.timer_outlined,
    'Full screen view, pills, shared timers',
  ),
  (
    'Kiosk',
    'Kiosk Mode',
    Icons.lock_outline,
    'Exit gesture, PIN, hardware buttons',
  ),
  (
    'Home',
    'Home Launcher',
    Icons.home_outlined,
    'Replace the device home screen',
  ),
  (
    'Launcher',
    'App Launcher',
    Icons.apps_outlined,
    'Open other apps from the kiosk',
  ),
  ('Gestures', 'Gestures', Icons.gesture, 'Touch, palm and clap gestures'),
  (
    'LED Control',
    'LED Control',
    Icons.blur_circular,
    'Status light colors and effects',
  ),
  (
    'Device',
    'Device',
    Icons.tablet_android_outlined,
    'Name, app theme, remote access',
  ),
  (
    'Fleet',
    'Fleet Management',
    Icons.hub_outlined,
    'Lead or follow other kiosks',
  ),
  (
    'Plugins',
    'Plugin Manager',
    Icons.extension_rounded,
    'Install and manage plugins',
  ),
  ('Logs', 'Logs', Icons.article_outlined, 'App log and web console'),
  ('About', 'About', Icons.info_outline, 'Version, author, license'),
];

/// The rail's headings, keyed by the category that opens each group. The
/// groups and their order match the remote admin sidebar: pick a heading,
/// then choose among a few pages, instead of reading the whole list. The
/// icon colors keep cycling across groups, so neighbors never share one.
const _railGroups = <String, String>{
  'Native Dashboards': 'Kiosk Satellite',
  'Home Assistant': 'Home Assistant',
  'Screen & Audio': 'Display',
  'Sendspin': 'Media & Cameras',
  'Intercom': 'Household',
  'Kiosk': 'Kiosk',
  'Device': 'System',
};

/// The Chimes page: each sound with its volume under it. The timer sound
/// is on the Timers page.
final List<SettingDef<Object>> _chimeRows = [
  for (final kind in voiceChimeSettings.keys)
    if (voiceChimeSettings[kind]!.subpage == 'Chimes') ...[
      voiceChimeSettings[kind]!,
      voiceChimeVolumes[kind]!,
    ],
];

/// Whether a category's page is listed. LED Control only exists on a
/// device with lights the app can drive (LedManager hides its settings
/// everywhere else).
bool _categoryShown(String category) =>
    category != 'LED Control' || _defsFor(category).isNotEmpty;

/// Where the category at [index] sits among the ones listed: what its icon
/// color cycles by, so a hidden page never leaves two neighbors alike.
int _shownPosition(int index) => [
  for (final c in _categories.take(index))
    if (_categoryShown(c.$1)) c,
].length;

List<SettingDef<Object>> _defsFor(String category) => [
  for (final def in allSettings)
    if (def.category == category &&
        !def.hidden &&
        !deviceHiddenKeys.contains(def.key))
      def,
];

/// The definitions the category page renders in place. The Device page
/// keeps its Kiosk Satellite Analytics entry out of the run: that page is
/// the last group on the page, after Permissions Manager, so its entry row
/// is placed by hand there rather than where its first setting sits.
List<SettingDef<Object>> _inlineDefsFor(String category) => [
  for (final def in _defsFor(category))
    if (category != 'Device' || def.subpage != 'Kiosk Satellite Analytics') def,
];

/// A category icon the way One UI paints them: a solid color disc with a
/// white glyph. The disc colors cycle the four brand accents (already
/// light/dark-adapted by the scheme).
class _CategoryIcon extends StatelessWidget {
  const _CategoryIcon({required this.index, required this.icon});

  final int index;

  /// [IconData], or an SVG asset path (see [_categories]).
  final Object icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The cycle's green is the brand sage, pinned rather than riding the
    // primary: with the primary teal it would double the secondary and the
    // green would leave the rail.
    final accents = [
      Theme.of(context).brightness == Brightness.dark
          ? ksSage
          : ksSageOnLight, // sage
      scheme.secondary, // teal
      scheme.tertiary, // ochre
      scheme.error, // rust
    ];
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: accents[index % accents.length],
        shape: BoxShape.circle,
      ),
      child: icon is IconData
          ? Icon(icon as IconData, color: Colors.white, size: 22)
          // Drawn in the disc's foreground like every Material glyph beside
          // it, so a product mark does not become the one colored thing in
          // the rail.
          : Center(
              child: SvgPicture.asset(
                icon as String,
                width: 21,
                height: 21,
                colorFilter: const ColorFilter.mode(
                  Colors.white,
                  BlendMode.srcIn,
                ),
              ),
            ),
    );
  }
}

/// A group heading over the category tiles, the remote admin sidebar's:
/// a small uppercase label, letter-spaced, in the muted ink the subtitles
/// use, set on the tile's inset so it sits over the discs. Every group but
/// the first opens with room above it, so the heading reads as a break
/// between groups rather than as the previous tile's caption.
class _RailHeading extends StatelessWidget {
  const _RailHeading(this.text, {required this.first});

  final String text;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, first ? 4 : 18, 16, 6),
      child: Text(
        navigationText(context, text).toUpperCase(),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
          letterSpacing: 1,
        ),
      ),
    );
  }
}

/// Hierarchical settings, One UI style: on a wide screen the category list is
/// a rail that stays put on the left while the selected category's settings
/// fill the right pane; on a narrow screen the rail is a page of its own and
/// categories push on top. Both render from the declarative setting
/// definitions — the same source the remote admin UI uses.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.container});

  final AppContainer container;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // Opens on Home Assistant, the page most visits are for, though
  // Navigation sits above it in the rail.
  int _selected = _categories.indexWhere((c) => c.$1 == 'Home Assistant');

  /// Search over every pane, One UI style: the field lives with the rail (or
  /// the hub on narrow screens), typing swaps the content for results, and a
  /// tapped result opens its pane and scrolls to the row.
  final _searchCtl = TextEditingController();

  /// The field's own focus, the editing stage of the two-stage search
  /// pill (see _searchField): held only while typing is actually wanted.
  final _searchFocus = FocusNode(debugLabel: 'settings search');
  bool _showResults = false;

  /// The row the last tapped result lands on; the epoch re-arms the landing
  /// so tapping the same result again scrolls again.
  String? _landing;
  int _landingEpoch = 0;

  /// The open second-level page, wide screens only. Narrow screens push
  /// [SubpageSettingsScreen] on top of the category page instead; here the
  /// rail must stay put, so the subpage takes over the right pane with a
  /// back arrow of its own — One UI's tablet behavior.
  String? _subpage;

  Object? _searchMessages;
  List<SettingsSearchEntry>? _cachedSearchIndex;

  List<SettingsSearchEntry> get _staticSearchIndex {
    final messages = l10n(context);
    if (!identical(messages, _searchMessages)) {
      _searchMessages = messages;
      _cachedSearchIndex = buildSettingsSearchIndex(
        [
          for (final (category, title, _, subtitle) in _categories)
            if (_categoryShown(category)) (category, title, subtitle),
        ],
        takesUploads: widget.container.update.takesUploads,
        pageText: (text) => navigationText(context, text),
        deviceTextFor: (text) => deviceText(context, text),
        haTextFor: (text) => haText(context, text),
        screenAudioTextFor: (text) => screenAudioText(context, text),
        screensaverTextFor: (text) => screensaverText(context, text),
        launcherTextFor: (text) => launcherText(context, text),
        kioskTextFor: (text) => kioskText(context, text),
        esphomeTextFor: (text) => esphomeText(context, text),
        voiceTextFor: (text) => voiceText(context, text),
        gestureTextFor: (text) => gestureText(context, text),
        fleetTextFor: (text) => fleetText(context, text),
        pluginTextFor: (text) => pluginText(context, text),
        intercomTextFor: (text) => intercomText(context, text),
        alarmsTextFor: (text) => settingsPageText(context, 'Alarms', text),
        timersTextFor: (text) => settingsPageText(context, 'Timers', text),
        calendarTextFor: (text) => settingsPageText(context, 'Calendar', text),
        todoTextFor: (text) => settingsPageText(context, 'To-do', text),
        mediaTextFor: (text) => mediaText(context, text),
        cameraStreamsTextFor: (text) => cameraStreamsText(context, text),
        cameraTextFor: (text) => cameraText(context, text),
        browserTextFor: (text) => settingsPageText(context, 'Browser', text),
        titleFor: (def) => def.localizedTitle(context),
        descriptionFor: (def) => def.localizedDescription(context),
      );
    }
    return _cachedSearchIndex!;
  }

  List<SettingsSearchEntry> get _searchIndex => [
    ..._staticSearchIndex,
    ...pluginSettingsSearchEntries(
      widget.container.plugins.installed.value,
      textFor: (text) => pluginText(context, text),
    ),
  ];

  String get _query => _searchCtl.text.trim();

  @override
  void dispose() {
    _searchCtl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openResult(SettingsSearchEntry entry) {
    FocusManager.instance.primaryFocus?.unfocus();
    final index = _categories.indexWhere((c) => c.$1 == entry.category);
    if (index < 0) return;
    final anchor = resolveSearchAnchor(
      entry,
      widget.container.settings.visible,
      pluginsEnabled: widget.container.plugins.enabled.value,
    );
    // A row that moved onto a second-level page has no target on the
    // category pane; open its subpage on top and land there instead. A
    // hand-built row carries its own page, since no definition speaks for it.
    final subpage =
        (anchor == 'x:plugins:master' ? null : entry.subpage) ??
        (anchor == null
            ? null
            : allSettings.where((d) => d.key == anchor).firstOrNull?.subpage);
    final (category, title, _, _) = _categories[index];
    final wide = MediaQuery.sizeOf(context).width >= 720;
    if (wide) {
      // The right pane goes straight to the subpage, so the landing target
      // is on screen either way.
      setState(() {
        _selected = index;
        _showResults = false;
        _subpage = subpage;
        _landing = anchor;
        _landingEpoch++;
      });
    } else {
      // The results stay behind the pushed pane, so Back returns to them.
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CategorySettingsScreen(
            container: widget.container,
            title: title,
            category: category,
            landingAnchor: subpage == null ? anchor : null,
          ),
        ),
      );
      if (subpage != null) {
        // The subpage rides on top of its category page, so Back unwinds to
        // the pane the entry row lives on, then to the results.
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SubpageSettingsScreen(
              container: widget.container,
              category: category,
              subpage: subpage,
              landingAnchor: anchor,
            ),
          ),
        );
      }
    }
  }

  /// The pill search field, One UI's shape: rounded fill, leading glass,
  /// trailing clear while there is something to clear.
  Widget _searchField(BuildContext context, {required EdgeInsets padding}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: padding,
      child: Focus(
        // Dpad/arrow navigation (issue #377), the TV two-stage pattern:
        // the arrows land on THIS node — the pill shows its ring and no
        // keyboard opens — and center or enter hands focus to the field
        // inside, which is when editing (and the IME) actually starts. A
        // field focused directly would pop the keyboard on every pass of
        // the traversal. Vertical arrows move on from either stage — they
        // mean nothing to a single-line field, whose trap once held a
        // remote with no touch for good — while left and right stay with
        // the cursor while editing.
        onKeyEvent: (node, event) {
          if (event is KeyUpEvent) return KeyEventResult.ignored;
          final key = event.logicalKey;
          if (node.hasPrimaryFocus &&
              (key == LogicalKeyboardKey.select ||
                  key == LogicalKeyboardKey.enter ||
                  key == LogicalKeyboardKey.numpadEnter)) {
            _searchFocus.requestFocus();
            return KeyEventResult.handled;
          }
          final down = key == LogicalKeyboardKey.arrowDown;
          if (!down && key != LogicalKeyboardKey.arrowUp) {
            return KeyEventResult.ignored;
          }
          node.focusInDirection(
            down ? TraversalDirection.down : TraversalDirection.up,
          );
          return KeyEventResult.handled;
        },
        child: Builder(
          builder: (context) {
            // Rebuilds on this subtree's focus changes: the ring below
            // shows for the hovering stage exactly as it does for editing.
            final hovering =
                Focus.of(context).hasFocus && !_searchFocus.hasFocus;
            return TextField(
              controller: _searchCtl,
              focusNode: _searchFocus,
              textInputAction: TextInputAction.search,
              onTap: () {
                if (_query.isNotEmpty && !_showResults) {
                  setState(() => _showResults = true);
                }
              },
              onChanged: (_) =>
                  setState(() => _showResults = _query.isNotEmpty),
              decoration: InputDecoration(
                hintText: l10n(context).settingsSearchHint,
                prefixIcon: Icon(Icons.search, color: scheme.onSurfaceVariant),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: l10n(context).settingsSearchClear,
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => setState(() {
                          _searchCtl.clear();
                          _showResults = false;
                        }),
                      ),
                filled: true,
                // The card surface, not the rail highlight: on dark the selected
                // category tile uses surfaceContainerHighest, and a field in the
                // same color read as another selected row.
                fillColor: scheme.surfaceContainer,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                // The pill, on every state: the theme's enabled and focused
                // borders (the 12 control radius with a hairline) would win over
                // a lone `border`, which is what squared the field off. No ring
                // at rest, the primary ring on focus, the remote's search pill.
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(100),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(100),
                  borderSide: hovering
                      ? BorderSide(color: scheme.primary)
                      : BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(100),
                  borderSide: BorderSide(color: scheme.primary),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// The results, grouped under their pane's heading the way One UI groups
  /// by page. Wide screens give it the pane header the category content has;
  /// narrow screens list it directly under the field.
  Widget _resultsPane(BuildContext context, {required bool wide}) {
    final theme = Theme.of(context);
    final results = searchSettings(_query, _searchIndex, [
      for (final c in _categories) c.$1,
    ]);
    final children = <Widget>[];
    if (wide) {
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 0, 18),
          child: Row(
            children: [
              const Icon(Icons.search, size: 26),
              const SizedBox(width: 12),
              Text(
                l10n(context).settingsSearchResults,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontFamily: Ks.displayFont,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (results.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(Ks.inset, 12, Ks.inset, 12),
          child: Text(
            l10n(context).settingsSearchEmpty(_query),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    } else {
      String? category;
      var rows = <Widget>[];
      void flush() {
        if (rows.isEmpty) return;
        children.add(SettingsCard(children: rows));
        rows = [];
      }

      for (final entry in results) {
        if (entry.category != category) {
          flush();
          category = entry.category;
          final title = _categories
              .where((c) => c.$1 == category)
              .map((c) => c.$2)
              .firstOrNull;
          children.add(
            SectionHeading(navigationText(context, title ?? entry.category)),
          );
        }
        rows.add(
          ListTile(
            title: _highlightMatch(entry.title, _query, theme),
            subtitle: entry.description.isEmpty
                ? null
                : Text(
                    entry.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
            trailing: entry.isPage ? const Icon(Icons.chevron_right) : null,
            onTap: () => _openResult(entry),
          ),
        );
      }
      flush();
    }
    return EdgeFade(
      child: ListView(
        padding: wide
            ? const EdgeInsets.fromLTRB(8, 24, 28, 24)
            : Ks.pagePadding,
        children: children,
      ),
    );
  }

  /// The result title with the first match of the query emphasized, so the
  /// eye can tell why each row is in the list.
  Widget _highlightMatch(String text, String query, ThemeData theme) {
    final q = query.trim().toLowerCase();
    final index = q.isEmpty ? -1 : text.toLowerCase().indexOf(q);
    if (index < 0) return Text(text);
    final emphasis = TextStyle(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w600,
    );
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: text.substring(0, index)),
          TextSpan(
            text: text.substring(index, index + q.length),
            style: emphasis,
          ),
          TextSpan(text: text.substring(index + q.length)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The split needs room for a readable rail plus content; below that,
    // fall back to push navigation (One UI does the same on phones).
    final wide = MediaQuery.sizeOf(context).width >= 720;
    return wide ? _splitView(context) : _hub(context);
  }

  Widget _splitView(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final railWidth = (width * 0.4).clamp(320.0, 430.0);
    final (category, title, icon, _) = _categories[_selected];
    return PopScope(
      // An open second-level page is what Back closes first; only once the
      // right pane is back on the category does Back leave Settings.
      canPop: _subpage == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _subpage = null);
      },
      child: Scaffold(
        body: SafeArea(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: railWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 20, 12, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              l10n(context).commonSettings,
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontFamily: Ks.displayFont,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            tooltip: l10n(context).commonClose,
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                    _searchField(
                      context,
                      padding: const EdgeInsets.fromLTRB(24, 0, 16, 10),
                    ),
                    Expanded(
                      child: EdgeFade(
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                          children: [
                            for (final (
                                  index,
                                  (category, title, icon, subtitle),
                                )
                                in _categories.indexed)
                              if (_categoryShown(category)) ...[
                                if (_railGroups[category] case final heading?)
                                  _RailHeading(heading, first: index == 0),
                                _railTile(
                                  context,
                                  index,
                                  title,
                                  icon,
                                  subtitle,
                                ),
                              ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _showResults
                    ? _resultsPane(context, wide: true)
                    : SearchLandingScope(
                        target: _landing,
                        epoch: _landingEpoch,
                        // Opening a subpage must not push over the rail: the
                        // right pane is the level that changes, exactly as it
                        // does when the rail picks a different category.
                        child: _SubpageNav(
                          open: _openSubpage,
                          close: () => setState(() => _subpage = null),
                          land: _landOn,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              // The category pane stays mounted under an
                              // open second-level page, hidden with its
                              // state kept, the way the pushed route leaves
                              // it on a phone. Rebuilding it on the way
                              // back lost the scroll: pages that fetch
                              // their rows (the dashboard list, the live
                              // Voice Satellite controls) paint short at
                              // first, the restored offset is clamped to
                              // that, and the rows arrive under a pane
                              // that has already settled at the top.
                              Visibility(
                                visible: _subpage == null,
                                maintainState: true,
                                child: _widePane(
                                  context,
                                  storageKey: 'settings-pane-$category',
                                  title: navigationText(context, title),
                                  icon: icon,
                                  child: _CategoryContent(
                                    key: ValueKey(category),
                                    container: widget.container,
                                    category: category,
                                  ),
                                ),
                              ),
                              if (_subpage != null)
                                _widePane(
                                  context,
                                  storageKey:
                                      'settings-sub-$category-$_subpage',
                                  title:
                                      (category == 'About' ||
                                          category == 'Voice Satellite' ||
                                          category == 'ESPHome' ||
                                          category == 'Device' ||
                                          category == 'Home Assistant' ||
                                          category == 'Screen & Audio' ||
                                          category == 'Screensaver')
                                      ? settingsPageText(
                                          context,
                                          category,
                                          _subpage!,
                                        )
                                      : pluginSubpageTitle(
                                          context,
                                          widget.container,
                                          category,
                                          _subpage!,
                                        ),
                                  icon: category == 'Plugins'
                                      ? Icons.extension_rounded
                                      : category == 'Users & Roles'
                                      ? usersSubpageIcon(_subpage!)
                                      : subpageIcon(_subpage!),
                                  onBack: () => setState(() => _subpage = null),
                                  child: _CategoryContent(
                                    key: ValueKey('$category/$_subpage'),
                                    container: widget.container,
                                    category: category,
                                    subpage: _subpage!,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The right pane's scaffolding: the title row, then the content. A
  /// [onBack] makes it a second level — the title takes the back arrow the
  /// pushed pages get from their AppBar, since this pane has no bar.
  Widget _widePane(
    BuildContext context, {
    required String storageKey,
    required String title,
    required Widget child,
    Object? icon,
    VoidCallback? onBack,
  }) {
    final theme = Theme.of(context);
    return EdgeFade(
      child: ListView(
        key: PageStorageKey(storageKey),
        padding: const EdgeInsets.fromLTRB(8, 24, 28, 24),
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(onBack == null ? 4 : 0, 0, 0, 18),
            child: Row(
              children: [
                if (onBack != null) ...[
                  IconButton(
                    icon: const Icon(Icons.arrow_back),
                    tooltip: l10n(context).commonBack,
                    onPressed: onBack,
                  ),
                  const SizedBox(width: 4),
                ],
                // The rail's icon again — bare glyph, no disc: the title row
                // is a label, not a button.
                if (icon is IconData)
                  Icon(icon, size: 26)
                else if (icon is String)
                  SvgPicture.asset(
                    icon,
                    width: 24,
                    height: 24,
                    colorFilter: ColorFilter.mode(
                      theme.colorScheme.onSurface,
                      BlendMode.srcIn,
                    ),
                  ),
                if (icon != null) const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontFamily: Ks.displayFont,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }

  void _landOn(String category, String? subpage, String anchor) {
    final index = _categories.indexWhere((c) => c.$1 == category);
    if (index < 0) return;
    setState(() {
      _selected = index;
      _showResults = false;
      _subpage = subpage;
      _landing = anchor;
      _landingEpoch++;
    });
  }

  void _openSubpage(String category, String subpage) {
    // A page of another category (a plugin screensaver's plugin page) moves
    // the rail there too, as a search result does.
    final index = _categories.indexWhere((c) => c.$1 == category);
    setState(() {
      if (index >= 0) _selected = index;
      _subpage = subpage;
      _landing = null;
    });
  }

  /// One rail row, One UI style: icon disc, semibold title, muted one-line
  /// subtitle, and a large rounded highlight on the selected row.
  Widget _railTile(
    BuildContext context,
    int index,
    String title,
    Object icon,
    String subtitle,
  ) {
    final theme = Theme.of(context);
    final selected = index == _selected;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected
            ? theme.colorScheme.surfaceContainerHighest
            : Colors.transparent,
        borderRadius: BorderRadius.circular(Ks.radiusCard),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          // Picking a category leaves the results, closes any open
          // second-level page and disarms the last landing — a stale target
          // must not flash on a later visit.
          onTap: () => setState(() {
            _selected = index;
            _showResults = false;
            _subpage = null;
            _landing = null;
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                _CategoryIcon(index: _shownPosition(index), icon: icon),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        navigationText(context, title),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        navigationText(context, subtitle),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Narrow screens: the classic hub page; categories push on top of it.
  /// The search field sits under the title; typing swaps the category list
  /// for results, and results push their pane like a category tap does.
  /// The categories in their rail groups, each entry keeping its place in
  /// [_categories] so the icon color cycle runs on across group edges.
  static List<(String, List<(int, (String, String, Object, String))>)>
  get _hubGroups {
    final groups = <(String, List<(int, (String, String, Object, String))>)>[];
    for (final entry in _categories.indexed) {
      if (!_categoryShown(entry.$2.$1)) continue;
      final heading = _railGroups[entry.$2.$1];
      if (heading != null) groups.add((heading, []));
      groups.last.$2.add(entry);
    }
    return groups;
  }

  Widget _hub(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(l10n(context).commonSettings)),
      body: constrainedColumn(
        Column(
          children: [
            _searchField(
              context,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            ),
            Expanded(
              child: _showResults
                  ? _resultsPane(context, wide: false)
                  : EdgeFade(
                      child: ListView(
                        padding: Ks.pagePadding,
                        children: [
                          for (final (index, (heading, entries))
                              in _hubGroups.indexed) ...[
                            _RailHeading(heading, first: index == 0),
                            SettingsCard(
                              children: [
                                for (final (
                                      index,
                                      (category, title, icon, subtitle),
                                    )
                                    in entries)
                                  ListTile(
                                    leading: _CategoryIcon(
                                      index: index,
                                      icon: icon,
                                    ),
                                    title: Text(navigationText(context, title)),
                                    subtitle: Text(
                                      navigationText(context, subtitle),
                                    ),
                                    trailing: const Icon(Icons.chevron_right),
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => CategorySettingsScreen(
                                          container: widget.container,
                                          title: title,
                                          category: category,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One category as a pushed page (narrow screens only — wide screens show the
/// same content as the split view's right pane).
class CategorySettingsScreen extends StatelessWidget {
  const CategorySettingsScreen({
    super.key,
    required this.container,
    required this.title,
    required this.category,
    this.landingAnchor,
  });

  final AppContainer container;
  final String title;
  final String category;

  /// The row a search result lands on: scrolled to and blinked once the
  /// pane is up. Null opens the pane at the top, the plain category tap.
  final String? landingAnchor;

  @override
  Widget build(BuildContext context) {
    final icon = _categories
        .where((c) => c.$1 == category)
        .map((c) => c.$3)
        .firstOrNull;
    return Scaffold(
      appBar: AppBar(
        // scaleDown instead of ellipsis: the longest title overshoots a
        // phone-width bar by only a few percent, and a barely smaller
        // complete title beats a chopped one.
        title: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon is IconData) ...[
                Icon(icon, size: 24),
                const SizedBox(width: 10),
              ] else if (icon is String) ...[
                SvgPicture.asset(
                  icon,
                  width: 22,
                  height: 22,
                  colorFilter: ColorFilter.mode(
                    Theme.of(context).colorScheme.onSurface,
                    BlendMode.srcIn,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Text(navigationText(context, title)),
            ],
          ),
        ),
      ),
      body: constrainedColumn(
        SearchLandingScope(
          target: landingAnchor,
          epoch: 1,
          child: EdgeFade(
            child: ListView(
              padding: Ks.pagePadding,
              children: [
                _CategoryContent(container: container, category: category),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// How a subpage entry row opens its page where there is no route to push:
/// the wide split view swaps its right pane instead, so the rail stays put.
/// Absent (the narrow pushed pages), the entry row pushes a route.
class _SubpageNav extends InheritedWidget {
  const _SubpageNav({
    required this.open,
    required this.close,
    required this.land,
    required super.child,
  });

  final void Function(String category, String subpage) open;

  /// Opens [category] (and [subpage] where the row sits on one) and lands
  /// on the row [anchor], the way a search result does.
  final void Function(String category, String? subpage, String anchor) land;

  /// Back to the category pane, for a page that closes itself (a profile
  /// just deleted).
  final VoidCallback close;

  static _SubpageNav? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SubpageNav>();

  @override
  bool updateShouldNotify(_SubpageNav oldWidget) => false;
}

/// Open a second-level page from a hand-built entry row outside this file:
/// the wide split view swaps its pane, a phone pushes the page. What
/// [_SubpageEntryTile] does for declared pages, for pages made at runtime
/// (a fleet profile).
void openSettingsSubpage(
  BuildContext context,
  AppContainer container,
  String category,
  String subpage,
) {
  final nav = _SubpageNav.maybeOf(context);
  if (nav != null) {
    nav.open(category, subpage);
    return;
  }
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SubpageSettingsScreen(
        container: container,
        category: category,
        subpage: subpage,
      ),
    ),
  );
}

/// Go to the row of the setting [key] wherever it lives, for a row that
/// links to another one ([SettingDef.linksTo]): the wide split view moves
/// its rail and pane there, a phone pushes the page. Either way the row is
/// scrolled to and blinked, like a search result.
void openSettingRow(BuildContext context, AppContainer container, String key) {
  final def = allSettings.where((d) => d.key == key).firstOrNull;
  if (def == null) return;
  final nav = _SubpageNav.maybeOf(context);
  if (nav != null) {
    nav.land(def.category, def.subpage, key);
    return;
  }
  final title = _categories
      .where((c) => c.$1 == def.category)
      .map((c) => c.$2)
      .firstOrNull;
  if (title == null) return;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => def.subpage == null
          ? CategorySettingsScreen(
              container: container,
              title: title,
              category: def.category,
              landingAnchor: key,
            )
          : SubpageSettingsScreen(
              container: container,
              category: def.category,
              subpage: def.subpage!,
              landingAnchor: key,
            ),
    ),
  );
}

/// Leave a second-level page from inside it: the pane goes back to the
/// category on a wide screen, the route pops on a phone.
void closeSettingsSubpage(BuildContext context) {
  final nav = _SubpageNav.maybeOf(context);
  if (nav != null) {
    nav.close();
  } else {
    Navigator.of(context).maybePop();
  }
}

/// Why the remote admin server is not listening, under the switch that says
/// it should be. Silent while it is serving or while it is off on purpose.
class _RemoteStatusRow extends StatelessWidget {
  const _RemoteStatusRow({required this.container});

  final AppContainer container;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: container.remote.stoppedReason,
      builder: (context, reason, _) => reason == null
          ? const SizedBox.shrink()
          : WarnRow(localizedRemoteReason(context, reason)),
    );
  }
}

/// A page entry on a card of its own, for the pages a screen places by hand
/// because the definitions do not describe their rows (live entity controls,
/// live hardware). [_sectionedCards] builds the same row for the pages it
/// collapses out of the definitions itself.
Widget _subpageEntryCard(
  AppContainer container,
  String category,
  String subpage,
) => SettingsCard(
  children: [
    _SubpageEntryTile(
      container: container,
      category: category,
      subpage: subpage,
    ),
  ],
);

/// The entry to the selected plugin screensaver's settings, where the stock
/// modes put theirs. A plugin's settings live on its Plugin Manager page, so
/// the row opens that page. Null while the mode is not a plugin's, its
/// plugin is gone or Enable Plugins is off, which closes that page.
/// Mirrored on the remote (plugins.js, renderPluginScreensaverEntry).
Widget? _pluginScreensaverEntry(AppContainer container) {
  final mode = container.settings.get(screensaverMode);
  if (!isPluginScreensaver(mode) || !container.plugins.enabled.value) {
    return null;
  }
  final id = mode.split(':')[1];
  final plugin = container.plugins.installed.value
      .where((p) => p['id'] == id)
      .firstOrNull;
  if (plugin == null) return null;
  final description = '${plugin['description'] ?? ''}';
  return SettingsCard(
    children: [
      Builder(
        builder: (context) => ListTile(
          leading: const Icon(Icons.extension_rounded),
          title: Text('${plugin['name']}'),
          subtitle: description.isEmpty ? null : Text(description),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openSettingsSubpage(context, container, 'Plugins', id),
        ),
      ),
    ],
  );
}

/// The One UI second-level entry: one row standing in for every setting that
/// declares this subpage, with a hint listing what moved inside. Tapping
/// opens the page; Back (arrow or gesture) returns to this row.
class _SubpageEntryTile extends StatelessWidget {
  const _SubpageEntryTile({
    required this.container,
    required this.category,
    required this.subpage,
  });

  final AppContainer container;
  final String category;
  final String subpage;

  @override
  Widget build(BuildContext context) {
    final hint = subpageHintFor(category, subpage);
    final nav = _SubpageNav.maybeOf(context);
    return SearchLandingTarget(
      id: 'sub:$subpage',
      // The page's glyph ahead of the name, the same one its title wears,
      // so the row and the page it opens answer to each other. A ListTile
      // rather than SettingsRow: the chevron is short, and the tile already
      // hangs the hint under the name, past the glyph, on any pane.
      child: ListTile(
        leading: SubpageGlyph(subpage),
        title: Text(
          _subpageDisplayTitle(context, container, category, subpage),
        ),
        subtitle: hint == null
            ? null
            : Text(settingsPageText(context, category, hint)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => nav == null
            ? Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SubpageSettingsScreen(
                    container: container,
                    category: category,
                    subpage: subpage,
                  ),
                ),
              )
            : nav.open(category, subpage),
      ),
    );
  }
}

/// A second-level settings page as a pushed route (narrow screens only —
/// wide screens show the same content in the split view's right pane). The
/// bar carries the entry row's title and the implicit back arrow; the system
/// back gesture pops the same route.
String pluginSubpageTitle(
  BuildContext context,
  AppContainer container,
  String category,
  String subpage,
) {
  if (category == 'Users & Roles') {
    if (subpage == userAddSubpage) return l10n(context).usersAddUser;
    if (subpage == roleAddSubpage) return l10n(context).usersAddRole;
    if (isRoleSubpage(subpage)) {
      final rid = roleIdFromSubpage(subpage);
      final role = rid == null
          ? null
          : container.users.roles.value.where((r) => r.id == rid).firstOrNull;
      return role == null ? subpage : localizedRoleName(context, role);
    }
    final user = container.users.userById(subpage);
    return user == null ? subpage : localizedUserName(context, user);
  }
  if (category != 'Plugins') return subpage;
  if (subpage == pluginDirectoryPage) {
    return pluginText(context, 'Browse plugins');
  }
  return container.plugins.installed.value
              .where((p) => p['id'] == subpage)
              .firstOrNull?['name']
          as String? ??
      subpage;
}

class SubpageSettingsScreen extends StatelessWidget {
  const SubpageSettingsScreen({
    super.key,
    required this.container,
    required this.category,
    required this.subpage,
    this.landingAnchor,
  });

  final AppContainer container;
  final String category;
  final String subpage;

  /// The row a search result lands on, like [CategorySettingsScreen]'s.
  final String? landingAnchor;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // The entry row's glyph again, bare, ahead of the name: the same
        // shape the wide pane's title row takes.
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            category == 'Plugins'
                ? const Icon(Icons.extension_rounded)
                : category == 'Users & Roles'
                ? Icon(usersSubpageIcon(subpage))
                : SubpageGlyph(subpage, size: 24),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                (category == 'About' ||
                        category == 'Voice Satellite' ||
                        category == 'ESPHome' ||
                        category == 'Device' ||
                        category == 'Home Assistant' ||
                        category == 'Screen & Audio' ||
                        category == 'Screensaver' ||
                        category == 'Camera')
                    ? _subpageDisplayTitle(
                        context,
                        container,
                        category,
                        subpage,
                      )
                    : pluginSubpageTitle(context, container, category, subpage),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      body: constrainedColumn(
        SearchLandingScope(
          target: landingAnchor,
          epoch: 1,
          child: EdgeFade(
            child: ListView(
              padding: Ks.pagePadding,
              children: [
                _CategoryContent(
                  container: container,
                  category: category,
                  subpage: subpage,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One category's settings content — the cards only, no scaffolding — shared
/// by the split view's right pane and the narrow-screen category page.
///
/// Home Assistant is the special case: the Voice Satellite section appears
/// only when the integration is detected on the connected instance, and the
/// required-permissions card only while wake word detection is on.
class _CategoryContent extends StatefulWidget {
  const _CategoryContent({
    super.key,
    required this.container,
    required this.category,
    this.subpage,
  });

  final AppContainer container;
  final String category;

  /// Set to render one of the category's second-level pages instead of the
  /// category page itself. The same widget either way, so a subpage keeps
  /// the hand-built cards and live state its category's page owns.
  final String? subpage;

  @override
  State<_CategoryContent> createState() => _CategoryContentState();
}

class _CategoryContentState extends State<_CategoryContent> {
  /// The ESPHome page's hand assembly: the Bluetooth proxy's "Required
  /// system permissions" group goes under the Bluetooth Proxy section's
  /// card (the grant gates that section and the Nearby list below, not the
  /// general ESPHome group above), and with the adapter off everything
  /// Bluetooth goes inert under a notice while the entity server above
  /// keeps its live controls. Every other category passes through.
  /// A dead server right where its switch is: without this the page renders
  /// identically whether the server runs or not (issue #240). The Bluetooth
  /// half of this category lives on a page of its own, taking its permissions
  /// group and its adapter notice with it (see [_subpageCards]).
  List<Widget> _withEsphomeStartError(List<Widget> cards) {
    if (widget.category != 'ESPHome' || cards.isEmpty) return cards;
    if (_espStartError == null ||
        !widget.container.settings.get(esphomeEnabled)) {
      return cards;
    }
    return [
      cards.first,
      WarnRow(l10n(context).esphomeStartFailed(_espStartError!)),
      ...cards.skip(1),
    ];
  }

  /// null until the first probe answers; only a definite false grays the
  /// page (a failed probe must not condemn a working setup).
  bool? _btAdapterOn;
  Timer? _btAdapterTimer;

  /// Why the ESPHome server is down, or null while healthy: without this
  /// row a failed start (a port conflict, issue #240) renders a page that
  /// looks exactly like a working one.
  String? _espStartError;
  String? _ibeaconStartError;

  Future<void> _pollBtAdapter() async {
    final result = await widget.container.commands.execute(
      'bluetoothAdapterOn',
      const {},
    );
    final status = await widget.container.commands.execute(
      'esphomeStatus',
      const {},
    );
    final beacon = await widget.container.commands.execute(
      'ibeaconStatus',
      const {},
    );
    String? error;
    if (status.ok && status.data is Map) {
      error = (status.data as Map)['startError'] as String?;
    }
    String? beaconError;
    if (beacon.ok && beacon.data is Map) {
      final rawErr = (beacon.data as Map)['error'] as String?;
      if (rawErr != null &&
          rawErr != 'Nearby devices permission not granted.') {
        beaconError = rawErr;
      }
    }
    if (mounted &&
        (error != _espStartError || beaconError != _ibeaconStartError)) {
      setState(() {
        _espStartError = error;
        _ibeaconStartError = beaconError;
      });
    }
    if (!result.ok) return;
    final on = (result.data as Map?)?['on'] == true;
    if (mounted && on != _btAdapterOn) setState(() => _btAdapterOn = on);
  }

  StreamSubscription<FleetSyncChanged>? _fleetEcho;

  void _pluginScreensaversChanged() {
    if (mounted && widget.category == 'Screensaver') setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.container.plugins.screensavers.addListener(
      _pluginScreensaversChanged,
    );
    // The plugin screensaver's entry row comes and goes with the plugins.
    widget.container.plugins.installed.addListener(_pluginScreensaversChanged);
    widget.container.plugins.enabled.addListener(_pluginScreensaversChanged);
    // The Managed banner comes and goes with the leader's pushes.
    _fleetEcho = widget.container.bus.on<FleetSyncChanged>().listen((_) {
      if (mounted) setState(() {});
    });
    // These panes render differently on a camera-less device (disabled
    // switch, hidden rows); rebuild once the async probe has its answer.
    if (widget.category == 'Camera' || widget.category == 'Screensaver') {
      widget.container.deviceCamera.cameraPresent().then((_) {
        if (mounted) setState(() {});
      });
    }
    if (widget.category == 'Camera') {
      unawaited(widget.container.deviceCamera.refreshStreamResolutions());
      // The Person Sensor page is hidden where the device has no person
      // sensor of its own (issue #734).
      widget.container.personSensor.sensorSupport().then((_) {
        if (mounted) setState(() {});
      });
    }
    // The face rows read the vision runtime's answer the same way
    // (issue #331: Android 7 cannot load it).
    if (widget.category == 'Screensaver') {
      widget.container.deviceCamera.visionSupport().then((_) {
        if (mounted) setState(() {});
      });
      // And the proximity rows read the sensor's answer: the switch is
      // disabled without one, and the row under it names the one there is.
      widget.container.proximity.proximitySupport().then((_) {
        if (mounted) setState(() {});
      });
      // And the Person Detection page reads the person sensor probe's:
      // the page is hidden where the device has no such sensor
      // (discussion #353).
      widget.container.personSensor.sensorSupport().then((_) {
        if (mounted) setState(() {});
      });
    }
    // The proxy page reflects the adapter live: grayed with a notice while
    // Bluetooth is off, back to normal when it returns, no reopen needed.
    if (widget.category == 'ESPHome') {
      // The proxy switch reads the platform's Bluetooth LE answer the same
      // way the face rows read the vision runtime's (issue #326).
      widget.container.btProxy.bleSupport().then((_) {
        if (mounted) setState(() {});
      });
      widget.container.btProxy.ibeaconSupport().then((_) {
        if (mounted) setState(() {});
      });
      // And the Report location switch reads the receiver's answer.
      widget.container.location.locationSupport().then((_) {
        if (mounted) setState(() {});
      });
      _pollBtAdapter();
      _btAdapterTimer = Timer.periodic(
        const Duration(seconds: 5),
        (_) => _pollBtAdapter(),
      );
    }
    // The display rows show with a second display connected, read again
    // each time the page opens (issue #1942).
    if (widget.category == 'Launcher') {
      widget.container.launcher.refreshDisplays().then((_) {
        if (mounted) setState(() {});
      });
    }
    // Remote saves, fleet updates and manager writes use the same event.
    // Listen while this pane is open, including cross-category dependencies.
    // Flutter combines events in the same frame into one rebuild.
    _settingsEcho = widget.container.bus.on<SettingChanged>().listen((_) {
      if (mounted) setState(() {});
    });
    _optionsEcho = widget.container.bus.on<SettingOptionsChanged>().listen((_) {
      if (mounted) setState(() {});
    });
  }

  StreamSubscription<SettingChanged>? _settingsEcho;
  StreamSubscription<SettingOptionsChanged>? _optionsEcho;

  @override
  void dispose() {
    widget.container.plugins.screensavers.removeListener(
      _pluginScreensaversChanged,
    );
    widget.container.plugins.installed.removeListener(
      _pluginScreensaversChanged,
    );
    widget.container.plugins.enabled.removeListener(_pluginScreensaversChanged);
    _btAdapterTimer?.cancel();
    _fleetEcho?.cancel();
    _settingsEcho?.cancel();
    _optionsEcho?.cancel();
    super.dispose();
  }

  void _toast(
    String title, {
    String? message,
    ToastKind kind = ToastKind.info,
  }) {
    if (!mounted) return;
    showToast(
      context,
      title: deviceText(context, title),
      message: message == null ? null : deviceText(context, message),
      kind: kind,
    );
  }

  Future<void> _exportConfig() async {
    final result = await widget.container.commands.execute(
      'exportConfig',
      const {},
    );
    if (!result.ok) {
      _toast('Export failed', message: result.error, kind: ToastKind.error);
      return;
    }
    final bytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(result.data),
    );
    // saveFile with bytes writes the file itself on Android; the system
    // dialog picks the destination.
    final path = await FilePicker.platform.saveFile(
      fileName: exportFileName(
        widget.container.settings.get(deviceName),
        DateTime.now(),
      ),
      type: FileType.custom,
      allowedExtensions: const ['json'],
      bytes: Uint8List.fromList(bytes),
    );
    if (path != null) {
      _toast('Configuration exported', kind: ToastKind.success);
    }
  }

  Future<void> _importConfig() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
      withData: true,
    );
    final bytes = picked?.files.single.bytes;
    if (bytes == null) return;
    Object? config;
    try {
      config = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      _toast(
        'Import failed',
        message: 'That file is not valid JSON.',
        kind: ToastKind.error,
      );
      return;
    }
    if (!mounted) return;
    final options = await showImportOptionsDialog(
      context,
      backupDeviceName: config is Map && config['settings'] is Map
          ? '${config['settings']['device.name'] ?? ''}'
          : null,
      dashboards: backupDashboardCount(config),
    );
    if (options == null) return;
    final result = await widget.container.commands.execute('importConfig', {
      'config': config,
      'adoptIdentity': options.adoptIdentity,
      'importLocalStorage': options.importLocalStorage,
      'importDashboards': options.importDashboards,
    });
    if (result.ok) {
      _toast(
        'Import complete',
        message: mounted
            ? l10n(
                context,
              ).deviceAppliedSettings('${(result.data as Map)['applied']}')
            : null,
        kind: ToastKind.success,
      );
      if (mounted) setState(() {});
    } else {
      if (!mounted) return;
      _toast(
        'Import failed',
        message: result.error == null
            ? null
            : setupImportError(context, result.error!),
        kind: ToastKind.error,
      );
    }
  }

  /// Leave the settings stack and show [url] in the kiosk browser.
  /// Opens a page in the link overlay above the dashboard, the surface a
  /// tapped dashboard link gets. Loading it into the kiosk view itself
  /// replaced the dashboard and took the Voice Satellite session with it.
  void _openLink(String url) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    widget.container.browser.showLinkOverlay(url);
  }

  /// The app log, mirroring the remote UI's Logs tab: the same buffer the
  /// admin serves, newest at the bottom, with copy for bug reports.
  /// Which log the App Logs page shows: the app's own ring buffer, or the
  /// Android logcat tail — where renderer crashes and OS-level kills appear,
  /// which the in-app log by definition cannot record.
  String _logSource = 'app';
  String? _logcatText;
  String? _logcatError;
  bool _logcatLoading = false;

  /// Logcat type filters, so a crash can be copied without 800 lines of
  /// noise around it. Continuation lines (stack traces) inherit the previous
  /// line's priority, so a filtered crash keeps its whole trace.
  bool _lcErrors = true;
  bool _lcWarnings = true;
  bool _lcInfo = false;

  static final _lcPriority = RegExp(r'^\d{2}-\d{2} [\d:.]+ ([VDIWEF])/');

  List<(String, String)> _filteredLogcat() {
    final text = _logcatText;
    if (text == null) return const [];
    final out = <(String, String)>[];
    var last = 'I';
    for (final line in text.split('\n')) {
      if (line.trim().isEmpty) continue;
      final m = _lcPriority.firstMatch(line);
      final pri = m?.group(1) ?? last;
      last = pri;
      final keep = switch (pri) {
        'E' || 'F' => _lcErrors,
        'W' => _lcWarnings,
        _ => _lcInfo,
      };
      if (keep) out.add((line, pri));
    }
    return out;
  }

  Future<void> _fetchLogcat(AppContainer container) async {
    setState(() => _logcatLoading = true);
    final r = await container.commands.execute('getLogcat', const {});
    if (!mounted) return;
    setState(() {
      _logcatLoading = false;
      _logcatText = r.ok ? '${r.data}' : null;
      _logcatError = r.ok ? null : r.error ?? '';
    });
  }

  /// A fixed-height, internally scrolling box for log lines, so the Logs
  /// page always fits the viewport and only the box itself scrolls — the
  /// remote UI's panes behave the same way. Starts pinned to the newest
  /// line at the bottom.
  Widget _logBox(List<Widget> lines, {double extraChrome = 0}) {
    // Estimated chrome around the box: page title, segmented nav, card
    // header and paddings, footer; the narrow layout adds its app bar.
    // A little short is a small gap below; too tall would put the scroll
    // back on the page.
    final size = MediaQuery.sizeOf(context);
    final chrome = (size.width >= 720 ? 300.0 : 370.0) + extraChrome;
    final height = (size.height - chrome).clamp(220.0, 1200.0);
    return SizedBox(
      height: height,
      child: EdgeFade(
        child: ListView(
          reverse: true,
          children: [for (final line in lines.reversed) line],
        ),
      ),
    );
  }

  List<Widget> _logsCards(AppContainer container) {
    final theme = Theme.of(context);
    final entries = container.log.recent;
    // Brand-mapped severities (rust / ochre), legible on both themes.
    Color levelColor(LogLevel level) => switch (level) {
      LogLevel.error => theme.colorScheme.error,
      LogLevel.warn => theme.colorScheme.tertiary,
      LogLevel.debug => theme.colorScheme.outline,
      _ => theme.colorScheme.onSurface,
    };
    String fmt(LogEntry e) =>
        '${e.time.toIso8601String().substring(11, 19)} ${e.tag}: ${e.message}';
    final isLogcat = _logSource == 'logcat';
    return [
      SettingsCard(
        children: [
          ListTile(
            title: Text(
              isLogcat
                  ? supportText(
                      context,
                      'Android system log for this app (crashes live here)',
                    )
                  : l10n(context).logsEntries((entries.length).toString()),
            ),
            trailing: Wrap(
              spacing: 4,
              children: [
                IconButton(
                  tooltip: supportText(context, 'Copy log'),
                  icon: const Icon(Icons.copy_outlined, size: 20),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(
                        text: isLogcat
                            ? _filteredLogcat().map((l) => l.$1).join('\n')
                            : entries.map(fmt).join('\n'),
                      ),
                    );
                    if (!mounted) return;
                    showToast(
                      context,
                      title: supportText(context, 'Copied'),
                      message: supportText(
                        context,
                        'The log is on the clipboard.',
                      ),
                      kind: ToastKind.success,
                      duration: const Duration(seconds: 2),
                    );
                  },
                ),
                IconButton(
                  tooltip: supportText(context, 'Refresh'),
                  icon: const Icon(Icons.refresh, size: 20),
                  onPressed: () =>
                      isLogcat ? _fetchLogcat(container) : setState(() {}),
                ),
              ],
            ),
          ),
          // Type filters, only for logcat: copy exactly the lines shown, so a
          // crash can go into a GitHub issue without hundreds of noise lines.
          if (isLogcat)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Wrap(
                spacing: 16,
                children: [
                  for (final (label, value, set) in [
                    (
                      supportText(context, 'Errors & crashes'),
                      _lcErrors,
                      (bool v) => _lcErrors = v,
                    ),
                    (
                      supportText(context, 'Warnings'),
                      _lcWarnings,
                      (bool v) => _lcWarnings = v,
                    ),
                    (
                      supportText(context, 'Info & debug'),
                      _lcInfo,
                      (bool v) => _lcInfo = v,
                    ),
                  ])
                    InkWell(
                      onTap: () => setState(() => set(!value)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            value: value,
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onChanged: (v) => setState(() => set(v ?? false)),
                          ),
                          Text(label, style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: isLogcat
                ? (_logcatLoading
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                              ),
                            ),
                          ),
                        )
                      : Builder(
                          builder: (context) {
                            if (_logcatError != null) {
                              return Text(
                                l10n(context).logsReadFailed(
                                  _logcatError!.isEmpty
                                      ? supportText(context, 'unknown')
                                      : _logcatError!,
                                ),
                              );
                            }
                            final lines = _filteredLogcat();
                            // Errors-only is the default; a quiet log must read
                            // as good news, not as a broken viewer.
                            if (lines.isEmpty && _logcatText != null) {
                              return Text(
                                supportText(
                                  context,
                                  'No matching lines. Enable more types above to '
                                  'see the full log.',
                                ),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              );
                            }
                            return _logBox([
                              for (final (line, pri) in lines)
                                Text(
                                  line,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    color: switch (pri) {
                                      'E' || 'F' => theme.colorScheme.error,
                                      'W' => theme.colorScheme.tertiary,
                                      _ => theme.colorScheme.onSurface,
                                    },
                                  ),
                                ),
                            ], extraChrome: 44);
                          },
                        ))
                : _logBox([
                    for (final e in entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: Text(
                          fmt(e),
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            color: levelColor(e.level),
                          ),
                        ),
                      ),
                  ]),
          ),
        ],
      ),
    ];
  }

  /// The WebView console, inline, mirroring the remote admin's view. The
  /// dock button hands over to the same feed as a panel over the live page,
  /// for watching output while the dashboard is actually in front.
  List<Widget> _consoleCards(AppContainer container) {
    final theme = Theme.of(context);
    // Brand-mapped severities, legible on both themes: rust errors, ochre
    // warnings, teal tips, sage commands.
    Color levelColor(String level) => switch (level) {
      'error' => theme.colorScheme.error,
      'warn' => theme.colorScheme.tertiary,
      'debug' => theme.colorScheme.outline,
      'tip' => theme.colorScheme.secondary,
      'cmd' => theme.colorScheme.primary,
      _ => theme.colorScheme.onSurface,
    };
    return [
      SettingsCard(
        children: [
          ValueListenableBuilder<int>(
            valueListenable: container.browser.consoleRevision,
            builder: (context, _, _) {
              final entries = container.browser.consoleEntries;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    title: Text(
                      l10n(context).logsEntries((entries.length).toString()),
                    ),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        IconButton(
                          tooltip: supportText(context, 'Copy log'),
                          icon: const Icon(Icons.copy_outlined, size: 20),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(
                                text: [
                                  for (final e in entries)
                                    '${e.time.toIso8601String()} '
                                        '[${e.level}] ${e.message}',
                                ].join('\n'),
                              ),
                            );
                            if (!context.mounted) return;
                            showToast(
                              context,
                              title: supportText(context, 'Copied'),
                              message: supportText(
                                context,
                                'The console log is on the clipboard.',
                              ),
                              kind: ToastKind.success,
                              duration: const Duration(seconds: 2),
                            );
                          },
                        ),
                        IconButton(
                          tooltip: supportText(context, 'Clear'),
                          icon: const Icon(Icons.block_outlined, size: 20),
                          onPressed: container.browser.clearConsole,
                        ),
                        IconButton(
                          tooltip: supportText(
                            context,
                            'Dock over the live page',
                          ),
                          icon: const Icon(Icons.terminal_outlined, size: 20),
                          onPressed: () {
                            Navigator.of(
                              context,
                            ).popUntil((route) => route.isFirst);
                            container.bus.publish(const WebConsoleRequested());
                          },
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: entries.isEmpty
                        ? Text(
                            supportText(context, 'No console output yet'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          )
                        : _logBox([
                            for (final e in entries)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 1,
                                ),
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text:
                                            '${e.time.toIso8601String().substring(11, 19)} ',
                                        style: TextStyle(
                                          color: theme.colorScheme.outline,
                                        ),
                                      ),
                                      TextSpan(text: e.message),
                                    ],
                                  ),
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                    color: levelColor(e.level),
                                  ),
                                ),
                              ),
                          ]),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    ];
  }

  /// The About page: app identity and attribution. Mirrored on the remote
  /// UI's About tab.
  List<Widget> _aboutCards(AppContainer container) {
    final device = container.device;
    Widget row(String name, String value, {VoidCallback? onTap}) => ListTile(
      title: Text(name),
      trailing: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .48,
        ),
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
      onTap: onTap,
    );
    return [
      if (container.systemUpdate.supported || device.romInfo != null)
        _SystemAboutSection(
          container: container,
          githubMark: _githubMark,
          onOpenLink: _openLink,
        ),
      SectionHeading(supportText(context, 'App')),
      SettingsCard(
        children: [
          row(
            supportText(context, 'App version'),
            '${device.appVersion} (${device.buildNumber})',
          ),
          row(supportText(context, 'Build'), device.buildMode),
          row(supportText(context, 'Package'), device.packageName),
        ],
      ),
      SectionHeading(supportText(context, 'Attribution')),
      SettingsCard(
        children: [
          row(
            supportText(context, 'Author'),
            'Xavier Larrea',
            onTap: () => _openLink('https://github.com/jxlarrea'),
          ),
          row(
            supportText(context, 'Website'),
            'kiosksatellite.com',
            onTap: () => _openLink('https://kiosksatellite.com'),
          ),
          ListTile(
            title: Text(supportText(context, 'Source code')),
            trailing: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .48,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SvgPicture.string(
                    _githubMark,
                    height: 15,
                    colorFilter: ColorFilter.mode(
                      Theme.of(context).colorScheme.onSurface,
                      BlendMode.srcIn,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      'jxlarrea/kiosk-satellite',
                      style: Theme.of(context).textTheme.bodyMedium,
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
            ),
            onTap: () =>
                _openLink('https://github.com/jxlarrea/kiosk-satellite'),
          ),
          row(
            supportText(context, 'License'),
            'CC BY-NC-ND 4.0',
            onTap: () => _openLink(
              'https://github.com/jxlarrea/kiosk-satellite/blob/main/LICENSE',
            ),
          ),
        ],
      ),
      SettingsCard(
        children: [
          _SubpageEntryTile(
            container: container,
            category: 'About',
            subpage: 'Localization Credits',
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Text(
          supportText(
            context,
            'Kiosk Satellite is source available and free for personal, '
            'non-commercial use. It is licensed under CC BY-NC-ND 4.0: you may '
            'use and share it, but commercial use of the app and '
            'redistribution of modified app builds are not permitted. '
            'Commercial use includes use in hotels, offices, other businesses '
            'and properties you rent out. Independent plugins have additional '
            'permission under PLUGIN-EXCEPTION.md.',
          ),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final container = widget.container;
    final subpage = widget.subpage;
    if (subpage != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: _subpageCards(container, subpage),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A follower's page the leader syncs says so before its rows.
        ...fleetManagedBanner(context, container, widget.category),
        if (widget.category == 'Home Assistant')
          ..._haConnectionCards(container)
        else if (widget.category == 'Fleet')
          FleetSettingsPanel(container: container)
        else if (widget.category == 'Plugins')
          PluginSettingsPanel(
            plugins: container.plugins,
            onOpen: (id) =>
                openSettingsSubpage(context, container, 'Plugins', id),
          )
        else if (widget.category == 'Voice Satellite')
          ValueListenableBuilder<bool>(
            valueListenable: container.homeAssistant.connectionOk,
            builder: (context, _, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: _vsContent(container),
            ),
          )
        else if (widget.category == 'Cameras')
          CameraSettingsPanel(container: container)
        else if (widget.category == 'Gestures')
          GestureSettingsPanel(container: container)
        else if (widget.category == 'Intercom')
          // The definition rows through the generic renderer (the key's
          // copy box, the Change key row, the ring sound picker and the
          // Talk mode stand-in ride the replacements and extras), wrapped
          // by the panel that adds the setup card and the Kiosks card.
          IntercomSettingsPanel(
            container: container,
            cards: _sectionedCards(
              container,
              _inlineDefsFor('Intercom'),
              () => setState(() {}),
              replace: _rowReplacements(container),
              after: _rowExtras(container),
            ),
          )
        else if (widget.category == 'Native Dashboards') ...[
          // The dashboards themselves and the ways to make one, then the
          // Theme entry from the definitions. Mirrored on the remote's page
          // (native_dashboards.js).
          SearchLandingTarget(
            id: 'x:native_dashboards',
            child: NativeDashboardsPanel(container: container),
          ),
          ..._sectionedCards(
            container,
            _inlineDefsFor('Native Dashboards'),
            () => setState(() {}),
            replace: _rowReplacements(container),
            after: _rowExtras(container),
          ),
        ] else if (widget.category == 'Users & Roles')
          UsersSettingsPanel(container: container)
        else if (widget.category == 'To-do') ...[
          // Open To-do, then the lists themselves (hand-built), then
          // Display, Editing and Kiosk from the definitions, then Voice
          // To-do. Mirrored on the remote's To-do page.
          TodoOpenCard(container: container),
          SectionHeading(l10n(context).todoLists),
          TodoListsCard(container: container),
          ..._sectionedCards(
            container,
            _inlineDefsFor('To-do'),
            () => setState(() {}),
            replace: _rowReplacements(container),
            after: _rowExtras(container),
          ),
          // The lists by voice live in Home Assistant (the blueprint), so
          // this group only points at the guide, as Voice Calendar does.
          SectionHeading(l10n(context).todoVoiceSection),
          SettingsCard(
            children: [
              SearchLandingTarget(
                id: 'x:todo_voice',
                child: SettingsRow(
                  leading: const Icon(Icons.record_voice_over_outlined),
                  title: Text(l10n(context).todoVoiceManage),
                  subtitle: Text(l10n(context).todoVoiceHint),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    container.commands.execute('showLinkPage', {
                      'url': _voiceTodoDocsUrl,
                    });
                  },
                ),
              ),
            ],
          ),
        ] else if (widget.category == 'Calendar') ...[
          // Open calendar, then the calendars themselves (hand-built, the
          // Alarms list's twin), then Display and Kiosk from the
          // definitions, then Voice Calendar. Mirrored on the remote's
          // Calendar page.
          CalendarOpenCard(container: container),
          SectionHeading(l10n(context).calendarCalendarsSection),
          CalendarSourcesCard(container: container),
          ..._sectionedCards(
            container,
            _inlineDefsFor('Calendar'),
            () => setState(() {}),
            replace: _rowReplacements(container),
            after: _rowExtras(container),
          ),
          // The calendar by voice lives in Home Assistant (the blueprint),
          // so this group only points at the guide, as Voice Alarms does.
          SectionHeading(l10n(context).calendarVoiceSection),
          SettingsCard(
            children: [
              SearchLandingTarget(
                id: 'x:calendar_voice',
                child: SettingsRow(
                  leading: const Icon(Icons.record_voice_over_outlined),
                  title: Text(l10n(context).calendarVoiceManage),
                  subtitle: Text(l10n(context).calendarVoiceHint),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    container.commands.execute('showLinkPage', {
                      'url': _voiceCalendarDocsUrl,
                    });
                  },
                ),
              ),
            ],
          ),
        ] else if (widget.category == 'Timers') ...[
          // The untitled card, then the timers themselves (the full screen
          // view, opened from here), then the pages one after another and
          // Voice timers. Mirrored on the remote's Timers page (timers.js).
          ..._sectionedCards(
            container,
            [
              for (final def in _inlineDefsFor('Timers'))
                if (def.subpage == null) def,
            ],
            () => setState(() {}),
            replace: _rowReplacements(container),
            after: _rowExtras(container),
          ),
          // With Enable timers off the page is the switch alone. Mirrored
          // in timers.js.
          if (container.settings.get(timersEnabled)) ...[
            SectionHeading(l10n(context).voiceTimersViewTitle),
            SearchLandingTarget(
              id: 'x:timers_manage',
              child: TimersManageCard(container: container),
            ),
            ..._sectionedCards(
              container,
              [
                for (final def in _inlineDefsFor('Timers'))
                  if (def.subpage != null) def,
              ],
              () => setState(() {}),
              replace: _rowReplacements(container),
              after: _rowExtras(container),
            ),
            // Timers by voice are Home Assistant's own, so this group only
            // points at the guide.
            SectionHeading(l10n(context).timersVoiceSection),
            SettingsCard(
              children: [
                SearchLandingTarget(
                  id: 'x:timers_voice',
                  child: SettingsRow(
                    leading: const Icon(Icons.record_voice_over_outlined),
                    title: Text(l10n(context).timersVoiceManage),
                    subtitle: Text(l10n(context).timersVoiceHint),
                    trailing: const Icon(Icons.open_in_new),
                    onTap: () {
                      Navigator.of(context).popUntil((route) => route.isFirst);
                      container.commands.execute('showLinkPage', {
                        'url': _voiceTimersDocsUrl,
                      });
                    },
                  ),
                ),
              ],
            ),
          ],
        ] else if (widget.category == 'Alarms') ...[
          // The Drawer menu items link on its own untitled card, then the list
          // itself (the full screen overlay, opened from here), then the
          // defaults, then Voice Alarms. Mirrored on the remote's Alarms
          // page.
          ..._sectionedCards(
            container,
            [
              for (final def in _inlineDefsFor('Alarms'))
                if (def.section == null) def,
            ],
            () => setState(() {}),
            replace: _rowReplacements(container),
            after: _rowExtras(container),
          ),
          SectionHeading(l10n(context).alarmsTitle),
          AlarmsManageCard(container: container),
          ..._sectionedCards(
            container,
            [
              for (final def in _inlineDefsFor('Alarms'))
                if (def.section != null) def,
            ],
            () => setState(() {}),
            replace: _rowReplacements(container),
            after: _rowExtras(container),
          ),
          // Voice alarms live in Home Assistant (the blueprint), so this
          // group only points at the guide. Last on the page, mirrored in
          // alarms.js.
          SectionHeading(l10n(context).alarmsVoiceSection),
          SettingsCard(
            children: [
              SearchLandingTarget(
                id: 'x:alarms_voice',
                child: SettingsRow(
                  leading: const Icon(Icons.record_voice_over_outlined),
                  title: Text(l10n(context).alarmsVoiceManage),
                  subtitle: Text(l10n(context).alarmsVoiceHint),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    container.commands.execute('showLinkPage', {
                      'url': _voiceAlarmsDocsUrl,
                    });
                  },
                ),
              ),
            ],
          ),
        ] else if (widget.category == 'Screen & Audio') ...[
          // Through the generic renderer, heading included, so the row
          // replacements and extras reach this card like any other: the
          // Default brightness row standing down under adaptive brightness
          // lives in _rowReplacements, not here.
          ..._sectionedCards(
            container,
            [
              for (final def in _defsFor('Screen & Audio'))
                if (def.section == 'Screen' && def.subpage == null) def,
            ],
            () => setState(() {}),
            replace: _rowReplacements(container),
            after: _rowExtras(container),
          ),
          // The room's light as a brightness source, a page of its own
          // (issue #343): a switch, a live reading and four numbers.
          _subpageEntryCard(container, 'Screen & Audio', 'Adaptive brightness'),
          _BrightnessGrantCard(container: container),
          _AmbientDisplayCard(container: container),
          // One card, mixer-style: the master fader (live device volume,
          // not a setting) with the media and assistant faders that scale
          // under it. The remote UI mirrors this page.
          SectionHeading(screenAudioText(context, 'Audio Volume')),
          SettingsCard(
            children: [
              SearchLandingTarget(
                id: 'x:master_volume',
                child: _MasterVolumeTile(container: container),
              ),
              for (final def in _defsFor('Screen & Audio'))
                if (def.section == 'Audio Volume')
                  SettingTile(
                    container: container,
                    def: def,
                    onChanged: () => setState(() {}),
                  ),
            ],
          ),
          // The room's noise as a volume source, a page of its own
          // (issue #1450): a switch, the room's level, a switch per volume
          // and the curve.
          _subpageEntryCard(container, 'Screen & Audio', 'Adaptive volume'),
          // Device pickers are hand-built (their options are live hardware);
          // the remote UI mirrors both rows. The mic one only while detection
          // is on — with it off this app never opens the microphone, the
          // browser does.
          SectionHeading(screenAudioText(context, 'Audio Devices')),
          SettingsCard(
            children: [
              if (container.settings.get(wakeWordEnabled))
                SearchLandingTarget(
                  id: audioMicDevice.key,
                  child: AudioDeviceTile(
                    container: container,
                    def: audioMicDevice,
                    inputs: true,
                  ),
                ),
              SearchLandingTarget(
                id: audioSpeakerDevice.key,
                child: AudioDeviceTile(
                  container: container,
                  def: audioSpeakerDevice,
                  inputs: false,
                ),
              ),
            ],
          ),
          // Capture tuning is a page of its own: none of it is a preference,
          // it is there for devices whose audio stack misbehaves, and every
          // default is what the app has always done.
          _subpageEntryCard(container, 'Screen & Audio', 'Microphone settings'),
          // The speaker equalizer, every row of it a declared setting.
          _subpageEntryCard(container, 'Screen & Audio', 'Equalizer'),
        ] else ...[
          // What every source has in common, said once at the top: the
          // surfaces only show for a player with something to show.
          if (widget.category == 'Sendspin')
            SettingsCard(
              children: [
                IntroRow(
                  icon: const Icon(Icons.info_outline),
                  subtitle: mediaText(context, _mediaPlayerIntro),
                ),
              ],
            ),
          ..._withEsphomeStartError(
            _sectionedCards(
              container,
              // With the Camera master switch off (or no camera on the
              // device at all), motion detection cannot run: the dismiss
              // switch renders disabled (below) with the reason, instead of
              // lying enabled; its tuning rows live in the Camera section
              // now and hide with the master there. A camera-less device
              // keeps only the disabled master switch.
              widget.category == 'Camera' &&
                      container.deviceCamera.cameraKnownAbsent
                  ? const [cameraEnabled]
                  // HTML5 Geolocation is placed by hand below, after the
                  // URL Filter.
                  : widget.category == 'Browser'
                  ? [
                      for (final def in _inlineDefsFor(widget.category))
                        if (def.key != webGeolocation.key) def,
                    ]
                  : _inlineDefsFor(widget.category),
              () => setState(() {}),
              replace: _rowReplacements(container),
              after: _rowExtras(container),
              before: {
                if (widget.category == 'Screensaver')
                  screensaverWidgetsEnabled.key: ?_pluginScreensaverEntry(
                    container,
                  ),
              },
            ),
          ),
          // No setting draws the URL Filter, so its row is placed here,
          // after the page's own rows. HTML5 Geolocation closes the page
          // (issue #1383): its switch, then the Location grant while it is
          // on. Mirrored on the remote (settings.js,
          // updateWebGeolocationRows).
          if (widget.category == 'Browser') ...[
            _subpageEntryCard(container, 'Browser', 'URL Filter'),
            ..._sectionedCards(container, const [
              webGeolocation,
            ], () => setState(() {})),
            if (container.settings.get(webGeolocation)) ...[
              SectionHeading(
                esphomeText(context, 'Required system permissions'),
              ),
              SettingsCard(
                children: [
                  _LocationPermissionsTile(
                    container: container,
                    use: _LocationUse.pages,
                  ),
                ],
              ),
            ],
          ],
        ],
        // Last and on their own card, like the Voice Satellite permissions:
        // the OS's to give, not ours to set. Always shown - Lockdown Mode
        // has no page on the device, so its grants live here too.
        if (widget.category == 'Kiosk') ...[
          SectionHeading(kioskText(context, 'Required system permissions')),
          SearchLandingTarget(
            id: 'x:kiosk_permissions',
            child: SettingsCard(
              children: [_KioskPermissionsTile(container: container)],
            ),
          ),
        ],
        // The home role's live state (issue #219): the toggle above is
        // intent, and on devices without ownership the role itself needs a
        // tap in a system dialog. This row is where that state is told and
        // finished, and where the crash fuse explains itself.
        if (widget.category == 'Home') ...[
          SectionHeading(kioskText(context, 'Status')),
          SearchLandingTarget(
            id: 'x:home_role',
            child: SettingsCard(
              children: [_HomeRoleTile(container: container)],
            ),
          ),
        ],
        // A display for each launcher app (issue #1942), while a second
        // display is connected. Mirrored on the remote (settings.js).
        if (widget.category == 'Launcher' &&
            container.settings.get(launcherEnabled) &&
            container.launcher.severalDisplays &&
            container.launcher.apps.isNotEmpty) ...[
          SectionHeading(launcherText(context, 'Display per app')),
          SettingsCard(
            children: [
              _LauncherAppDisplays(
                container: container,
                onChanged: () => setState(() {}),
              ),
            ],
          ),
        ],
        // The grants of the ways back (issues #317, #2076), only while one
        // is on: the launcher without them needs nothing from the OS.
        if (widget.category == 'Launcher' &&
            container.settings.get(launcherEnabled) &&
            (container.settings.get(launcherAutoReturn) ||
                container.settings.get(launcherReturnButton))) ...[
          SectionHeading(launcherText(context, 'Required system permissions')),
          SearchLandingTarget(
            id: 'x:launcher_permissions',
            child: SettingsCard(
              children: [_LauncherPermissionsTile(container: container)],
            ),
          ),
        ],
        // Local Media Session's one grant, only while it is the pick:
        // Android lists other apps' sessions to no one without it.
        // Mirrored on the remote (panels.js, updateSessionPermissions).
        if (widget.category == 'Sendspin' &&
            _localSessionPicked(container)) ...[
          SectionHeading(mediaText(context, 'Required system permissions')),
          SearchLandingTarget(
            id: 'x:media_session_permissions',
            child: SettingsCard(
              children: [_MediaSessionPermissionsTile(container: container)],
            ),
          ),
        ],
        if (widget.category == 'Device') ...[
          UpdateHelperSettings(
            container: container,
            entryBuilder: (_) => _subpageEntryCard(
              container,
              'Device',
              'Optional update helper',
            ),
          ),
          SectionHeading(deviceText(context, 'Configuration')),
          SettingsCard(
            children: [
              SearchLandingTarget(
                id: 'x:export_config',
                child: ListTile(
                  title: Text(deviceText(context, 'Export configuration')),
                  subtitle: Text(
                    deviceText(
                      context,
                      "Save every setting, the page's local storage and the "
                      'native dashboards to a file.',
                    ),
                  ),
                  trailing: Icon(Icons.download_outlined),
                  onTap: _exportConfig,
                ),
              ),
              SearchLandingTarget(
                id: 'x:import_config',
                child: ListTile(
                  title: Text(deviceText(context, 'Import configuration')),
                  subtitle: Text(
                    deviceText(
                      context,
                      "Replace this device's settings from an exported file.",
                    ),
                  ),
                  trailing: Icon(Icons.upload_outlined),
                  onTap: _importConfig,
                ),
              ),
            ],
          ),
        ],
        if (widget.category == 'Device') ...[
          // Every OS grant in one place (issue #156). The per-feature groups
          // elsewhere answer "what does this feature need" where it is
          // configured; this one answers "what does the app use, and where
          // do I stand" — which is how a grant nobody's current features
          // ask for, like the battery exemption on a device without voice,
          // becomes findable at all.
          SectionHeading(deviceText(context, 'Permissions Manager')),
          SearchLandingTarget(
            id: 'x:device_permissions',
            child: SettingsCard(
              children: [
                // The explanation is the group's first row rather than
                // floating text under the heading.
                HintRow(deviceText(context, _permissionsGroupNote)),
                _DevicePermissionsTile(container: container),
              ],
            ),
          ),
          // Last on the page: what the app shares about itself, after the
          // grants that say what it may use. The remote keeps the same
          // order (#device-analytics).
          _subpageEntryCard(container, 'Device', 'Kiosk Satellite Analytics'),
        ],
        if (widget.category == 'Home Assistant')
          ValueListenableBuilder<bool>(
            valueListenable: container.homeAssistant.connectionOk,
            builder: (context, connected, _) => connected
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _haConfiguredCards(container),
                  )
                : const SizedBox.shrink(),
          ),
        if (widget.category == 'About') ..._aboutCards(container),
        if (widget.category == 'Logs') ...[
          // One log at a time, picked by the links on top; the remote
          // admin's Logs tab is the same three views.
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            // The pill never wraps: on a phone it scrolls sideways under
            // the edge fade.
            child: ScrollingSegments(
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  const ButtonSegment(
                    value: 'app',
                    label: Text('Kiosk Satellite'),
                  ),
                  const ButtonSegment(value: 'logcat', label: Text('Logcat')),
                  ButtonSegment(
                    value: 'console',
                    label: Text(supportText(context, 'Web Console')),
                  ),
                ],
                selected: {_logSource},
                onSelectionChanged: (selection) {
                  setState(() => _logSource = selection.first);
                  if (_logSource == 'logcat' && _logcatText == null) {
                    _fetchLogcat(container);
                  }
                },
              ),
            ),
          ),
          if (_logSource == 'console')
            ..._consoleCards(container)
          else
            ..._logsCards(container),
        ],
        _MadeByFooter(container: container),
      ],
    );
  }

  /// The connection card: base URL, token, and the validation row. Always
  /// visible — it is the gate everything else on this page waits behind.
  List<Widget> _haConnectionCards(AppContainer container) {
    return [
      SettingsCard(
        children: [
          SettingTile(
            container: container,
            def: haUrl,
            onChanged: () => setState(() {}),
          ),
          SettingTile(
            container: container,
            def: haToken,
            onChanged: () => setState(() {}),
          ),
          SearchLandingTarget(
            id: 'x:ha_validate',
            child: ListTile(
              title: Text(haText(context, 'Validate connection')),
              subtitle: Text(
                _haValidating
                    ? haText(context, 'Checking…')
                    : (_haError == null
                              ? null
                              : haConnectionError(context, _haError!)) ??
                          (container.homeAssistant.connectionOk.value
                              ? haText(context, 'Connected')
                              : haText(
                                  context,
                                  'Not validated yet. The settings below unlock '
                                  'once the connection checks out.',
                                )),
              ),
              trailing: _haValidating
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : Icon(
                      container.homeAssistant.connectionOk.value
                          ? Icons.cloud_done_outlined
                          : Icons.cloud_off_outlined,
                    ),
              onTap: _haValidating ? null : () => _validateHa(container),
            ),
          ),
          if (!_haValidating &&
              (_haError == 'client certificate required' ||
                  _haError == 'client certificate expired' ||
                  _haError == 'client certificate rejected'))
            ListTile(
              leading: const Icon(Icons.lock_outline),
              title: Text(deviceText(context, 'TLS and mTLS')),
              subtitle: Text(
                deviceText(
                  context,
                  'Server and client certificates for encrypted connections',
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SubpageSettingsScreen(
                      container: container,
                      category: 'Device',
                      subpage: 'TLS and mTLS',
                    ),
                  ),
                );
                if (mounted) await _validateHa(container);
              },
            ),
          // Hand-built (and mirrored in the remote UI's connection card):
          // the row's enabled state derives from the URL scheme. https
          // needs no proxy, so the switch sits disabled and off; a plain
          // http URL enables it, and validation turns it on with a modal.
          SearchLandingTarget(
            id: 'x:secure_proxy',
            child: Builder(
              builder: (context) {
                final uri = Uri.tryParse(container.settings.get(haUrl).trim());
                final isHttp =
                    uri != null &&
                    uri.scheme == 'http' &&
                    uri.host != 'localhost' &&
                    uri.host != '127.0.0.1';
                return SwitchListTile(
                  title: Text(haText(context, secureProxy.title)),
                  subtitle: Text(haText(context, secureProxy.description)),
                  value: container.settings.get(secureProxy),
                  onChanged: isHttp
                      ? (v) async {
                          await container.settings.set(secureProxy, v);
                          if (mounted) setState(() {});
                        }
                      : null,
                );
              },
            ),
          ),
          // Auto-login lives with the connection it borrows the token
          // from (and is mirrored in the remote UI's connection card).
          SettingTile(
            container: container,
            def: haAutoLogin,
            onChanged: () => setState(() {}),
          ),
        ],
      ),
    ];
  }

  bool _haValidating = false;
  String? _haError;

  Future<void> _validateHa(AppContainer container) async {
    // A plain-http URL means the browser will withhold the microphone and
    // every other https-only API from the dashboard. The secure context
    // proxy is the fix; tell the user it is being turned on and why before
    // validating.
    final url = container.settings.get(haUrl).trim();
    final uri = Uri.tryParse(url);
    if (uri != null &&
        uri.scheme == 'http' &&
        uri.host != 'localhost' &&
        uri.host != '127.0.0.1' &&
        !container.settings.get(secureProxy)) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(haText(context, 'Secure context proxy')),
          content: Text(
            haText(
              context,
              'This Home Assistant URL uses plain http, and browsers block '
              'the microphone and other features on http pages. Kiosk '
              'Satellite will route the dashboard through a secure proxy '
              'inside the app so everything works. You may need to sign in '
              'to Home Assistant again.',
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: Text(haText(context, 'OK')),
            ),
          ],
        ),
      );
      await container.settings.set(secureProxy, true);
      if (!mounted) return;
    }
    setState(() {
      _haValidating = true;
      _haError = null;
    });
    final error = await container.homeAssistant.validateConnection();
    if (!mounted) return;
    setState(() {
      _haValidating = false;
      _haError = error;
    });
  }

  /// Everything a proven connection unlocks: the regular Home Assistant
  /// settings, most of which live one level down, so what is left here is
  /// the row that opens each of those pages. The default dashboard is on
  /// Settings > Navigation, under the Classic style it belongs to.
  List<Widget> _haConfiguredCards(AppContainer container) {
    return [
      // The person's own pages, offered by the dashboard picker beside the
      // dashboards. No setting draws the page, so its row is placed here.
      _subpageEntryCard(container, 'Home Assistant', 'Custom Pages'),
      ..._sectionedCards(container, [
        for (final def in _defsFor('Home Assistant'))
          if (def.key != haUrl.key &&
              def.key != haToken.key &&
              // In the connection card above, with the token it borrows.
              def.key != haAutoLogin.key)
            def,
      ], () => setState(() {})),
    ];
  }

  /// The app's own wake word detection settings: the ones that declare the
  /// Wake Word page, plus the cache row, which is not a setting but belongs
  /// behind the same line as the rest.
  Widget _vsDetectionCard(AppContainer container) => SettingsCard(
    children: [
      for (final def in _defsFor('Voice Satellite'))
        if (def.subpage == 'Wake Word' &&
            !def.key.startsWith('voice.') &&
            container.settings.visible(def))
          SettingTile(
            container: container,
            def: def,
            onChanged: () => setState(() {}),
          ),
      // Gone with the rest when detection is off: with nothing running in
      // the kiosk there is no cache to clear.
      if (container.settings.get(wakeWordEnabled))
        ClearModelCacheTile(container: container),
    ],
  );

  /// Rows a category draws itself instead of the generic tile: a switch
  /// shown disabled with the reason it cannot be used. Keyed by setting
  /// key and handed to every render of the category, the pages below it
  /// included, so a replacement follows its row onto its page.
  Map<String, Widget> _rowReplacements(AppContainer container) => {
    // Picked from pictures. Mirrored on the remote (rows.js).
    if (widget.category == 'Sendspin')
      sendspinVisualizerStyle.key: SearchLandingTarget(
        id: sendspinVisualizerStyle.key,
        child: VisualizerRow(
          container: container,
          onChanged: () {
            if (mounted) setState(() {});
          },
        ),
      ),
    // The buttons this kiosk puts on the screen of the kiosk it calls, in
    // the plugin list editor. Mirrored on the remote (intercom.js).
    if (widget.category == 'Intercom')
      intercomCallButtons.key: SearchLandingTarget(
        id: intercomCallButtons.key,
        child: IntercomCallButtonsRow(container: container),
      ),
    // The callers the answer mode treats apart: names and a checkbox list,
    // in the place of the text field. Mirrored on the remote (rows.js).
    if (widget.category == 'Intercom')
      for (final def in [intercomAutoAnswerFor, intercomAlwaysRingFor])
        def.key: SearchLandingTarget(
          id: def.key,
          child: IntercomCallersRow(
            container: container,
            def: def,
            // A kiosk picked here reveals Answer with camera on.
            onChanged: () => setState(() {}),
          ),
        ),
    if (widget.category == 'ESPHome')
      esphomeExcludedEntities.key: SearchLandingTarget(
        id: esphomeExcludedEntities.key,
        child: EspHomeExcludedEntitiesRow(
          settings: container.settings,
          commands: container.commands,
          onChanged: () {
            if (mounted) setState(() {});
          },
        ),
      ),
    // Voice Satellite's TTS output: this kiosk or a Home Assistant media
    // player, from the live list, in the place of the text field.
    // The kiosks to share timers with: names and a checkbox list, in the
    // place of the text field. Mirrored on the remote (rows.js).
    if (widget.category == 'Timers')
      voiceTimersShareWith.key: SearchLandingTarget(
        id: voiceTimersShareWith.key,
        child: SharedTimersShareWithRow(container: container),
      ),
    if (widget.category == 'Voice Satellite')
      voiceTtsOutput.key: SearchLandingTarget(
        id: voiceTtsOutput.key,
        child: _TtsOutputRow(
          container: container,
          onChanged: () => setState(() {}),
        ),
      ),
    // The player pick (issue #265): a grouped picker fed by the live
    // player lists, in the place of the plain text field its definition
    // would draw.
    if (widget.category == 'Sendspin')
      sendspinPlayer.key: SearchLandingTarget(
        id: sendspinPlayer.key,
        child: _PlayerRow(
          container: container,
          onChanged: () => setState(() {}),
        ),
      ),
    // Scanning cannot work on this build (issue #326: Android starts no
    // GATT service without the Bluetooth LE feature declared): the switch
    // says so instead of offering a proxy that fails every scan.
    if (widget.category == 'ESPHome' && container.btProxy.bleKnownUnsupported)
      btproxyEnabled.key: SearchLandingTarget(
        id: btproxyEnabled.key,
        child: SwitchListTile(
          title: Text(btproxyEnabled.localizedTitle(context)),
          subtitle: Text(
            esphomeText(
              context,
              container.btProxy.bleHint ?? 'Not available on this device.',
            ),
          ),
          value: false,
          onChanged: null,
        ),
      ),
    if (widget.category == 'ESPHome' &&
        container.btProxy.ibeaconKnownUnsupported)
      ibeaconEnabled.key: SearchLandingTarget(
        id: ibeaconEnabled.key,
        child: SwitchListTile(
          title: Text(ibeaconEnabled.localizedTitle(context)),
          subtitle: Text(
            esphomeText(
              context,
              container.btProxy.ibeaconHint ?? 'Not available on this device.',
            ),
          ),
          value: false,
          onChanged: null,
        ),
      ),
    // No GPS receiver on this device (issue #363): the switch says so
    // instead of offering sensors that could never read anything.
    if (widget.category == 'ESPHome' &&
        container.location.locationKnownUnsupported)
      locationEnabled.key: SearchLandingTarget(
        id: locationEnabled.key,
        child: SwitchListTile(
          title: Text(locationEnabled.localizedTitle(context)),
          subtitle: Text(
            esphomeText(
              context,
              container.location.locationHint ??
                  'Not available on this device.',
            ),
          ),
          value: false,
          onChanged: null,
        ),
      ),
    // A Home Assistant entity in the camera's place (issue #973) keeps the
    // switch usable without one.
    if (widget.category == 'Screensaver' &&
        !container.deviceCamera.effectiveEnabled &&
        !container.settings.get(motionUseEntity))
      screensaverDismissOnMotion.key: SearchLandingTarget(
        id: screensaverDismissOnMotion.key,
        child: SwitchListTile(
          title: Text(screensaverText(context, 'Dismiss on motion')),
          subtitle: Text(
            screensaverText(
              context,
              "Requires the camera. Turn it on in the Camera settings first.",
            ),
          ),
          value: false,
          onChanged: null,
        ),
      ),
    if (widget.category == 'Screensaver' &&
        !container.deviceCamera.effectiveEnabled)
      screensaverDismissOnFace.key: SearchLandingTarget(
        id: screensaverDismissOnFace.key,
        child: SwitchListTile(
          title: Text(screensaverText(context, 'Dismiss on face')),
          subtitle: Text(
            screensaverText(
              context,
              "Requires the camera. Turn it on in the Camera settings first.",
            ),
          ),
          value: false,
          onChanged: null,
        ),
      ),
    // The face runtime cannot load on this Android version (issue #331):
    // the switch says so instead of offering a leg that never sees.
    if (widget.category == 'Screensaver' &&
        container.deviceCamera.effectiveEnabled &&
        container.deviceCamera.facesKnownUnsupported)
      screensaverDismissOnFace.key: SearchLandingTarget(
        id: screensaverDismissOnFace.key,
        child: SwitchListTile(
          title: Text(screensaverText(context, 'Dismiss on face')),
          subtitle: Text(
            screensaverText(
              context,
              container.deviceCamera.visionHint ??
                  'Not available on this device.',
            ),
          ),
          value: false,
          onChanged: null,
        ),
      ),
    // No proximity sensor on this device: the switch says so instead of
    // offering a leg that can never fire.
    if (widget.category == 'Screensaver' &&
        container.proximity.proximityKnownUnsupported)
      screensaverDismissOnProximity.key: SearchLandingTarget(
        id: screensaverDismissOnProximity.key,
        child: SwitchListTile(
          title: Text(screensaverDismissOnProximity.localizedTitle(context)),
          subtitle: Text(
            screensaverText(
              context,
              container.proximity.proximityHint ??
                  'Not available on this device.',
            ),
          ),
          value: false,
          onChanged: null,
        ),
      ),
    // Adaptive brightness owns the level while it is on: the slider says
    // so instead of moving a panel that the curve moves right back.
    // Mirrored on the remote (notices.js, updateAdaptiveBrightnessRows).
    if (widget.category == 'Screen & Audio' && _adaptiveOn(container))
      defaultBrightness.key: SearchLandingTarget(
        id: defaultBrightness.key,
        child: SettingsRow(
          enabled: false,
          title: Text(defaultBrightness.localizedTitle(context)),
          subtitle: Text(screenAudioText(context, _adaptiveOwnsNote)),
          trailing: Text(
            '${brightnessPercent(container.settings.get(defaultBrightness))}%',
          ),
        ),
      ),
    // The announcements' text to speech engine, language and voice are
    // picked from Home Assistant's lists, not typed. Mirrored on the
    // remote (intercom.js).
    if (widget.category == 'ESPHome') ...{
      announcementsTtsEngine.key: AnnouncementTtsEngineRow(
        container: container,
      ),
      for (final def in [announcementsTtsLanguage, announcementsTtsVoice])
        def.key: TtsVoiceRow(
          container: container,
          def: def,
          engineDef: announcementsTtsEngine,
          languageDef: announcementsTtsLanguage,
          voiceDef: announcementsTtsVoice,
        ),
    },
    // The forecast's weather entity is picked, never typed. Mirrored on
    // the remote (rows.js).
    if (widget.category == 'Calendar') ...{
      calendarWeatherEntity.key: SearchLandingTarget(
        id: calendarWeatherEntity.key,
        child: CalendarWeatherRow(container: container),
      ),
      // The to-do lists the calendar shows are picked from the lists of
      // Settings > To-do. Mirrored on the remote (rows.js).
      calendarTodoLists.key: SearchLandingTarget(
        id: calendarTodoLists.key,
        child: CalendarTodoListsRow(container: container),
      ),
    },
    if (widget.category == 'Timers') ...{
      timersTtsEngine.key: AnnouncementTtsEngineRow(
        container: container,
        def: timersTtsEngine,
        languageDef: timersTtsLanguage,
        voiceDef: timersTtsVoice,
      ),
      for (final def in [timersTtsLanguage, timersTtsVoice])
        def.key: TtsVoiceRow(
          container: container,
          def: def,
          engineDef: timersTtsEngine,
          languageDef: timersTtsLanguage,
          voiceDef: timersTtsVoice,
        ),
    },
    if (widget.category == 'Alarms') ...{
      alarmsTtsEngine.key: AnnouncementTtsEngineRow(
        container: container,
        def: alarmsTtsEngine,
        languageDef: alarmsTtsLanguage,
        voiceDef: alarmsTtsVoice,
      ),
      for (final def in [alarmsTtsLanguage, alarmsTtsVoice])
        def.key: TtsVoiceRow(
          container: container,
          def: def,
          engineDef: alarmsTtsEngine,
          languageDef: alarmsTtsLanguage,
          voiceDef: alarmsTtsVoice,
        ),
    },
    // The Clock screensaver's Night mode (issue #391) has nothing to
    // watch without the sensor either: same disabled switch, same reason.
    // The Home Assistant entity adaptive brightness follows stands in for
    // a missing sensor (issue #1636). Mirrored on the remote (notices.js,
    // updateClockNightRows).
    if (widget.category == 'Screensaver' &&
        !container.device.hasLightSensor &&
        !followsLightEntity(container.settings))
      screensaverClockNight.key: SearchLandingTarget(
        id: screensaverClockNight.key,
        child: SwitchListTile(
          title: Text(screensaverClockNight.localizedTitle(context)),
          subtitle: Text(screenAudioText(context, _noLightSensorNote)),
          value: false,
          onChanged: null,
        ),
      ),
    if (widget.category == 'Camera' && container.deviceCamera.cameraKnownAbsent)
      cameraEnabled.key: SearchLandingTarget(
        id: cameraEnabled.key,
        child: SwitchListTile(
          title: Text(cameraEnabled.localizedTitle(context)),
          subtitle: Text(cameraEnabled.localizedDescription(context)),
          value: false,
          onChanged: null,
        ),
      ),
    // One camera means no front/back choice to offer (the
    // capture falls back to the camera present regardless of
    // the stored value).
    if (widget.category == 'Camera' &&
        container.deviceCamera.knownFacings?.length == 1)
      cameraDevice.key: SearchLandingTarget(
        id: cameraDevice.key,
        child: ListTile(
          title: Text(cameraDevice.localizedTitle(context)),
          subtitle: Text(
            cameraText(context, 'The only camera this device has.'),
          ),
          trailing: Text(
            cameraDevice.localizedOption(
              context,
              container.deviceCamera.knownFacings!.single,
              container.settings.optionLabel(
                    cameraDevice,
                    container.deviceCamera.knownFacings!.single,
                  ) ??
                  container.deviceCamera.knownFacings!.single,
            ),
          ),
        ),
      ),
  };

  bool _adaptiveOn(AppContainer container) =>
      container.settings.get(adaptiveBrightness);

  /// Extra widgets rendered directly under a setting: notices, validate
  /// rows, live telemetry. Keyed and forwarded the same way.
  Map<String, Widget> _rowExtras(AppContainer container) => {
    if (widget.category == 'Kiosk' && container.settings.get(kioskEnabled))
      kioskAllowDrawer.key: ListTile(
        title: Text(l10n(context).usersKioskGuestPermsTitle),
        subtitle: Text(l10n(context).usersKioskGuestPermsDesc),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openSettingsSubpage(
          context,
          container,
          'Users & Roles',
          roleSubpageKey('guest'),
        ),
      ),
    // Ground Control: whether the service was found, who is enrolled and
    // Open for its app, under the switch and the address it uses (the
    // address shows only with Ground Control on, and so do these).
    groundControlAddress.key: GroundControlStatusRow(container: container),
    // Under Enable Face Recognition: start the guided capture here.
    if (container.settings.get(visionMatchFaceRecognition))
      visionMatchFaceRecognition.key: FaceEnrollRow(container: container),
    if (widget.category == 'Sendspin') ...{
      sendspinDuckPercent.key: AlbumArtCacheRow(container: container),
      sendspinMasterVolume.key: SearchLandingTarget(
        id: 'x:sendspin_pairing_token',
        child: _SendspinPairingTokenRow(container: container),
      ),
    },
    // Under the key's copy box: paste one from another kiosk or make a
    // new one. Mirrored on the remote (intercom.js).
    if (widget.category == 'Intercom')
      intercomKey.key: IntercomChangeKeyRow(
        container: container,
        onChanged: () {
          if (mounted) setState(() {});
        },
      ),
    if (widget.category == 'Browser' &&
        container.settings.get(autoReloadOnError))
      autoReloadOnError.key: _OverlayGrantRow(key: UniqueKey()),
    // The last coordinates, live, under the Report location switch: what
    // the sensors are reading, or why they read nothing. Mirrored on the
    // remote (settings.js, the GPS Sensor page block).
    if (widget.category == 'ESPHome' &&
        !container.location.locationKnownUnsupported)
      locationEnabled.key: _LocationStatusRow(container: container),
    // Where the Celestial sky's location source places it, or why it
    // cannot: under the Location select for the GPS and the home zone,
    // under the picker for an entity. Manual shows its own field.
    // Mirrored on the remote (settings.js).
    if (widget.category == 'Screensaver' &&
        const {
          'gps',
          'ha_home',
        }.contains(container.settings.get(screensaverCelestialLocation)))
      screensaverCelestialLocation.key: CelestialLocationStatusRow(
        key: ValueKey(container.settings.get(screensaverCelestialLocation)),
        container: container,
        source: container.settings.get(screensaverCelestialLocation),
      ),
    if (widget.category == 'Screensaver' &&
        container.settings.get(screensaverCelestialLocation) == 'ha_entity')
      screensaverCelestialEntity.key: CelestialLocationStatusRow(
        container: container,
        source: 'ha_entity',
      ),
    // What the device's person sensor is reporting, live, under Dismiss
    // on person: someone in view or not and the age of the last heartbeat,
    // or why nothing is being read. Mirrored on the remote (settings.js,
    // updatePersonSensorRows).
    if (widget.category == 'Screensaver' &&
        !container.personSensor.knownUnsupported)
      screensaverDismissOnPerson.key: _PersonSensorStatusRow(
        container: container,
      ),
    // The same reading under the Person Sensor switch (issue #734).
    if (widget.category == 'Camera' && !container.personSensor.knownUnsupported)
      personSensorEnabled.key: _PersonSensorStatusRow(container: container),
    // The sensor's reading, live, under the switch: the curve's two light
    // levels are typed against it, and what a sensor calls a lit room is
    // anyone's guess until it is on screen. Without a sensor, a note says
    // so in its place: the switch stays usable, since a Home Assistant
    // entity can stand in (issue #911). Mirrored on the remote
    // (notices.js, updateAdaptiveBrightnessRows).
    if (widget.category == 'Screen & Audio')
      adaptiveBrightness.key: container.device.hasLightSensor
          ? _AmbientLightRow(container: container)
          : HintRow(screenAudioText(context, _noLightSensorNote)),
    // The room's noise level as adaptive volume follows it, live, under
    // the switch (issue #1450): the curve's noise levels are typed against
    // it. Mirrored on the remote (notices.js, updateAdaptiveVolumeRows).
    if (widget.category == 'Screen & Audio')
      adaptiveVolume.key: _RoomNoiseRows(container: container),
    // Under the screensaver's brightness sliders while adaptive brightness
    // is on: the slider is the bright-room level the room's light dims
    // from, which is not what a slider called "brightness" says on its own.
    if (widget.category == 'Screensaver' && _adaptiveOn(container))
      screensaverBrightnessLevel.key: HintRow(
        screenAudioText(context, _adaptiveNote),
      ),
    // Under the ONVIF motion events source (issue #1098): picking a sensor
    // does not turn it on, so say where to. Mirrored on the remote
    // (settings.js, updateOnvifEventsRows).
    if (widget.category == 'Camera' && _onvifEventsNotice(container) != null)
      cameraOnvifEventsSource.key: WarnRow(
        cameraText(context, _onvifEventsNotice(container)!),
      ),
    if (widget.category == 'Camera')
      cameraRtspResolution.key: HintRow(
        cameraResolutionNotice(
          context,
          container.settings.cameraResolutionNotice,
        ),
      ),
    if (widget.category == 'Camera')
      cameraEnabled.key: Column(
        children: [
          _NoCameraRow(container: container),
          if (container.settings.usbCameraUnsupported)
            WarnRow(
              cameraText(
                context,
                'A USB camera is connected, but Android on this device does '
                'not support it.',
              ),
            ),
          if (container.deviceCamera.effectiveEnabled) ...[
            _CameraGrantRow(key: UniqueKey()),
            ValueListenableBuilder<bool>(
              valueListenable: container.motion.cameraFailed,
              builder: (context, failed, _) => failed
                  ? WarnRow(
                      cameraText(
                        context,
                        'No frames received from the selected camera. Motion, '
                        'face and hand detection are paused.',
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ],
      ),
    // Where the tuning rows used to be: camera pick, frame rate
    // and sensitivity are Camera-settings decisions now.
    if (widget.category == 'Screensaver')
      screensaverPostponeOnMotion.key: HintRow(
        screensaverText(
          context,
          'Motion detection is tuned in the Camera settings.',
        ),
      ),
    // Dismiss on motion owns the wake-up while it is on (issue #304): the
    // face leg is idle, and the row says so instead of looking armed.
    if (widget.category == 'Screensaver' &&
        container.deviceCamera.effectiveEnabled &&
        container.settings.get(screensaverDismissOnMotion))
      screensaverDismissOnFace.key: WarnRow(
        screensaverText(context, _faceMotionNote),
      ),
    if (widget.category == 'Screensaver')
      faceSensitivity.key: HintRow(screensaverText(context, _faceTuningNote)),
    // The sensor's name under the switch, where there is one: the name is
    // what tells a hover sensor from a phone's call-only palm sensor.
    // Mirrored on the remote (notices.js, updateProximityRows).
    if (widget.category == 'Screensaver' &&
        !container.proximity.proximityKnownUnsupported &&
        container.proximity.sensorName != null)
      screensaverDismissOnProximity.key: SettingsRow(
        title: Text(screensaverText(context, 'Sensor')),
        subtitle: Text(screensaverText(context, _proximitySensorNote)),
        trailing: Text(
          container.proximity.sensorName!,
          textAlign: TextAlign.end,
        ),
      ),
    // Keep the permission notice below the action toggle so it stays put.
    if (widget.category == 'Screensaver')
      (container.settings.visible(screensaverScreenOffBlack)
          ? screensaverScreenOffBlack.key
          : screensaverScreenOffMinutes.key): _ScreenOffAdminRow(
        key: const ValueKey('screensaver-screen-off-admin'),
        container: container,
      ),
    // Dim is the one mode the pause-dashboard optimization cannot
    // help: there is no overlay, the page IS the display. Lives in
    // the Dim group, whose rows only render while Dim is selected.
    if (widget.category == 'Screensaver' &&
        (container.settings.get(screensaverMode) == 'dim' ||
            _adaptiveOn(container)))
      screensaverDimLevel.key: Column(
        children: [
          if (container.settings.get(screensaverMode) == 'dim')
            WarnRow(screensaverText(context, _dimModeNote)),
          if (_adaptiveOn(container))
            HintRow(screenAudioText(context, _adaptiveNote)),
        ],
      ),
    if (widget.category == 'Screensaver') ...{
      // Rendered only while their anchor rows are (mode: immich).
      // Keyed: the press writes its outcome into the row's own state, and
      // the rebuild that follows must not hand that state to a fresh row
      // (which would drop the message the press just produced).
      screensaverImmichApiKey.key: _ImmichValidateRow(
        key: const ValueKey('immich-validate'),
        container: container,
        onChanged: () => setState(() {}),
      ),
      screensaverImmichCacheMax.key: _ImmichCacheStatsRow(container: container),
    },
    // What the switch above actually did. Turning it on is not enough on
    // its own — the server also needs an admin password and a free port —
    // and until this row existed a switch reading "on" with nothing serving
    // looked identical to a working setup.
    if (widget.category == 'Device')
      remoteEnabled.key: _RemoteStatusRow(container: container),
    // Under the last credential field, where the Home Assistant
    // and Immich cards put theirs.
    if (widget.category == 'Sendspin')
      sendspinMaToken.key: _MaValidateRow(container: container),
    // Say what the pick turns off on this device, under the row that holds
    // it: the Sendspin player and the AirPlay receiver, each while switched
    // on and not the pick itself. Mirrored on the remote (panels.js,
    // offlineNotice).
    if (widget.category == 'Sendspin' &&
        _offlineNotice(context, container) != null)
      sendspinPlayer.key: WarnRow(_offlineNotice(context, container)!),
    // The live list right under the sort picker that orders it.
    // Rides the section's dependsOn: with the proxy off there is
    // nothing to list and none of these rows render.
    // What the real-MAC switch actually did, right under it: with
    // the address unreadable the flip is otherwise a silent no-op
    // that renders identically to a working one.
    if (widget.category == 'ESPHome' && container.settings.get(esphomeRealMac))
      esphomeRealMac.key: _RealMacStatusRow(
        key: UniqueKey(),
        container: container,
        onChanged: () => setState(() {}),
      ),
    // The connection budget, right under the toggle that spends
    // it: a hard Android-stack limit per proxy, and the thing a
    // user must know before wondering why a fifth device will
    // not connect.
    if (widget.category == 'ESPHome')
      btproxyConnections.key: _BtSlotsHintRow(
        key: UniqueKey(),
        container: container,
      ),
    if (widget.category == 'ESPHome')
      btproxyNearbySort.key: SearchLandingTarget(
        id: 'x:btproxy_nearby',
        child: _BtNearbyDevicesRow(container: container),
      ),
  };

  /// One second-level page's cards. Most pages are the plain sectioned
  /// render of the settings that declare the subpage; the Home Assistant
  /// ones below are hand-built for the same reasons they always were (a live
  /// dashboard list, a cross-group disabled state, telemetry under a toggle)
  /// and simply moved with their group.
  List<Widget> _subpageCards(AppContainer container, String subpage) {
    if (widget.category == 'About' && subpage == 'Localization Credits') {
      return [
        for (final entry in localizationCredits.entries) ...[
          SectionHeading(messageLanguageLabels[entry.key] ?? entry.key),
          SettingsCard(
            children: [
              for (final contributor in entry.value)
                ListTile(
                  title: Text(contributor['name']!),
                  trailing: contributor['login']!.isEmpty
                      ? null
                      : ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(context).width * .45,
                          ),
                          child: TextButton(
                            onPressed: () => _openLink(
                              'https://github.com/${contributor['login']}',
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SvgPicture.string(
                                  _githubMark,
                                  width: 15,
                                  height: 15,
                                  excludeFromSemantics: true,
                                  colorFilter: ColorFilter.mode(
                                    Theme.of(context).colorScheme.primary,
                                    BlendMode.srcIn,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    contributor['login']!,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
            ],
          ),
        ],
        _MadeByFooter(container: container),
      ];
    }
    if (widget.category == 'Plugins' && subpage == pluginDirectoryPage) {
      return [
        PluginDirectoryPanel(
          plugins: container.plugins,
          settings: container.settings,
          onOpen: (id) =>
              openSettingsSubpage(context, container, 'Plugins', id),
        ),
      ];
    }
    if (widget.category == 'Plugins') {
      return [
        PluginDetailPanel(
          plugins: container.plugins,
          container: container,
          id: subpage,
          onDisabled: () => closeSettingsSubpage(context),
        ),
      ];
    }
    // Fleet profiles are pages made at runtime, one per profile, named
    // after it.
    if (widget.category == 'Fleet') {
      return [FleetProfilePage(container: container, name: subpage)];
    }
    if (widget.category == 'Users & Roles') {
      if (isRoleSubpage(subpage)) {
        return [
          RoleEditSubpage(
            key: ValueKey('role-subpage-$subpage'),
            container: container,
            roleId: roleIdFromSubpage(subpage),
          ),
        ];
      }
      return [
        UserEditSubpage(
          key: ValueKey('user-subpage-$subpage'),
          container: container,
          userId: subpage == userAddSubpage ? null : subpage,
        ),
      ];
    }
    void changed() => setState(() {});
    // The category's own replacements and extras come along: a validate row
    // or a notice belongs under the setting it explains, on whichever page
    // that setting ended up on.
    List<Widget> sectioned(
      List<SettingDef<Object>> defs, {
      Map<String, Widget>? replace,
      Map<String, Widget>? after,
    }) => _sectionedCards(
      container,
      defs,
      changed,
      replace: replace ?? _rowReplacements(container),
      after: after ?? _rowExtras(container),
      subpage: subpage,
    );

    if (widget.category == 'Camera' &&
        subpage == 'RTSP & ONVIF Streaming' &&
        container.settings.get(cameraRtspEnabled) &&
        container.settings.get(cameraEnabled)) {
      return [
        _RtspPage(
          container: container,
          settingsCards: (url) => sectioned(
            [
              for (final def in _defsFor(widget.category))
                if (def.subpage == subpage) def,
            ],
            after: {
              ..._rowExtras(container),
              (container.settings.get(cameraStreamingProtocol) == 'onvif'
                      ? cameraOnvifPort.key
                      : cameraRtspPort.key):
                  url,
            },
          ),
        ),
      ];
    }

    // Realtime: one row per provider in the Providers group, where its
    // first setting sits. Its settings live in the dialog the row opens.
    if (widget.category == 'Voice Satellite' && subpage == 'Realtime') {
      final inDialog = {
        for (final list in realtimeProviderSettings.values)
          for (final def in list.skip(1)) def.key,
        for (final list in realtimeProviderSwitches.values)
          for (final def in list) def.key,
      };
      return [
        ...sectioned(
          [
            for (final def in _defsFor(widget.category))
              if (def.subpage == subpage && !inDialog.contains(def.key)) def,
          ],
          replace: {
            ..._rowReplacements(container),
            for (final provider in RealtimeProvider.values)
              realtimeProviderSettings[provider.id]!.first.key:
                  SearchLandingTarget(
                    id: realtimeProviderSettings[provider.id]!.first.key,
                    child: RealtimeProviderRow(
                      key: ValueKey('realtime-provider-${provider.id}'),
                      container: container,
                      provider: provider,
                      onChanged: changed,
                    ),
                  ),
          },
        ),
      ];
    }

    if (widget.category == 'ESPHome' && subpage == 'Bluetooth Proxy') {
      // The proxy's own settings, then the grants scanning needs, then the
      // Nearby devices group: the grants sit right above the list that
      // stays empty without them.
      final defs = [
        for (final def in _defsFor(widget.category))
          if (def.subpage == subpage) def,
      ];
      final cards = [
        ...sectioned([
          for (final def in defs)
            if (def.section != 'Nearby devices') def,
        ]),
        SectionHeading(esphomeText(context, 'Required system permissions')),
        const SearchLandingTarget(
          id: 'x:btproxy_permissions',
          child: SettingsCard(children: [_BtProxyPermissionsTile()]),
        ),
        ...sectioned([
          for (final def in defs)
            if (def.section == 'Nearby devices') def,
        ]),
      ];
      // A build that cannot scan at all has its say on the switch itself;
      // the adapter's state would change nothing there.
      if (_btAdapterOn != false ||
          widget.container.btProxy.bleKnownUnsupported) {
        return cards;
      }
      // The adapter is off: nothing on this page can do anything, so say so
      // and render it inert. The poll in initState lifts this the moment
      // Bluetooth comes back.
      return [
        NoticeBanner(
          text: esphomeText(
            context,
            'Bluetooth is off. Turn it on to use the proxy.',
          ),
        ),
        AbsorbPointer(
          child: Opacity(opacity: 0.45, child: Column(children: cards)),
        ),
      ];
    }

    if (widget.category == 'ESPHome' && subpage == 'iBeacon') {
      final defs = [
        for (final def in _defsFor(widget.category))
          if (def.subpage == subpage) def,
      ];
      final cards = <Widget>[
        ...sectioned(defs),
        if (_ibeaconStartError != null &&
            container.settings.get(ibeaconEnabled))
          WarnRow(esphomeText(context, _ibeaconStartError!)),
        SectionHeading(esphomeText(context, 'Required system permissions')),
        SearchLandingTarget(
          id: 'x:ibeacon_permissions',
          child: SettingsCard(
            children: [_IBeaconPermissionsTile(container: container)],
          ),
        ),
      ];
      if (_btAdapterOn != false ||
          widget.container.btProxy.ibeaconKnownUnsupported) {
        return cards;
      }
      return [
        NoticeBanner(
          text: esphomeText(
            context,
            'Bluetooth is off. Turn it on to broadcast the iBeacon.',
          ),
        ),
        AbsorbPointer(
          child: Opacity(opacity: 0.45, child: Column(children: cards)),
        ),
      ];
    }

    if (widget.category == 'ESPHome' && subpage == 'Notifications') {
      // Where notifications come from and a way to hear one, above the
      // sound and volume they arrive with. Mirrored on the remote
      // (settings.js, the Notifications page block).
      return [
        SearchLandingTarget(
          id: 'x:notification_test',
          child: SettingsCard(
            children: [_NotificationTestRow(container: container)],
          ),
        ),
        ...sectioned([
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage) def,
        ]),
      ];
    }

    if (widget.category == 'Camera' && subpage == 'Person Sensor') {
      // The device's own person sensor as a Home Assistant occupancy
      // sensor (issue #734): the switch with the live Occupancy row, then
      // the Log access grant, as on the Person Detection page. Mirrored on
      // the remote (settings.js, updatePersonSensorRows).
      return [
        ...sectioned([
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage) def,
        ]),
        SectionHeading(cameraText(context, 'Required system permissions')),
        SearchLandingTarget(
          id: 'x:person_sensor_log_access',
          child: SettingsCard(
            children: [_PersonSensorLogAccessTile(container: container)],
          ),
        ),
      ];
    }

    if (widget.category == 'Screensaver' &&
        subpage == 'Clock screensaver' &&
        _nightPowersOff(container)) {
      // Turn screen off at night powers the panel down through the Device
      // admin grant, so the page closes with it while that is the way.
      // Mirrored on the remote (settings.js, updateClockNightAdminRows).
      return [
        ...sectioned([
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage) def,
        ]),
        SectionHeading(screensaverText(context, 'Required system permissions')),
        SettingsCard(
          children: [_NightScreenOffAdminTile(container: container)],
        ),
      ];
    }

    if (widget.category == 'Screensaver' &&
        subpage == 'Celestial screensaver' &&
        container.settings.visible(screensaverCelestialLocation) &&
        container.settings.get(screensaverCelestialLocation) == 'gps') {
      // The GPS source reads the receiver, so the location grant follows
      // the group holding the Location select rather than waiting at the
      // end of the long page. Mirrored on the remote (settings.js,
      // updateCelestialPermissionRows).
      final defs = [
        for (final def in _defsFor(widget.category))
          if (def.subpage == subpage) def,
      ];
      final first = defs.first.section;
      return [
        ...sectioned([
          for (final def in defs)
            if (def.section == first) def,
        ]),
        SectionHeading(screensaverText(context, 'Required system permissions')),
        SearchLandingTarget(
          id: 'x:celestial_location_permissions',
          child: SettingsCard(
            children: [
              _LocationPermissionsTile(
                container: container,
                use: _LocationUse.sky,
              ),
            ],
          ),
        ),
        ...sectioned([
          for (final def in defs)
            if (def.section != first) def,
        ]),
      ];
    }

    if (widget.category == 'Screensaver' && subpage == 'Person Detection') {
      // The device's own person sensor (discussion #353, today the Meta
      // Portal's): the two switches with the live Occupancy row, then the
      // one grant reading it needs, which only adb can give. Mirrored on
      // the remote (settings.js, updatePersonSensorRows).
      return [
        ...sectioned([
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage) def,
        ]),
        SectionHeading(screensaverText(context, 'Required system permissions')),
        SearchLandingTarget(
          id: 'x:person_log_access',
          child: SettingsCard(
            children: [_PersonSensorLogAccessTile(container: container)],
          ),
        ),
      ];
    }

    if (widget.category == 'ESPHome' && subpage == 'GPS Sensor') {
      // The switch and its interval, then the one grant the receiver
      // needs. Mirrored on the remote (settings.js, the GPS Sensor page
      // block).
      return [
        ...sectioned([
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage) def,
        ]),
        SectionHeading(esphomeText(context, 'Required system permissions')),
        SearchLandingTarget(
          id: 'x:location_permissions',
          child: SettingsCard(
            children: [_LocationPermissionsTile(container: container)],
          ),
        ),
      ];
    }

    if (widget.category == 'Device' && subpage == 'Kiosk Satellite Service') {
      // The keep-alive service's page: what it is doing and why, its one
      // setting, and the grants it needs for what it is doing. Live rows,
      // mirrored on the remote (renderServicePage in service.js).
      return [
        SectionHeading(deviceText(context, 'Status')),
        SearchLandingTarget(
          id: 'x:service_status',
          child: SettingsCard(
            children: [_ServiceStatusTile(container: container)],
          ),
        ),
        SectionHeading(deviceText(context, 'Keeping it running')),
        SettingsCard(children: [_ServiceReasonsTile(container: container)]),
        ...sectioned([
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage) def,
        ]),
        SectionHeading(deviceText(context, 'Required system permissions')),
        SearchLandingTarget(
          id: 'x:service_permissions',
          child: SettingsCard(
            children: [_ServicePermissionsTile(container: container)],
          ),
        ),
      ];
    }

    if (widget.category == 'Device' && subpage == 'Shizuku') {
      return [
        ShizukuSettingsPanel(
          manager: container.shizuku,
          updateSettings: SettingTile(
            container: container,
            def: shizukuInstallUpdates,
            onChanged: () => setState(() {}),
          ),
        ),
      ];
    }

    if (widget.category == 'Device' && subpage == 'Optional update helper') {
      return [UpdateHelperSettings(container: container)];
    }

    if (widget.category == 'Device' && subpage == 'Kiosk Satellite Analytics') {
      return [
        // Why, and where to read the details, above the switches that
        // decide what leaves the device.
        SettingsCard(
          children: [
            HintRow(deviceText(context, _analyticsIntro)),
            SearchLandingTarget(
              id: 'x:analytics_docs',
              child: Material(
                type: MaterialType.transparency,
                child: ListTile(
                  title: Text(
                    deviceText(context, 'Learn how we process your data'),
                  ),
                  subtitle: Text(
                    deviceText(
                      context,
                      'What Kiosk Satellite Analytics sends and what it never '
                      'sends.',
                    ),
                  ),
                  trailing: Icon(Icons.open_in_new),
                  onTap: () {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    container.commands.execute('showLinkPage', {
                      'url': _analyticsDocsUrl,
                    });
                  },
                ),
              ),
            ),
          ],
        ),
        ...sectioned([
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage) def,
        ]),
      ];
    }

    if (widget.category == 'Device' && subpage == 'Updates') {
      // Kiosk Satellite's own update rows and cards first, then Android's
      // system updates (issue #1292), which only a device owner sees.
      bool android(SettingDef<Object> def) =>
          def.section == androidUpdatePolicy.section;
      return [
        ...sectioned([
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage && !android(def)) def,
        ]),
        // An APK uploaded through the remote admin (issue #566): the
        // upload itself happens in a browser, the install can be started
        // from either side.
        if (container.update.takesUploads)
          SettingsCard(
            children: [
              SearchLandingTarget(
                id: 'x:update_upload',
                child: _UploadedApkRow(container: container),
              ),
            ],
          ),
        if (container.systemUpdate.supportsCustomUrl)
          SettingsCard(
            children: [_RomCustomUrlRow(container: container)],
          ),
        // Last: how to host a repository of your own, for whoever picked
        // Custom Repository above and wonders what goes in the folder.
        SettingsCard(
          children: [
            SearchLandingTarget(
              id: 'x:update_docs',
              child: ListTile(
                title: Text(deviceText(context, 'Custom repository guide')),
                subtitle: Text(
                  deviceText(
                    context,
                    'How to host the releases file and the APKs on your own '
                    'network.',
                  ),
                ),
                trailing: Icon(Icons.open_in_new),
                onTap: () {
                  Navigator.of(context).popUntil((route) => route.isFirst);
                  container.commands.execute('showLinkPage', {
                    'url': _updateDocsUrl,
                  });
                },
              ),
            ),
          ],
        ),
        ...sectioned([
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage && android(def)) def,
        ]),
      ];
    }

    if (widget.category == 'Device' && subpage == 'TLS and mTLS') {
      return [TlsSettingsPanel(container: container)];
    }

    if (widget.category == 'Device' && subpage == 'Battery Saver Mode') {
      final pageDefs = [
        for (final def in _defsFor(widget.category))
          if (def.subpage == subpage) def,
      ];
      return [
        ...sectioned([
          for (final def in pageDefs)
            if (def.section == 'Battery Saver Mode') def,
        ]),
        if (container.settings.get(batterySaverEnabled))
          _BatterySaverStatusCard(container: container),
        ...sectioned([
          for (final def in pageDefs)
            if (def.section != 'Battery Saver Mode') def,
        ]),
        SettingsCard(
          children: [
            SearchLandingTarget(
              id: 'x:battery_saver_docs',
              child: ListTile(
                title: Text(deviceText(context, 'Battery Saver Mode guide')),
                subtitle: Text(
                  deviceText(
                    context,
                    'Read how each lock and background option behaves across '
                    'Android manufacturers.',
                  ),
                ),
                trailing: const Icon(Icons.open_in_new),
                onTap: () {
                  Navigator.of(context).popUntil((route) => route.isFirst);
                  container.commands.execute('showLinkPage', {
                    'url': _batterySaverDocsUrl,
                  });
                },
              ),
            ),
          ],
        ),
      ];
    }

    if (widget.category == 'Device' && subpage == 'Remote Administration') {
      return [
        ...sectioned([
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage) def,
        ]),
        // Where to reach it, under the settings that decide whether it can
        // be reached at all.
        if (container.settings.get(remoteEnabled))
          _AdminAddressCard(container: container),
      ];
    }

    // The curve's four settings draw as one editor (issue #742), in the
    // place of the first of them; the search lands on it for any of the
    // four. Mirrored on the remote (brightness_curve.js).
    if (widget.category == 'Screen & Audio' &&
        subpage == 'Adaptive brightness') {
      const folded = {
        'screen.adaptive_max_brightness',
        'screen.adaptive_dark_lux',
        'screen.adaptive_bright_lux',
      };
      Widget editor = BrightnessCurveEditor(container: container);
      for (final key in [adaptiveMinBrightness.key, ...folded]) {
        editor = SearchLandingTarget(id: key, child: editor);
      }
      return sectioned(
        [
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage && !folded.contains(def.key)) def,
        ],
        replace: {
          ..._rowReplacements(container),
          adaptiveMinBrightness.key: editor,
        },
      );
    }

    // The curve draws as one editor in its setting's place (issue #1450),
    // with a way to hear it under it. Mirrored on the remote
    // (volume_curve.js, settings.js updateVolumeTestRows).
    if (widget.category == 'Screen & Audio' && subpage == 'Adaptive volume') {
      return [
        ...sectioned(
          [
            for (final def in _defsFor(widget.category))
              if (def.subpage == subpage) def,
          ],
          replace: {
            ..._rowReplacements(container),
            adaptiveVolumeCurve.key: SearchLandingTarget(
              id: adaptiveVolumeCurve.key,
              child: VolumeCurveEditor(container: container),
            ),
          },
        ),
        if (container.settings.get(adaptiveVolume)) ...[
          SectionHeading(screenAudioText(context, 'Test volume')),
          SettingsCard(children: [_VolumeTestRows(container: container)]),
        ],
      ];
    }

    if (widget.category == 'Screen & Audio' && subpage == 'Equalizer') {
      return sectioned([
        for (final def in _defsFor(widget.category))
          if (def.subpage == subpage) def,
      ]);
    }

    if (widget.category == 'Screen & Audio') {
      return [
        GroupNote(screenAudioText(context, _micGroupNote)),
        SettingsCard(
          children: [
            for (final def in _defsFor(widget.category))
              if (def.subpage == subpage && container.settings.visible(def))
                SettingTile(container: container, def: def, onChanged: changed),
            // The capture channel of a multichannel microphone. Hand-built
            // (its options run to the selected mic's channel count) and only
            // with detection on, like the mic picker on the page above.
            if (container.settings.get(wakeWordEnabled))
              SearchLandingTarget(
                id: micChannel.key,
                child: MicChannelTile(container: container),
              ),
            // Live capture level under the gain it verifies. Only with
            // detection on: it opens the microphone when no engine holds
            // it, and with detection off this app never opens it.
            if (container.settings.get(wakeWordEnabled)) const MicLevelTile(),
          ],
        ),
      ];
    }

    // The improvement program, the switch, then what it recorded while on:
    // activations, near misses.
    if (widget.category == 'Voice Satellite' &&
        subpage == 'Wake word diagnostics') {
      return [
        WakeProgramBanner(
          wakeWord: container.wakeWord,
          diagnosticsOn: container.settings.get(wakeWordDiagnostics),
        ),
        SettingsCard(
          children: [
            SettingTile(
              container: container,
              def: wakeWordDiagnostics,
              onChanged: changed,
            ),
          ],
        ),
        if (container.settings.get(wakeWordDiagnostics))
          WakeDiagnosticsLists(container: container),
      ];
    }

    if (widget.category == 'Voice Satellite') {
      final pageDefs = [
        for (final def in _defsFor(widget.category))
          if (def.subpage == subpage) def,
      ];
      switch (subpage) {
        case 'Companion screens':
          return [CompanionScreensPage(container: container)];
        case 'Conversation' when container.settings.companionScreen:
          // How long it stays is the kiosk's whose session it is.
          return sectioned([
            for (final def in pageDefs)
              if (!companionHiddenSettings.contains(def.key)) def,
          ]);
        case 'Assistant':
          return [
            SectionHeading(voiceText(context, 'Pipelines')),
            SearchLandingTarget(
              id: 'x:vs_pipelines',
              child: SettingsCard(
                children: [
                  VoiceHaSelects(container: container, rows: voicePipelineRows),
                ],
              ),
            ),
            ...sectioned(pageDefs),
          ];
        case 'Wake Word':
          final native = [
            voiceWakeWordEngine,
            voiceWakeWordSensitivity,
            voiceWakeWordFineTune,
            voiceNoiseGate,
            voiceStopWord,
            voiceStopWordFineTune,
          ];
          return [
            SearchLandingTarget(
              id: 'x:vs_wake',
              child: SettingsCard(
                children: [
                  SettingTile(
                    container: container,
                    def: voiceWakeWordEngine,
                    onChanged: changed,
                  ),
                  // Amazon's engine: which language its models listen in,
                  // which the wake word selects below follow.
                  if (container.settings.visible(voiceAmazonLocale) &&
                      !deviceHiddenKeys.contains(voiceAmazonLocale.key))
                    SettingTile(
                      container: container,
                      def: voiceAmazonLocale,
                      onChanged: changed,
                    ),
                  VoiceHaSelects(container: container, rows: voiceWakeWordRows),
                  for (final def in native.skip(1))
                    if (container.settings.visible(def))
                      SettingTile(
                        container: container,
                        def: def,
                        onChanged: changed,
                      ),
                ],
              ),
            ),
            ...sectioned([voiceWakeArbitration, voiceWakeArbitrationWindowMs]),
            _vsDetectionCard(container),
            CustomWakeModelsGroup(container: container),
          ];
        case 'Appearance':
          return sectioned(
            pageDefs,
            replace: {
              ..._rowReplacements(container),
              voiceSkin.key: VoiceSkinRow(
                container: container,
                onChanged: changed,
              ),
              voiceSkin2.key: VoiceSkinRow(
                container: container,
                onChanged: changed,
                def: voiceSkin2,
              ),
              voiceBackgroundOpacity.key: VoiceBackgroundRow(
                container: container,
                onChanged: changed,
              ),
            },
            after: {
              ..._rowExtras(container),
              voiceReactiveBar.key: VoicePreviewRow(container: container),
            },
          );
        case 'Chimes':
          return [
            ...sectioned([voiceWakeSound]),
            ...sectioned(_chimeRows),
          ];
        case 'Wake word diagnostics':
          break;
        default:
          return sectioned(pageDefs);
      }
    }

    switch (subpage) {
      case 'Custom Pages':
        return [CustomPagesCard(container: container)];
      case 'URL Filter':
        return [UrlFilterCard(container: container)];
      case 'Dashboard View Rotation':
        // Hand-built: the view checkboxes need the live dashboards from Home
        // Assistant, which the generic renderer cannot supply.
        return [_RotationCard(container: container, onChanged: changed)];
      case 'Return to home dashboard view':
        // Mutually exclusive with rotation (issue #83), which owns navigation
        // on an idle kiosk: the manager forces the switch off when rotation
        // turns on, and it renders disabled with the reason here.
        return sectioned(
          [haReturnHomeEnabled, haReturnHomeSeconds],
          replace: {
            if (container.settings.get(haRotationEnabled))
              haReturnHomeEnabled.key: SearchLandingTarget(
                id: haReturnHomeEnabled.key,
                child: SwitchListTile(
                  title: Text(haText(context, 'Return to home dashboard view')),
                  subtitle: Text(
                    haText(
                      context,
                      'Turned off while Dashboard view rotation is on.',
                    ),
                  ),
                  value: false,
                  onChanged: null,
                ),
              ),
          },
          after: {
            if (!container.settings.get(haRotationEnabled))
              haReturnHomeEnabled.key: HintRow(
                _returnHomeTargetHint(container),
              ),
          },
        );
      case 'Optimizations':
        // Hand-built so the update filter can show live telemetry under it.
        return [_OptimizationsCard(container: container)];
      case 'Theme':
        return sectioned([
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage &&
                // Redundant while the theme mirror is on: the schedule
                // already targets the app theme then (issue #92).
                (def.key != themeAutoApp.key ||
                    !container.settings.get(themeMatchApp)))
              def,
        ]);
      case 'Sonos' when widget.category == 'Sendspin':
        // The setting, then the speakers the device knows: a live list
        // with a search and an address field, which no definition can
        // draw.
        return [
          ...sectioned([
            for (final def in _defsFor(widget.category))
              if (def.subpage == subpage) def,
          ]),
          SectionHeading(mediaText(context, 'Speakers')),
          SearchLandingTarget(
            id: 'x:sonos_speakers',
            child: SettingsCard(
              children: [_SonosSpeakersCard(container: container)],
            ),
          ),
        ];
      case 'Music Library' when widget.category == 'Sendspin':
        // Voice music lives in Home Assistant (the blueprint), so this
        // group only points at the guide. Last on the page, mirrored in
        // updateMusicLibraryPage (panels.js).
        return [
          ...sectioned([
            for (final def in _defsFor(widget.category))
              if (def.subpage == subpage) def,
          ]),
          SectionHeading(l10n(context).libraryVoiceSection),
          SettingsCard(
            children: [
              SearchLandingTarget(
                id: 'x:library_voice',
                child: SettingsRow(
                  leading: const Icon(Icons.record_voice_over_outlined),
                  title: Text(l10n(context).libraryVoiceManage),
                  subtitle: Text(l10n(context).libraryVoiceHint),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                    container.commands.execute('showLinkPage', {
                      'url': _voiceMusicDocsUrl,
                    });
                  },
                ),
              ),
            ],
          ),
        ];
      default:
        return sectioned([
          for (final def in _defsFor(widget.category))
            if (def.subpage == subpage) def,
        ]);
    }
  }

  /// Where the return-home timeout lands, so nobody has to guess which
  /// view "the dashboard" means. Wording shared with the remote admin
  /// (which carries its own copy in the HTML).
  String _returnHomeTargetHint(AppContainer container) =>
      l10n(context).haReturnCompass;

  /// For the native Voice Satellite page (an extension of this state).
  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// The Voice Satellite page: gated on the proven HA connection like the
  /// rest of the HA-derived configuration, then on the integration actually
  /// being installed.
  List<Widget> _vsContent(AppContainer container) {
    if (!container.homeAssistant.connectionOk.value) {
      return [
        SettingsCard(
          children: [
            ListTile(
              title: Text(voiceText(context, 'Home Assistant not connected')),
              subtitle: Text(
                voiceText(
                  context,
                  'Validate the connection under Home Assistant Setup first.',
                ),
              ),
            ),
          ],
        ),
      ];
    }
    return _nativeVsContent(container);
  }
}

extension on _CategoryContentState {
  /// Voice Satellite's page: the switch and status, the pages, the tester
  /// and the permissions.
  List<Widget> _nativeVsContent(AppContainer container) {
    final settings = container.settings;
    final enabled = settings.get(voiceEnabled);
    // A companion screen runs no satellite of its own: only the switch,
    // the status and the pages about how the sessions look are left.
    final companion = settings.companionScreen;
    void changed() => _rebuild();
    SettingTile tile(SettingDef<Object> def) =>
        SettingTile(container: container, def: def, onChanged: changed);
    return [
      SearchLandingTarget(
        id: 'x:vs_status',
        child: VoiceStatusCard(
          container: container,
          rows: [
            tile(voiceEnabled),
            if (enabled && !companion) ...[
              tile(voiceMute),
              for (final def in [
                wakeWordBackground,
                wakeWordReturnToBackground,
              ])
                if (settings.visible(def)) tile(def),
            ],
          ],
        ),
      ),
      if (enabled && companion)
        for (final page in const [
          'Appearance',
          'Conversation',
          'Companion screens',
        ])
          _subpageEntryCard(container, 'Voice Satellite', page),
      if (enabled && !companion) ...[
        for (final page in const [
          'Wake Word',
          'Assistant',
          'Realtime',
          'Appearance',
          'Conversation',
          'Chimes',
          'Companion screens',
        ])
          _subpageEntryCard(container, 'Voice Satellite', page),
        SectionHeading(voiceText(context, 'Wake Word Tester')),
        SearchLandingTarget(
          id: 'x:wake_word_tester',
          child: SettingsCard(
            children: [
              WakeWordTesterTile(container: container),
              if (settings.visible(wakeWordDiagnostics))
                _SubpageEntryTile(
                  container: container,
                  category: 'Voice Satellite',
                  subpage: 'Wake word diagnostics',
                ),
            ],
          ),
        ),
        SectionHeading(voiceText(context, 'Required system permissions')),
        SearchLandingTarget(
          id: 'x:vs_permissions',
          child: SettingsCard(
            children: [SystemPermissionsTile(container: container)],
          ),
        ),
      ],
    ];
  }
}

/// The GitHub mark (octocat silhouette), inlined so the link row needs no
/// asset round-trip; tinted via colorFilter where used.
const _githubMark =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'
    '<path d="M12 0C5.37 0 0 5.37 0 12c0 5.31 3.435 9.795 8.205 11.385.6.105'
    '.825-.255.825-.57 0-.285-.015-1.23-.015-2.235-3.015.555-3.795-.735-4.035'
    '-1.41-.135-.345-.72-1.41-1.23-1.695-.42-.225-1.02-.78-.015-.795.945-.015 '
    '1.62.87 1.845 1.23 1.08 1.815 2.805 1.305 3.495.99.105-.78.42-1.305.765'
    '-1.605-2.67-.3-5.46-1.335-5.46-5.925 0-1.305.465-2.385 1.23-3.225-.12-.3'
    '-.54-1.53.12-3.18 0 0 1.005-.315 3.3 1.23.96-.27 1.98-.405 3-.405s2.04'
    '.135 3 .405c2.295-1.56 3.3-1.23 3.3-1.23.66 1.65.24 2.88.12 3.18.765.84 '
    '1.23 1.905 1.23 3.225 0 4.605-2.805 5.625-5.475 5.925.435.375.81 1.095'
    '.81 2.22 0 1.605-.015 2.895-.015 3.3 0 .315.225.69.825.57A12.02 12.02 0 '
    '0 0 24 12c0-6.63-5.37-12-12-12z"/></svg>';

/// A notice shown on the Screen page only while the "Modify system settings"
/// grant is missing: without it, brightness set from the app, the remote
/// admin or Home Assistant falls back to an app-window override the system
/// value never reflects. Disappears once granted.
/// The camera permission's status, rendered directly under "Dismiss on
/// motion" while it is enabled: motion detection silently sees nothing
/// without the grant, and the switch is where that surprise gets noticed.
/// Hidden once granted; same shape as the permission rows under Voice
/// Satellite.
/// The "Display over other apps" status, rendered directly under "Auto-reload
/// on error" while it is enabled: without the grant the app cannot bring
/// itself back after a whole-process crash on Android 10+, and the toggle is
/// where that surprise gets noticed. Hidden once granted; same shape as the
/// camera row below.
/// The grants the kiosk and lockdown protections lean on, in the same shape
/// as the Voice Satellite permissions card (mirrored in the remote UI's
/// Kiosk and Lockdown tabs): a row per grant saying what breaks without it.
/// The System UI guard is the accessibility service that closes the
/// notification shade and recents whenever they open while protections
/// hold; Android only lets the person at the device enable it, so its row
/// opens the Accessibility settings screen.
class _KioskPermissionsTile extends StatefulWidget {
  const _KioskPermissionsTile({required this.container});

  final AppContainer container;

  @override
  State<_KioskPermissionsTile> createState() => _KioskPermissionsTileState();
}

class _KioskPermissionsTileState extends State<_KioskPermissionsTile>
    with WidgetsBindingObserver {
  bool? _overlay;
  bool? _uiGuard;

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

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Both are given on OS screens that report nothing back, so re-read
    // them when the user returns from one.
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    bool? overlay;
    bool? uiGuard;
    try {
      overlay = (await Permission.systemAlertWindow.status).isGranted;
    } catch (_) {}
    try {
      uiGuard = await widget.container.kiosk.uiGuardEnabled();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _overlay = overlay;
      _uiGuard = uiGuard;
    });
  }

  /// Same shape as the Voice Satellite permission rows.
  Widget _row({
    required bool? granted,
    required IconData missingIcon,
    required String title,
    required String held,
    required String missing,
    required VoidCallback onGrant,
    String action = 'Grant',
  }) {
    final theme = Theme.of(context);
    return SettingsRow(
      leading: Icon(
        granted == true ? Icons.check_circle_outline : missingIcon,
        color: granted == true ? null : theme.colorScheme.error,
      ),
      title: Text(kioskText(context, title)),
      subtitle: Text(kioskText(context, granted == true ? held : missing)),
      trailing: granted == true
          ? null
          : TextButton(
              onPressed: onGrant,
              child: Text(kioskText(context, action)),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: separatedRows([
        _row(
          granted: _overlay,
          missingIcon: Icons.open_in_new_off_outlined,
          title: 'Display over other apps',
          held: 'Kiosk Satellite can bring itself back in the foreground.',
          missing:
              'Without this the kiosk cannot bring itself back and the '
              'lockdown shield only covers the app.',
          onGrant: () async {
            await requestOsPermission(Permission.systemAlertWindow);
            await _refresh();
          },
        ),
        _row(
          granted: _uiGuard,
          missingIcon: Icons.shield_outlined,
          title: 'System UI guard',
          held:
              'The notification shade and recents close on their own '
              'while the screen is protected.',
          missing:
              'Without this the notification shade and recents stay '
              'reachable. Enable Kiosk Satellite under Accessibility.',
          action: 'Enable',
          onGrant: () async {
            await widget.container.kiosk.openUiGuardSettings();
          },
        ),
      ]),
    );
  }
}

/// The Home Launcher's status row (issue #219): whether the kiosk is the
/// device's home screen right now, in the permission rows' shape. The
/// home.enabled switch above it is intent; on devices without device
/// ownership the role needs a tap in a system dialog, and this row is
/// where that is finished ("Set as default"), where an unsupported device
/// says so, and where the crash fuse explains a self-disable.
class _HomeRoleTile extends StatefulWidget {
  const _HomeRoleTile({required this.container});

  final AppContainer container;

  @override
  State<_HomeRoleTile> createState() => _HomeRoleTileState();
}

class _HomeRoleTileState extends State<_HomeRoleTile>
    with WidgetsBindingObserver {
  Map<String, Object?>? _status;
  StreamSubscription<HomeRoleChanged>? _roleSub;
  StreamSubscription<SettingChanged>? _setSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _roleSub = widget.container.bus.on<HomeRoleChanged>().listen(
      (_) => _refresh(),
    );
    _setSub = widget.container.bus.on<SettingChanged>().listen((e) {
      if (e.key.startsWith('home.')) _refresh();
    });
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _roleSub?.cancel();
    _setSub?.cancel();
    super.dispose();
  }

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The role dialog and the system home settings both report nothing
    // back; coming home from them is the refresh signal.
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    final res = await widget.container.commands.execute(
      'homeLauncherStatus',
      const {},
    );
    if (!mounted) return;
    final data = res.data;
    setState(() => _status = data is Map ? data.cast<String, Object?>() : null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = _status;
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.6);
    if (s == null) {
      return SettingsRow(
        leading: Icon(Icons.home_outlined),
        title: Text(kioskText(context, "Home screen")),
        subtitle: Text(kioskText(context, "Checking the device...")),
      );
    }
    if (s['supported'] != true) {
      final fireos = s['reason'] == 'fireos';
      return SettingsRow(
        leading: Icon(Icons.info_outline, color: muted),
        title: Text(kioskText(context, "Home screen")),
        subtitle: Text(
          fireos
              ? kioskText(
                  context,
                  "Fire OS does not allow replacing its launcher.",
                )
              : kioskText(
                  context,
                  "This device does not allow changing the home screen.",
                ),
          style: TextStyle(color: muted),
        ),
      );
    }
    final enabled = s['enabled'] == true;
    final held = s['held'] == true;
    final fuseReason = '${s['storedFuseReason'] ?? ''}';
    if (!enabled && fuseReason.isNotEmpty) {
      return SettingsRow(
        leading: Icon(
          Icons.warning_amber_outlined,
          color: theme.colorScheme.error,
        ),
        title: Text(kioskText(context, "Home screen")),
        subtitle: Text(
          kioskText(
            context,
            "Turned off automatically after repeated failed starts; the previous launcher was restored. Turn the switch back on to try again.",
          ),
        ),
      );
    }
    if (held) {
      return SettingsRow(
        leading: Icon(Icons.check_circle_outline),
        title: Text(kioskText(context, "Home screen")),
        subtitle: Text(
          kioskText(
            context,
            "Kiosk Satellite is the home screen. The kiosk starts at boot and every home press returns to it.",
          ),
        ),
      );
    }
    if (!enabled) {
      return SettingsRow(
        leading: Icon(Icons.home_outlined, color: muted),
        title: Text(kioskText(context, "Home screen")),
        subtitle: Text(
          kioskText(
            context,
            "Not the home screen. Turn on Act as the home screen above.",
          ),
          style: TextStyle(color: muted),
        ),
      );
    }
    // Enabled but the role has not landed: finish it here. Past two
    // denials Android silently refuses the dialog, so the system's own
    // picker is the path that still works.
    final settingsPath = (s['roleDenials'] is num
        ? (s['roleDenials']! as num) >= 2
        : false);
    return SettingsRow(
      leading: Icon(Icons.error_outline, color: theme.colorScheme.error),
      title: Text(kioskText(context, "Home screen")),
      subtitle: Text(
        kioskText(
          context,
          "Not the current home screen yet: the device is waiting for a confirmation.",
        ),
      ),
      trailing: TextButton(
        onPressed: () async {
          await widget.container.commands.execute('acquireHomeRole', const {});
        },
        child: Text(
          settingsPath
              ? kioskText(context, "Open home settings")
              : kioskText(context, "Set as default"),
        ),
      ),
    );
  }
}

/// The App Launcher's Display per app group (issue #1942): a row per
/// launcher app, in the launcher's order, with the display it opens on.
/// Default follows Open apps in this display.
class _LauncherAppDisplays extends StatelessWidget {
  const _LauncherAppDisplays({
    required this.container,
    required this.onChanged,
  });

  final AppContainer container;
  final VoidCallback onChanged;

  /// The dropdown's value for an app that follows the setting. A display
  /// is its key after `d:`, so no display's name can read as this.
  static const _follow = 'follow';

  @override
  Widget build(BuildContext context) {
    final launcher = container.launcher;
    final picks = launcher.appDisplays;
    final displays = launcher.displays;
    final own =
        displays.where((d) => d.key.isEmpty).map((d) => d.name).firstOrNull ??
        'Built-in Screen';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HintRow(
          launcherText(context, 'Default follows the display picked above.'),
        ),
        for (final app in launcher.apps)
          _row(context, app, picks[app.package], own),
      ],
    );
  }

  Widget _row(BuildContext context, LauncherApp app, String? pick, String own) {
    final displays = container.launcher.displays;
    final missing =
        pick != null && pick.isNotEmpty && !displays.any((d) => d.key == pick);
    return DropdownRow<String>(
      title: app.label,
      description: missing
          ? launcherText(context, launcherDisplayMissingNotice)
          : app.package,
      value: pick == null ? _follow : 'd:$pick',
      options: [
        (_follow, launcherText(context, 'Default')),
        ('d:', own),
        for (final display in displays)
          if (display.key.isNotEmpty) ('d:${display.key}', display.key),
        if (missing) ('d:$pick', pick),
      ],
      onChanged: (value) async {
        if (value == null) return;
        await container.launcher.setAppDisplay(
          app.package,
          value == _follow ? null : value.substring(2),
        );
        onChanged();
      },
    );
  }
}

/// The App Launcher's Required system permissions group (issue #317):
/// what Return automatically leans on, in the Kiosk group's shape. The
/// return button (issue #2076) on its own needs the overlay grant alone.
class _LauncherPermissionsTile extends StatefulWidget {
  const _LauncherPermissionsTile({required this.container});

  final AppContainer container;

  @override
  State<_LauncherPermissionsTile> createState() =>
      _LauncherPermissionsTileState();
}

class _LauncherPermissionsTileState extends State<_LauncherPermissionsTile>
    with WidgetsBindingObserver {
  SystemPermissions? _perms;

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

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The grants are given on OS screens that report nothing back.
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    SystemPermissions? perms;
    try {
      perms = await SystemPermissions.read();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _perms = perms);
  }

  Widget _row({
    required bool? granted,
    required IconData missingIcon,
    required String title,
    required String held,
    required String missing,
    required Future<void> Function() onGrant,
  }) {
    final theme = Theme.of(context);
    return SettingsRow(
      leading: Icon(
        granted == true ? Icons.check_circle_outline : missingIcon,
        color: granted == true ? null : theme.colorScheme.error,
      ),
      title: Text(launcherText(context, title)),
      subtitle: Text(launcherText(context, granted == true ? held : missing)),
      trailing: granted == true
          ? null
          : TextButton(
              onPressed: () async {
                await onGrant();
                await _refresh();
              },
              child: Text(launcherText(context, 'Grant')),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final autoReturn = widget.container.settings.get(launcherAutoReturn);
    return Column(
      children: separatedRows([
        _row(
          granted: _perms?.displayOverOtherApps,
          missingIcon: Icons.open_in_new_off_outlined,
          title: launcherText(context, 'Display over other apps'),
          held: launcherText(
            context,
            autoReturn
                ? 'Kiosk Satellite can bring itself back in the foreground and '
                      'notice touches in the other app.'
                : 'The return button can show over the other app and bring '
                      'the kiosk back.',
          ),
          missing: launcherText(
            context,
            autoReturn
                ? 'Without this the kiosk cannot come back on its own, and '
                      'touches in the other app go unseen.'
                : 'Without this the return button cannot show over the other app.',
          ),
          onGrant: () => requestOsPermission(Permission.systemAlertWindow),
        ),
        if (autoReturn)
          _row(
            granted: _perms?.batteryUnrestricted,
            missingIcon: Icons.battery_alert_outlined,
            title: launcherText(context, 'Unrestricted battery'),
            held: launcherText(
              context,
              'Allows the process to run in the background without being '
              'paused or killed.',
            ),
            missing: launcherText(
              context,
              'Android may pause the app behind the other one, and a paused '
              'clock never brings the kiosk back.',
            ),
            onGrant: BackgroundListening.requestBatteryUnrestricted,
          ),
        // Wait during media and calls reads other apps' media sessions
        // (issue #1055), which Android shows to no one without this.
        if (autoReturn &&
            widget.container.settings.get(launcherAutoReturnMedia))
          _row(
            granted: _perms?.notificationAccess,
            missingIcon: Icons.notifications_off_outlined,
            title: launcherText(context, 'Notification access'),
            held: launcherText(
              context,
              'The kiosk stays away while video or music plays in another '
              'app.',
            ),
            missing: launcherText(
              context,
              'Without this the kiosk cannot tell when video or music is '
              'playing and comes back anyway.',
            ),
            onGrant: () async {
              await widget.container.commands.execute('requestOsPermissions', {
                'which': ['notificationAccess'],
              });
            },
          ),
      ]),
    );
  }
}

/// The Local Media Session player's Required system permissions group:
/// the Notification access grant, in the Launcher group's shape.
class _MediaSessionPermissionsTile extends StatefulWidget {
  const _MediaSessionPermissionsTile({required this.container});

  final AppContainer container;

  @override
  State<_MediaSessionPermissionsTile> createState() =>
      _MediaSessionPermissionsTileState();
}

class _MediaSessionPermissionsTileState
    extends State<_MediaSessionPermissionsTile>
    with WidgetsBindingObserver {
  bool? _granted;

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

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The grant is given on an OS screen that reports nothing back.
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    final granted = await SessionPlayer.hasAccess();
    if (!mounted) return;
    setState(() => _granted = granted);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final granted = _granted;
    return SettingsRow(
      leading: Icon(
        granted == true
            ? Icons.check_circle_outline
            : Icons.notifications_off_outlined,
        color: granted == true ? null : theme.colorScheme.error,
      ),
      title: Text(mediaText(context, 'Notification access')),
      subtitle: Text(
        mediaText(
          context,
          granted == true
              ? 'Now Playing can follow the apps playing on this device.'
              : 'Without this Android lists no media sessions, so Now '
                    'Playing cannot follow the apps playing on this device.',
        ),
      ),
      trailing: granted == true
          ? null
          : TextButton(
              onPressed: () async {
                await widget.container.commands.execute(
                  'requestOsPermissions',
                  {
                    'which': ['notificationAccess'],
                  },
                );
                await _refresh();
              },
              child: Text(mediaText(context, 'Grant')),
            ),
    );
  }
}

class _OverlayGrantRow extends StatefulWidget {
  const _OverlayGrantRow({super.key});

  @override
  State<_OverlayGrantRow> createState() => _OverlayGrantRowState();
}

class _OverlayGrantRowState extends State<_OverlayGrantRow> {
  bool? _granted;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final status = await Permission.systemAlertWindow.status;
    if (!mounted) return;
    setState(() => _granted = status.isGranted);
  }

  @override
  Widget build(BuildContext context) {
    if (_granted != false) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return SettingsRow(
      leading: Icon(Icons.layers_outlined, color: theme.colorScheme.error),
      title: Text(l10n(context).deviceOverlay),
      subtitle: Text(l10n(context).browserCrashPermissionHelp),
      trailing: TextButton(
        onPressed: () async {
          await requestOsPermission(Permission.systemAlertWindow);
          await _refresh();
        },
        child: Text(l10n(context).commonGrant),
      ),
    );
  }
}

/// The warning that stands before real screen-off, on the slider and on a
/// schedule entry's own (mirrored in the remote UI): what a dark panel does
/// to Wi-Fi, the camera and the app itself is the manufacturer's call, not
/// the app's (issue #184 and kin), and the Black screensaver avoids the
/// whole regime. True when the person chose to go ahead. Night mode's Turn
/// screen off at night passes [message], its own version of the risk.
Future<bool> confirmScreenOff(BuildContext context, {String? message}) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(screensaverText(context, 'WARNING: Please Read!')),
      content: Text(
        message ??
            screensaverText(
              context,
              'Once the display truly powers off, the tablet\'s own '
              'power management takes over, and many Android models '
              'misbehave in that state: Wi-Fi naps or drops, the '
              'Home Assistant entities go unavailable, the camera '
              'can be revoked, and some models kill background apps '
              'outright. What happens depends on the manufacturer.\n\n'
              'The reliable alternative is the Black screensaver '
              'with this setting left at 0: the panel looks just as '
              'dark, and the app keeps full control.',
            ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(screensaverText(context, 'Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(screensaverText(context, 'Turn screen off anyway')),
        ),
      ],
    ),
  );
  return go == true;
}

const _nightTurnOffWarning =
    'When the display really powers off, the tablet\'s own power management '
    'takes over. Many Android models misbehave in that state: Wi-Fi naps or '
    'drops, Home Assistant entities go unavailable, the camera can be revoked '
    'and some models kill background apps. Some light sensors also stop '
    'reporting with the display off, so the screen may not turn back on by '
    'itself when the room brightens. What happens depends on the '
    'manufacturer.\n\n'
    'The reliable alternative is Use a black screen instead. The panel looks '
    'just as dark and the app keeps full control.';

/// Whether Turn screen off at night is set to really power the panel off,
/// the one way it needs the Device admin grant.
bool _nightPowersOff(AppContainer container) {
  final settings = container.settings;
  return settings.visible(screensaverClockNightTurnOffMinutes) &&
      settings.get(screensaverClockNightTurnOffMinutes) > 0 &&
      !settings.get(screensaverClockNightTurnOffBlack);
}

/// The Clock screensaver's Required system permissions group while Turn
/// screen off at night powers the panel off: the Device admin grant, in the
/// standard permission row shape. Mirrored in the remote UI.
class _NightScreenOffAdminTile extends StatefulWidget {
  const _NightScreenOffAdminTile({required this.container});

  final AppContainer container;

  @override
  State<_NightScreenOffAdminTile> createState() =>
      _NightScreenOffAdminTileState();
}

class _NightScreenOffAdminTileState extends State<_NightScreenOffAdminTile>
    with WidgetsBindingObserver {
  bool? _granted;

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

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The grant is given on Android's own screen, which reports nothing on
    // the way back; returning here is the moment to look again.
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    bool? granted;
    try {
      granted = await BackgroundListening.isScreenOffAvailable();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _granted = granted);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final granted = _granted;
    return SettingsRow(
      leading: Icon(
        granted == true
            ? Icons.check_circle_outline
            : Icons.admin_panel_settings_outlined,
        color: granted == true ? null : theme.colorScheme.error,
      ),
      title: Text(screensaverText(context, 'Device admin')),
      subtitle: Text(
        granted == true
            ? deviceText(context, 'Allows the app to turn the screen off.')
            : screensaverText(
                context,
                'Not granted, so the screen cannot turn off.',
              ),
      ),
      trailing: granted != false
          ? null
          : TextButton(
              onPressed: () async {
                await widget.container.commands.execute(
                  'requestOsPermissions',
                  {
                    'which': ['deviceAdmin'],
                  },
                );
                await _refresh();
              },
              child: Text(screensaverText(context, 'Enable')),
            ),
    );
  }
}

/// The device-admin grant, surfaced right under "Turn screen off after"
/// (mirrored in the remote UI): the timer fails quietly without the grant,
/// so this row is what says why nothing turned off. Same shape as the
/// Permissions Manager's Device admin row; hidden entirely while the grant
/// is held.
class _ScreenOffAdminRow extends StatefulWidget {
  const _ScreenOffAdminRow({super.key, required this.container});

  final AppContainer container;

  @override
  State<_ScreenOffAdminRow> createState() => _ScreenOffAdminRowState();
}

class _ScreenOffAdminRowState extends State<_ScreenOffAdminRow>
    with WidgetsBindingObserver {
  bool? _granted;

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

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The grant is given on Android's own screen, which reports nothing on
    // the way back; returning here is the moment to look again.
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    final granted = await BackgroundListening.isScreenOffAvailable();
    if (!mounted) return;
    setState(() => _granted = granted);
  }

  @override
  Widget build(BuildContext context) {
    if (_granted != false ||
        widget.container.settings.get(screensaverScreenOffBlack)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return SettingsRow(
      leading: Icon(
        Icons.admin_panel_settings_outlined,
        color: theme.colorScheme.error,
      ),
      title: Text(screensaverText(context, 'Device admin')),
      subtitle: Text(
        screensaverText(context, 'Not granted, so the screen cannot turn off.'),
      ),
      trailing: TextButton(
        onPressed: () async {
          await widget.container.commands.execute('requestOsPermissions', {
            'which': ['deviceAdmin'],
          });
          await _refresh();
        },
        child: Text(screensaverText(context, 'Enable')),
      ),
    );
  }
}

/// The screensaver schedule editor (mirrored in the remote UI): one row per
/// entry, summarizing its time, mode and overrides, plus an add button.
/// Each entry applies from its time until the next one's, and its settings
/// live in a dialog — the row itself would need six controls otherwise,
/// which fits neither a phone nor the remote admin's row.
class _ScheduleEditor extends StatefulWidget {
  const _ScheduleEditor({required this.container, required this.onChanged});

  final AppContainer container;
  final VoidCallback onChanged;

  @override
  State<_ScheduleEditor> createState() => _ScheduleEditorState();
}

class _ScheduleEditorState extends State<_ScheduleEditor> {
  List<Map<String, Object?>> _entries() {
    try {
      final decoded = jsonDecode(
        widget.container.settings.get(screensaverSchedule),
      );
      if (decoded is! List) return [];
      return [
        for (final e in decoded)
          if (e is Map) e.cast<String, Object?>(),
      ];
    } catch (_) {
      return [];
    }
  }

  int _minutes(String at) {
    final parts = at.split(':');
    return (int.tryParse(parts[0]) ?? 0) * 60 +
        (int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0);
  }

  Future<void> _save(List<Map<String, Object?>> entries) async {
    entries.sort(
      (a, b) => _minutes('${a['at']}').compareTo(_minutes('${b['at']}')),
    );
    await widget.container.settings.setFromJson(
      screensaverSchedule.key,
      jsonEncode(entries),
    );
    if (mounted) setState(() {});
    widget.onChanged();
  }

  Future<String?> _pickTime(String current) => showKsTimePicker(
    context,
    title: screensaverText(context, 'Time'),
    initial: current,
  );

  String _modeLabel(String mode) => screensaverMode.localizedOption(
    context,
    mode,
    widget.container.settings.optionLabel(screensaverMode, mode) ??
        (mode.isEmpty ? mode : mode[0].toUpperCase() + mode.substring(1)),
  );

  String _immichAlbumLabel(BuildContext context, List<ImmichNamed>? albums) {
    if (albums == null) return screensaverText(context, 'Default');
    if (albums.isEmpty) return screensaverText(context, 'All media');
    return [
      for (final a in albums) a.name.isEmpty ? a.id : a.name,
    ].join(', ');
  }

  /// The row's second line: the mode, then only the overrides actually set,
  /// so a plain entry reads as one word instead of a row of "default"s.
  String _summary(Map<String, Object?> entry) {
    final parts = <String>[_modeLabel('${entry['mode']}')];
    if (entry['mode'] == 'immich' && entry['immich_album'] is List) {
      parts.add(
        _immichAlbumLabel(
          context,
          decodeImmichNamedList(entry['immich_album'] as List),
        ),
      );
    }
    final brightness = entry['brightness'];
    if (brightness is num) {
      parts.add(
        l10n(
          context,
        ).screensaverBrightnessPercent('${brightnessPercent(brightness)}'),
      );
    }
    if (entry['motion'] is bool) {
      parts.add(
        entry['motion'] == true
            ? l10n(context).screensaverSummaryMotionOn
            : l10n(context).screensaverSummaryMotionOff,
      );
    }
    if (entry['face'] is bool) {
      parts.add(
        entry['face'] == true
            ? l10n(context).screensaverSummaryFaceOn
            : l10n(context).screensaverSummaryFaceOff,
      );
    }
    if (entry['proximity'] is bool) {
      parts.add(
        entry['proximity'] == true
            ? l10n(context).screensaverSummaryProximityOn
            : l10n(context).screensaverSummaryProximityOff,
      );
    }
    if (entry['person'] is bool) {
      parts.add(
        entry['person'] == true
            ? l10n(context).screensaverSummaryPersonOn
            : l10n(context).screensaverSummaryPersonOff,
      );
    }
    if (entry['widgets'] is bool) {
      parts.add(
        entry['widgets'] == true
            ? l10n(context).screensaverSummaryWidgetsOn
            : l10n(context).screensaverSummaryWidgetsOff,
      );
    }
    if (entry['glance'] is bool) {
      parts.add(
        entry['glance'] == true
            ? l10n(context).screensaverSummaryGlanceOn
            : l10n(context).screensaverSummaryGlanceOff,
      );
    }
    if (entry['now_playing'] is bool) {
      parts.add(
        entry['now_playing'] == true
            ? l10n(context).screensaverSummaryNowPlayingOn
            : l10n(context).screensaverSummaryNowPlayingOff,
      );
    }
    final screenOff = entry['screen_off'];
    if (screenOff is num) {
      parts.add(
        screenOff <= 0
            ? screensaverText(context, 'Screen off never')
            : l10n(context).screensaverScreenOffAfter('${screenOff.round()}'),
      );
    }
    return parts.join(' · ');
  }

  /// One entry's settings, as a dialog. [index] null adds a new time;
  /// otherwise it is the position in the stored (time-sorted) list, which is
  /// how an edit finds the entry it replaces — [_entries] decodes fresh maps
  /// on every call, so the row's own map is never the one to remove.
  Future<void> _edit(BuildContext context, int? index) async {
    final existing = index == null ? null : _entries()[index];
    final s = widget.container.settings;
    final entry = <String, Object?>{
      'at': existing?['at'] ?? '19:00',
      'mode': existing?['mode'] ?? s.get(screensaverMode),
      // Optional (issue #411): absent follows the Screensaver brightness
      // switch outside the schedule, so an entry can leave the panel to
      // adaptive brightness like the main screensaver does.
      if (existing?['brightness'] is num)
        'brightness': (existing!['brightness'] as num).toDouble(),
      if (existing?['motion'] is bool) 'motion': existing!['motion'],
      if (existing?['face'] is bool) 'face': existing!['face'],
      if (existing?['proximity'] is bool) 'proximity': existing!['proximity'],
      if (existing?['person'] is bool) 'person': existing!['person'],
      if (existing?['widgets'] is bool) 'widgets': existing!['widgets'],
      if (existing?['glance'] is bool) 'glance': existing!['glance'],
      if (existing?['now_playing'] is bool)
        'now_playing': existing!['now_playing'],
      // Optional the same way (issue #437): absent follows the Turn screen
      // off after slider outside the schedule, present it is this entry's
      // own countdown, 0 keeping the panel on through its hours.
      if (existing?['screen_off'] is num)
        'screen_off': (existing!['screen_off'] as num).clamp(0, 60).toInt(),
    };
    List<ImmichNamed>? immichAlbums = existing?['immich_album'] is List
        ? decodeImmichNamedList(existing!['immich_album'] as List)
        : null;
    final immichValidated = s.get(screensaverImmichValidated);
    // The value a screen-off slider drag started from, for the warning.
    var screenOffBefore = 0;
    final cameraOn = widget.container.deviceCamera.effectiveEnabled;
    // The proximity override is offered wherever the sensor is not known
    // to be missing (never disabled on a guess, like the switch), and the
    // person override only where the Person Detection page exists at all
    // (a Portal's sensor, hidden everywhere else).
    final proximity = widget.container.proximity;
    final noProximity = proximity.proximityKnownUnsupported;
    final personShown = !deviceHiddenKeys.contains(
      screensaverDismissOnPerson.key,
    );

    final submitted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          // The three overrides share one shape: Default follows the
          // matching setting outside the schedule, On and Off decide it for
          // this entry's hours.
          Widget override(
            String title,
            String key, {
            bool enabled = true,
            String? helper,
          }) => LabeledField(
            label: title,
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: switch (entry[key]) {
                true => 'on',
                false => 'off',
                _ => 'default',
              },
              decoration: InputDecoration(
                helperText: helper,
                helperMaxLines: 3,
              ),
              items: [
                DropdownMenuItem(
                  value: 'default',
                  child: Text(screensaverText(context, 'Default')),
                ),
                DropdownMenuItem(
                  value: 'on',
                  child: Text(screensaverText(context, 'On')),
                ),
                DropdownMenuItem(
                  value: 'off',
                  child: Text(screensaverText(context, 'Off')),
                ),
              ],
              onChanged: !enabled
                  ? null
                  : (choice) => setDialogState(() {
                      if (choice == null || choice == 'default') {
                        entry.remove(key);
                      } else {
                        entry[key] = choice == 'on';
                      }
                    }),
            ),
          );
          final level = (entry['brightness'] as num?)?.toDouble();
          final screenOff = (entry['screen_off'] as num?)?.toInt();
          return AlertDialog(
            title: Text(
              existing == null
                  ? screensaverText(context, 'Add time')
                  : '${entry['at']}',
            ),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    // Inside an editor the time is a labeled field, full
                    // width, opening the same picker as the time rows.
                    LabeledField(
                      label: screensaverText(context, 'Time'),
                      child: TimeBox(
                        value: '${entry['at']}',
                        expand: true,
                        onTap: () async {
                          final at = await _pickTime('${entry['at']}');
                          if (at != null) {
                            setDialogState(() => entry['at'] = at);
                          }
                        },
                      ),
                    ),
                    LabeledField(
                      label: screensaverText(context, 'Screensaver'),
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue:
                            (widget.container.settings
                                    .optionsFor(screensaverMode)
                                    .contains(entry['mode']) ||
                                isPluginScreensaver(entry['mode']))
                            ? entry['mode'] as String
                            : screensaverMode.defaultValue,
                        decoration: InputDecoration(),
                        items: [
                          for (final mode in {
                            ...widget.container.settings.optionsFor(
                              screensaverMode,
                            ),
                            if (isPluginScreensaver(entry['mode']))
                              entry['mode'] as String,
                          })
                            DropdownMenuItem(
                              value: mode,
                              child: Text(_modeLabel(mode)),
                            ),
                        ],
                        onChanged: (mode) => setDialogState(
                          () => entry['mode'] = mode ?? entry['mode'],
                        ),
                      ),
                    ),
                    if (entry['mode'] == 'immich')
                      LabeledField(
                        label: screensaverText(context, 'Albums'),
                        helper: immichValidated
                            ? null
                            : screensaverText(
                                context,
                                'Set up and validate Immich Media first.',
                              ),
                        child: Opacity(
                          opacity: immichValidated ? 1 : 0.5,
                          child: ControlBox(
                            onTap: immichValidated
                                ? () async {
                                    final picked =
                                        await _pickScheduleImmichAlbums(
                                          context,
                                          immichAlbums,
                                        );
                                    if (picked != null) {
                                      setDialogState(
                                        () => immichAlbums = picked.albums,
                                      );
                                    }
                                  }
                                : null,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _immichAlbumLabel(context, immichAlbums),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: immichAlbums == null
                                              ? Theme.of(
                                                  context,
                                                ).colorScheme.onSurfaceVariant
                                              : Theme.of(
                                                  context,
                                                ).colorScheme.onSurface,
                                        ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  Icons.keyboard_arrow_down,
                                  size: 20,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    // The same switch as the main screensaver page: off,
                    // the entry follows the Screensaver brightness setting
                    // outside the schedule (which may itself be off, leaving
                    // the panel to the device or adaptive brightness); on,
                    // the slider below is this entry's own level.
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        screensaverText(context, 'Screensaver brightness'),
                      ),
                      subtitle: Text(
                        level == null
                            ? screensaverText(
                                context,
                                'Follows the Screensaver brightness setting.',
                              )
                            : screensaverText(
                                context,
                                'Applies to every mode except Black.',
                              ),
                      ),
                      value: level != null,
                      onChanged: (on) => setDialogState(() {
                        if (on) {
                          entry['brightness'] = s
                              .get(screensaverBrightnessLevel)
                              .toDouble();
                        } else {
                          entry.remove('brightness');
                        }
                      }),
                    ),
                    if (level != null)
                      Row(
                        children: [
                          Icon(
                            Icons.brightness_6_outlined,
                            size: 18,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                          Expanded(
                            child: Slider(
                              value: brightnessStopFor(level).toDouble(),
                              max: (brightnessStops.length - 1).toDouble(),
                              divisions: brightnessStops.length - 1,
                              onChanged: (v) => setDialogState(
                                () => entry['brightness'] =
                                    brightnessStops[v.round()],
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 44,
                            child: Text(
                              '${brightnessPercent(level)}%',
                              textAlign: TextAlign.end,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    // The same slider as the main screensaver page, behind
                    // a switch: off, the entry follows the Turn screen off
                    // after slider outside the schedule; on, the slider
                    // below is this entry's own countdown, starting from
                    // that slider's value, 0 keeping the panel on through
                    // its hours even when that slider is set (issue #437).
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        screensaverText(context, 'Turn screen off after'),
                      ),
                      subtitle: Text(
                        screenOff == null
                            ? screensaverText(
                                context,
                                'Follows the Turn screen off after setting.',
                              )
                            : screenOff == 0
                            ? screensaverText(
                                context,
                                'Keeps the screen on during these hours.',
                              )
                            : screensaverText(
                                context,
                                'Powers down the display once the '
                                'screensaver has run this long. Requires '
                                'Device Administrator permission.',
                              ),
                      ),
                      value: screenOff != null,
                      onChanged: (on) => setDialogState(() {
                        if (on) {
                          entry['screen_off'] = s
                              .get(screensaverScreenOffMinutes)
                              .toInt();
                        } else {
                          entry.remove('screen_off');
                        }
                      }),
                    ),
                    if (screenOff != null)
                      Row(
                        children: [
                          Icon(
                            Icons.power_settings_new,
                            size: 18,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                          Expanded(
                            child: Slider(
                              value: screenOff.clamp(0, 120).toDouble(),
                              max: 120,
                              divisions: 120,
                              onChangeStart: (_) => screenOffBefore = screenOff,
                              onChanged: (v) => setDialogState(
                                () => entry['screen_off'] = v.round(),
                              ),
                              // Leaving 0 gets the same warning as the
                              // slider outside the schedule.
                              onChangeEnd: (v) async {
                                if (screenOffBefore > 0 ||
                                    v.round() == 0 ||
                                    widget.container.settings.get(
                                      screensaverScreenOffBlack,
                                    )) {
                                  return;
                                }
                                if (!await confirmScreenOff(context)) {
                                  setDialogState(() => entry['screen_off'] = 0);
                                }
                              },
                            ),
                          ),
                          SizedBox(
                            width: 56,
                            child: Text(
                              screenOff == 0
                                  ? screensaverText(context, 'Never')
                                  : l10n(context).haMinutes('$screenOff'),
                              textAlign: TextAlign.end,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    override(
                      screensaverText(context, 'Dismiss on motion'),
                      'motion',
                      enabled: cameraOn,
                      helper: cameraOn
                          ? null
                          : screensaverText(
                              context,
                              'Requires the camera. Turn it on in the Camera '
                              'settings first.',
                            ),
                    ),
                    // Motion keeps precedence inside an entry too: On here
                    // with motion On above still wakes on motion.
                    override(
                      screensaverText(context, 'Dismiss on face'),
                      'face',
                      enabled: cameraOn,
                      helper: cameraOn
                          ? null
                          : screensaverText(
                              context,
                              'Requires the camera. Turn it on in the Camera '
                              'settings first.',
                            ),
                    ),
                    override(
                      screensaverText(context, 'Dismiss on proximity'),
                      'proximity',
                      enabled: !noProximity,
                      helper: noProximity
                          ? screensaverText(
                              context,
                              proximity.proximityHint ??
                                  'Not available on this device.',
                            )
                          : null,
                    ),
                    if (personShown)
                      override(
                        screensaverText(context, 'Dismiss on person'),
                        'person',
                      ),
                    override(screensaverText(context, 'Widgets'), 'widgets'),
                    override(screensaverText(context, 'At a glance'), 'glance'),
                    override(
                      screensaverText(
                        context,
                        'Show Now Playing next to the screensaver',
                      ),
                      'now_playing',
                      helper: screensaverText(
                        context,
                        'Default follows the global layout. On uses a '
                        'shared layout when Now Playing is enabled. Off '
                        'hides Now Playing during these hours.',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(screensaverText(context, 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                  existing == null
                      ? screensaverText(context, 'Add')
                      : screensaverText(context, 'Save'),
                ),
              ),
            ],
          );
        },
      ),
    );
    if (submitted != true) return;
    if (entry['mode'] == 'immich' && immichAlbums != null) {
      entry['immich_album'] = [for (final a in immichAlbums!) a.toJson()];
    }
    await _save(upsertScheduleEntry(_entries(), entry, index));
  }

  Future<({List<ImmichNamed>? albums})?> _pickScheduleImmichAlbums(
    BuildContext context,
    List<ImmichNamed>? current,
  ) async {
    final result = await widget.container.commands.execute('immichAlbums', {});
    if (!context.mounted) return null;
    if (!result.ok) {
      showToast(
        context,
        title: screensaverText(context, 'Could not list the albums'),
        message: result.error == null
            ? null
            : immichError(context, result.error!),
        kind: ToastKind.error,
      );
      return null;
    }
    final items = (result.data as List).cast<Map>();
    final options = [
      for (final item in items)
        ImmichNamed(id: '${item['id']}', name: '${item['name']}'),
    ];
    final details = {
      for (final item in items)
        if (item['count'] != null)
          '${item['id']}': l10n(
            context,
          ).screensaverMediaItems('${item['count']}'),
    };
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    var follow = current == null;
    final selected = {
      if (current != null)
        for (final n in current) n.id,
    };
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(screensaverText(context, 'Albums')),
          content: SizedBox(
            width: 420,
            child: EdgeFade(
              child: ListView(
                shrinkWrap: true,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: follow,
                    title: Text(
                      screensaverText(context, 'Follow Immich Media setting'),
                    ),
                    subtitle: Text(
                      screensaverText(
                        context,
                        'Use the media source chosen in Immich Media. Turn '
                        'this off to pick albums for these hours or leave all '
                        'unchecked for all media.',
                      ),
                    ),
                    onChanged: (on) => setState(() => follow = on),
                  ),
                  const Divider(),
                  if (options.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        screensaverText(
                          context,
                          'No albums yet. Create one in Immich first.',
                        ),
                        style: TextStyle(color: muted),
                      ),
                    )
                  else
                    for (final option in options)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: !follow && selected.contains(option.id),
                        title: Text(option.name),
                        subtitle: details[option.id] != null
                            ? Text(details[option.id]!)
                            : null,
                        onChanged: follow
                            ? null
                            : (on) => setState(() {
                                if (on == true) {
                                  selected.add(option.id);
                                } else {
                                  selected.remove(option.id);
                                }
                              }),
                      ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(screensaverText(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(screensaverText(context, 'Save')),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return null;
    return (
      albums: follow
          ? null
          : [
              for (final option in options)
                if (selected.contains(option.id)) option,
            ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // An empty list is a row, not a blank card.
        if (entries.isEmpty)
          ListTile(
            leading: Icon(Icons.schedule),
            title: Text(screensaverText(context, 'No times yet')),
            subtitle: Text(screensaverSchedule.localizedDescription(context)),
          ),
        // Indexed, not by identity: every read decodes new maps, so the
        // position in the stored list is what identifies an entry.
        for (var i = 0; i < entries.length; i++)
          ListTile(
            leading: Icon(Icons.schedule),
            title: Text('${entries[i]['at']}'),
            subtitle: Text(_summary(entries[i])),
            trailing: IconButton(
              icon: Icon(Icons.delete_outline),
              tooltip: screensaverText(context, 'Remove time'),
              onPressed: () => _save([...entries]..removeAt(i)),
            ),
            onTap: () => _edit(context, i),
          ),
        // The add row is the last row of the card, the whole row the
        // button, mirrored on the remote.
        ListTile(
          leading: Icon(Icons.add),
          title: Text(screensaverText(context, 'Add time')),
          subtitle: Text(
            screensaverText(context, 'A screensaver from that time on.'),
          ),
          onTap: () => _edit(context, null),
        ),
      ],
    );
  }
}

/// An entity's friendly name from the loaded entity list, the id when the
/// list does not have it.
String _entityName(String id) =>
    PickCatalog.of('entities').value?.find(id)?.name ?? id;

class _WidgetsEditor extends StatefulWidget {
  const _WidgetsEditor({required this.container, required this.onChanged});

  final AppContainer container;
  final VoidCallback onChanged;

  @override
  State<_WidgetsEditor> createState() => _WidgetsEditorState();
}

class _WidgetsEditorState extends State<_WidgetsEditor> {
  List<ScreensaverWidget> _widgets() => decodeScreensaverWidgets(
    widget.container.settings.get(screensaverWidgets),
  );

  Future<void> _save(List<ScreensaverWidget> widgets) async {
    await widget.container.settings.setFromJson(
      screensaverWidgets.key,
      encodeScreensaverWidgets(widgets),
    );
    if (mounted) setState(() {});
    widget.onChanged();
  }

  IconData _icon(String type) => switch (type) {
    'clock' => Icons.access_time,
    'weather' => Icons.cloud_outlined,
    'forecast' => Icons.wb_sunny_outlined,
    'battery' => Icons.battery_full,
    'entity' => Icons.sensors,
    'alarm' => Icons.alarm,
    'calendar' => Icons.calendar_month_outlined,
    _ => Icons.widgets_outlined,
  };

  /// The per-type hint under the dialog's title: where the widget
  /// deliberately stays off, so nobody hunts for a hidden clock.
  String? _modeNote(String type) => switch (type) {
    'clock' => screensaverText(
      context,
      'Hidden in Digital Clock and Camera Streams screensaver modes.',
    ),
    'weather' => screensaverText(
      context,
      'Hidden in the Camera Streams screensaver mode.',
    ),
    'battery' => screensaverText(
      context,
      'Hidden in the Camera Streams screensaver mode.',
    ),
    'forecast' || 'entity' || 'alarm' || 'calendar' => screensaverText(
      context,
      'Hidden in the Camera Streams screensaver mode.',
    ),
    _ => null,
  };

  Future<void> _edit(BuildContext context, ScreensaverWidget? existing) async {
    final others = [
      for (final w in _widgets())
        if (w.position != existing?.position) w,
    ];
    // Only unclaimed corners are offered: one widget per corner.
    final free = [
      for (final corner in cornerOptions)
        if (!others.any((w) => w.position == corner)) corner,
    ];
    var position = existing?.position ?? free.first;
    var type = existing?.type ?? screensaverWidgetTypes.first;
    // Defaults first, so entries saved before a type grew a key still edit
    // cleanly.
    var config = <String, Object?>{
      ...screensaverWidgetDefaults(type),
      ...?existing?.config,
    };
    // The weather location override, or the entity widget's custom name;
    // a controller so edits survive the dialog's rebuilds.
    final labelCtrl = TextEditingController(text: '${config['label'] ?? ''}');
    // The entity widget's visible states (issue #1066).
    final statesCtrl = TextEditingController(
      text: '${config['show_states'] ?? ''}',
    );

    final route = DialogRoute<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final note = _modeNote(type);
          final colorParts = '${config['color'] ?? ''}'
              .split(',')
              .map((p) => int.tryParse(p.trim()))
              .toList();
          final swatch =
              (colorParts.length == 3 && colorParts.every((p) => p != null))
              ? Color.fromARGB(
                  255,
                  colorParts[0]!,
                  colorParts[1]!,
                  colorParts[2]!,
                )
              : const Color(0xFFFAFAFA);
          // Both types carry a color; the toggle rows are per type.
          Widget colorRow() => ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(screensaverText(context, 'Color')),
            trailing: GestureDetector(
              onTap: () async {
                final picked = await pickColor(
                  context,
                  initial: '${config['color'] ?? ''}',
                  title: screensaverText(context, 'Color'),
                );
                if (picked != null) {
                  setDialogState(() => config['color'] = picked);
                }
              },
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: swatch,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
              ),
            ),
          );
          Widget toggle(String title, String key) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(title),
            value: config[key] == true,
            onChanged: (v) => setDialogState(() => config[key] = v),
          );
          // Every type carries its own scale, a percent offset from the
          // size the Global widget scaling slider gives it: -50 halves
          // this widget, 50 grows it half again, 0 leaves it as is.
          final scalePercent =
              ((screensaverWidgetScaleFactor(config) - 1) * 100).round();
          Widget scaleRow() => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(screensaverText(context, 'Scale')),
                subtitle: Text(
                  screensaverText(
                    context,
                    'Scale this widget size to better fit your screen.',
                  ),
                ),
                trailing: Text(
                  scalePercent > 0 ? '+$scalePercent%' : '$scalePercent%',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Slider(
                value: scalePercent.toDouble(),
                min: screensaverWidgetScaleMin.toDouble(),
                max: screensaverWidgetScaleMax.toDouble(),
                divisions:
                    (screensaverWidgetScaleMax - screensaverWidgetScaleMin) ~/
                    5,
                onChanged: (v) =>
                    setDialogState(() => config['scale'] = v.round()),
              ),
            ],
          );
          // Every type also picks its typeface and weight: Default follows
          // the Global font family and Global font weight rows outside.
          Widget fontRow() => LabeledField(
            label: screensaverText(context, 'Font family'),
            child: DropdownButtonFormField<String>(
              initialValue:
                  screensaverWidgetFontOptions.contains(config['font'])
                  ? '${config['font']}'
                  : screensaverWidgetFontDefault,
              decoration: const InputDecoration(),
              items: [
                for (final f in screensaverWidgetFontOptions)
                  DropdownMenuItem(
                    value: f,
                    child: Text(
                      f == screensaverWidgetFontDefault
                          ? screensaverText(context, 'Default')
                          : screensaverText(context, fontFamilyLabels[f] ?? f),
                    ),
                  ),
              ],
              onChanged: (value) => setDialogState(
                () => config['font'] = value ?? screensaverWidgetFontDefault,
              ),
            ),
          );
          Widget fontWeightRow() => LabeledField(
            label: screensaverText(context, 'Font weight'),
            child: DropdownButtonFormField<String>(
              initialValue:
                  screensaverWidgetFontWeightOptions.contains(
                    config['font_weight'],
                  )
                  ? '${config['font_weight']}'
                  : screensaverWidgetFontDefault,
              decoration: const InputDecoration(),
              items: [
                for (final w in screensaverWidgetFontWeightOptions)
                  DropdownMenuItem(
                    value: w,
                    child: Text(
                      screensaverWidgetFontWeight.localizedOption(
                        context,
                        w,
                        fontWeightLabels[w] ?? w,
                      ),
                    ),
                  ),
              ],
              onChanged: (value) => setDialogState(
                () => config['font_weight'] =
                    value ?? screensaverWidgetFontDefault,
              ),
            ),
          );
          // The weather and entity widgets both read one entity, cached
          // with its friendly name under the same keys.
          final weatherEntity = '${config['entity'] ?? ''}';
          final weatherName = '${config['name'] ?? ''}';
          return AlertDialog(
            // The widget's own name: the dialog reads as that widget's
            // settings, not as a generic form.
            title: Text(
              screensaverText(context, describeScreensaverWidgetType(type)),
            ),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    if (note != null)
                      Text(
                        note,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    LabeledField(
                      label: screensaverText(context, 'Corner'),
                      child: DropdownButtonFormField<String>(
                        initialValue: position,
                        decoration: const InputDecoration(),
                        items: [
                          for (final corner in free)
                            DropdownMenuItem(
                              value: corner,
                              child: Text(
                                screensaverText(
                                  context,
                                  cornerLabels[corner] ?? corner,
                                ),
                              ),
                            ),
                        ],
                        onChanged: (value) =>
                            setDialogState(() => position = value ?? position),
                      ),
                    ),
                    LabeledField(
                      label: screensaverText(context, 'Widget'),
                      child: DropdownButtonFormField<String>(
                        initialValue: type,
                        decoration: const InputDecoration(),
                        items: [
                          for (final t in screensaverWidgetTypes)
                            DropdownMenuItem(
                              value: t,
                              child: Text(
                                screensaverText(
                                  context,
                                  describeScreensaverWidgetType(t),
                                ),
                              ),
                            ),
                        ],
                        onChanged: (value) => setDialogState(() {
                          if (value == null || value == type) return;
                          type = value;
                          // A different widget, different settings: start it
                          // from its own defaults.
                          config = {...screensaverWidgetDefaults(type)};
                          labelCtrl.text = '${config['label'] ?? ''}';
                          statesCtrl.text = '';
                        }),
                      ),
                    ),
                    if (type == 'clock') ...[
                      colorRow(),
                      scaleRow(),
                      fontRow(),
                      fontWeightRow(),
                      toggle(screensaverText(context, '24-hour clock'), 'h24'),
                      // On unless switched off: entries saved before the
                      // switch existed carry no key.
                      if (config['h24'] != true)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(screensaverText(context, 'Show AM/PM')),
                          value: config['ampm'] != false,
                          onChanged: (v) =>
                              setDialogState(() => config['ampm'] = v),
                        ),
                      toggle(screensaverText(context, 'Show date'), 'date'),
                    ],
                    if (type == 'weather') ...[
                      // The entity everything is read from; the friendly
                      // name is cached in the config so both editors can
                      // show it without a Home Assistant round trip.
                      LabeledField(
                        label: screensaverText(context, 'Weather entity'),
                        child: PickFieldBox(
                          spec: entitySpec(
                            context,
                            widget.container.commands,
                            domains: const ['weather'],
                          ),
                          value: weatherEntity,
                          onTap: () async {
                            final picked = await showEntityPicker(
                              context,
                              widget.container,
                              title: screensaverText(context, 'Weather entity'),
                              selected: weatherEntity,
                              domains: const ['weather'],
                            );
                            final id = picked?.id;
                            if (id == null) return;
                            setDialogState(() {
                              config['entity'] = id;
                              config['name'] = _entityName(id);
                            });
                          },
                        ),
                      ),
                      // Weather entities carry no city attribute, so the
                      // place shown over the temperature is named by hand.
                      LabeledField(
                        label: screensaverText(context, 'Location name'),
                        child: TextField(
                          controller: labelCtrl,
                          decoration: InputDecoration(
                            helperText: screensaverText(
                              context,
                              'Leave empty to hide the location line.',
                            ),
                          ),
                          onChanged: (v) => config['label'] = v.trim(),
                        ),
                      ),
                      colorRow(),
                      scaleRow(),
                      fontRow(),
                      fontWeightRow(),
                      // The temperature always shows; each other line also
                      // needs the entity to carry the reading. Feels like
                      // rides the temperature line, so it sits where the
                      // temperature does, between Location and Forecast.
                      toggle(screensaverText(context, 'Location'), 'location'),
                      toggle(
                        screensaverText(context, 'Feels like'),
                        'feels_like',
                      ),
                      toggle(
                        screensaverText(context, 'Feels like only'),
                        'feels_like_only',
                      ),
                      toggle(screensaverText(context, 'Forecast'), 'forecast'),
                      toggle(
                        screensaverText(context, 'High and low'),
                        'high_low',
                      ),
                      toggle(screensaverText(context, 'Humidity'), 'humidity'),
                      toggle(screensaverText(context, 'Wind speed'), 'wind'),
                      toggle(
                        screensaverText(context, 'Visibility'),
                        'visibility',
                      ),
                      // On unless switched off, like the forecast widget's.
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(screensaverText(context, 'Colored icons')),
                        value: config['colored_icons'] != false,
                        onChanged: (v) =>
                            setDialogState(() => config['colored_icons'] = v),
                      ),
                    ],
                    if (type == 'forecast') ...[
                      // The Weather widget's entity keys and picker.
                      LabeledField(
                        label: screensaverText(context, 'Weather entity'),
                        child: PickFieldBox(
                          spec: entitySpec(
                            context,
                            widget.container.commands,
                            domains: const ['weather'],
                          ),
                          value: weatherEntity,
                          onTap: () async {
                            final picked = await showEntityPicker(
                              context,
                              widget.container,
                              title: screensaverText(context, 'Weather entity'),
                              selected: weatherEntity,
                              domains: const ['weather'],
                            );
                            final id = picked?.id;
                            if (id == null) return;
                            setDialogState(() {
                              config['entity'] = id;
                              config['name'] = _entityName(id);
                            });
                          },
                        ),
                      ),
                      colorRow(),
                      scaleRow(),
                      fontRow(),
                      fontWeightRow(),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(screensaverText(context, 'Days shown')),
                        trailing: DropdownButton<int>(
                          value: switch ((config['days'] as num?)?.toInt()) {
                            final d? when forecastDayOptions.contains(d) => d,
                            _ => 5,
                          },
                          items: [
                            for (final d in forecastDayOptions)
                              DropdownMenuItem(value: d, child: Text('$d')),
                          ],
                          onChanged: (d) =>
                              setDialogState(() => config['days'] = d ?? 5),
                        ),
                      ),
                      // On unless switched off, like Show AM/PM.
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(screensaverText(context, 'Include today')),
                        value: config['today'] != false,
                        onChanged: (v) =>
                            setDialogState(() => config['today'] = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(screensaverText(context, 'Colored icons')),
                        value: config['colored_icons'] != false,
                        onChanged: (v) =>
                            setDialogState(() => config['colored_icons'] = v),
                      ),
                    ],
                    if (type == 'calendar') ...[
                      colorRow(),
                      scaleRow(),
                      fontRow(),
                      fontWeightRow(),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n(context).calendarWidgetEvents),
                        trailing: DropdownButton<int>(
                          value: ((config['count'] as num?)?.toInt() ?? 3)
                              .clamp(1, 5),
                          items: [
                            for (var n = 1; n <= 5; n++)
                              DropdownMenuItem(value: n, child: Text('$n')),
                          ],
                          onChanged: (n) =>
                              setDialogState(() => config['count'] = n ?? 3),
                        ),
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n(context).calendarWidgetDays),
                        trailing: DropdownButton<int>(
                          value: switch ((config['days'] as num?)?.toInt()) {
                            final d? when upNextDayOptions.contains(d) => d,
                            _ => 1,
                          },
                          items: [
                            for (final d in upNextDayOptions)
                              DropdownMenuItem(
                                value: d,
                                child: Text(switch (d) {
                                  1 => l10n(context).calendarToday,
                                  2 => l10n(context).calendarWidgetTomorrow,
                                  _ => l10n(context).calendarWidgetWeek,
                                }),
                              ),
                          ],
                          onChanged: (d) =>
                              setDialogState(() => config['days'] = d ?? 1),
                        ),
                      ),
                      // What it lists. One of the two stays on: switching
                      // the last one off switches the other on.
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n(context).calendarWidgetShowEvents),
                        value:
                            config['events'] != false ||
                            config['todos'] != true,
                        onChanged: (v) => setDialogState(() {
                          config['events'] = v;
                          if (!v) config['todos'] = true;
                        }),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n(context).calendarWidgetShowTodos),
                        subtitle: Text(
                          l10n(context).calendarWidgetShowTodosHint,
                        ),
                        value: config['todos'] == true,
                        onChanged: (v) => setDialogState(() {
                          config['todos'] = v;
                          if (!v) config['events'] = true;
                        }),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n(context).calendarWidgetAllDay),
                        value: config['all_day'] != false,
                        onChanged: (v) =>
                            setDialogState(() => config['all_day'] = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(l10n(context).calendarWidgetDots),
                        value: config['dots'] == true,
                        onChanged: (v) =>
                            setDialogState(() => config['dots'] = v),
                      ),
                    ],
                    if (type == 'battery') ...[
                      colorRow(),
                      scaleRow(),
                      fontRow(),
                      fontWeightRow(),
                      toggle(
                        screensaverText(context, 'Show percentage'),
                        'percent',
                      ),
                      toggle(screensaverText(context, 'Only when low'), 'low'),
                    ],
                    if (type == 'entity') ...[
                      // The entity everything is read from, picked the
                      // way the At a Glance row's are; the friendly name is
                      // cached in the config so both editors can show it
                      // without a round trip.
                      LabeledField(
                        label: screensaverText(context, 'Entity'),
                        child: PickFieldBox(
                          spec: entitySpec(context, widget.container.commands),
                          value: weatherEntity,
                          onTap: () async {
                            final picked = await showEntityPicker(
                              context,
                              widget.container,
                              title: screensaverText(context, 'Entity'),
                              selected: weatherEntity,
                            );
                            final id = picked?.id;
                            if (id == null) return;
                            setDialogState(() {
                              // Another entity has other attributes: back
                              // to its state.
                              if (id != config['entity']) {
                                config['attribute'] = '';
                              }
                              config['entity'] = id;
                              config['name'] = _entityName(id);
                            });
                          },
                        ),
                      ),
                      LabeledField(
                        label: screensaverText(context, 'Name'),
                        child: TextField(
                          controller: labelCtrl,
                          decoration: InputDecoration(
                            hintText: weatherName.isNotEmpty
                                ? weatherName
                                : null,
                            helperText: screensaverText(
                              context,
                              'Leave empty to use the Home Assistant name.',
                            ),
                          ),
                          onChanged: (v) => config['label'] = v.trim(),
                        ),
                      ),
                      // An image entity shows its picture, which has no value
                      // to pick, to compare with or to put an icon beside.
                      if (!entityWidgetShowsPicture(weatherEntity)) ...[
                        LabeledField(
                          label: screensaverText(context, 'Displayed value'),
                          child: ChoiceBox(
                            text: '${config['attribute'] ?? ''}'.isEmpty
                                ? screensaverText(context, 'State')
                                : '${config['attribute']}',
                            onTap: weatherEntity.isEmpty
                                ? null
                                : () async {
                                    final picked = await showEntityValuePicker(
                                      context,
                                      widget.container,
                                      entityId: weatherEntity,
                                      current: '${config['attribute'] ?? ''}',
                                    );
                                    if (picked != null) {
                                      setDialogState(
                                        () => config['attribute'] = picked,
                                      );
                                    }
                                  },
                          ),
                        ),
                        // Compared with the displayed value above, so the
                        // list follows whatever that shows.
                        LabeledField(
                          label: screensaverText(context, 'Visible states'),
                          child: TextField(
                            controller: statesCtrl,
                            decoration: InputDecoration(
                              helperText: screensaverText(
                                context,
                                'Show the widget only when its value is one of these, separated by commas. Prefix a value with ! to hide it instead. Leave empty to always show it.',
                              ),
                              helperMaxLines: 4,
                            ),
                            onChanged: (v) => config['show_states'] = v.trim(),
                          ),
                        ),
                      ],
                      colorRow(),
                      scaleRow(),
                      fontRow(),
                      fontWeightRow(),
                      toggle(
                        screensaverText(context, 'Show name'),
                        'show_name',
                      ),
                      if (!entityWidgetShowsPicture(weatherEntity))
                        toggle(
                          screensaverText(context, 'Show icon'),
                          'show_icon',
                        ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(screensaverText(context, 'Cancel')),
              ),
              FilledButton(
                // A weather, forecast or entity widget without its
                // entity has nothing to show.
                onPressed:
                    (type == 'weather' ||
                            type == 'forecast' ||
                            type == 'entity') &&
                        weatherEntity.isEmpty
                    ? null
                    : () => Navigator.pop(context, true),
                child: Text(
                  existing == null
                      ? screensaverText(context, 'Add')
                      : screensaverText(context, 'Save'),
                ),
              ),
            ],
          );
        },
      ),
    );
    final submitted = await Navigator.of(context).push(route);
    await route.completed;
    labelCtrl.dispose();
    statesCtrl.dispose();
    if (submitted != true) return;
    await _save([
      // The corner dropdown only offers free corners, but drop any claimant
      // anyway so a stale dialog cannot double-book one.
      for (final w in others)
        if (w.position != position) w,
      ScreensaverWidget(
        position: position,
        type: type,
        config: config,
        enabled: existing?.enabled ?? true,
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final widgets = _widgets();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widgets.isEmpty)
          ListTile(
            title: Text(screensaverText(context, 'No widgets yet')),
            subtitle: Text(screensaverWidgets.localizedDescription(context)),
          ),
        for (final w in widgets)
          ListTile(
            leading: Icon(_icon(w.type)),
            title: Text(
              screensaverText(context, describeScreensaverWidgetType(w.type)),
            ),
            subtitle: Text(
              screensaverText(context, cornerLabels[w.position] ?? w.position),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: screensaverText(context, 'Show this widget'),
                  child: Switch(
                    value: w.enabled,
                    onChanged: (on) => _save([
                      for (final x in widgets)
                        x.position == w.position
                            ? ScreensaverWidget(
                                position: x.position,
                                type: x.type,
                                config: x.config,
                                enabled: on,
                              )
                            : x,
                    ]),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: screensaverText(context, 'Remove widget'),
                  onPressed: () => _save(
                    [...widgets]..removeWhere((x) => x.position == w.position),
                  ),
                ),
              ],
            ),
            onTap: () => _edit(context, w),
          ),
        // The add row is the last row of the card, the whole row the
        // button, mirrored on the remote. Every corner taken means nothing
        // left to add: the row stays, disabled, rather than disappearing.
        ListTile(
          leading: const Icon(Icons.add),
          title: Text(screensaverText(context, 'Add widget')),
          subtitle: Text(
            screensaverText(
              context,
              'A small clock, the weather, the battery or an entity in a corner.',
            ),
          ),
          enabled: widgets.length < cornerOptions.length,
          onTap: () => _edit(context, null),
        ),
      ],
    );
  }
}

/// A muted explanatory line inside a settings card, for context that is
/// not a control (where the motion camera picker used to be).
/// Wording for the Dim screensaver warning, shared with the remote admin
/// (which carries its own copy in the HTML).
const _dimModeNote =
    'WARNING: Dim keeps the dashboard visible, so the "Pause dashboard '
    'during screensaver" optimization will not be applied and the dashboard '
    'keeps using CPU, GPU and battery.';

/// Under "Dismiss on face" while Dismiss on motion is on (issue #304).
/// Shared wording with the remote admin, which carries its own copy.
const _faceMotionNote =
    'Dismiss on motion is on and takes precedence, so face detection stays '
    'idle until it is turned off.';

/// Under the proximity sensor's name row. Shared wording with the remote
/// admin, which carries its own copy.
const _proximitySensorNote =
    'What the device reports as the proximity sensor. A sensor made for '
    'calls named "palm" or "touch" will not work.';

/// Under each brightness slider while adaptive brightness is on, and the
/// disabled switch's reason on a device without the sensor. Shared wording
/// with the remote admin, which carries its own copy.
const _adaptiveNote =
    'Level in a bright room. Adaptive brightness dims it from there.';
const _adaptiveOwnsNote = 'Adaptive brightness is on.';
const _noLightSensorNote = 'No ambient light sensor on this device.';
const _ambientLightNote = 'What the ambient light sensor reads right now.';

const _roomNoiseNote = 'What the microphone reads while this device is silent.';
const _roomNoiseHoldsNote =
    'The reading holds while this device plays. Changes in the room during '
    'playback are not used.';
const _roomNoiseNoReadingNote =
    'If there is no reading, turn on adaptive volume or wake word detection '
    'and check that the microphone is not muted.';

/// The room's noise level as adaptive volume follows it (issue #1450),
/// live, with the rule that makes it trustworthy under it: the room is
/// only measured while the kiosk is silent. With no reading a second note
/// says what one needs: the microphone opens for it while adaptive volume
/// or wake word detection is on, and not while the satellite is muted.
class _RoomNoiseRows extends StatefulWidget {
  const _RoomNoiseRows({required this.container});

  final AppContainer container;

  @override
  State<_RoomNoiseRows> createState() => _RoomNoiseRowsState();
}

class _RoomNoiseRowsState extends State<_RoomNoiseRows> {
  StreamSubscription<AdaptiveVolumeChanged>? _sub;
  double? _noise;

  @override
  void initState() {
    super.initState();
    _noise = widget.container.adaptiveVolume.noise;
    _sub = widget.container.bus.on<AdaptiveVolumeChanged>().listen((e) {
      if (mounted && e.noise != _noise) setState(() => _noise = e.noise);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final noise = _noise;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRow(
          title: Text(screenAudioText(context, 'Room noise')),
          subtitle: Text(screenAudioText(context, _roomNoiseNote)),
          trailing: Text(
            noise == null
                ? screenAudioText(context, 'No reading yet')
                : l10n(context).screenAudioDbfs('${noise.round()}'),
          ),
        ),
        HintRow(screenAudioText(context, _roomNoiseHoldsNote)),
        if (noise == null)
          HintRow(screenAudioText(context, _roomNoiseNoReadingNote)),
      ],
    );
  }
}

const _assistantTestHint =
    'Plays a Voice Satellite announcement at the Assistant volume. Needs '
    'Voice Satellite set up in Home Assistant.';
const _mediaTestHint =
    'Plays an ESPHome announcement at the Media volume. Needs Announcements '
    'turned on under ESPHome.';
const _volumeTestMessage = 'This is how loud an announcement plays right now.';

/// Two buttons under the volume curve that play an announcement at the
/// level the room picks now: one through Voice Satellite at the Assistant
/// volume, one through the ESPHome announce action at the Media volume.
/// Each waits for its feature to be set up. Settings stay on screen, so
/// the curve can be changed and tried again. Mirrored on the remote
/// (settings.js, updateVolumeTestRows).
class _VolumeTestRows extends StatefulWidget {
  const _VolumeTestRows({required this.container});

  final AppContainer container;

  @override
  State<_VolumeTestRows> createState() => _VolumeTestRowsState();
}

class _VolumeTestRowsState extends State<_VolumeTestRows> {
  static final _keys = {
    voiceEnabled.key,
    esphomeEnabled.key,
    announcementsEnabled.key,
  };

  StreamSubscription<SettingChanged>? _sub;

  /// The row playing now, 'assistant' or 'media'.
  String? _playing;

  /// The row whose last test failed, shown for a moment.
  String? _failed;
  Timer? _failedTimer;

  @override
  void initState() {
    super.initState();
    _sub = widget.container.bus.on<SettingChanged>().listen((e) {
      if (mounted && _keys.contains(e.key)) setState(() {});
    });
    widget.container.voice.homeAssistant.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _sub?.cancel();
    _failedTimer?.cancel();
    widget.container.voice.homeAssistant.removeListener(_changed);
    super.dispose();
  }

  bool get _mediaReady {
    final settings = widget.container.settings;
    return settings.get(esphomeEnabled) && settings.get(announcementsEnabled);
  }

  Future<void> _test(String which) async {
    final message = screenAudioText(context, _volumeTestMessage);
    setState(() {
      _playing = which;
      _failed = null;
    });
    final r = which == 'assistant'
        ? await widget.container.commands.execute('voiceTestAnnouncement', {
            'message': message,
          })
        : await widget.container.commands.execute('announce', {
            'message': message,
            'audio_only': true,
          });
    if (!mounted) return;
    setState(() {
      _playing = null;
      if (!r.ok) _failed = which;
    });
    if (!r.ok) {
      _failedTimer?.cancel();
      _failedTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _failed = null);
      });
    }
  }

  Widget _button(String which, bool ready) {
    final label = _failed == which
        ? 'Failed'
        : _playing == which
        ? 'Playing'
        : 'Test';
    return FilledButton.tonal(
      onPressed: ready && _playing == null ? () => _test(which) : null,
      child: Text(screenAudioText(context, label)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsRow(
          title: Text(screenAudioText(context, 'Test Assistant volume')),
          subtitle: Text(screenAudioText(context, _assistantTestHint)),
          trailing: _button('assistant', widget.container.voice.canAnnounce),
        ),
        SettingsRow(
          title: Text(screenAudioText(context, 'Test Media volume')),
          subtitle: Text(screenAudioText(context, _mediaTestHint)),
          trailing: _button('media', _mediaReady),
        ),
      ],
    );
  }
}

/// The ambient light sensor's reading, live off the sensor stream.
class _AmbientLightRow extends StatefulWidget {
  const _AmbientLightRow({required this.container});

  final AppContainer container;

  @override
  State<_AmbientLightRow> createState() => _AmbientLightRowState();
}

class _AmbientLightRowState extends State<_AmbientLightRow> {
  StreamSubscription<LightLevelChanged>? _sub;
  double? _lux;
  bool _live = false;

  @override
  void initState() {
    super.initState();
    _lux = widget.container.device.lightLux;
    _live = widget.container.device.lightLive;
    _sub = widget.container.bus.on<LightLevelChanged>().listen((e) {
      if (mounted) {
        setState(() {
          _lux = e.lux;
          _live = true;
        });
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lux = _lux;
    return SettingsRow(
      title: Text(screenAudioText(context, 'Ambient light')),
      subtitle: Text(screenAudioText(context, _ambientLightNote)),
      trailing: Text(
        lux == null
            ? screenAudioText(context, 'No reading yet')
            : (_live
                  ? l10n(context).screenAudioLux
                  : l10n(context).screenAudioLuxLast)(
                '${lux == lux.roundToDouble() ? lux.toInt() : lux.toStringAsFixed(1)}',
              ),
      ),
    );
  }
}

/// Adaptive brightness's Home Assistant light sensor (issue #911): the
/// entity picked, with its reading live beside it, the way the Ambient
/// light row shows the device sensor's. Tapping it opens the entity
/// search. Mirrored on the remote (rows.js).
class _LightEntityRow extends StatefulWidget {
  const _LightEntityRow({
    required this.container,
    required this.def,
    required this.onChanged,
  });

  final AppContainer container;
  final SettingDef<Object> def;
  final VoidCallback onChanged;

  @override
  State<_LightEntityRow> createState() => _LightEntityRowState();
}

class _LightEntityRowState extends State<_LightEntityRow> {
  StreamSubscription<AdaptiveLightChanged>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.container.bus.on<AdaptiveLightChanged>().listen((_) {
      if (mounted) setState(() {});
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
    final def = widget.def;
    final entity = c.settings.get(adaptiveLightEntity);
    final light = c.adaptiveLight;
    final lux = light.source == 'entity' ? light.lux : null;
    final reading = lux == null
        ? screenAudioText(context, 'No reading yet')
        : (light.live
              ? l10n(context).screenAudioLux
              : l10n(context).screenAudioLuxLast)(
            '${lux == lux.roundToDouble() ? lux.toInt() : lux.toStringAsFixed(1)}',
          );
    // The field opens the entity picker on light level sensors; the line
    // under it carries the reading the brightness follows.
    return PickRow(
      title: def.localizedTitle(context),
      description: entity.isEmpty ? def.localizedDescription(context) : reading,
      spec: entitySpec(context, c.commands, deviceClass: 'illuminance'),
      value: entity,
      allowClear: true,
      onPick: (id) async {
        await c.settings.setFromJson(def.key, id ?? '');
        widget.onChanged();
      },
    );
  }
}

/// The Home Assistant motion sensor picked in the camera's place (issue
/// #973): the field opens the entity picker on occupancy, motion and
/// presence sensors, and once one is picked the line under it says what
/// it reads, live. Mirrored on the remote (rows.js).
class _MotionEntityRow extends StatefulWidget {
  const _MotionEntityRow({
    required this.container,
    required this.def,
    required this.onChanged,
  });

  final AppContainer container;
  final SettingDef<Object> def;
  final VoidCallback onChanged;

  @override
  State<_MotionEntityRow> createState() => _MotionEntityRowState();
}

class _MotionEntityRowState extends State<_MotionEntityRow> {
  StreamSubscription<ExternalMotionChanged>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.container.bus.on<ExternalMotionChanged>().listen((_) {
      if (mounted) setState(() {});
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
    final def = widget.def;
    final entity = c.settings.get(motionEntity);
    final reading = switch (c.motionEntity.detected) {
      true => screensaverText(context, 'Detected'),
      false => l10n(context).screensaverDetectionClear,
      null => screenAudioText(context, 'No reading yet'),
    };
    return PickRow(
      title: def.localizedTitle(context),
      description: entity.isEmpty ? def.localizedDescription(context) : reading,
      spec: entitySpec(context, c.commands, deviceClass: 'occupancy'),
      value: entity,
      allowClear: true,
      onPick: (id) async {
        await c.settings.setFromJson(def.key, id ?? '');
        widget.onChanged();
      },
    );
  }
}

/// Why the picked ONVIF motion source sends nothing, or null when it can:
/// its sensor is off, or the camera cannot watch while it streams.
String? _onvifEventsNotice(AppContainer c) => switch (c.settings.get(
  cameraOnvifEventsSource,
)) {
  'camera' when !c.settings.get(motionSensor) =>
    'The camera motion sensor is off. Turn it on in Camera > Motion Sensor.',
  'camera' when !c.settings.get(cameraRtspAnalysis) =>
    'Motion analysis while streaming is off, so the camera cannot detect '
        'motion while a viewer is connected.',
  'person' when !c.settings.get(personSensorEnabled) =>
    'The person sensor is off. Turn it on in Camera > Person Sensor.',
  _ => null,
};

/// Under the face sensitivity slider: the rest of the tuning is the
/// motion camera's, shared with it.
const _faceTuningNote =
    'Frame rate, camera pick and startup delay are tuned in the Camera '
    'settings.';

/// A warning line under a setting's row, for a choice that carries a cost
/// the row itself does not show. Same shape as [HintRow], in the theme's
/// warning color.

/// Shown under "Enable camera" when the device has no camera at all
/// (a ROM without a camera HAL, e.g. LineageOS on an Echo Show): the
/// switches would work, the camera never will, so say it up front.
class _NoCameraRow extends StatelessWidget {
  const _NoCameraRow({required this.container});

  final AppContainer container;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: container.deviceCamera.cameraPresent(),
      builder: (context, snapshot) {
        if (snapshot.data != false) return const SizedBox.shrink();
        return ListTile(
          leading: Icon(
            Icons.no_photography_outlined,
            color: Theme.of(context).colorScheme.error,
          ),
          title: Text(cameraText(context, 'No camera detected')),
          subtitle: Text(
            cameraText(
              context,
              'This device does not report any usable camera.',
            ),
          ),
        );
      },
    );
  }
}

class _CameraGrantRow extends StatefulWidget {
  const _CameraGrantRow({super.key});

  @override
  State<_CameraGrantRow> createState() => _CameraGrantRowState();
}

class _CameraGrantRowState extends State<_CameraGrantRow> {
  bool? _granted;
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final status = await Permission.camera.status;
    if (!mounted) return;
    setState(() {
      _granted = status.isGranted;
      _blocked = status.isPermanentlyDenied;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_granted != false) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return SettingsRow(
      leading: Icon(
        Icons.no_photography_outlined,
        color: theme.colorScheme.error,
      ),
      title: Text(cameraText(context, 'Camera')),
      subtitle: Text(
        _blocked
            ? cameraText(
                context,
                "Blocked. Android will not ask again, so allow it in the app settings.",
              )
            : cameraText(context, 'Without this the camera cannot be used.'),
      ),
      trailing: TextButton(
        onPressed: () async {
          if (_blocked) {
            await openOsAppSettings();
          } else {
            final outcome = await requestOsPermission(Permission.camera);
            if (outcome == PermissionOutcome.blocked && mounted) {
              setState(() => _blocked = true);
            }
          }
          await _refresh();
        },
        child: Text(
          _blocked
              ? cameraText(context, 'App settings')
              : cameraText(context, 'Grant'),
        ),
      ),
    );
  }
}

/// The Immich validate row, directly under the API key: mirrors the Home
/// Assistant connection card's gate. The rows below it only exist once the
/// server has actually answered with the calls the screensaver needs.
class _ImmichValidateRow extends StatefulWidget {
  const _ImmichValidateRow({
    super.key,
    required this.container,
    required this.onChanged,
  });

  final AppContainer container;
  final VoidCallback onChanged;

  @override
  State<_ImmichValidateRow> createState() => _ImmichValidateRowState();
}

class _ImmichValidateRowState extends State<_ImmichValidateRow> {
  bool _validating = false;
  String? _error;

  /// What the last press actually answered, kept beside the stored flag so
  /// the row always reports the button the user just pressed. Reading the
  /// flag alone let a failure with no message, or a write landing after the
  /// press, read as the untouched "Not validated yet" (issue #285).
  bool? _lastOk;

  Future<void> _validate() async {
    setState(() {
      _validating = true;
      _error = null;
    });
    final result = await widget.container.commands.execute(
      'immichValidate',
      const {},
    );
    if (!mounted) return;
    setState(() {
      _validating = false;
      _lastOk = result.ok;
      _error = result.ok
          ? null
          : (result.error?.trim().isNotEmpty ?? false)
          ? result.error
          : 'Validation failed. See the app log for the failing call.';
    });
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final validated = widget.container.settings.get(screensaverImmichValidated);
    return ListTile(
      title: Text(screensaverText(context, 'Validate connection')),
      subtitle: Text(
        _validating
            ? screensaverText(context, 'Checking…')
            : (_error == null ? null : immichError(context, _error!)) ??
                  (validated || _lastOk == true
                      ? screensaverText(context, 'Connected')
                      : screensaverText(
                          context,
                          'Not validated yet. The settings below unlock once '
                          'the connection checks out.',
                        )),
      ),
      trailing: _validating
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            )
          : Icon(
              validated || (_error == null && _lastOk == true)
                  ? Icons.cloud_done_outlined
                  : Icons.cloud_off_outlined,
            ),
      onTap: _validating ? null : _validate,
    );
  }
}

/// The Notification sound dropdown over the sounds folder, plus the row
/// that copies a file of this device's into that folder. The list is read
/// once per build of the page and again after a pick; the File Manager,
/// USB and the remote admin can add files too, and a reopen of the page
/// sees them. Mirrored on the remote (settings.js, the Notifications page
/// block, over the listNotificationSounds command).
class _NotificationSoundTile extends StatefulWidget {
  const _NotificationSoundTile({
    super.key,
    required this.container,
    required this.def,
    required this.onChanged,
  });

  final AppContainer container;
  final SettingDef<Object> def;
  final VoidCallback onChanged;

  @override
  State<_NotificationSoundTile> createState() => _NotificationSoundTileState();
}

class _NotificationSoundTileState extends State<_NotificationSoundTile> {
  List<String> _sounds = const [];
  StreamSubscription<SoundEnded>? _ended;
  StreamSubscription<VoiceChimesChanged>? _chimes;
  bool _previewing = false;
  bool _previewBusy = false;

  bool get _isChime => widget.def.key.startsWith('voice_chimes.');

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    if (_isChime) {
      _ended = widget.container.bus.on<SoundEnded>().listen((event) {
        if (event.id == 'voice-preview' && mounted) {
          setState(() => _previewing = false);
        }
      });
      _chimes = widget.container.bus.on<VoiceChimesChanged>().listen((_) {
        unawaited(_refresh());
      });
    }
  }

  Future<void> _refresh() async {
    final sounds = await NotificationSounds.list();
    if (mounted) setState(() => _sounds = sounds);
  }

  Future<void> _browse() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: notificationSoundExtensions,
    );
    final file = picked?.files.single.path;
    if (file == null) return;
    final String name;
    try {
      // The picker's filter is advisory on some OEM pickers ("All files"
      // gets past it); the copy checks the name again.
      name = await NotificationSounds.import(file);
    } on ArgumentError catch (e) {
      if (mounted) {
        showToast(
          context,
          title: intercomText(context, "Not a supported sound"),
          message: intercomText(context, '${e.message}'),
          kind: ToastKind.error,
        );
      }
      return;
    } catch (e) {
      if (mounted) {
        showToast(
          context,
          title: intercomText(context, "Could not copy the file"),
          message: '$e',
          kind: ToastKind.error,
        );
      }
      return;
    }
    await widget.container.settings.setFromJson(widget.def.key, name);
    if (widget.def.key.startsWith('voice_chimes.')) {
      await widget.container.commands.execute(
        'getVoiceChimeDurations',
        const {},
      );
    }
    await _refresh();
    widget.onChanged();
  }

  @override
  void dispose() {
    unawaited(_ended?.cancel());
    unawaited(_chimes?.cancel());
    if (_isChime) {
      unawaited(
        widget.container.commands.execute('stopSound', {'id': 'voice-preview'}),
      );
    }
    super.dispose();
  }

  Future<void> _preview() async {
    if (_previewBusy) return;
    final stop = _previewing;
    setState(() => _previewBusy = true);
    try {
      await widget.container.commands.execute('stopSound', {
        'id': 'voice-preview',
      });
      if (!mounted) return;
      setState(() => _previewing = !stop);
      if (stop) return;
      final result = await widget.container.commands.execute(
        'previewVoiceChime',
        {'kind': widget.def.key.split('.').last},
      );
      if (!result.ok && mounted) {
        setState(() => _previewing = false);
        showToast(
          context,
          title: voiceText(context, 'Could not play the sound.'),
          kind: ToastKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _previewBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final def = widget.def;
    final current = (widget.container.settings.get(def) as String).trim();
    // A stored name whose file has gone stays visible, marked, rather than
    // silently reading as the built-in chime the row would fall back to.
    final options = [
      (
        '',
        def.key == intercomRingSound.key
            ? intercomText(context, "Built-in ring")
            : def.key == alarmsTone.key
            ? l10n(context).alarmsBuiltInTone
            : intercomText(context, "Built-in chime"),
      ),
      for (final sound in _sounds) (sound, sound),
      if (current.isNotEmpty && !_sounds.contains(current))
        (current, l10n(context).intercomMissingFile(current)),
    ];
    if (_isChime) {
      return SettingsRow(
        title: settingTitle(context, def),
        subtitle: Text(def.localizedDescription(context)),
        stack: true,
        trailing: SizedBox(
          width: tightPane(context) ? double.infinity : 300,
          child: Row(
            children: [
              Expanded(
                child: KsDropdown<String>(
                  value: current,
                  expand: true,
                  items: [
                    for (final (value, label) in options)
                      DropdownMenuItem(
                        value: value,
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (value) async {
                    if (value == null) return;
                    await widget.container.settings.setFromJson(def.key, value);
                    widget.onChanged();
                  },
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: voiceText(
                  context,
                  _previewing ? 'Stop' : 'Preview on kiosk',
                ),
                onPressed: _previewBusy ? null : _preview,
                icon: Icon(
                  _previewing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                ),
              ),
              IconButton(
                tooltip: intercomText(context, 'Add a sound'),
                onPressed: _browse,
                icon: const Icon(Icons.upload_file_outlined),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        DropdownRow<String>(
          title: def.localizedTitle(context),
          description: def.localizedDescription(context),
          value: current,
          options: options,
          onChanged: (v) async {
            if (v == null) return;
            await widget.container.settings.setFromJson(def.key, v);
            widget.onChanged();
          },
        ),
        ListTile(
          title: Text(intercomText(context, "Add a sound")),
          subtitle: Text(
            intercomText(
              context,
              "Copy a sound file from this device into the sounds folder.",
            ),
          ),
          trailing: TextButton(
            onPressed: _browse,
            child: Text(intercomText(context, "Browse")),
          ),
        ),
      ],
    );
  }
}

/// How a notification reaches this kiosk, with the action's exact name
/// (Home Assistant builds it from the node name), and a button that sends
/// one. Settings sits over the kiosk screen the card draws on, so the test
/// first steps back to it: a chime with nothing to see would read as the
/// card being broken.
class _NotificationTestRow extends StatelessWidget {
  const _NotificationTestRow({required this.container});

  final AppContainer container;

  @override
  Widget build(BuildContext context) {
    final node = container.settings.get(esphomeNodeName).trim();
    final action = node.isEmpty
        ? 'esphome.<node name>_notification'
        : 'esphome.${node.replaceAll('-', '_')}_notification';
    return ListTile(
      title: Text(esphomeText(context, 'Test notification')),
      subtitle: Text(l10n(context).esphomeNotificationHelp(action)),
      trailing: FilledButton.tonal(
        onPressed: () {
          Navigator.of(context).popUntil((route) => route.isFirst);
          unawaited(
            container.commands.execute('showNotification', {
              'title': esphomeText(context, 'Test notification'),
              'message': esphomeText(
                context,
                'This is what a notification from Home Assistant '
                'looks and sounds like.',
              ),
              'type': 'info',
              'icon': 'mdi:bell-ring',
            }),
          );
        },
        child: Text(esphomeText(context, 'Test')),
      ),
    );
  }
}

/// The live nearby-device list under the Bluetooth proxy's lookup toggle:
/// what this kiosk hears right now, identified as far as honesty allows
/// (broadcast name, then device class, then vendor). Refreshes itself while
/// on screen; rotating-address devices are marked because their row is an
/// appearance, not a stable device.
class _BtNearbyDevicesRow extends StatefulWidget {
  const _BtNearbyDevicesRow({required this.container});

  final AppContainer container;

  @override
  State<_BtNearbyDevicesRow> createState() => _BtNearbyDevicesRowState();
}

class _BtNearbyDevicesRowState extends State<_BtNearbyDevicesRow> {
  static const _shown = 25;
  List<Map<String, Object?>> _devices = const [];
  Timer? _refresh;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _poll();
    _refresh = Timer.periodic(const Duration(seconds: 10), (_) => _poll());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    final result = await widget.container.commands.execute(
      'btProxyNearby',
      const {},
    );
    if (!mounted) return;
    final data = result.data;
    setState(() {
      _loaded = true;
      _devices = result.ok && data is Map
          ? [
              for (final d in (data['devices'] as List? ?? const []))
                if (d is Map) Map<String, Object?>.from(d),
            ]
          : const [];
    });
  }

  String _age(Object? iso) {
    final seen = DateTime.tryParse('$iso');
    if (seen == null) return '';
    final age = DateTime.now().difference(seen);
    if (age.inSeconds < 60) {
      return l10n(context).esphomeSecondsAgo(age.inSeconds.toString());
    }
    if (age.inMinutes < 60) {
      return l10n(context).esphomeMinutesAgo(age.inMinutes.toString());
    }
    return l10n(context).esphomeHoursAgo(age.inHours.toString());
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    if (_devices.isEmpty) {
      return HintRow(
        esphomeText(
          context,
          'Nothing heard yet. Devices appear here once the proxy is scanning.',
        ),
      );
    }
    final sorted = sortNearbyJson(
      _devices,
      widget.container.settings.get(btproxyNearbySort),
    );
    final visible = sorted.take(_shown).toList();
    // The remote admin's tier palette, verbatim: dark enough tones that the
    // tag text reads in either app theme, and both UIs color alike.
    Color tierColor(int rssi) => switch (rssiTier(rssi)) {
      'strong' => const Color(0xFF56814F),
      'medium' => const Color(0xFF9C742A),
      _ => const Color(0xFFA9501F),
    };
    return Column(
      children: [
        for (final device in visible)
          ListTile(
            dense: true,
            title: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text:
                        '${esphomeDeviceIdentity(context, device)}'
                        '${device['rotating'] == true ? '  ${esphomeText(context, '(rotating address)')}' : ''}',
                  ),
                  // The devices this kiosk is actively serving a Home
                  // Assistant connection for; the accent tone keeps it
                  // apart from the signal tiers.
                  if (device['connected'] == true) ...[
                    const TextSpan(text: '  '),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF44686C),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          esphomeText(context, 'Connected'),
                          style: TextStyle(color: Colors.white, fontSize: 11.5),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            subtitle: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: [
                      '${device['mac']}',
                      if (device['vendor'] != null &&
                          '${device['vendor']}' != '${device['identity']}')
                        '${device['vendor']}',
                      '',
                    ].join('  ·  '),
                  ),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: tierColor((device['rssi'] as int?) ?? -128),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${device['rssi']} dBm',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ),
                  TextSpan(text: '  ·  ${_age(device['last_seen'])}'),
                ],
              ),
            ),
          ),
        if (_devices.length > _shown)
          HintRow(
            l10n(
              context,
            ).esphomeNearbyCount(_shown.toString(), _devices.length.toString()),
          ),
      ],
    );
  }
}

/// The Music Assistant check, mirroring the Home Assistant and Immich
/// rows: it opens the API with the address and token above and authenticates,
/// which is the only way to tell a wrong port from a wrong token.
class _MaValidateRow extends StatefulWidget {
  const _MaValidateRow({required this.container});

  final AppContainer container;

  @override
  State<_MaValidateRow> createState() => _MaValidateRowState();
}

class _MaValidateRowState extends State<_MaValidateRow> {
  bool _validating = false;
  bool? _ok;
  String? _message;

  Future<void> _validate() async {
    setState(() {
      _validating = true;
      _message = null;
    });
    final result = await widget.container.commands.execute(
      'maValidate',
      const {},
    );
    if (!mounted) return;
    setState(() {
      _validating = false;
      _ok = result.ok;
      if (result.ok) {
        final data = result.data;
        final version = data is Map ? data['version'] : null;
        _message = version == null
            ? 'Connected'
            : 'Connected to Music Assistant $version';
      } else {
        _message = result.error;
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(mediaText(context, 'Validate connection')),
    subtitle: Text(
      _validating
          ? mediaText(context, 'Checking…')
          : mediaError(
              context,
              _message ??
                  'Check the address and token before turning on the shortcut or lyrics.',
            ),
    ),
    trailing: _validating
        ? const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          )
        : Icon(
            _ok == null
                ? Icons.cloud_queue_outlined
                : _ok!
                ? Icons.cloud_done_outlined
                : Icons.cloud_off_outlined,
          ),
    onTap: _validating ? null : _validate,
  );
}

/// Whether this device's Local Media Session is the pick: the surfaces
/// follow whichever other app plays on the device (issue #722).
bool _localSessionPicked(AppContainer container) =>
    container.settings.get(sendspinPlayerSource).isEmpty &&
    container.settings.get(sendspinPlayer) == SendspinManager.localSessionPick;

/// What the Player pick turns off on this device: the Sendspin player and
/// the AirPlay receiver, each only while switched on and not the pick
/// itself. Null for a pick that leaves both as they were.
String? _offlineNotice(BuildContext context, AppContainer container) {
  final settings = container.settings;
  final source = settings.get(sendspinPlayerSource);
  final local = source.isEmpty;
  final pick = settings.get(sendspinPlayer);
  // A followed group this device is in keeps the Sendspin player on.
  final kept = settings.get(sendspinKeptFor);
  final sendspinOff =
      settings.get(sendspinEnabled) &&
      !(local && pick.isEmpty) &&
      !(kept.isNotEmpty && kept == pick);
  final airplayOff =
      settings.get(airplayEnabled) &&
      !(local && pick == SendspinManager.airplayPick);
  if (!sendspinOff && !airplayOff) return null;
  final name = settings.get(sendspinPlayerName).trim();
  final player = local && pick.isEmpty
      ? mediaText(context, 'Sendspin Player')
      : _localSessionPicked(container)
      ? mediaText(context, SendspinManager.localSessionName)
      : _airplayPicked(container)
      ? SendspinManager.airplayName
      : name.isNotEmpty
      ? name
      // A source with no player picked yet: the source by name.
      : sendspinPlayerSource.localizedOption(
          context,
          source,
          sendspinPlayerSource.optionLabels?[source] ??
              l10n(context).mediaAnotherPlayer,
        );
  final strings = l10n(context);
  return sendspinOff && airplayOff
      ? strings.mediaOfflineBoth(player)
      : sendspinOff
      ? strings.mediaOfflineSendspin(player)
      : strings.mediaOfflineAirplay(player);
}

/// Read-only copy box for the local Sendspin player's 107-char `SP:` pairing
/// token, with live status when a server is paired. Mirrored on the remote
/// (`updateSendspinPairingRow` in `panels.js`).
class _SendspinPairingTokenRow extends StatelessWidget {
  const _SendspinPairingTokenRow({required this.container});

  final AppContainer container;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SendspinPairingInfo>(
      valueListenable: container.sendspin.pairing,
      builder: (context, info, _) {
        final subtitle = info.paired && info.serverName.isNotEmpty
            ? l10n(context).mediaSendspinPairedServer(info.serverName)
            : info.paired || info.hasPairingRecord
            ? mediaText(
                context,
                'Paired. Paste into Reconfigure Player in Music Assistant to '
                'pair another server.',
              )
            : mediaText(
                context,
                'Paste into Reconfigure Player in Music Assistant to pair '
                'this player.',
              );
        return SettingsRow(
          stack: true,
          title: Text(mediaText(context, 'Pairing token')),
          subtitle: Text(subtitle),
          trailing: CopyBox(
            value: info.pairingToken,
            placeholder: mediaText(context, 'Generated on first start'),
          ),
        );
      },
    );
  }
}

/// Whether this device's AirPlay receiver is the pick: the surfaces follow
/// whichever iPhone, iPad or Mac plays to it.
bool _airplayPicked(AppContainer container) =>
    container.settings.get(sendspinPlayerSource).isEmpty &&
    container.settings.get(sendspinPlayer) == SendspinManager.airplayPick;

/// Which player of the picked source the Now Playing surfaces follow
/// (issue #265): a wall tablet showing and controlling the kitchen
/// speakers instead of itself. The list is the source's, fetched when the
/// row is tapped. This device offers its own three: the Sendspin player,
/// the Local Media Session (issue #722) and the AirPlay receiver.
class _PlayerRow extends StatefulWidget {
  const _PlayerRow({required this.container, required this.onChanged});

  final AppContainer container;

  /// Rebuilds the pane: the warning under the source row names the pick.
  final VoidCallback onChanged;

  @override
  State<_PlayerRow> createState() => _PlayerRowState();
}

class _PlayerRowState extends State<_PlayerRow> {
  @override
  void initState() {
    super.initState();
    PluginPlayers.published.addListener(_onPluginPlayers);
  }

  @override
  void dispose() {
    PluginPlayers.published.removeListener(_onPluginPlayers);
    super.dispose();
  }

  /// A plugin started or stopped offering a player.
  void _onPluginPlayers() {
    if (mounted) setState(() {});
  }

  static const _titles = {
    'ma': 'Music Assistant player',
    'ha': 'Home Assistant media player',
    'sonos': 'Sonos room',
  };

  /// This device's own three players and the ones running plugins
  /// publish, or the picked source's.
  PickSpec _spec(BuildContext context, String source) => source.isEmpty
      ? fixedPlayerSpec(
          context,
          // A list per set of plugin players, so a new one shows.
          key: 'players:local:${PluginPlayers.published.value.keys.join(',')}',
          items: [
            PickItem(
              id: '',
              name: mediaText(context, 'Sendspin Player'),
              icon: 'mdi:speaker',
            ),
            const PickItem(
              id: SendspinManager.airplayPick,
              name: SendspinManager.airplayName,
              // The AirPlay audio mark: a triangle under sound waves.
              icon: 'mdi:cast-audio-variant',
            ),
            PickItem(
              id: SendspinManager.localSessionPick,
              name: mediaText(context, SendspinManager.localSessionName),
              icon: 'mdi:cellphone-sound',
            ),
            for (final player in PluginPlayers.published.value.values)
              PickItem(
                id: player.pick,
                name: player.name,
                icon: 'mdi:puzzle-outline',
              ),
          ],
        )
      : playerSpec(context, widget.container.commands, source: source);

  Future<void> _picked(String id, PickSpec spec) async {
    final container = widget.container;
    final source = container.settings.get(sendspinPlayerSource);
    final name = PickCatalog.of(spec.key).value?.find(id)?.name ?? id;
    await container.settings.set(sendspinPlayer, id);
    // Stored in English like every other name the pick keeps; the rows
    // translate it on the way out.
    await container.settings.set(
      sendspinPlayerName,
      id == SendspinManager.localSessionPick
          ? SendspinManager.localSessionName
          : id == SendspinManager.airplayPick
          ? SendspinManager.airplayName
          : PluginPlayers.published.value[id]?.name ?? name,
    );
    // The manager maintains this flag from the same inputs, but over the
    // async bus — write it here too so the pane rebuild below already
    // sees the rows it should.
    await container.settings.set(
      sendspinPlayerActive,
      container.settings.get(sendspinEnabled) ||
          source.isNotEmpty ||
          id.isNotEmpty,
    );
    if (mounted) setState(() {});
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.container.settings;
    final source = settings.get(sendspinPlayerSource);
    final local = source.isEmpty;
    final name = settings.get(sendspinPlayerName).trim();
    final spec = _spec(context, source);
    return PickRow(
      title: sendspinPlayer.localizedTitle(context),
      description: sendspinPlayer.localizedDescription(context),
      dialogTitle: local
          ? sendspinPlayer.localizedTitle(context)
          : mediaText(context, _titles[source] ?? 'Player'),
      spec: spec,
      value: settings.get(sendspinPlayer),
      // This device's Sendspin player is the empty pick.
      emptyIsPick: local,
      placeholder: local
          ? mediaText(context, 'Sendspin Player')
          : mediaText(context, 'Pick a player'),
      // Only the Local Media Session's name is the app's to translate; a
      // player's own name stays exactly as the source sent it.
      fallbackLabel: name.isEmpty
          ? null
          : name == SendspinManager.localSessionName
          ? mediaText(context, name)
          : name,
      flagMissing: false,
      onPick: (id) => _picked(id ?? '', spec),
    );
  }
}

/// The speakers the Now Playing pill offers (issue #974), ticked off
/// Music Assistant's players and the Sonos rooms in one picker, with a
/// chip per source. Each pick counts only for its own source's menu.
/// Mirrored on the remote (rows.js).
class _SpeakerPillPlayersRow extends StatefulWidget {
  const _SpeakerPillPlayersRow({
    required this.container,
    required this.onChanged,
  });

  final AppContainer container;
  final VoidCallback onChanged;

  @override
  State<_SpeakerPillPlayersRow> createState() => _SpeakerPillPlayersRowState();
}

class _SpeakerPillPlayersRowState extends State<_SpeakerPillPlayersRow> {
  AppContainer get c => widget.container;

  /// Whether the list was asked for yet.
  bool _loaded = false;

  List<String> _stored() =>
      decodeSpeakerPillPlayers(c.settings.get(sendspinSpeakerPillPlayers));

  Future<void> _pick(PickSpec spec) async {
    final ids = await showItemMultiPicker(
      context,
      title: sendspinSpeakerPillPlayers.localizedTitle(context),
      spec: spec,
      selected: _stored(),
    );
    if (ids == null) return;
    await c.settings.set(sendspinSpeakerPillPlayers, jsonEncode(ids));
    if (mounted) setState(() {});
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final spec = speakerPillSpec(context, c.commands);
    if (!_loaded) {
      _loaded = true;
      if (PickCatalog.of(spec.key).value == null) {
        PickCatalog.load(spec.key, spec.loader);
      }
    }
    final picks = _stored();
    return ValueListenableBuilder<PickList?>(
      valueListenable: PickCatalog.of(spec.key),
      builder: (context, list, _) {
        final scheme = Theme.of(context).colorScheme;
        // A pick the list lacks (not loaded yet, or away) reads its id.
        final names = [
          for (final id in picks)
            list?.find(id)?.name ?? id.substring(id.indexOf(':') + 1),
        ];
        final field = ControlBox(
          onTap: () => _pick(spec),
          child: Row(
            children: [
              Icon(
                picks.length > 1 ? Icons.speaker_group_outlined : Icons.speaker,
                size: 20,
                color: picks.isEmpty ? scheme.onSurfaceVariant : scheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  picks.isEmpty
                      ? mediaText(context, 'All speakers')
                      : names.join(', '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    color: picks.isEmpty
                        ? scheme.onSurfaceVariant
                        : scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.keyboard_arrow_down,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        );
        return SettingsRow(
          title: Text(sendspinSpeakerPillPlayers.localizedTitle(context)),
          stack: true,
          subtitle: Text(
            sendspinSpeakerPillPlayers.localizedDescription(context),
          ),
          trailing: tightPane(context)
              ? field
              : SizedBox(width: 300, child: field),
        );
      },
    );
  }
}

/// Where Voice Satellite speaks its answers: this kiosk, or a Home
/// Assistant media player picked from the live list.
class _TtsOutputRow extends StatefulWidget {
  const _TtsOutputRow({required this.container, required this.onChanged});

  final AppContainer container;
  final VoidCallback onChanged;

  @override
  State<_TtsOutputRow> createState() => _TtsOutputRowState();
}

class _TtsOutputRowState extends State<_TtsOutputRow> {
  @override
  Widget build(BuildContext context) {
    final container = widget.container;
    final id = container.settings.get(voiceTtsOutput);
    return PickRow(
      title: voiceTtsOutput.localizedTitle(context),
      description: voiceTtsOutput.localizedDescription(context),
      spec: playerSpec(
        context,
        container.commands,
        source: 'ha',
        speakers: true,
      ),
      // The list's ids carry their source; the setting keeps the entity.
      value: id.isEmpty ? '' : 'ha:$id',
      placeholder: voiceText(context, 'This kiosk'),
      // Clear is this kiosk.
      allowClear: true,
      flagMissing: false,
      onPick: (picked) async {
        await container.settings.set(
          voiceTtsOutput,
          (picked ?? '').replaceFirst('ha:', ''),
        );
        if (mounted) setState(() {});
        widget.onChanged();
      },
    );
  }
}

/// The Sonos page's speakers: every room the device knows, with a way to
/// forget one, a search of the network for more and an address field for
/// a speaker the search cannot reach (another VLAN). Everything inline:
/// no prompt, no popup.
class _SonosSpeakersCard extends StatefulWidget {
  const _SonosSpeakersCard({required this.container});

  final AppContainer container;

  @override
  State<_SonosSpeakersCard> createState() => _SonosSpeakersCardState();
}

class _SonosSpeakersCardState extends State<_SonosSpeakersCard> {
  List<Map<String, Object?>>? _speakers;
  bool _busy = false;
  final _host = TextEditingController();
  StreamSubscription<SettingChanged>? _hosts;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    // The list is the hosts setting: a speaker added or forgotten from
    // the remote admin, or pushed by a fleet leader, lands here too.
    _hosts = widget.container.bus.on<SettingChanged>().listen((e) {
      if (e.key == sendspinSonosHosts.key && mounted && !_busy) {
        unawaited(_load());
      }
    });
  }

  @override
  void dispose() {
    _hosts?.cancel();
    _host.dispose();
    super.dispose();
  }

  Future<void> _load({bool discover = false}) async {
    setState(() => _busy = true);
    final result = await widget.container.commands.execute('sonosSpeakers', {
      'discover': discover,
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _speakers = [
        for (final p in (result.data as List? ?? const []))
          if (p is Map) p.cast<String, Object?>(),
      ];
    });
    if (discover && (_speakers?.isEmpty ?? true)) {
      showToast(
        context,
        title: mediaText(context, 'No Sonos found'),
        message: mediaText(
          context,
          'Nothing answered on this network. Add one by address.',
        ),
        kind: ToastKind.warning,
      );
    }
  }

  Future<void> _add() async {
    _host.clear();
    final host = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(mediaText(context, 'Add a Sonos by address')),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: _host,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(hintText: '192.168.1.40'),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(mediaText(context, 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _host.text),
            child: Text(mediaText(context, 'Add')),
          ),
        ],
      ),
    );
    if (host == null || host.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    final result = await widget.container.commands.execute('sonosAdd', {
      'host': host.trim(),
    });
    if (!mounted) return;
    if (!result.ok) {
      setState(() => _busy = false);
      showToast(
        context,
        title: mediaText(context, 'No Sonos found'),
        message: result.error == null
            ? null
            : mediaError(context, result.error!),
        kind: ToastKind.error,
      );
      return;
    }
    _host.clear();
    await _load();
  }

  Future<void> _forget(String id) async {
    await widget.container.commands.execute('sonosForget', {'id': id});
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final speakers = _speakers;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (speakers == null)
          ListTile(title: Text(mediaText(context, 'Looking…')))
        else if (speakers.isEmpty)
          ListTile(
            title: Text(mediaText(context, 'No speakers yet')),
            subtitle: Text(
              mediaText(
                context,
                'Search this network or add a speaker by its address.',
              ),
            ),
          )
        else
          for (final p in speakers)
            ListTile(
              leading: const Icon(Icons.speaker_outlined),
              title: Text('${p['name']}'),
              // The address, and the id an automation can follow the
              // room by.
              subtitle: Text('${p['host']} · ${p['id']}'),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: mediaText(context, 'Forget'),
                onPressed: _busy ? null : () => _forget('${p['id']}'),
              ),
            ),
        const Divider(height: 1),
        SettingsRow(
          title: Text(mediaText(context, 'Search the network')),
          subtitle: Text(
            mediaText(
              context,
              'Finds Sonos speakers on this network. The speakers must be on the same VLAN as this device to be auto discovered.',
            ),
          ),
          trailing: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.4),
                )
              : OutlinedButton(
                  onPressed: () => _load(discover: true),
                  child: Text(mediaText(context, 'Search')),
                ),
        ),
        SettingsRow(
          title: Text(mediaText(context, 'Add by address')),
          subtitle: Text(
            mediaText(
              context,
              "The speaker's address on the network. The whole household is added from it.",
            ),
          ),
          trailing: FilledButton(
            onPressed: _busy ? null : _add,
            child: Text(mediaText(context, 'Add')),
          ),
        ),
        if (speakers != null && speakers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Text(
              mediaText(context, 'Pick a room under Player source, Sonos.'),
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// The queue artwork stored on this device, below the ducking slider.
class AlbumArtCacheRow extends StatefulWidget {
  const AlbumArtCacheRow({super.key, required this.container});
  final AppContainer container;

  @override
  State<AlbumArtCacheRow> createState() => _AlbumArtCacheRowState();
}

class _AlbumArtCacheRowState extends State<AlbumArtCacheRow> {
  Map<String, Object?>? _stats;
  String? _error;
  bool _busy = false;
  Timer? _refresh;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _read();
    _refresh = Timer.periodic(const Duration(seconds: 5), (_) => _read());
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    if (_busy) return;
    final revision = _revision;
    try {
      final stats = await widget.container.sendspin.queueArtworkCache.stats();
      if (mounted && !_busy && revision == _revision) {
        setState(() {
          _stats = stats;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted && revision == _revision) {
        setState(() => _error = 'Could not read cache size.');
      }
    }
  }

  Future<void> _clear() async {
    _revision++;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.container.sendspin.queueArtworkCache.clear();
      final stats = await widget.container.sendspin.queueArtworkCache.stats();
      if (mounted) setState(() => _stats = stats);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not clear the cache.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    return SettingsRow(
      title: Text(mediaText(context, 'Album art cache')),
      subtitle: Text(
        _error != null
            ? mediaText(context, _error!)
            : (stats == null
                  ? mediaText(context, 'Checking cache size...')
                  : l10n(context).mediaCacheUsage(
                      formatBytes(stats['bytes'] as int),
                      formatBytes(stats['maxBytes'] as int),
                    )),
      ),
      trailing: OutlinedButton(
        onPressed: _busy ? null : _clear,
        child: Text(mediaText(context, _busy ? 'Clearing...' : 'Clear')),
      ),
    );
  }
}

/// Cache usage, directly under the cache size field: how many items sit on
/// disk and what they weigh, so the cap is a decision, not a guess.
class _ImmichCacheStatsRow extends StatefulWidget {
  const _ImmichCacheStatsRow({required this.container});

  final AppContainer container;

  @override
  State<_ImmichCacheStatsRow> createState() => _ImmichCacheStatsRowState();
}

class _ImmichCacheStatsRowState extends State<_ImmichCacheStatsRow> {
  Map<String, Object?>? _stats;

  @override
  void initState() {
    super.initState();
    widget.container.immich.cacheStats().then((stats) {
      if (mounted) setState(() => _stats = stats);
    });
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    final text = stats == null
        ? '…'
        : l10n(context).screensaverMediaCached(
            '${stats['items']}',
            formatBytes(stats['bytes'] as int),
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
}

/// Where to point the browser: shown under the Remote Administration
/// settings while the admin is enabled, since the address lives on the
/// device and nowhere else visible.
class _AdminAddressCard extends StatefulWidget {
  const _AdminAddressCard({required this.container});

  final AppContainer container;

  @override
  State<_AdminAddressCard> createState() => _AdminAddressCardState();
}

class _AdminAddressCardState extends State<_AdminAddressCard> {
  String? _ip;
  StreamSubscription<SettingChanged>? _sub;

  @override
  void initState() {
    super.initState();
    _refreshIp();
    _sub = widget.container.bus.on<SettingChanged>().listen((e) {
      if (e.key == remotePreferVpn.key) _refreshIp();
    });
  }

  void _refreshIp() {
    widget.container.device.ipAddress().then((ip) {
      if (mounted) setState(() => _ip = ip);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final port = widget.container.settings.get(remotePort).toInt();
    final address =
        '${widget.container.settings.get(remoteTls) ? 'https' : 'http'}://${_ip ?? '…'}:$port';
    // The same admin by name (issue #470), while the kiosk has one: the
    // Hostname setting or the device name as a DNS label. With an imported
    // certificate, the name it covers instead (issue #833).
    final hostUrl = widget.container.fleet.hostUrl;
    final byCertificate = widget.container.fleet.certificateName.isNotEmpty;
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w600,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(deviceText(context, 'Access')),
        SettingsCard(
          children: [
            ListTile(
              title: Text(deviceText(context, 'Admin address')),
              subtitle: Text(
                deviceText(
                  context,
                  'Open this address in a browser on your computer.',
                ),
              ),
              trailing: Text(address, style: style),
            ),
            if (hostUrl != null)
              ListTile(
                title: Text(deviceText(context, 'By name')),
                subtitle: Text(
                  byCertificate
                      ? deviceText(
                          context,
                          'The same address by the name on its certificate.',
                        )
                      : deviceText(
                          context,
                          'The same address by hostname, on networks that '
                          'resolve .local names.',
                        ),
                ),
                trailing: Text(hostUrl, style: style),
              ),
          ],
        ),
      ],
    );
  }
}

class _BrightnessGrantCard extends StatefulWidget {
  const _BrightnessGrantCard({required this.container});

  final AppContainer container;

  @override
  State<_BrightnessGrantCard> createState() => _BrightnessGrantCardState();
}

class _BrightnessGrantCardState extends State<_BrightnessGrantCard> {
  bool? _granted;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    final permissions = await SystemPermissions.read();
    if (!mounted) return;
    setState(() => _granted = permissions.writeSettings);
    if (permissions.writeSettings) _poll?.cancel();
  }

  Future<void> _request() async {
    await widget.container.commands.execute('requestOsPermissions', {
      'which': ['writeSettings'],
    });
    // The grant happens on Android's own settings screen; keep re-reading
    // until it lands so the notice dismisses itself.
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _check());
    Timer(const Duration(minutes: 2), () => _poll?.cancel());
  }

  @override
  Widget build(BuildContext context) {
    if (_granted != false) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(screenAudioText(context, 'Permission')),
        SettingsCard(
          children: [
            ListTile(
              leading: const Icon(Icons.brightness_6_outlined),
              title: Text(
                screenAudioText(context, 'Brightness is using a fallback'),
              ),
              subtitle: Text(
                screenAudioText(
                  context,
                  'Without the "Modify system settings" permission, '
                  'brightness changes only dim this app instead of setting '
                  "the panel's actual brightness.",
                ),
              ),
              trailing: FilledButton.tonal(
                onPressed: _request,
                child: Text(screenAudioText(context, 'Grant')),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Shown on the Screen page only on a device that keeps its panel lit after
/// a screen-off: an always-on lock screen the app has no way to override.
/// The row exists because the alternative is a "Screen off" that appears not
/// to work, and a Home Assistant entity that has quietly withdrawn itself
/// with no explanation anywhere (issue #51).
class _AmbientDisplayCard extends StatefulWidget {
  const _AmbientDisplayCard({required this.container});

  final AppContainer container;

  @override
  State<_AmbientDisplayCard> createState() => _AmbientDisplayCardState();
}

class _AmbientDisplayCardState extends State<_AmbientDisplayCard> {
  StreamSubscription<AmbientDisplayChanged>? _sub;

  @override
  void initState() {
    super.initState();
    // The switch is flipped in Android's settings, not here, so the row has
    // to appear and disappear on its own while this page is open.
    _sub = widget.container.bus.on<AmbientDisplayChanged>().listen(
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.container.screen.ambientDisplay) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(screenAudioText(context, 'Always-on display')),
        SettingsCard(
          children: [
            ListTile(
              leading: const Icon(Icons.brightness_low_outlined),
              title: Text(
                screenAudioText(context, 'This device keeps a dim clock on'),
              ),
              subtitle: Text(
                screenAudioText(
                  context,
                  'Turning the screen off puts the device to sleep, but the '
                  'always-on display lights the lock screen back up and no app '
                  'can stop it. Turn off "Always show time and info" in '
                  'Android settings under Display, near the lock screen '
                  'options; some ROMs call it always-on display. The Home '
                  'Assistant screen entity stays unavailable until you do.',
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The Optimizations group: connection and performance toggles, with live
/// telemetry beneath the update filter so it is visible that it is working
/// (how much of the Home Assistant update stream it is dropping for this view).
class _OptimizationsCard extends StatefulWidget {
  const _OptimizationsCard({required this.container});

  final AppContainer container;

  @override
  State<_OptimizationsCard> createState() => _OptimizationsCardState();
}

class _OptimizationsCardState extends State<_OptimizationsCard> {
  Timer? _poll;
  ({int allow, int total, int dropped})? _stats;
  bool _ready = false;
  bool _runtimeAll = false;

  /// The wrapper's reported mode: 'filtering', 'passthrough' (this view's
  /// entities cannot be determined, so it is deliberately unfiltered),
  /// 'custom-page' (a custom page is on screen, never filtered) or 'boot'
  /// while the allowlist has not been built yet.
  String _mode = 'boot';

  /// Tap on the "Watching N entities" link: opens the watched-entities list.
  late final TapGestureRecognizer _watchLink = TapGestureRecognizer()
    ..onTap = _showWatched;
  late final TapGestureRecognizer _scanLink = TapGestureRecognizer()
    ..onTap = _showScanDiagnostic;

  /// Samples of the wrapper's cumulative counters, kept for the last minute
  /// so the row reports a live rate — the raw counters run since page load
  /// and a lifetime total ("206980 of 206980") reads as a bug, not a status.
  final List<(DateTime, int total, int fwd)> _hist = [];

  AppContainer get c => widget.container;
  bool get _filterOn => c.settings.get(wsFilter);

  @override
  void initState() {
    super.initState();
    _syncPolling();
  }

  /// Poll the in-page filter's counters only while the filter is on.
  void _syncPolling() {
    if (_filterOn && _poll == null) {
      _poll = Timer.periodic(Duration(seconds: 2), (_) => _refresh());
      _refresh();
    } else if (!_filterOn && _poll != null) {
      _poll!.cancel();
      _poll = null;
      _stats = null;
      _ready = false;
      _hist.clear();
    }
  }

  Future<void> _refresh() async {
    final raw = await c.browser.eval(
      'JSON.stringify(window.__ksWs ? window.__ksWs.stats() : null)',
    );
    if (!mounted) return;
    Object? decoded;
    try {
      decoded = raw == null ? null : jsonDecode(raw);
      if (decoded is String) {
        decoded = jsonDecode(decoded); // some engines double-encode
      }
    } catch (_) {
      decoded = null;
    }
    // Something on the page subscribed to every entity change on its own.
    // Those updates never pass through this filter, and a stream that big is
    // what gets a tablet dropped by Home Assistant for falling behind.
    _rawFirehose =
        decoded is Map && (decoded['stateChangedSubs'] as num? ?? 0) > 0;
    _runtimeAll = decoded is Map && decoded['runtimeAll'] == true;
    if (decoded is! Map || decoded['mode'] == null) {
      setState(() {
        _ready = false;
        _mode = 'boot';
        _stats = null;
        _hist.clear();
      });
      return;
    }
    if (decoded['mode'] != 'filtering') {
      setState(() {
        _ready = true;
        _mode = '${(decoded as Map)['mode']}';
        _stats = null;
        _hist.clear();
      });
      return;
    }
    final total = (decoded['cTotal'] as num?)?.toInt() ?? 0;
    final fwd = (decoded['cFwd'] as num?)?.toInt() ?? 0;
    final now = DateTime.now();
    // A page reload resets the counters; a shrinking total means the history
    // belongs to a previous page and must be discarded.
    if (_hist.isNotEmpty && total < _hist.last.$2) _hist.clear();
    _hist.add((now, total, fwd));
    _hist.removeWhere((s) => now.difference(s.$1) > Duration(minutes: 1));
    // Deltas over the retained window, not lifetime counts.
    final dTotal = _hist.length > 1 ? total - _hist.first.$2 : 0;
    final dFwd = _hist.length > 1 ? fwd - _hist.first.$3 : 0;
    setState(() {
      _ready = true;
      _mode = 'filtering';
      _stats = (
        allow: decoded is Map && decoded['allow'] is num
            ? (decoded['allow'] as num).toInt()
            : 0,
        total: dTotal,
        dropped: dTotal - dFwd,
      );
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _watchLink.dispose();
    _scanLink.dispose();
    super.dispose();
  }

  void _onToggle() {
    _syncPolling();
    if (mounted) setState(() {});
  }

  Future<void> _showScanDiagnostic() async {
    final raw = await c.browser.eval(
      'JSON.stringify({details: window.__ksWs && window.__ksWs.scanDiagnostic '
      '? window.__ksWs.scanDiagnostic() : null})',
    );
    Object? decoded;
    try {
      decoded = raw == null ? null : jsonDecode(raw);
      if (decoded is String) decoded = jsonDecode(decoded);
    } catch (_) {}
    if (!mounted) return;
    final saved = decoded is Map ? decoded['details'] : null;
    final details = saved is String && saved.isNotEmpty
        ? saved
        : haText(
            context,
            'Scan details are not available for the current view.',
          );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(haText(context, 'Dashboard scan details')),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(child: SelectableText(details)),
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: details)),
            child: Text(haText(context, 'Copy')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(haText(context, 'Close')),
          ),
        ],
      ),
    );
  }

  /// The filter's current allowlist, with friendly names from the page's own
  /// state store, shown in a dialog so "Watching N entities" is inspectable.
  Future<void> _showWatched() async {
    final raw = await c.browser.eval(
      '(function(){var S=window.__ksWs;if(!S||!S.allow)return "null";'
      'var h=document.querySelector("home-assistant");'
      'var st=(h&&h.hass&&h.hass.states)||{};'
      'var out=Array.from(S.allow).map(function(id){var s=st[id];'
      'return {id:id,name:(s&&s.attributes&&s.attributes.friendly_name)||""};});'
      'out.sort(function(a,b){return (a.name||a.id).localeCompare(b.name||b.id);});'
      'return JSON.stringify(out);})()',
    );
    Object? decoded;
    try {
      decoded = raw == null ? null : jsonDecode(raw);
      if (decoded is String) decoded = jsonDecode(decoded);
    } catch (_) {
      decoded = null;
    }
    if (!mounted || decoded is! List || decoded.isEmpty) return;
    final items = [
      for (final e in decoded)
        if (e is Map) (id: '${e['id']}', name: '${e['name'] ?? ''}'),
    ];
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n(context).haWatchedTitle('${items.length}')),
        content: SizedBox(
          width: 420,
          child: EdgeFade(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final it in items)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(it.name.isEmpty ? it.id : it.name),
                    subtitle: it.name.isEmpty ? null : Text(it.id),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(haText(context, 'Close')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SettingsCard(
      children: [
        SettingTile(container: c, def: disableSuspend, onChanged: _onToggle),
        SettingTile(
          container: c,
          def: freezeOnScreensaver,
          onChanged: _onToggle,
        ),
        SettingTile(
          container: c,
          def: pauseDashboardCameras,
          onChanged: _onToggle,
        ),
        SettingTile(container: c, def: wsFilter, onChanged: _onToggle),
        if (_filterOn) _telemetry(theme),
      ],
    );
  }

  /// Whether the page carries a raw entity-change subscription of its own
  /// (see [_refresh]).
  bool _rawFirehose = false;

  String get _rawFirehoseNote => ' ${l10n(context).haRawUpdates}';

  Widget _telemetry(ThemeData theme) {
    final s = _stats;
    final pct = (s != null && s.total > 0)
        ? (100 * s.dropped / s.total).round()
        : null;
    final base = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    // Filtering with data: the "Watching N entities" sentence is a link that
    // opens the watched-entities list, so the number is inspectable.
    if (_ready && _mode == 'filtering' && s != null) {
      final rest =
          (pct == null
              ? ' ${l10n(context).haNoUpdates}'
              : ' ${l10n(context).haFiltered('$pct', '${s.dropped}', '${s.total}')}') +
          (_rawFirehose ? _rawFirehoseNote : '');
      return _telemetryRow(
        theme,
        Text.rich(
          TextSpan(
            style: base,
            children: [
              TextSpan(
                text: l10n(context).haWatching('${s.allow}'),
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  decoration: TextDecoration.underline,
                  decorationColor: theme.colorScheme.primary,
                ),
                recognizer: _watchLink,
              ),
              TextSpan(text: rest),
            ],
          ),
        ),
      );
    }
    // The person's own page under /local/: nothing of Home Assistant's
    // to filter.
    if (_ready && _mode == 'custom-page') {
      return _telemetryRow(
        theme,
        Text(haText(context, 'Not used on custom pages.'), style: base),
      );
    }
    final note = _rawFirehose ? _rawFirehoseNote : '';
    final text =
        (_ready && _mode == 'passthrough'
            ? (_runtimeAll
                  ? l10n(context).haAllStates
                  : l10n(context).haUnknownEntities)
            : l10n(context).haWaiting) +
        note;
    return _telemetryRow(
      theme,
      Text.rich(
        TextSpan(
          style: base,
          children: [
            TextSpan(text: text),
            if (_ready && _mode == 'passthrough' && _runtimeAll)
              TextSpan(
                text: ' ${l10n(context).haShowScan}',
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  decoration: TextDecoration.underline,
                  decorationColor: theme.colorScheme.primary,
                ),
                recognizer: _scanLink,
              ),
          ],
        ),
      ),
    );
  }

  Widget _telemetryRow(ThemeData theme, Widget child) => Padding(
    padding: EdgeInsets.fromLTRB(16, 12, 16, 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.insights_outlined,
          size: 18,
          color: theme.colorScheme.primary,
        ),
        SizedBox(width: 10),
        Expanded(child: child),
      ],
    ),
  );
}

/// Dashboard view rotation: the enable toggle, the dwell time, then (once
/// on) the picked views in order with an Add views row that opens the
/// dashboard picker. The selection is stored as a JSON array of navigation
/// paths ("url_path/view-route") in the hidden ha.rotation_dashboards
/// setting; the rotation itself runs in HomeAssistantManager.
class _RotationCard extends StatefulWidget {
  const _RotationCard({required this.container, this.onChanged});

  final AppContainer container;

  /// Fired when the enable toggle flips, so the parent pane can refresh
  /// what gates on it (the Return to Dashboard switch below).
  final VoidCallback? onChanged;

  @override
  State<_RotationCard> createState() => _RotationCardState();
}

class _RotationCardState extends State<_RotationCard> {
  AppContainer get c => widget.container;

  @override
  void initState() {
    super.initState();
    // The rows name their views once the dashboards are known.
    if (DashboardCatalog.current.value == null) DashboardCatalog.load(c);
  }

  List<String> _selected() {
    try {
      final list = jsonDecode(c.settings.get(haRotationDashboards)) as List;
      return [
        for (final p in list)
          if (p is String) p,
      ];
    } catch (_) {
      return const [];
    }
  }

  // The list as just changed, shown until its save lands, so a dropped
  // row stays where it was dropped.
  List<String>? _viewsNow;
  List<String>? _urlsNow;

  Future<void> _save(List<String> selected) async {
    setState(() => _viewsNow = selected);
    await c.settings.setFromJson(
      haRotationDashboards.key,
      jsonEncode(selected),
    );
    if (mounted) setState(() => _viewsNow = null);
  }

  Future<void> _addViews() async {
    final picked = await showDashboardMultiPicker(
      context,
      container: c,
      title: haRotationDashboards.localizedTitle(context),
      selected: _selected(),
    );
    if (picked != null) await _save(picked);
  }

  final _urlField = TextEditingController();

  List<String> _urls() {
    try {
      final list = jsonDecode(c.settings.get(haRotationUrls)) as List;
      return [
        for (final u in list)
          if (u is String) u,
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveUrls(List<String> urls) async {
    setState(() => _urlsNow = urls);
    await c.settings.setFromJson(haRotationUrls.key, jsonEncode(urls));
    if (mounted) setState(() => _urlsNow = null);
  }

  Future<void> _addUrl() async {
    var url = _urlField.text.trim();
    if (url.isEmpty) return;
    // A bare host is almost always meant as a web address; default the
    // scheme so the WebView does not treat it as a relative path.
    if (!url.contains('://')) url = 'https://$url';
    final urls = _urls();
    if (!urls.contains(url)) urls.add(url);
    _urlField.clear();
    await _saveUrls(urls);
  }

  @override
  void dispose() {
    _urlField.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = c.settings.get(haRotationEnabled);
    final settings = SettingsCard(
      children: [
        SettingTile(
          container: c,
          def: haRotationEnabled,
          onChanged: () {
            setState(() {});
            widget.onChanged?.call();
          },
        ),
        if (enabled) ...[
          SettingTile(
            container: c,
            def: haRotationSeconds,
            onChanged: () => setState(() {}),
          ),
          SettingTile(
            container: c,
            def: haRotationPauseSeconds,
            onChanged: () => setState(() {}),
          ),
          SettingTile(
            container: c,
            def: haRotationCrossfade,
            onChanged: () => setState(() {}),
          ),
          if (c.settings.get(haRotationCrossfade))
            SettingTile(
              container: c,
              def: haRotationFadeSeconds,
              onChanged: () => setState(() {}),
            ),
        ],
      ],
    );
    if (!enabled) return settings;
    final views = _viewsNow ?? _selected();
    final urls = _urlsNow ?? _urls();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        settings,
        // The picked views in rotation order, each dragged by its handle
        // or moved with the arrows, then the row that opens the picker to
        // add more.
        SectionHeading(haRotationDashboards.localizedTitle(context)),
        SettingsCard(
          children: [
            if (views.isNotEmpty)
              _OrderedRows(
                items: views,
                onChanged: _save,
                rowBuilder: (context, path, handle, actions) =>
                    DashboardViewListRow(
                      value: path,
                      leading: handle,
                      trailing: actions,
                    ),
              ),
            ListTile(
              leading: Icon(
                Icons.add_circle_outline,
                color: theme.colorScheme.primary,
              ),
              title: Text(
                haText(context, 'Add views'),
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: _addViews,
            ),
          ],
        ),
        // External pages: shown in their own overlay during rotation, so
        // the dashboard (and Voice Satellite) stays loaded underneath.
        SectionHeading(haText(context, 'External pages')),
        SettingsCard(
          children: [
            if (urls.isNotEmpty)
              _OrderedRows(
                items: urls,
                onChanged: _saveUrls,
                rowBuilder: (context, url, handle, actions) => ListTile(
                  // The view rows' insets, so the handles and the actions
                  // of the two lists line up.
                  contentPadding: const EdgeInsets.fromLTRB(Ks.inset, 0, 8, 0),
                  leading: handle,
                  title: Text(
                    url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: actions,
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Ks.inset, 12, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _urlField,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      onSubmitted: (_) => _addUrl(),
                      // Border and fill come from the input theme.
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'https://example.com',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _addUrl,
                    child: Text(haText(context, 'Add')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The rotation's rows in order inside their card. With two or more, each
/// row gets a drag handle and the move up, move down and remove actions.
/// A tight pane keeps the handle and drops the arrows, which would leave
/// no room for the row's own text. A lone row gets only its remove button.
/// Every change hands the whole new list to [onChanged].
class _OrderedRows extends StatelessWidget {
  const _OrderedRows({
    required this.items,
    required this.onChanged,
    required this.rowBuilder,
  });

  final List<String> items;
  final ValueChanged<List<String>> onChanged;
  final Widget Function(
    BuildContext context,
    String item,
    Widget? handle,
    Widget actions,
  )
  rowBuilder;

  void _move(int from, int to) {
    final next = [...items];
    next.insert(to, next.removeAt(from));
    onChanged(next);
  }

  void _remove(int index) => onChanged([...items]..removeAt(index));

  @override
  Widget build(BuildContext context) {
    final orderable = items.length > 1;
    final arrows = orderable && !tightPane(context);
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: items.length,
      // onReorderItem: newIndex is already adjusted for the removal.
      onReorderItem: _move,
      itemBuilder: (context, index) => Column(
        // The index is part of the key: a list saved from elsewhere could
        // name one view twice.
        key: ValueKey('$index ${items[index]}'),
        mainAxisSize: MainAxisSize.min,
        children: [
          if (index > 0)
            const Divider(height: 1, indent: Ks.inset, endIndent: Ks.inset),
          rowBuilder(
            context,
            items[index],
            orderable
                ? ReorderableDragStartListener(
                    index: index,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Icon(Icons.drag_handle),
                    ),
                  )
                : null,
            arrows
                ? OrderActions(
                    first: index == 0,
                    last: index == items.length - 1,
                    onUp: () => _move(index, index - 1),
                    onDown: () => _move(index, index + 1),
                    onRemove: () => _remove(index),
                  )
                : IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: l10n(context).commonRemove,
                    onPressed: () => _remove(index),
                  ),
          ),
        ],
      ),
    );
  }
}

/// The maker's mark, closing every settings page: centered, quiet, with
/// the name linking to GitHub and the coffee cup to the tip jar. Links
/// open in the link overlay above the dashboard, like a dashboard link
/// does. Loading them into the kiosk view itself replaced the dashboard
/// page and took the Voice Satellite session down with it.
class _MadeByFooter extends StatelessWidget {
  const _MadeByFooter({required this.container});

  final AppContainer container;

  void _open(BuildContext context, String url) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    container.browser.showLinkOverlay(url);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final link = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w600,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(Ks.inset, 18, Ks.inset, 10),
      // scaleDown: the line is a touch wider than a phone pane, and an
      // overflowing Row clips at the right edge and loses its centering.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ...l10n(context)
                .settingsMadeBy('{heart}', '{author}')
                .split(
                  RegExp(r'(?=\{heart\}|\{author\})|(?<=\{heart\}|\{author\})'),
                )
                .where((part) => part.isNotEmpty)
                .map(
                  (part) => switch (part) {
                    '{heart}' => const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 1),
                      child: Icon(
                        Icons.favorite,
                        size: 15,
                        color: Color(0xFFE86A6A),
                      ),
                    ),
                    '{author}' => InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () =>
                          _open(context, 'https://github.com/jxlarrea'),
                      child: Text('Xavier Larrea', style: link),
                    ),
                    _ => Text(part, style: muted),
                  },
                ),
            Text(' \u00b7 \u2615 ', style: muted),
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => _open(context, 'https://buymeacoffee.com/jxlarrea'),
              child: Text(l10n(context).settingsBuyCoffee, style: link),
            ),
          ],
        ),
      ),
    );
  }
}

/// Wording for the Microphone settings group, shared with the remote admin
/// (which carries its own copy in the HTML).
const _micGroupNote =
    'Adjust capture for your microphone and room. Test wake words and voice '
    'interactions after changing these settings.';

const _permissionsGroupNote =
    'Grants are given on this device, so each button opens an Android '
    'dialog or settings screen here. Some brands add their own battery or '
    'autostart manager on top, which Android cannot report.';

/// A microphone or speaker picker over the live device list ([def] selects
/// which). Options come from getAudioDevices at open; the stored value is
/// AudioRouting's stable selector, so a device that is currently off still
/// shows (by the name embedded in its selector) instead of being silently
/// forgotten.
class AudioDeviceTile extends StatefulWidget {
  const AudioDeviceTile({
    super.key,
    required this.container,
    required this.def,
    required this.inputs,
  });

  final AppContainer container;
  final SettingDef<String> def;

  /// True lists capture devices, false playback devices.
  final bool inputs;

  @override
  State<AudioDeviceTile> createState() => _AudioDeviceTileState();
}

class _AudioDeviceTileState extends State<AudioDeviceTile> {
  List<(String, String)>? _devices; // (selector, label), null while loading
  StreamSubscription<AudioDevicesChanged>? _hotplug;

  @override
  void initState() {
    super.initState();
    _load();
    // A Bluetooth headset connecting while this page is open should appear
    // without reopening settings.
    _hotplug = widget.container.bus.on<AudioDevicesChanged>().listen(
      (_) => _load(),
    );
  }

  @override
  void dispose() {
    _hotplug?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final result = await widget.container.commands.execute(
      'getAudioDevices',
      const {},
    );
    if (!mounted) return;
    final data = result.data;
    final list = (data is Map
        ? data[widget.inputs ? 'inputs' : 'outputs']
        : null);
    setState(() {
      _devices = [
        if (list is List)
          for (final d in list)
            if (d is Map) ('${d['selector']}', '${d['label']}'),
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.container;
    final current = c.settings.get(widget.def);
    final devices = _devices;
    final options = <(String, String)>[
      ('', screenAudioText(context, 'Automatic')),
      ...?devices,
      // A configured device that is not present right now: keep it choosable
      // (it comes back when the device does), named from its selector.
      if (devices != null &&
          current.isNotEmpty &&
          !devices.any((d) => d.$1 == current))
        (
          current,
          l10n(context).screenAudioDisconnected(
            current.split('|').length > 2 && current.split('|')[2].isNotEmpty
                ? current.split('|')[2]
                : screenAudioText(context, 'Selected device'),
          ),
        ),
    ];
    if (devices == null) {
      return ListTile(
        title: Text(
          screenAudioText(context, widget.def.localizedTitle(context)),
        ),
        subtitle: Text(
          screenAudioText(context, widget.def.localizedDescription(context)),
        ),
        trailing: const Text('…'),
      );
    }
    return DropdownRow<String>(
      title: screenAudioText(context, widget.def.localizedTitle(context)),
      description: screenAudioText(
        context,
        widget.def.localizedDescription(context),
      ),
      value: options.any((o) => o.$1 == current) ? current : '',
      options: options,
      onChanged: (v) async {
        if (v == null) return;
        await c.settings.setFromJson(widget.def.key, v);
        if (mounted) setState(() {});
      },
    );
  }
}

/// The capture channel of a multichannel microphone, in the Microphone
/// settings group. Hand-built because the option list is live hardware: the
/// row only exists while the selected microphone reports more than one
/// channel, and the options run to its count. Downmix (every channel
/// averaged by the platform) is the default and the app's historical
/// behavior; arrays like the reSpeaker XVF3800 reserve a channel for
/// recognition engines, and picking it keeps the call-processed channel out
/// of the wake models.
class MicChannelTile extends StatefulWidget {
  const MicChannelTile({super.key, required this.container});

  final AppContainer container;

  @override
  State<MicChannelTile> createState() => _MicChannelTileState();
}

class _MicChannelTileState extends State<MicChannelTile> {
  int _channels = 0; // of the selected mic; below 2 renders nothing

  StreamSubscription<AudioDevicesChanged>? _hotplug;
  StreamSubscription<SettingChanged>? _selection;

  @override
  void initState() {
    super.initState();
    _load();
    // Both the hardware changing under the selection and the selection
    // itself: the row follows whichever microphone capture would use now.
    _hotplug = widget.container.bus.on<AudioDevicesChanged>().listen(
      (_) => _load(),
    );
    _selection = widget.container.bus.on<SettingChanged>().listen((e) {
      if (e.key == audioMicDevice.key) _load();
    });
  }

  @override
  void dispose() {
    _hotplug?.cancel();
    _selection?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final c = widget.container;
    final selected = c.settings.get(audioMicDevice);
    var channels = 0;
    // Only a USB microphone array: capture ignores a pick on any other.
    if (isUsbInput(selected)) {
      final result = await c.commands.execute('getAudioDevices', const {});
      final data = result.data;
      final list = data is Map ? data['inputs'] : null;
      if (list is List) {
        for (final d in list) {
          if (d is Map && '${d['selector']}' == selected) {
            channels = (d['channels'] as num?)?.toInt() ?? 0;
          }
        }
      }
    }
    if (!mounted) return;
    setState(() => _channels = channels);
  }

  @override
  Widget build(BuildContext context) {
    if (_channels < 2) return const SizedBox.shrink();
    final c = widget.container;
    final current = c.settings.get(micChannel).toInt();
    final options = <(num, String)>[
      (0, screenAudioText(context, 'Downmix (default)')),
      for (var i = 1; i <= _channels; i++)
        (i, l10n(context).screenAudioChannel('$i')),
      // A stored channel beyond what the mic reports stays visible instead
      // of masquerading as another option; capture falls back to the mono
      // downmix until it is repicked.
      if (current > _channels)
        (current, l10n(context).screenAudioChannelMissing('$current')),
    ];
    return DropdownRow<num>(
      title: screenAudioText(context, micChannel.title),
      description: screenAudioText(context, micChannel.description),
      value: current,
      options: options,
      onChanged: (v) async {
        if (v == null) return;
        await c.settings.setFromJson(micChannel.key, v);
        if (mounted) setState(() {});
      },
    );
  }
}

/// A microphone selector ("type|address|name") of a USB input, the only
/// kind a channel pick applies to (MicRecorder.kt).
bool isUsbInput(String selector) {
  final type = int.tryParse(selector.split('|').first);
  // AudioDeviceInfo.TYPE_USB_DEVICE, TYPE_USB_ACCESSORY, TYPE_USB_HEADSET.
  return type == 11 || type == 12 || type == 22;
}

/// Every OS grant the app can use, in one list, on the Device page (issue
/// #156).
///
/// The per-feature groups elsewhere are deliberately narrow: they show what
/// the feature being configured needs, right where it is configured. The cost
/// is that a grant no enabled feature asks for is reachable from nowhere —
/// the battery exemption used to appear only under background wake-word
/// listening, so a kiosk with no voice at all could not find the one grant
/// that keeps its Home Assistant connection alive in Doze, which is the
/// report this list comes from.
///
/// Three states rather than two, because a flat granted/missing list would
/// paint half the rows red on any setup that does not use every feature:
///   * granted — held, nothing to do
///   * missing — not held AND something currently switched on needs it, so
///     something is broken right now
///   * not granted — not held and nothing needs it yet; muted, still
///     grantable, so anything can be given ahead of turning its feature on
///
/// Read on build and again on resume: these are Android dialogs and settings
/// screens that report nothing back, so returning to the app is the only
/// reliable moment to re-read them.
/// The Kiosk Satellite Service's live status: whether it runs and holds its
/// foreground exemption, the types it declares, and its locks. Polled while
/// the page is up; the rows come from native state, so they say what the
/// service is doing rather than what the app last asked of it.
class _ServiceStatusTile extends StatefulWidget {
  const _ServiceStatusTile({required this.container});

  final AppContainer container;

  @override
  State<_ServiceStatusTile> createState() => _ServiceStatusTileState();
}

class _ServiceStatusTileState extends State<_ServiceStatusTile> {
  Map<String, Object?>? _status;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    // After the first frame: the route check in _refresh reads an
    // inherited widget, which initState may not.
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    _poll = Timer.periodic(Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    // A pushed page leaves this one mounted underneath; nothing to show.
    if (ModalRoute.of(context)?.isCurrent == false) return;
    Map<String, Object?>? status;
    try {
      status = await widget.container.service.status();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _status = status);
  }

  static String _uptime(Object? ms) {
    if (ms is! num) return '';
    var s = ms ~/ 1000;
    final d = s ~/ 86400;
    final h = (s % 86400) ~/ 3600;
    final m = (s % 3600) ~/ 60;
    s = s % 60;
    if (d > 0) return '${d}d ${h}h';
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m';
    return '${s}s';
  }

  Widget _row(String title, String subtitle, {IconData? icon, bool? ok}) {
    final theme = Theme.of(context);
    return ListTile(
      leading: icon == null
          ? null
          : Icon(icon, color: ok == false ? theme.colorScheme.error : null),
      title: Text(deviceText(context, title)),
      subtitle: Text(deviceText(context, subtitle)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = _status;
    if (st == null) {
      return ListTile(
        title: Text(deviceText(context, 'Service')),
        subtitle: Text(deviceText(context, 'Reading…')),
      );
    }
    final running = st['running'] == true;
    final foreground = st['foreground'] == true;
    final error = st['error'] as String?;
    final types = (st['types'] as List?)?.cast<String>() ?? <String>[];
    final ok = running && foreground;
    final up = _uptime(st['uptimeMs']);
    return Column(
      children: separatedRows([
        _row(
          deviceText(context, 'Service'),
          !running
              ? (error == null
                    ? deviceText(context, 'Stopped.')
                    : l10n(context).deviceServiceStopped(error))
              : foreground
              ? (up.isEmpty
                    ? deviceText(context, 'Running.')
                    : l10n(context).deviceServiceRunning(up))
              : deviceText(
                  context,
                  'Running without the foreground exemption.',
                ),
          icon: ok ? Icons.check_circle_outline : Icons.error_outline,
          ok: ok,
        ),
        _row(
          deviceText(context, 'Foreground service types'),
          types.isEmpty
              ? deviceText(context, 'None declared.')
              : types.join(', '),
        ),
        _row(
          deviceText(context, 'CPU wake lock'),
          st['cpuLockSuppressed'] == true
              ? deviceText(context, 'Off: released by Battery Saver Mode.')
              : st['cpuAwake'] == false
              ? deviceText(context, 'Off: the setting below is off.')
              : st['cpuLockHeld'] == true
              ? deviceText(context, 'Held: the screen is off.')
              : st['screenInteractive'] != false
              ? deviceText(context, 'Released while the screen is on.')
              : deviceText(context, 'Not held.'),
        ),
        _row(
          deviceText(context, 'Wi-Fi lock'),
          st['wifiLockSuppressed'] == true
              ? deviceText(context, 'Off: released by Battery Saver Mode.')
              : st['wifiLockHeld'] == true
              ? deviceText(
                  context,
                  'Held: the radio stays out of power saving.',
                )
              : deviceText(context, 'Not held.'),
        ),
        _row(
          deviceText(context, 'Notification'),
          st['notificationsEnabled'] == false
              ? deviceText(
                  context,
                  'Hidden: notifications are turned off for the app. The '
                  'service runs regardless.',
                )
              : deviceText(
                  context,
                  'Shown in the notification shade while the service runs.',
                ),
        ),
      ]),
    );
  }
}

/// Live status card for Battery Saver Mode when enabled.
class _BatterySaverStatusCard extends StatefulWidget {
  const _BatterySaverStatusCard({required this.container});

  final AppContainer container;

  @override
  State<_BatterySaverStatusCard> createState() =>
      _BatterySaverStatusCardState();
}

class _BatterySaverStatusCardState extends State<_BatterySaverStatusCard> {
  StreamSubscription<Object?>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.container.bus.on<BatterySaverChanged>().listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.container.batterySaver.state;
    final paused = st.pausedWhilePlugged;
    final levelSuffix = st.batteryLevel != null ? ' (${st.batteryLevel}%)' : '';
    return SettingsCard(
      children: [
        ListTile(
          leading: Icon(
            paused ? Icons.power_outlined : Icons.battery_saver_outlined,
          ),
          title: Text(
            '${deviceText(context, 'Battery Saver status')}$levelSuffix',
          ),
          subtitle: Text(
            deviceText(
              context,
              paused
                  ? 'Paused while plugged in at or above the minimum battery '
                        'level.'
                  : 'Active. Selected locks and background features follow '
                        'Battery Saver Mode.',
            ),
          ),
        ),
      ],
    );
  }
}

/// What the service is being kept alive for: one row per reason, read from
/// the manager, which recomputes them on every relevant settings change.
class _ServiceReasonsTile extends StatelessWidget {
  const _ServiceReasonsTile({required this.container});

  final AppContainer container;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: separatedRows([
        for (final reason in container.service.reasons)
          ListTile(
            title: Text(deviceText(context, reason.title)),
            subtitle: Text(deviceText(context, reason.detail)),
          ),
      ]),
    );
  }
}

/// The grants the service needs for what it is doing right now, in the
/// Permissions Manager's three states. The three it needs whatever runs are
/// always listed; a feature's grant appears only while that feature is one
/// of the reasons.
class _ServicePermissionsTile extends StatefulWidget {
  const _ServicePermissionsTile({required this.container});

  final AppContainer container;

  @override
  State<_ServicePermissionsTile> createState() =>
      _ServicePermissionsTileState();
}

class _ServicePermissionsTileState extends State<_ServicePermissionsTile>
    with WidgetsBindingObserver {
  SystemPermissions? _perms;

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

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    SystemPermissions? perms;
    try {
      perms = await SystemPermissions.read();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _perms = perms);
  }

  Widget _row({
    required bool? granted,
    required bool needed,
    required IconData missingIcon,
    required String title,
    required String held,
    required String missing,
    required String idle,
    required Future<void> Function() onGrant,
    String action = 'Grant',
    // The device has no screen for the grant: the hint (an adb command)
    // stands in for the button, and the row is not painted as an error
    // nobody at the tablet can fix.
    String? adbHint,
  }) {
    final theme = Theme.of(context);
    final ok = granted == true;
    final muted = theme.colorScheme.onSurfaceVariant;
    final urgent = needed && adbHint == null;
    return SettingsRow(
      leading: Icon(
        ok ? Icons.check_circle_outline : missingIcon,
        color: ok
            ? null
            : urgent
            ? theme.colorScheme.error
            : muted,
      ),
      title: Text(deviceText(context, title)),
      subtitle: Text(
        deviceText(context, ok ? held : adbHint ?? (needed ? missing : idle)),
        style: ok || urgent ? null : TextStyle(color: muted),
      ),
      trailing: ok || adbHint != null
          ? null
          : TextButton(
              onPressed: () async {
                await onGrant();
                await _refresh();
              },
              child: Text(deviceText(context, action)),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = widget.container.service;
    final needed = service.neededGrants();
    final reasons = {for (final r in service.reasons) r.id};
    final perms = _perms;
    final micBlocked = perms?.microphoneBlocked == true;
    return Column(
      children: separatedRows([
        _row(
          granted: perms?.batteryUnrestricted,
          needed: needed['batteryUnrestricted'] == true,
          missingIcon: Icons.battery_alert_outlined,
          title: 'Unrestricted battery',
          held:
              'Allows the process to run in the background without being paused or killed.',
          missing:
              'Android may pause the app when the screen is off, dropping '
              'the Home Assistant connection and the ESPHome entities with it.',
          idle: '',
          onGrant: BackgroundListening.requestBatteryUnrestricted,
          adbHint: perms?.batteryRequestable == false ? batteryAdbHint : null,
        ),
        _row(
          granted: perms?.displayOverOtherApps,
          needed: needed['displayOverOtherApps'] == true,
          missingIcon: Icons.open_in_new_off_outlined,
          title: 'Display over other apps',
          held: 'Kiosk Satellite can bring itself back in the foreground.',
          missing:
              'Without this the service cannot relaunch the kiosk after a '
              'crash or a close from recents.',
          idle: 'Needed to relaunch the kiosk after a crash.',
          onGrant: () => requestOsPermission(Permission.systemAlertWindow),
          adbHint: perms?.overlayRequestable == false ? overlayAdbHint : null,
        ),
        _row(
          granted: perms?.notification,
          needed: needed['notification'] == true,
          missingIcon: Icons.notifications_off_outlined,
          title: 'Notifications',
          held:
              "Allows the Kiosk Satellite Service's ongoing notification, "
              'which says what it is keeping alive.',
          missing:
              "Needed to show the Kiosk Satellite Service's ongoing notification.",
          idle: '',
          onGrant: () => ensureOsPermission(Permission.notification),
        ),
        if (reasons.contains('listening'))
          _row(
            granted: perms?.microphone,
            needed: needed['microphone'] == true,
            missingIcon: Icons.mic_off_outlined,
            title: 'Microphone',
            held:
                'Allows microphone usage for wake word detection, speech to text and intercom calls.',
            missing: micBlocked
                ? 'Blocked. Android will not ask again, so allow it in the '
                      'app settings.'
                : 'Background listening is on and nothing is listening.',
            idle: 'Needed by background listening.',
            action: micBlocked ? 'App settings' : 'Grant',
            onGrant: () async {
              if (micBlocked) {
                await openOsAppSettings();
              } else {
                await ensureOsPermission(Permission.microphone);
              }
            },
          ),
        if (reasons.contains('camera'))
          _row(
            granted: perms?.camera,
            needed: needed['camera'] == true,
            missingIcon: Icons.videocam_off_outlined,
            title: 'Camera',
            held: 'Motion detection and snapshots can use the camera.',
            missing: 'The camera is switched on and cannot be opened.',
            idle: 'Needed by motion detection.',
            onGrant: () => ensureOsPermission(Permission.camera),
          ),
        if (reasons.contains('bluetooth'))
          _row(
            granted: perms == null
                ? null
                : perms.bluetooth &&
                      (!reasons.contains('ibeacon') ||
                          perms.bluetoothAdvertise),
            needed:
                needed['bluetooth'] == true ||
                needed['bluetoothAdvertise'] == true,
            missingIcon: Icons.bluetooth_disabled_outlined,
            title: 'Nearby devices',
            held: 'The Bluetooth proxy can scan for nearby devices.',
            missing: perms?.bluetoothPair == false
                ? 'The Bluetooth proxy is switched on and cannot scan.'
                : reasons.contains('ibeacon') &&
                      perms?.bluetoothAdvertise == false
                ? 'iBeacon is switched on and cannot broadcast.'
                : perms?.location == false
                ? 'Bluetooth scanning needs the Location permission.'
                : 'Location is off in the device settings, so Bluetooth '
                      'scanning finds nothing.',
            idle: 'Needed by the Bluetooth proxy to scan for devices.',
            onGrant: () async {
              await SystemPermissions.requestBluetooth();
              widget.container.btProxy.syncIBeacon();
            },
          )
        else if (reasons.contains('ibeacon'))
          _row(
            granted: perms?.bluetoothAdvertise,
            needed: needed['bluetoothAdvertise'] == true,
            missingIcon: Icons.bluetooth_disabled_outlined,
            title: 'Nearby devices',
            held: 'Allows Bluetooth LE iBeacon broadcasts.',
            missing: 'iBeacon is switched on and cannot broadcast.',
            idle: 'Needed by iBeacon to broadcast.',
            onGrant: () async {
              await SystemPermissions.requestBluetoothAdvertise();
              widget.container.btProxy.syncIBeacon();
            },
          ),
      ]),
    );
  }
}

class _DevicePermissionsTile extends StatefulWidget {
  const _DevicePermissionsTile({required this.container});

  final AppContainer container;

  @override
  State<_DevicePermissionsTile> createState() => _DevicePermissionsTileState();
}

class _DevicePermissionsTileState extends State<_DevicePermissionsTile>
    with WidgetsBindingObserver {
  SystemPermissions? _perms;
  bool? _uiGuard;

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

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    SystemPermissions? perms;
    bool? uiGuard;
    try {
      perms = await SystemPermissions.read();
    } catch (_) {}
    try {
      uiGuard = await widget.container.kiosk.uiGuardEnabled();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _perms = perms;
      _uiGuard = uiGuard;
    });
  }

  /// One grant. [needed] drives the middle state: not held and needed reads
  /// as an error, not held and unneeded stays muted and merely informative.
  Widget _row({
    required bool? granted,
    required bool needed,
    required IconData missingIcon,
    required String title,
    required String held,
    required String missing,
    required String idle,
    required Future<void> Function() onGrant,
    String action = 'Grant',
    // The device has no screen for the grant: the hint (an adb command)
    // stands in for the button, and the row is not painted as an error
    // nobody at the tablet can fix.
    String? adbHint,
  }) {
    final theme = Theme.of(context);
    final ok = granted == true;
    final muted = theme.colorScheme.onSurfaceVariant;
    final urgent = needed && adbHint == null;
    return SettingsRow(
      leading: Icon(
        ok ? Icons.check_circle_outline : missingIcon,
        color: ok
            ? null
            : urgent
            ? theme.colorScheme.error
            : muted,
      ),
      title: Text(deviceText(context, title)),
      subtitle: Text(
        deviceText(context, ok ? held : adbHint ?? (needed ? missing : idle)),
        style: ok || urgent ? null : TextStyle(color: muted),
      ),
      trailing: ok || adbHint != null
          ? null
          : TextButton(
              onPressed: () async {
                await onGrant();
                await _refresh();
              },
              child: Text(deviceText(context, action)),
            ),
    );
  }

  Future<void> _requestVia(String which) async {
    await widget.container.commands.execute('requestOsPermissions', {
      'which': [which],
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.container.settings;
    final perms = _perms;
    final listening = widget.container.wakeWord.inUse;
    final background = listening && settings.get(wakeWordBackground);
    final micBlocked = perms?.microphoneBlocked == true;
    return Column(
      children: separatedRows([
        _row(
          granted: perms?.microphone,
          needed: listening,
          missingIcon: Icons.mic_off_outlined,
          title: devicePermissionDescriptions['microphone']!.title,
          held: devicePermissionDescriptions['microphone']!.description,
          missing: micBlocked
              ? 'Blocked. Android will not ask again, so allow it in the '
                    'app settings.'
              : 'Wake word detection is on and nothing is listening.',
          idle:
              'Needed by wake word detection, the intercom and pages that '
              'ask for the microphone.',
          action: micBlocked ? 'App settings' : 'Grant',
          onGrant: () async {
            if (micBlocked) {
              await openOsAppSettings();
            } else {
              await ensureOsPermission(Permission.microphone);
            }
          },
        ),
        // Always needed: the app keeps its Home Assistant and ESPHome
        // connections alive while the screen is off, and Doze is what stops
        // them. Nothing has to be switched on for this one to matter.
        _row(
          granted: perms?.batteryUnrestricted,
          needed: true,
          missingIcon: Icons.battery_alert_outlined,
          title: devicePermissionDescriptions['batteryUnrestricted']!.title,
          held:
              devicePermissionDescriptions['batteryUnrestricted']!.description,
          missing:
              'Android may pause the app when the screen is off, dropping '
              'the Home Assistant connection and the ESPHome entities with it.',
          idle: '',
          onGrant: BackgroundListening.requestBatteryUnrestricted,
          adbHint: perms?.batteryRequestable == false ? batteryAdbHint : null,
        ),
        if (perms?.hasCamera != false)
          _row(
            granted: perms?.camera,
            needed: settings.get(cameraEnabled),
            missingIcon: Icons.videocam_off_outlined,
            title: devicePermissionDescriptions['camera']!.title,
            held: devicePermissionDescriptions['camera']!.description,
            missing: 'The camera is switched on and cannot be opened.',
            idle:
                'Needed by motion detection, camera snapshots and pages '
                'that ask for the camera.',
            onGrant: () => ensureOsPermission(Permission.camera),
          ),
        if (perms?.hasBluetooth != false)
          Builder(
            builder: (_) {
              final proxyOn =
                  settings.get(esphomeEnabled) && settings.get(btproxyEnabled);
              final beaconOn = settings.get(ibeaconEnabled);
              final beaconOnly = beaconOn && !proxyOn;
              return _row(
                granted: perms == null
                    ? null
                    : beaconOnly
                    ? perms.bluetoothAdvertise
                    : beaconOn
                    ? perms.bluetooth && perms.bluetoothAdvertise
                    : perms.bluetooth,
                needed: proxyOn || beaconOn,
                missingIcon: Icons.bluetooth_disabled_outlined,
                title: devicePermissionDescriptions['bluetooth']!.title,
                held: beaconOnly
                    ? 'Allows Bluetooth LE iBeacon broadcasts.'
                    : devicePermissionDescriptions['bluetooth']!.description,
                missing: beaconOnly
                    ? 'iBeacon is switched on and cannot broadcast.'
                    : perms?.bluetoothPair == false
                    ? 'The Bluetooth proxy is switched on and cannot scan.'
                    : beaconOn && perms?.bluetoothAdvertise == false
                    ? 'iBeacon is switched on and cannot broadcast.'
                    : perms?.location == false
                    ? 'Bluetooth scanning needs the Location permission.'
                    : 'Location is off in the device settings, so Bluetooth '
                          'scanning finds nothing.',
                idle: 'Needed by the Bluetooth proxy to scan for devices.',
                onGrant: () async {
                  if (beaconOnly) {
                    await SystemPermissions.requestBluetoothAdvertise();
                  } else {
                    await SystemPermissions.requestBluetooth();
                  }
                  widget.container.btProxy.syncIBeacon();
                },
              );
            },
          ),
        _row(
          granted: perms?.notification,
          // The service's notification is part of every install's deal.
          needed: true,
          missingIcon: Icons.notifications_off_outlined,
          title: devicePermissionDescriptions['notification']!.title,
          held: devicePermissionDescriptions['notification']!.description,
          missing:
              "Needed to show the Kiosk Satellite Service's ongoing notification.",
          idle: '',
          onGrant: () => ensureOsPermission(Permission.notification),
        ),
        _row(
          granted: perms?.displayOverOtherApps,
          needed:
              background ||
              settings.get(autoReloadOnError) ||
              settings.get(kioskStartOnBoot) ||
              settings.get(kioskDisableStatusBar),
          missingIcon: Icons.open_in_new_off_outlined,
          title: devicePermissionDescriptions['displayOverOtherApps']!.title,
          held:
              devicePermissionDescriptions['displayOverOtherApps']!.description,
          missing:
              'Without this the app cannot reopen itself after a crash, an '
              'update or a wake word heard behind another app.',
          idle:
              'Lets the app bring itself back to the front, and the '
              'lockdown shield cover the whole screen.',
          onGrant: () => requestOsPermission(Permission.systemAlertWindow),
          adbHint: perms?.overlayRequestable == false ? overlayAdbHint : null,
        ),
        _row(
          granted: perms?.writeSettings,
          needed:
              settings.get(setBrightnessOnLaunch) ||
              settings.get(screensaverBrightnessEnabled) ||
              settings.get(adaptiveBrightness),
          missingIcon: Icons.brightness_6_outlined,
          title: devicePermissionDescriptions['writeSettings']!.title,
          held: devicePermissionDescriptions['writeSettings']!.description,
          missing:
              'Brightness only dims the app window, so the panel and Home '
              'Assistant never see the change.',
          idle:
              "Needed to set the panel's real brightness rather than "
              'dimming the app window.',
          onGrant: () => _requestVia('writeSettings'),
          adbHint: perms?.writeSettingsRequestable == false
              ? writeSettingsAdbHint
              : null,
        ),
        _row(
          granted: _uiGuard,
          needed:
              settings.get(kioskEnabled) && settings.get(kioskDisableStatusBar),
          missingIcon: Icons.shield_outlined,
          title: devicePermissionDescriptions['uiGuard']!.title,
          held: devicePermissionDescriptions['uiGuard']!.description,
          missing:
              'The notification shade and recents stay reachable. Enable '
              'Kiosk Satellite under Accessibility.',
          idle:
              'Closes the notification shade and recents while kiosk mode '
              'protects the screen.',
          action: 'Enable',
          onGrant: widget.container.kiosk.openUiGuardSettings,
          adbHint: perms?.uiGuardRequestable == false ? uiGuardAdbHint : null,
        ),
        // Never marked needed: the Screen entity falls back to a dark
        // panel without it, which is a lesser version of
        // the feature rather than a broken one.
        _row(
          granted: perms?.deviceAdmin,
          needed: false,
          missingIcon: Icons.admin_panel_settings_outlined,
          title: devicePermissionDescriptions['deviceAdmin']!.title,
          held: devicePermissionDescriptions['deviceAdmin']!.description,
          missing: '',
          idle:
              'Lets Screen off power the panel down instead of only '
              'blacking it out.',
          action: 'Enable',
          onGrant: () => _requestVia('deviceAdmin'),
          adbHint: perms?.deviceAdminRequestable == false
              ? deviceAdminAdbHint
              : null,
        ),
        // Same shape as Device admin: without it the File Manager still
        // works on the app's own folder, a lesser version of the feature
        // rather than a broken one.
        _row(
          granted: perms?.allFiles,
          needed: false,
          missingIcon: Icons.folder_off_outlined,
          title: devicePermissionDescriptions['allFiles']!.title,
          held: devicePermissionDescriptions['allFiles']!.description,
          missing: '',
          idle:
              'Lets the File Manager browse the shared storage instead of '
              'only the app folder.',
          onGrant: () => _requestVia('allFiles'),
          adbHint: perms?.allFilesRequestable == false ? allFilesAdbHint : null,
        ),
        // Same shape again: without it the Foreground app sensor still
        // reports Kiosk Satellite itself, it just cannot name other apps.
        _row(
          granted: perms?.usageAccess,
          needed: false,
          missingIcon: Icons.apps_outage,
          title: devicePermissionDescriptions['usageAccess']!.title,
          held: devicePermissionDescriptions['usageAccess']!.description,
          missing: '',
          idle:
              'Lets the Foreground app sensor name apps other than '
              'Kiosk Satellite.',
          onGrant: () => _requestVia('usageAccess'),
          adbHint: perms?.usageAccessRequestable == false
              ? usageAccessAdbHint
              : null,
        ),
        // The Local Media Session player reads other apps' sessions
        // through it, so it counts as missing only while it is picked.
        _row(
          granted: perms?.notificationAccess,
          needed: _localSessionPicked(widget.container),
          missingIcon: Icons.notifications_off_outlined,
          title: devicePermissionDescriptions['notificationAccess']!.title,
          held: devicePermissionDescriptions['notificationAccess']!.description,
          missing:
              'Without this Android lists no media sessions, so Now '
              'Playing cannot follow the apps playing on this device.',
          idle: 'Lets Now Playing follow the apps playing on this device.',
          onGrant: () => _requestVia('notificationAccess'),
          adbHint: perms?.notificationAccessRequestable == false
              ? notificationAccessAdbHint
              : null,
        ),
        // Pages ask for this themselves when they need it, and Bluetooth
        // scanning cannot run without it on any Android version: the scan
        // deliberately drops neverForLocation so beacon frames survive
        // (issue #246). The location sensors are the one native reader of
        // the position, and only while switched on (issue #363).
        _row(
          granted: perms?.location,
          needed:
              settings.get(btproxyEnabled) ||
              settings.get(locationEnabled) ||
              settings.get(webGeolocation) ||
              (settings.get(screensaverMode) == 'celestial' &&
                  settings.get(screensaverCelestialLocation) == 'gps'),
          missingIcon: Icons.location_off_outlined,
          title: devicePermissionDescriptions['location']!.title,
          held: devicePermissionDescriptions['location']!.description,
          missing:
              'Android will not deliver Bluetooth scan results without '
              'Location, and the location sensors cannot read the GPS '
              'receiver.',
          idle:
              'Used by pages that ask for your location, by Bluetooth '
              'scanning and by the ESPHome location sensors.',
          onGrant: SystemPermissions.requestLocation,
        ),
      ]),
    );
  }
}

/// Every OS grant the app needs, and whether it actually holds it.
///
/// Together and last, because they are one kind of thing: not preferences but
/// permissions, given on an Android screen, each of which silently stops
/// something working when it is missing. A row per grant, saying what breaks
/// rather than what it is called — "microphone" means nothing to someone
/// wondering why the wake word went quiet.
///
/// The microphone is always listed. The three background grants only appear
/// with the setting that needs them, because until then none of them applies.
class SystemPermissionsTile extends StatefulWidget {
  const SystemPermissionsTile({super.key, required this.container});

  final AppContainer container;

  @override
  State<SystemPermissionsTile> createState() => _SystemPermissionsTileState();
}

class _SystemPermissionsTileState extends State<SystemPermissionsTile>
    with WidgetsBindingObserver {
  /// Null until read, or when we could not read them at all — which is not
  /// the same as denied and must not be drawn as if it were.
  SystemPermissions? _perms;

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

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Every one of these is given on an OS screen that tells us nothing on the
    // way back, so re-read them when the user returns from one.
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    try {
      final perms = await SystemPermissions.read();
      if (!mounted) return;
      setState(() => _perms = perms);
    } catch (_) {
      if (!mounted) return;
      setState(() => _perms = null);
    }
  }

  /// One grant. [granted] null means we could not tell, which is not the same
  /// as denied and must not be drawn as if it were.
  Widget _row({
    required bool? granted,
    required IconData missingIcon,
    required String title,
    required String held,
    required String missing,
    required VoidCallback onGrant,
    String action = 'Grant',
  }) {
    final theme = Theme.of(context);
    return SettingsRow(
      leading: Icon(
        granted == true ? Icons.check_circle_outline : missingIcon,
        color: granted == true ? null : theme.colorScheme.error,
      ),
      title: Text(voiceText(context, title)),
      subtitle: Text(voiceText(context, granted == true ? held : missing)),
      trailing: granted == true
          ? null
          : TextButton(
              onPressed: onGrant,
              child: Text(voiceText(context, action)),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = widget.container.settings.get(wakeWordBackground);
    final perms = _perms;
    return Column(
      children: separatedRows([
        // Nothing else here matters without this one: no microphone, no wake
        // word, in the foreground or out of it.
        _row(
          granted: perms?.microphone,
          missingIcon: Icons.mic_off_outlined,
          title: 'Microphone',
          held: 'Wake word detection can hear you.',
          missing: perms?.microphoneBlocked == true
              ? 'Blocked. Android will not ask again, so allow it in the '
                    'app settings.'
              : 'Without this nothing is listening for the wake word.',
          action: perms?.microphoneBlocked == true ? 'App settings' : 'Grant',
          onGrant: () async {
            if (perms?.microphoneBlocked == true) {
              await openOsAppSettings();
            } else {
              await ensureOsPermission(Permission.microphone);
            }
            await _refresh();
          },
        ),
        if (background)
          _row(
            granted: perms?.displayOverOtherApps,
            missingIcon: Icons.open_in_new_off_outlined,
            title: 'Display over other apps',
            held: 'Kiosk Satellite can come forward when it hears you.',
            missing: 'Without this the wake word is heard and nothing happens.',
            onGrant: BackgroundListening.requestBringToFront,
          ),
        if (background)
          _row(
            granted: perms?.notification,
            missingIcon: Icons.notifications_off_outlined,
            title: 'Notifications',
            held:
                'The ongoing notification that enables background '
                'listening.',
            missing: 'Needed for background listening to work reliably.',
            onGrant: () async {
              await ensureOsPermission(Permission.notification);
              await _refresh();
            },
          ),
        if (background)
          _row(
            granted: perms?.batteryUnrestricted,
            missingIcon: Icons.battery_alert_outlined,
            title: 'Unrestricted battery',
            held: 'Android will leave the listener running.',
            missing: 'Without this the listener is stopped after a few hours.',
            onGrant: BackgroundListening.requestBatteryUnrestricted,
          ),
      ]),
    );
  }
}

/// The Bluetooth proxy's grant, in the per-feature shape Voice Satellite
/// and Kiosk Mode use: what the feature needs, where the feature lives.
/// The Device page's Permissions Manager stays the whole-app view.
/// The device-connection budget under the toggle that spends it. The
/// number comes from the running server (two slots on Android 11 and
/// older, three on newer stacks), so the row only renders while the
/// server runs with connections on.
class _BtSlotsHintRow extends StatefulWidget {
  const _BtSlotsHintRow({super.key, required this.container});

  final AppContainer container;

  @override
  State<_BtSlotsHintRow> createState() => _BtSlotsHintRowState();
}

class _BtSlotsHintRowState extends State<_BtSlotsHintRow> {
  int _slots = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // One quiet retry: a settings flip restarts the proxy (debounced), and
    // the first read can race the bounce.
    for (var attempt = 0; attempt < 2; attempt++) {
      final result = await widget.container.commands.execute(
        'esphomeStatus',
        const {},
      );
      final slots = result.ok && result.data is Map
          ? ((result.data as Map)['connectionSlots'] as num?)?.toInt() ?? 0
          : 0;
      if (slots > 0) {
        if (mounted) setState(() => _slots = slots);
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
      if (!mounted) return;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_slots <= 0 || !widget.container.settings.get(btproxyConnections)) {
      return const SizedBox.shrink();
    }
    return HintRow(l10n(context).esphomeSlots(_slots.toString()));
  }
}

/// The outcome of the real-MAC switch (issue #252): the adopted address, or
/// the fact that Android would not reveal one — in which case the switch
/// changed nothing and only this row says so. Where the hardware read
/// failed, the field for typing the address in follows (issue #300), and
/// stays while a typed address is in use so it can be corrected or cleared.
/// Rebuilt under a fresh key on every page change, so the row answers for
/// the switch and the field as they are now.
class _RealMacStatusRow extends StatefulWidget {
  const _RealMacStatusRow({
    super.key,
    required this.container,
    required this.onChanged,
  });

  final AppContainer container;
  final VoidCallback onChanged;

  @override
  State<_RealMacStatusRow> createState() => _RealMacStatusRowState();
}

class _RealMacStatusRowState extends State<_RealMacStatusRow> {
  WifiMacIdentity? _identity;

  @override
  void initState() {
    super.initState();
    wifiMacIdentity(widget.container.settings).then((identity) {
      if (mounted) setState(() => _identity = identity);
    });
  }

  @override
  Widget build(BuildContext context) {
    final identity = _identity;
    if (identity == null) return const SizedBox.shrink();
    final field = SettingTile(
      container: widget.container,
      def: esphomeMacOverride,
      onChanged: widget.onChanged,
    );
    return switch (identity.source) {
      WifiMacSource.hardware => HintRow(
        l10n(context).esphomeMacHardware(identity.mac!),
      ),
      WifiMacSource.manual => Column(
        children: [
          HintRow(l10n(context).esphomeMacManual(identity.mac!)),
          field,
        ],
      ),
      WifiMacSource.none => Column(
        children: [
          WarnRow(
            esphomeText(
              context,
              "Android will not reveal this device's hardware address.",
            ),
          ),
          field,
        ],
      ),
    };
  }
}

/// The GPS Sensor page's Required system permissions group (issue #363):
/// one row, the location grant plus the system-wide location switch,
/// which is what the receiver needs before it reads anything. Grant runs
/// the dialog, then the OS location settings screen when the switch is
/// what is off, and nudges the location manager so a stream refused for
/// the missing grant comes up at once. The Celestial screensaver's GPS
/// source and Web Browsing's HTML5 Geolocation show the same row with their
/// own lines.
class _LocationPermissionsTile extends StatefulWidget {
  const _LocationPermissionsTile({
    required this.container,
    this.use = _LocationUse.sensors,
  });

  final AppContainer container;

  /// What reads the position, which the held and missing lines name.
  final _LocationUse use;

  @override
  State<_LocationPermissionsTile> createState() =>
      _LocationPermissionsTileState();
}

/// Who a [_LocationPermissionsTile] answers for: the ESPHome location
/// sensors, the Celestial sky or the pages of the web views.
enum _LocationUse { sensors, sky, pages }

class _LocationPermissionsTileState extends State<_LocationPermissionsTile>
    with WidgetsBindingObserver {
  SystemPermissions? _perms;
  bool _failed = false;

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

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The dialog reports nothing on the way back; re-read on return.
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    try {
      final perms = await SystemPermissions.read();
      if (!mounted) return;
      setState(() {
        _perms = perms;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
    widget.container.location.sync();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final perms = _perms;
    final granted = _failed
        ? null
        : perms == null
        ? null
        : perms.location && perms.locationServicesOn;
    return SettingsRow(
      leading: Icon(
        granted == true
            ? Icons.check_circle_outline
            : Icons.location_off_outlined,
        color: granted == true ? null : theme.colorScheme.error,
      ),
      title: Text(esphomeText(context, 'Location')),
      subtitle: Text(
        perms != null && !perms.location && perms.locationApproximate
            ? esphomeText(
                context,
                'Only approximate location is allowed, and the GPS receiver '
                'needs precise location.',
              )
            : perms == null || !perms.location
            ? switch (widget.use) {
                _LocationUse.sky => screensaverText(
                  context,
                  'Without this the GPS receiver cannot be read and the '
                  'sky has no location.',
                ),
                _LocationUse.pages => settingsPageText(
                  context,
                  'Browser',
                  'Without this pages cannot read the device location.',
                ),
                _LocationUse.sensors => esphomeText(
                  context,
                  'Without this the GPS receiver cannot be read and the '
                  'location sensors stay unknown.',
                ),
              }
            : !perms.locationServicesOn
            ? esphomeText(
                context,
                'Location is off in the device settings, so the receiver '
                'delivers nothing.',
              )
            : switch (widget.use) {
                _LocationUse.sky => screensaverText(
                  context,
                  'The sky can follow the GPS receiver.',
                ),
                _LocationUse.pages => settingsPageText(
                  context,
                  'Browser',
                  'Pages can read the device location.',
                ),
                _LocationUse.sensors => esphomeText(
                  context,
                  'The location sensors can read the GPS receiver.',
                ),
              },
      ),
      trailing: granted == true
          ? null
          : TextButton(
              onPressed: () async {
                await SystemPermissions.requestLocation();
                await _refresh();
              },
              child: Text(esphomeText(context, 'Grant')),
            ),
    );
  }
}

/// The last coordinates under the Report location switch, refreshed every
/// few seconds while the page is open: the coordinates on the right with
/// accuracy and age under the name, or why there are none yet (the grant,
/// the receiver, a cold start).
class _LocationStatusRow extends StatefulWidget {
  const _LocationStatusRow({required this.container});

  final AppContainer container;

  @override
  State<_LocationStatusRow> createState() => _LocationStatusRowState();
}

class _LocationStatusRowState extends State<_LocationStatusRow> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final location = widget.container.location;
    final fix = location.last;
    final String text;
    String? coordinates;
    if (!location.enabled) {
      text = esphomeText(context, 'Off.');
    } else if (location.error != null) {
      text = esphomeError(context, location.error!);
    } else if (fix == null) {
      text = esphomeText(
        context,
        'Waiting for the first fix. A cold start under open sky can '
        'take a few minutes.',
      );
    } else {
      final age = DateTime.now().toUtc().difference(fix.time);
      final ago = age.inSeconds < 60
          ? l10n(context).esphomeSecondsAgo(age.inSeconds.toString())
          : age.inMinutes < 60
          ? l10n(context).esphomeMinutesAgo(age.inMinutes.toString())
          : l10n(context).esphomeHoursAgo(age.inHours.toString());
      coordinates =
          '${fix.latitude.toStringAsFixed(5)}, '
          '${fix.longitude.toStringAsFixed(5)}';
      text =
          '${fix.accuracy == null ? '' : '±${fix.accuracy!.round()} m, '}'
          '$ago';
    }
    return SettingsRow(
      leading: const Icon(Icons.my_location_outlined),
      title: Text(esphomeText(context, 'Last coordinates')),
      subtitle: Text(text),
      trailing: coordinates == null ? null : Text(coordinates),
    );
  }
}

/// The Person Detection page's Required system permissions group
/// (discussion #353): one row, the READ_LOGS grant the device's sensor is
/// read through. No dialog can
/// give it, so the row shows the adb line while it is missing, and a
/// Restart button while it is granted but not yet in effect (the grant
/// reaches the process at its next start).
class _PersonSensorLogAccessTile extends StatefulWidget {
  const _PersonSensorLogAccessTile({required this.container});

  final AppContainer container;

  @override
  State<_PersonSensorLogAccessTile> createState() =>
      _PersonSensorLogAccessTileState();
}

class _PersonSensorLogAccessTileState extends State<_PersonSensorLogAccessTile>
    with WidgetsBindingObserver {
  LogAccess? _access;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    // The grant lands from a computer, not from this screen: re-read
    // while the page is open so the row flips on its own.
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    final access = await widget.container.personSensor.refreshAccess();
    if (!mounted) return;
    setState(() => _access = access);
    widget.container.personSensor.sync();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final access = _access;
    // Both: a grant revoked while the app runs leaves the process its log
    // group until the next start, and that is not Granted.
    final ok = access != null && access.granted && access.effective;
    return SettingsRow(
      leading: Icon(
        ok ? Icons.check_circle_outline : Icons.article_outlined,
        color: ok ? null : theme.colorScheme.error,
      ),
      title: Text(screensaverText(context, 'Log access')),
      subtitle: Text(
        access == null
            ? screensaverText(context, 'Checking...')
            : ok
            ? screensaverText(
                context,
                "The device's person sensor can be read.",
              )
            : access.granted
            ? screensaverText(
                context,
                'Granted. Restart Kiosk Satellite to apply it.',
              )
            : screensaverText(
                context,
                "This permission can only be granted via ADB. The Meta Portal doc has the full command. Restart Kiosk Satellite afterwards.",
              ),
      ),
      trailing: access != null && access.granted && !ok
          ? TextButton(
              onPressed: () =>
                  widget.container.commands.execute('restartApp', const {}),
              child: Text(screensaverText(context, 'Restart')),
            )
          : null,
    );
  }
}

/// What the device's person sensor reports, under Dismiss on person,
/// refreshed every few seconds while the page is open: someone in view or not with the age
/// of the last heartbeat, or why nothing is being read (off, the grant, a
/// tail waiting for its first beat). While the tail is attached, an AI
/// logging row under it says whether the Portal's AI metrics frames lead
/// (issue #2015), with a button to Meta's AI service while they do not.
class _PersonSensorStatusRow extends StatefulWidget {
  const _PersonSensorStatusRow({required this.container});

  final AppContainer container;

  @override
  State<_PersonSensorStatusRow> createState() => _PersonSensorStatusRowState();
}

class _PersonSensorStatusRowState extends State<_PersonSensorStatusRow> {
  Timer? _timer;
  StreamSubscription<PersonSensorChanged>? _changes;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
    // The AI metrics frames change the reading within a second, faster
    // than the timer.
    _changes = widget.container.bus.on<PersonSensorChanged>().listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _changes?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sensor = widget.container.personSensor;
    final String text;
    String? value;
    if (!sensor.wanted) {
      text = screensaverText(context, 'Off.');
    } else if (sensor.error != null) {
      text = screensaverText(context, sensor.error!);
    } else if (!sensor.running) {
      text = screensaverText(context, 'Starting...');
    } else if (sensor.frames) {
      text = l10n(
        context,
      ).screensaverDetectionPeopleInView('${sensor.people ?? 0}');
      value = sensor.present
          ? screensaverText(context, 'Detected')
          : l10n(context).screensaverDetectionClear;
    } else if (sensor.lastBeat == null) {
      text = screensaverText(
        context,
        "Waiting for the first heartbeat. The sensor reports every 30 seconds while someone is in view.",
      );
      value = l10n(context).screensaverDetectionClear;
    } else {
      final age = DateTime.now().difference(sensor.lastBeat!);
      final ago = age.inSeconds < 60
          ? l10n(
              context,
            ).screensaverDetectionSecondsAgo(age.inSeconds.toString())
          : age.inMinutes < 60
          ? l10n(
              context,
            ).screensaverDetectionMinutesAgo(age.inMinutes.toString())
          : l10n(context).screensaverDetectionHoursAgo(age.inHours.toString());
      text = l10n(context).screensaverDetectionLastHeartbeat(ago);
      value = sensor.present
          ? screensaverText(context, 'Detected')
          : l10n(context).screensaverDetectionClear;
    }
    final occupancy = SettingsRow(
      leading: const Icon(Icons.sensor_occupied_outlined),
      title: Text(screensaverText(context, 'Occupancy')),
      subtitle: Text(text),
      trailing: value == null ? null : Text(value),
    );
    if (!sensor.running) return occupancy;
    final frames = sensor.frames;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        occupancy,
        SettingsRow(
          leading: Icon(
            frames ? Icons.check_circle_outline : Icons.speed_outlined,
          ),
          title: Text(screensaverText(context, 'AI logging')),
          subtitle: Text(
            frames
                ? screensaverText(
                    context,
                    'On. Presence updates within seconds and includes a people count.',
                  )
                : screensaverText(
                    context,
                    "Turn on Enable AI logging in Meta's AI service for presence updates within seconds and a people count. It stays on after a restart.",
                  ),
          ),
          trailing: frames
              ? null
              : TextButton(
                  onPressed: () => widget.container.commands.execute(
                    'openPortalAiService',
                    const {},
                  ),
                  child: Text(screensaverText(context, 'Open')),
                ),
        ),
      ],
    );
  }
}

class _BtProxyPermissionsTile extends StatefulWidget {
  const _BtProxyPermissionsTile();

  @override
  State<_BtProxyPermissionsTile> createState() =>
      _BtProxyPermissionsTileState();
}

class _BtProxyPermissionsTileState extends State<_BtProxyPermissionsTile>
    with WidgetsBindingObserver {
  bool? _bluetooth;
  SystemPermissions? _perms;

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

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The dialog reports nothing on the way back; re-read on return.
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    try {
      final perms = await SystemPermissions.read();
      if (!mounted) return;
      setState(() {
        _bluetooth = perms.bluetooth;
        _perms = perms;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _bluetooth = null);
    }
  }

  Widget _row({
    required bool? granted,
    required IconData missingIcon,
    required String title,
    required String subtitle,
  }) {
    final theme = Theme.of(context);
    return SettingsRow(
      leading: Icon(
        granted == true ? Icons.check_circle_outline : missingIcon,
        color: granted == true ? null : theme.colorScheme.error,
      ),
      title: Text(esphomeText(context, title)),
      subtitle: Text(esphomeText(context, subtitle)),
      trailing: granted == true
          ? null
          : TextButton(
              onPressed: () async {
                // One flow covers both rows: the pair on 12+, then the
                // location grant, then the location settings screen when
                // the system switch is what is off (issues #240, #246).
                await SystemPermissions.requestBluetooth();
                await _refresh();
              },
              child: Text(esphomeText(context, 'Grant')),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final perms = _perms;
    // Two rows because they are two different grants: the Bluetooth pair
    // (a formality below Android 12) and the location gate Android ties
    // Bluetooth scanning to on every version, beacons included (#246).
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _row(
          granted: _bluetooth == null ? null : perms?.bluetoothPair,
          missingIcon: Icons.bluetooth_disabled_outlined,
          title: esphomeText(context, 'Nearby devices'),
          subtitle: perms?.bluetoothPair == true
              ? esphomeText(
                  context,
                  'The proxy can scan for nearby Bluetooth devices.',
                )
              : esphomeText(
                  context,
                  'Without this the proxy cannot scan for devices.',
                ),
        ),
        _row(
          granted: _bluetooth == null
              ? null
              : perms != null && perms.location && perms.locationServicesOn,
          missingIcon: Icons.location_off_outlined,
          title: esphomeText(context, 'Location'),
          subtitle: perms == null || !perms.location
              ? esphomeText(
                  context,
                  'Android only delivers Bluetooth scan results, beacons '
                  'included, with Location granted. The proxy never reads '
                  'the device position.',
                )
              : !perms.locationServicesOn
              ? esphomeText(
                  context,
                  'Location is off in the device settings, so Bluetooth '
                  'scanning finds nothing.',
                )
              : esphomeText(context, 'Bluetooth scanning can hear beacons.'),
        ),
      ],
    );
  }
}

class _IBeaconPermissionsTile extends StatefulWidget {
  const _IBeaconPermissionsTile({required this.container});

  final AppContainer container;

  @override
  State<_IBeaconPermissionsTile> createState() =>
      _IBeaconPermissionsTileState();
}

class _IBeaconPermissionsTileState extends State<_IBeaconPermissionsTile>
    with WidgetsBindingObserver {
  bool? _granted;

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

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    try {
      final perms = await SystemPermissions.read();
      if (!mounted) return;
      setState(() => _granted = perms.bluetoothAdvertise);
    } catch (_) {
      if (!mounted) return;
      setState(() => _granted = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ok = _granted == true;
    return SettingsRow(
      leading: Icon(
        ok ? Icons.check_circle_outline : Icons.bluetooth_disabled_outlined,
        color: ok ? null : theme.colorScheme.error,
      ),
      title: Text(esphomeText(context, 'Nearby devices')),
      subtitle: Text(
        esphomeText(
          context,
          ok
              ? 'Allows Bluetooth LE iBeacon broadcasts.'
              : 'Without this the iBeacon cannot broadcast.',
        ),
      ),
      trailing: ok
          ? null
          : TextButton(
              onPressed: () async {
                await SystemPermissions.requestBluetoothAdvertise();
                widget.container.btProxy.syncIBeacon();
                await _refresh();
              },
              child: Text(esphomeText(context, 'Grant')),
            ),
    );
  }
}

/// Drop the cached models and re-download them.
///
/// Mirrored by the web admin's "Clear cache" button (both call
/// `clearWakeWordModels`). Models cache by URL, so a model re-published on Home
/// Assistant under the same name never reaches a device that already has one.
class ClearModelCacheTile extends StatefulWidget {
  const ClearModelCacheTile({super.key, required this.container});

  final AppContainer container;

  @override
  State<ClearModelCacheTile> createState() => _ClearModelCacheTileState();
}

class _ClearModelCacheTileState extends State<ClearModelCacheTile> {
  bool _busy = false;
  bool? _ok;
  String _removed = '0';

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.cleaning_services_outlined),
      title: Text(voiceText(context, 'Cached models')),
      subtitle: Text(
        _ok == true
            ? l10n(context).voiceCacheCleared(_removed)
            : _ok == false
            ? voiceText(context, 'Could not clear the cache.')
            : voiceText(
                context,
                'Re-download from Home Assistant. Use after re-publishing a model.',
              ),
      ),
      trailing: _busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : TextButton(
              onPressed: () async {
                setState(() => _busy = true);
                final result = await widget.container.commands.execute(
                  'clearWakeWordModels',
                  const {},
                );
                if (!mounted) return;
                final removed = (result.data as Map?)?['removed'];
                setState(() {
                  _busy = false;
                  _ok = result.ok;
                  _removed = '${removed ?? 0}';
                });
              },
              child: Text(voiceText(context, 'Clear')),
            ),
    );
  }
}

/// A bounded number setting as a slider row: the value reads at the right of
/// the row, the slider spans beneath. Dragging updates the label live; the
/// setting is written once, on release, so a drag is one change event rather
/// than a stream of them (settings changes can restart cameras and reload
/// pages — see KioskScreen._onSettingChanged).
/// The master volume fader: the device's live volume, not a setting, so
/// it is read and written through the getVolume/setVolume commands and
/// follows outside moves (hardware buttons, ESPHome) while the page is open.
class _MasterVolumeTile extends StatefulWidget {
  const _MasterVolumeTile({required this.container});

  final AppContainer container;

  @override
  State<_MasterVolumeTile> createState() => _MasterVolumeTileState();
}

class _MasterVolumeTileState extends State<_MasterVolumeTile> {
  /// Value under the finger mid-drag; null shows the device's own level.
  double? _drag;
  double _percent = 0;
  StreamSubscription<VolumeChanged>? _sub;

  @override
  void initState() {
    super.initState();
    _read();
    _sub = widget.container.bus.on<VolumeChanged>().listen((_) => _read());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    final r = await widget.container.commands.execute('getVolume', const {});
    if (!mounted || !r.ok || r.data is! num) return;
    setState(() => _percent = (r.data as num).toDouble().clamp(0, 100));
  }

  @override
  Widget build(BuildContext context) {
    final value = _drag ?? _percent;
    return Column(
      children: [
        ListTile(
          title: Text(screenAudioText(context, 'Master volume')),
          subtitle: Text(
            screenAudioText(
              context,
              'The device volume. Media, intercom and assistant volumes scale under it.',
            ),
          ),
          trailing: Text(
            '${value.round()}%',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Slider(
            value: value,
            min: 0,
            max: 100,
            divisions: 20,
            onChanged: (v) => setState(() => _drag = v),
            onChangeEnd: (v) async {
              setState(() {
                _drag = null;
                _percent = v;
              });
              await widget.container.commands.execute('setVolume', {
                'percent': v.round(),
              });
            },
          ),
        ),
      ],
    );
  }
}

class _SliderTile extends StatefulWidget {
  const _SliderTile({
    required this.container,
    required this.def,
    required this.onChanged,
  });

  final AppContainer container;
  final SettingDef<Object> def;
  final VoidCallback onChanged;

  @override
  State<_SliderTile> createState() => _SliderTileState();
}

class _SliderTileState extends State<_SliderTile> {
  /// Value under the finger mid-drag; null reads the stored setting.
  double? _drag;

  String _label(num v) {
    final def = widget.def;
    if (brightnessStopKeys.contains(def.key)) return '${brightnessPercent(v)}%';
    if (def.unit == '%') {
      // max <= 1 marks a 0..1 fraction stored, percentage shown.
      return '${(def.max! <= 1 ? v * 100 : v).round()}%';
    }
    // Hold mode's auto-release reads as a clock, not a raw minute count:
    // 0 is "Never" (the description carries the meaning; a bare "0" did
    // not) and 90 is "1 h 30 min". Wording mirrored in the remote admin.
    // The realtime session duration, in half hours, reads the same way.
    if (def.key == haHoldReleaseMinutes.key ||
        def.key == voiceRealtimeHistoryHours.key) {
      final minutes = def.key == voiceRealtimeHistoryHours.key
          ? (v * 60).round()
          : v.round();
      if (minutes <= 0) return haText(context, 'Never');
      final h = minutes ~/ 60;
      final m = minutes % 60;
      if (h == 0) return l10n(context).haMinutes('$m');
      return m == 0
          ? l10n(context).haHours('$h')
          : l10n(context).haHoursMinutes('$h', '$m');
    }
    final text = v == v.roundToDouble()
        ? v.toInt().toString()
        : v.toStringAsFixed(2);
    return def.unit == null ? text : '$text${def.unit}';
  }

  @override
  Widget build(BuildContext context) {
    final def = widget.def;
    final min = def.min!.toDouble();
    final max = def.max!.toDouble();
    final step = def.step?.toDouble();
    final value =
        _drag ??
        (widget.container.settings.get(def) as num).toDouble().clamp(min, max);
    // A screen brightness slider holds the index of its stop, so the ones
    // below 1% take as much room as a whole percent.
    final stops = brightnessStopKeys.contains(def.key) ? brightnessStops : null;
    double level(double v) => stops == null ? v : stops[v.round()];
    return Column(
      children: [
        ListTile(
          title: settingTitle(context, def),
          subtitle: Text(def.localizedDescription(context)),
          trailing: Text(
            _label(value),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Slider(
            value: stops == null ? value : brightnessStopFor(value).toDouble(),
            min: stops == null ? min : 0,
            max: stops == null ? max : (stops.length - 1).toDouble(),
            divisions: stops != null
                ? stops.length - 1
                : step != null
                ? ((max - min) / step).round()
                : null,
            onChanged: (v) => setState(() => _drag = level(v)),
            onChangeEnd: (v) async {
              _drag = null;
              // Trim float noise so a whole value stores as a whole value.
              final parsed = num.parse(level(v).toStringAsFixed(4));
              // Enabling real screen-off gets a warning first: what a dark
              // panel does to Wi-Fi, the camera and the app itself is the
              // manufacturer's call, not the app's (issue #184 and kin),
              // and the Black screensaver avoids the whole regime.
              if (def.key == screensaverScreenOffMinutes.key &&
                  (widget.container.settings.get(def) as num) == 0 &&
                  parsed > 0 &&
                  !widget.container.settings.get(screensaverScreenOffBlack)) {
                final go = await confirmScreenOff(context);
                if (!go) {
                  // The slider snaps back to the stored 0.
                  if (mounted) setState(() {});
                  return;
                }
              } else if (def.key == screensaverClockNightTurnOffMinutes.key &&
                  // Night mode's own, with the light sensor added: the room
                  // brightening is what turns the screen back on.
                  (widget.container.settings.get(def) as num) == 0 &&
                  parsed > 0 &&
                  !widget.container.settings.get(
                    screensaverClockNightTurnOffBlack,
                  )) {
                final go = await confirmScreenOff(
                  context,
                  message: screensaverText(context, _nightTurnOffWarning),
                );
                if (!go) {
                  // The slider snaps back to the stored 0.
                  if (mounted) setState(() {});
                  return;
                }
              }
              // A value the definition turns down (an end of a range
              // crossing the other end) snaps back and says why, where a
              // typed field would say it under itself.
              final message = widget.container.settings.validate(def, parsed);
              if (message != null) {
                if (!mounted || !context.mounted) return;
                setState(() {});
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(message)));
                return;
              }
              await widget.container.settings.setFromJson(def.key, parsed);
              widget.onChanged();
            },
          ),
        ),
      ],
    );
  }
}

/// A single setting rendered by its declared type.
class SettingTile extends StatelessWidget implements ContinuesRow {
  const SettingTile({
    super.key,
    required this.container,
    required this.def,
    required this.onChanged,
  });

  final AppContainer container;
  final SettingDef<Object> def;
  final VoidCallback onChanged;

  AppContainer get c => container;

  /// A select's options, filtered for context. The Home Assistant Media,
  /// Weather Mood and Home Assistant Dashboard screensavers only make sense
  /// with Home Assistant connected, so their options are hidden until a URL
  /// and token are set.
  List<String> _optionsFor(SettingDef<Object> def) {
    final options = List<String>.from(c.settings.optionsFor(def));
    if (def.key == screensaverMode.key && !c.homeAssistant.configured) {
      options.remove('media');
      options.remove('weather_mood');
      options.remove('dashboard');
    }
    return options;
  }

  /// A number without a pointless trailing `.0` — 10, not 10.0.
  String _formatNum(num v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// Photo Gallery selection, through the system gallery picker; the
  /// modern Android photo picker needs no permission at all. The picker
  /// hands back cache copies, which the OS may purge, so the selection is
  /// copied into app documents where it survives reboots and cache trims;
  /// re-picking replaces the set.
  ///
  /// Big picks are the fragile part (issue #233): the picker keeps
  /// draining originals into its cache long after DONE (cloud-backed
  /// photos download one by one), and one bad item fails the whole batch.
  /// So a progress barrier covers the whole wait, the copy stages into a
  /// scratch folder that only replaces the previous set once it is
  /// complete, and a failure surfaces as a toast instead of vanishing
  /// as an unhandled async error after the old selection is already gone.
  Future<void> _pickGalleryPhotos(BuildContext context) async {
    final strings = l10n(context);
    final overlay = Overlay.of(context, rootOverlay: true);
    final navigator = Navigator.of(context, rootNavigator: true);
    final progress = ValueNotifier<String?>(null);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              children: [
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: ValueListenableBuilder<String?>(
                    valueListenable: progress,
                    builder: (context, label, _) =>
                        Text(label ?? strings.screensaverMediaLoadingPhotos),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    try {
      var picked = await ImagePicker().pickMultipleMedia();
      if (picked.isEmpty) {
        // Empty usually means cancel, but Android may have recreated the
        // activity behind a long-running pick; the plugin parks the
        // result for exactly that case.
        picked = (await ImagePicker().retrieveLostData()).files ?? const [];
        if (picked.isEmpty) return;
      }
      final docs = await getApplicationDocumentsDirectory();
      final staging = Directory('${docs.path}/gallery_staging');
      if (await staging.exists()) await staging.delete(recursive: true);
      await staging.create(recursive: true);
      final names = <String>[];
      for (var i = 0; i < picked.length; i++) {
        progress.value = strings.screensaverMediaCopying(
          '${i + 1}',
          '${picked.length}',
        );
        final name =
            '${i.toString().padLeft(4, '0')}_'
            '${picked[i].name.replaceAll('/', '_')}';
        await File(picked[i].path).copy('${staging.path}/$name');
        names.add(name);
      }
      final dir = Directory('${docs.path}/gallery');
      if (await dir.exists()) await dir.delete(recursive: true);
      await staging.rename(dir.path);
      await c.settings.setFromJson(
        def.key,
        jsonEncode([for (final n in names) '${dir.path}/$n']),
      );
      onChanged();
    } catch (e) {
      c.log.warn('screensaver', 'gallery pick failed: $e');
      showToastIn(
        overlay,
        title: strings.screensaverMediaCopyFailed,
        message: strings.screensaverMediaSmallerSelection,
        kind: ToastKind.error,
      );
    } finally {
      navigator.pop();
    }
  }

  @override
  bool get continuesRow => def.key == nativeDashboardsBackgroundGradient.key;

  @override
  Widget build(BuildContext context) =>
      // Every definition-rendered row is a search landing: the settings
      // search scrolls to and blinks the row whose key it resolved.
      SearchLandingTarget(id: def.key, child: _tile(context));

  Widget _tile(BuildContext context) {
    // A row that stands for another setting: a plain row to it, mirrored
    // on the remote (rows.js).
    if (def.linksTo case final target?) {
      // Vision Match > Used in other settings: the setting's value too.
      final to = c.settings.defByKey(target);
      final value = to?.groundControl == null
          ? null
          : groundControlValueText(context, c.settings, to!);
      return ListTile(
        title: Text(def.localizedTitle(context)),
        subtitle: Text(def.localizedDescription(context)),
        trailing: value == null
            ? const Icon(Icons.chevron_right)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right),
                ],
              ),
        onTap: () => openSettingRow(context, c, target),
      );
    }
    // Settings > Navigation: the Compass layout map, mirrored on the remote
    // (compass.js).
    if (def.key == navCompassLayout.key) {
      return CompassLayoutEditor(container: c, onChanged: onChanged);
    }
    // The kiosk menu's rows (issue #1194): picked and arranged in the
    // shared picker, never typed as JSON.
    if (def.key == uiDrawerItems.key) {
      return ListTile(
        title: settingTitle(context, def),
        subtitle: Text(def.localizedDescription(context)),
        trailing: const Icon(Icons.edit_outlined),
        onTap: () => _pickDrawerItems(context),
      );
    }
    switch (def.type) {
      case SettingType.boolean:
        // Switched off by another setting (pull to refresh under Compass):
        // greyed out in place, with the reason under its description.
        final offBy = def.offWhen == null
            ? null
            : c.settings.defByKey(def.offWhen!);
        final off = offBy != null && def.offBy(c.settings.get(offBy));
        return SwitchListTile(
          title: settingTitle(context, def),
          subtitle: off
              ? Text(
                  '${def.localizedDescription(context)}\n'
                  '${def.localizedOffNote(context)}',
                )
              : Text(def.localizedDescription(context)),
          value: c.settings.get(def) as bool,
          onChanged: off
              ? null
              : (v) async {
                  if (def.key == remoteTls.key &&
                      !await confirmRemoteProtocol(context, c, v)) {
                    return;
                  }
                  await c.settings.setFromJson(def.key, v);
                  onChanged();
                },
        );
      case SettingType.select:
        final options = _optionsFor(def);
        if (options.isEmpty && def.key == cameraRtspResolution.key) {
          return ListTile(
            title: settingTitle(context, def),
            subtitle: Text(
              cameraText(
                context,
                'No supported sizes available. Check the camera connection.',
              ),
            ),
            enabled: false,
          );
        }
        final current = c.settings.get(def) as String;
        // Stored values are lowercase identifiers; people read the declared
        // label ('media' → "Home Assistant Media"), or Capitalised as a
        // fallback.
        String label(String option) => def.localizedOption(
          context,
          option,
          c.settings.optionLabel(def, option) ??
              (option.isEmpty
                  ? option
                  : option[0].toUpperCase() + option.substring(1)),
        );
        return DropdownRow<String>(
          title: def.localizedTitle(context),
          // An unplugged display says so in place of the description
          // (issue #1942). Mirrored on the remote (rows.js).
          description:
              def.key == launcherDisplay.key &&
                  c.settings.launcherDisplayMissing
              ? launcherText(context, launcherDisplayMissingNotice)
              : def.localizedDescription(context),
          value: options.contains(current) ? current : options.first,
          options: [for (final option in options) (option, label(option))],
          onChanged: (v) async {
            if (v == null) return;
            await c.settings.setFromJson(def.key, v);
            onChanged();
          },
        );
      case SettingType.string || SettingType.password || SettingType.number:
        // A bounded number is dragged, not typed — a slider in both UIs.
        if (def.type == SettingType.number &&
            def.min != null &&
            def.max != null) {
          return _SliderTile(container: c, def: def, onChanged: onChanged);
        }
        final value = c.settings.get(def);
        final display = def.secret
            ? ((value as String).isEmpty
                  ? deviceText(context, 'Not set')
                  : '••••••••')
            : (value is num
                  ? _formatNum(value)
                  : ('$value'.isEmpty
                        ? deviceText(context, 'Not set')
                        : '$value'));
        // A color is picked, not typed. Every "r,g,b" setting ends in
        // _color by convention; the remote UI keys off the same suffix.
        if (def.key.endsWith('_color')) {
          final rgb = value as String;
          final parts = rgb
              .split(',')
              .map((p) => int.tryParse(p.trim()))
              .toList();
          final swatch = (parts.length == 3 && parts.every((p) => p != null))
              ? Color.fromARGB(255, parts[0]!, parts[1]!, parts[2]!)
              : const Color(0xFFFAFAFA);
          return ListTile(
            title: settingTitle(context, def),
            subtitle: Text(def.localizedDescription(context)),
            trailing: GestureDetector(
              onTap: () async {
                final picked = await pickColor(
                  context,
                  initial: rgb,
                  title: def.localizedTitle(context),
                );
                if (picked != null) {
                  await c.settings.setFromJson(def.key, picked);
                  onChanged();
                }
              },
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: swatch,
                  shape: BoxShape.circle,
                  // Theme outline so the ring survives both themes; a fixed
                  // dark border vanished against the dark surface.
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
              ),
            ),
          );
        }
        // The native dashboards' gradient, drawn as the grid and the
        // controls the dashboard editor has.
        if (def.key == nativeDashboardsBackgroundGradient.key) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(Ks.inset, 0, Ks.inset, 14),
            child: GradientField(
              value: value as String,
              dark: gradientsDark(
                context,
                c.settings.get(nativeDashboardsTheme),
              ),
              onChanged: (v, {merge = false}) async {
                await c.settings.setFromJson(def.key, v);
                onChanged();
              },
            ),
          );
        }
        // The clock's background photo (issue #132): one image via the
        // system photo picker, copied into app documents the same way the
        // gallery set is, or an image URL typed in (issue #464), the same
        // text editor the remote admin's row is. Clear returns to the
        // solid color and removes the copy when the value is one. The
        // native dashboards' background image is picked the same way.
        if (def.key == screensaverClockBackground.key ||
            def.key == nativeDashboardsBackgroundImage.key) {
          final path = value as String;
          final isUrl = isClockBackgroundUrl(path);
          // The dashboards' image is only ever picked from the gallery: it
          // has its own Image URL setting, and a typed path asks too much.
          final picksOnly = def.key == nativeDashboardsBackgroundImage.key;
          Future<void> browse() async {
            final picked = await ImagePicker().pickImage(
              source: ImageSource.gallery,
            );
            if (picked == null) return;
            final dir = await _photoCopies();
            if (await dir.exists()) await dir.delete(recursive: true);
            await dir.create(recursive: true);
            final dest = '${dir.path}/${picked.name.replaceAll('/', '_')}';
            await File(picked.path).copy(dest);
            await c.settings.setFromJson(def.key, dest);
            onChanged();
          }

          return SettingsRow(
            stack: true,
            title: settingTitle(context, def),
            subtitle: Text(
              path.isEmpty
                  ? screensaverText(context, 'No photo selected')
                  : isUrl
                  ? path
                  : path.split('/').last,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: picksOnly ? browse : () => _editText(context),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (path.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      await c.settings.setFromJson(def.key, '');
                      await _deletePhotoCopy(path);
                      onChanged();
                    },
                    child: Text(screensaverText(context, 'Clear')),
                  ),
                if (!picksOnly)
                  TextButton(
                    onPressed: () => _editText(context),
                    child: Text('URL'),
                  ),
                TextButton(
                  onPressed: browse,
                  child: Text(screensaverText(context, 'Browse')),
                ),
              ],
            ),
          );
        }
        // Alarm music: the music picker behind a box, like the alarm's own.
        if (def.key == alarmsMusic.key) {
          return AlarmMusicSettingTile(
            key: const ValueKey('alarms-music'),
            container: c,
            title: def.localizedTitle(context),
            description: def.localizedDescription(context),
            onChanged: onChanged,
          );
        }
        // The notification sound (issue #320): a dropdown over the sounds
        // folder, and a row to put a file of this device's into it. The
        // intercom's ring sound is picked from the same folder.
        if (voiceChimeSettings.values.any((sound) => sound.key == def.key) ||
            def.key == notificationsChimeFile.key ||
            def.key == intercomRingSound.key ||
            def.key == announcementsChimeFile.key ||
            def.key == alarmsTone.key) {
          return _NotificationSoundTile(
            key: ValueKey('sound-${def.key}'),
            container: c,
            def: def,
            onChanged: onChanged,
          );
        }
        // Photo Gallery: picked with the system gallery picker, in
        // _pickGalleryPhotos below.
        if (def.key == screensaverGalleryItems.key) {
          var count = 0;
          try {
            count = (jsonDecode(value as String) as List).length;
          } catch (_) {}
          return ListTile(
            title: settingTitle(context, def),
            subtitle: Text(
              count == 0
                  ? screensaverText(context, 'No photos selected')
                  : l10n(context).screensaverMediaSelected('$count'),
            ),
            trailing: TextButton(
              onPressed: () => _pickGalleryPhotos(context),
              child: Text(screensaverText(context, 'Browse')),
            ),
          );
        }
        // The local-media folder is picked with the system picker, not
        // typed. Media permissions are asked for first — the screensaver
        // needs them to read the files later, and asking at pick time is
        // the moment the user understands why.
        if (def.key == screensaverLocalFolder.key) {
          return ListTile(
            title: settingTitle(context, def),
            subtitle: Text(
              display,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: TextButton(
              onPressed: () async {
                await ensureOsPermission(Permission.photos);
                await ensureOsPermission(Permission.videos);
                final path = await FilePicker.platform.getDirectoryPath();
                if (path != null) {
                  await c.settings.setFromJson(def.key, path);
                  onChanged();
                }
              },
              child: Text(screensaverText(context, 'Browse')),
            ),
          );
        }
        if (def.key == screensaverWeatherEntity.key) {
          return WeatherMoodEntityRow(container: c);
        }
        if (def.key == screensaverCelestialEntity.key) {
          return CelestialEntityRow(container: c);
        }
        // Adaptive brightness's light sensor entity (issue #911), picked
        // with the entity search the plugins' entity fields use.
        if (def.key == adaptiveLightEntity.key) {
          return _LightEntityRow(container: c, def: def, onChanged: onChanged);
        }
        // The external motion sensor (issue #973), picked the same way.
        if (def.key == motionEntity.key) {
          return _MotionEntityRow(container: c, def: def, onChanged: onChanged);
        }
        // The Home Assistant sensor ONVIF motion events follow (issue
        // #1098), from the same occupancy, motion and presence sensors.
        if (def.key == cameraOnvifEventsEntity.key) {
          return PickRow(
            title: def.localizedTitle(context),
            description: def.localizedDescription(context),
            spec: entitySpec(context, c.commands, deviceClass: 'occupancy'),
            value: c.settings.get(cameraOnvifEventsEntity),
            allowClear: true,
            onPick: (id) async {
              await c.settings.setFromJson(def.key, id ?? '');
              onChanged();
            },
          );
        }
        // The speakers the Now Playing pill offers, ticked off the players
        // of the source its menu reads from, never typed as JSON.
        if (def.key == sendspinSpeakerPillPlayers.key) {
          return _SpeakerPillPlayersRow(container: c, onChanged: onChanged);
        }
        // The Home Assistant Dashboard screensaver's view and Now Playing's
        // chosen view are picked from the instance's dashboards in the
        // dashboard picker, never typed.
        // The Native Dashboard screensaver's view, from the native
        // dashboards alone.
        if (def.key == screensaverNativeDashboard.key) {
          return DashboardViewRow(
            container: c,
            title: def.localizedTitle(context),
            description: def.localizedDescription(context),
            value: c.settings.get(def as SettingDef<String>),
            nativeOnly: true,
            onPick: (path) async {
              await c.settings.setFromJson(def.key, path);
              onChanged();
            },
          );
        }
        if (def.key == screensaverDashboardView.key ||
            def.key == sendspinFullscreenReturnView.key) {
          return DashboardViewRow(
            container: c,
            title: def.localizedTitle(context),
            description: def.localizedDescription(context),
            value: c.settings.get(def as SettingDef<String>),
            native: def.key == sendspinFullscreenReturnView.key,
            onPick: (path) async {
              await c.settings.setFromJson(def.key, path);
              onChanged();
            },
          );
        }
        // The screensaver's media is picked from Home Assistant, not typed.
        if (def.key == screensaverMediaId.key) {
          return ListTile(
            title: settingTitle(context, def),
            subtitle: Text(
              display,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: TextButton(
              onPressed: () async {
                final picked = await pickMedia(context, c);
                if (picked != null) {
                  await c.settings.setFromJson(def.key, picked.id);
                  // Remember folder-ness so the playlist settings (shuffle,
                  // subfolders, interval) know whether to show.
                  await c.settings.setFromJson(
                    screensaverMediaIsFolder.key,
                    picked.isFolder,
                  );
                  onChanged();
                }
              },
              child: Text(screensaverText(context, 'Browse')),
            ),
          );
        }
        // The At a Glance entities: the picks in order, each with its own
        // name and displayed value, and a row that opens the entity picker
        // to add more. Never typed as JSON.
        if (def.key == screensaverGlanceEntities.key) {
          return GlanceRows(container: c, def: def, onChanged: onChanged);
        }
        // The launcher whitelist: ticked off the device's launchable apps,
        // never typed as JSON.
        if (def.key == launcherApps.key) {
          final chosen = decodeLauncherApps(value as String);
          return ListTile(
            title: settingTitle(context, def),
            subtitle: Text(
              chosen.isEmpty
                  ? launcherText(
                      context,
                      'None yet. Pick the apps the launcher offers.',
                    )
                  : chosen.map((a) => a.label).join(', '),
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _pickLauncherApps(context),
          );
        }
        // The Immich albums and the people and tag filters: names ticked
        // off the server's lists, never typed as JSON (issue #345).
        final immichNamed = _immichNamedRows[def.key];
        if (immichNamed != null) {
          final chosen = decodeImmichNamed(value as String);
          return ListTile(
            title: settingTitle(context, def),
            subtitle: Text(
              chosen.isEmpty
                  ? screensaverText(context, immichNamed.empty)
                  : chosen.map((n) => n.name).join(', '),
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _pickImmichNamed(context, immichNamed),
          );
        }
        if (def.key == screensaverImmichSharedAlbums.key) {
          final raw = value as String;
          final all = immichAllSharedAlbums(raw);
          final chosen = all ? const <ImmichNamed>[] : decodeImmichNamed(raw);
          return ListTile(
            title: settingTitle(context, def),
            subtitle: Text(
              all
                  ? screensaverText(context, 'All shared albums.')
                  : chosen.isEmpty
                  ? screensaverText(context, 'No shared albums.')
                  : chosen.map((n) => n.name).join(', '),
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _pickImmichSharedAlbums(context),
          );
        }
        // Show lists and folders: what the Music Library shows, ticked off
        // in a dialog of what each source lists rather than typed as JSON.
        if (def.key == libraryHidden.key) {
          return _LibraryHiddenRow(
            container: c,
            def: def,
            value: value as String,
            onChanged: onChanged,
          );
        }
        // Show system toast notifications: the toasts shown, ticked off in a
        // dialog from a dropdown-style box rather than typed as JSON.
        if (def.key == uiToastsHidden.key) {
          return _ToastsHiddenRow(
            container: c,
            def: def,
            value: value as String,
            onChanged: onChanged,
          );
        }
        // Wake to screensaver: what wakes to the screensaver, ticked off in a
        // dialog from a dropdown-style box rather than typed as JSON.
        if (def.key == screensaverScreenOffWakeToScreensaver.key) {
          return _WakeToScreensaverRow(
            container: c,
            def: def,
            value: value as String,
            onChanged: onChanged,
          );
        }
        // The camera screensaver's views are picked from the ones configured
        // under Camera Streams, never typed — the value is a JSON list of
        // opaque view ids in rotation order.
        if (def.key == screensaverCameraViews.key) {
          final views = c.camera.config.views
              .where((view) => view.cameraIds.isNotEmpty)
              .toList();
          final chosen = [
            for (final id in decodeCameraViewIds(value as String))
              for (final view in views)
                if (view.id == id) view,
          ];
          return ListTile(
            title: settingTitle(context, def),
            subtitle: Text(
              views.isEmpty
                  ? screensaverText(
                      context,
                      'No camera view has cameras yet. Add one under Camera '
                      'Streams.',
                    )
                  : chosen.isEmpty
                  ? screensaverText(
                      context,
                      'None yet. Pick the views the screensaver cycles through.',
                    )
                  : chosen.map((view) => view.name).join(', '),
            ),
            trailing: Icon(Icons.edit_outlined),
            onTap: views.isEmpty ? null : () => _pickCameraViews(context),
          );
        }
        // The screensaver schedule: times with a mode and overrides each,
        // edited in place rather than typed as JSON.
        if (def.key == screensaverSchedule.key) {
          return _ScheduleEditor(container: c, onChanged: onChanged);
        }
        // The screensaver widgets: one summary row per corner overlay,
        // configured in a dialog rather than typed as JSON.
        if (def.key == screensaverWidgets.key) {
          return _WidgetsEditor(container: c, onChanged: onChanged);
        }
        // A time of day is picked, not typed: the control box shows the
        // value and opens the time picker, on both surfaces.
        if (def.key == themeDarkAt.key ||
            def.key == themeLightAt.key ||
            def.key == androidUpdateWindowStart.key ||
            def.key == androidUpdateWindowEnd.key) {
          final current = value as String;
          return ListTile(
            title: settingTitle(context, def),
            subtitle: Text(def.localizedDescription(context)),
            trailing: TimeBox(
              value: current,
              onTap: () => _pickTime(context, current),
            ),
          );
        }
        // A filter date is picked off a calendar, not typed: the control
        // box shows the day and opens the date picker, on both surfaces
        // (issue #383). Empty is no bound, which the placeholder names.
        if (def.key == screensaverImmichTakenFrom.key ||
            def.key == screensaverImmichTakenTo.key) {
          final current = value as String;
          return ListTile(
            title: settingTitle(context, def),
            subtitle: Text(def.localizedDescription(context)),
            trailing: DateBox(
              value: current,
              placeholder: def.localizedPlaceholder(context) ?? 'Not set',
              onTap: () => _pickFilterDate(context, current),
            ),
          );
        }
        // The ESPHome encryption key is read back and pasted into Home
        // Assistant, never typed: a read-only copy box, mirrored on the
        // remote. The tap copies the whole key, which a text selection
        // never reliably did. The intercom key is the same shape, with
        // its Change row underneath for the paste.
        if (def.key == btproxyKey.key || def.key == intercomKey.key) {
          return SettingsRow(
            stack: true,
            title: settingTitle(context, def),
            subtitle: Text(def.localizedDescription(context)),
            trailing: CopyBox(
              value: value as String,
              placeholder: def.localizedPlaceholder(context) ?? 'Not set',
            ),
          );
        }
        return ListTile(
          title: settingTitle(context, def),
          // A multiline blob (pasted JavaScript) is edited, not read off the
          // row — the description carries the row instead.
          subtitle: Text(
            def.multiline ? def.localizedDescription(context) : display,
          ),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () => _editText(context),
        );
    }
  }

  Future<void> _pickCameraViews(BuildContext context) async {
    final saved = await showCameraViewsPicker(
      context,
      container: c,
      initial: decodeCameraViewIds(c.settings.get(screensaverCameraViews)),
    );
    if (saved == null) return;
    await c.settings.setFromJson(
      screensaverCameraViews.key,
      encodeCameraViewIds(saved),
    );
    onChanged();
  }

  /// The launcher's apps through the shared picker, in the order they are
  /// picked and arranged there (issue #1067).
  Future<void> _pickLauncherApps(BuildContext context) async {
    final result = await c.commands.execute('installedApps', const {});
    if (!context.mounted) return;
    if (!result.ok || result.data is! List) {
      showToast(
        context,
        title: launcherText(context, 'Could not list the apps'),
        message: result.error == null
            ? null
            : launcherError(context, result.error!),
        kind: ToastKind.error,
      );
      return;
    }
    final spec = appSpec(context, (result.data as List).cast<Map>());
    final ids = await showItemMultiPicker(
      context,
      title: launcherText(context, 'Apps'),
      spec: spec,
      selected: [
        for (final app in decodeLauncherApps(c.settings.get(launcherApps)))
          app.package,
      ],
    );
    final list = PickCatalog.of(spec.key).value;
    if (ids == null || list == null) return;
    // Rebuilt from the device's list, so labels refresh and uninstalled
    // leftovers drop out on every save.
    await c.settings.setFromJson(
      launcherApps.key,
      jsonEncode([
        for (final id in ids)
          if (list.find(id) case final app?)
            {'package': app.id, 'label': app.name},
      ]),
    );
    onChanged();
  }

  /// Drawer menu items through the shared picker: the rows on, in the
  /// order they are arranged there. Every row the menu can show is
  /// listed, whether or not it has anything to do on this kiosk yet, a
  /// stopped plugin's actions included. The save keeps only what was
  /// listed, so an action its plugin dropped goes with it.
  Future<void> _pickDrawerItems(BuildContext context) async {
    final spec = drawerItemSpec(context, c);
    final items = DrawerItems.decode(c.settings.get(uiDrawerItems));
    final all = [
      for (final action in drawerPluginActions(c))
        drawerPluginItem('${action['pluginId']}', '${action['command']}'),
      for (final view in c.pluginViews.all)
        if (view.quickControls) drawerPluginViewItem(view.id),
      ...drawerItemOrder,
    ];
    final ids = await showItemMultiPicker(
      context,
      title: def.localizedTitle(context),
      spec: spec,
      selected: items.arrange(all),
    );
    if (ids == null) return;
    await c.settings.setFromJson(
      uiDrawerItems.key,
      DrawerItems(
        shown: ids,
        hidden: {
          for (final id in all)
            if (!ids.contains(id)) id,
        },
      ).encode(),
    );
    onChanged();
  }

  /// The Immich name pickers and what each asks the server for.
  static final _immichNamedRows = {
    screensaverImmichAlbum.key: const _ImmichNamedRow(
      def: screensaverImmichAlbum,
      command: 'immichAlbums',
      empty: 'All media.',
      none: 'No albums yet. Create one in Immich first.',
      errorTitle: 'Could not list the albums',
    ),
    screensaverImmichPeople.key: const _ImmichNamedRow(
      def: screensaverImmichPeople,
      command: 'immichPeople',
      empty: 'Anyone.',
      none: 'No named people yet. Name them in Immich first.',
      errorTitle: 'Could not list the people',
    ),
    screensaverImmichExcludePeople.key: const _ImmichNamedRow(
      def: screensaverImmichExcludePeople,
      command: 'immichPeople',
      empty: 'No one.',
      none: 'No named people yet. Name them in Immich first.',
      errorTitle: 'Could not list the people',
    ),
    screensaverImmichTags.key: const _ImmichNamedRow(
      def: screensaverImmichTags,
      command: 'immichTags',
      empty: 'Any.',
      none: 'No tags yet. Create them in Immich first.',
      errorTitle: 'Could not list the tags',
    ),
    screensaverImmichExcludeTags.key: const _ImmichNamedRow(
      def: screensaverImmichExcludeTags,
      command: 'immichTags',
      empty: 'No tags.',
      none: 'No tags yet. Create them in Immich first.',
      errorTitle: 'Could not list the tags',
    ),
  };

  Future<void> _pickImmichNamed(
    BuildContext context,
    _ImmichNamedRow row,
  ) async {
    final result = await c.commands.execute(row.command, {});
    if (!context.mounted) return;
    if (!result.ok) {
      showToast(
        context,
        title: screensaverText(context, row.errorTitle),
        message: result.error == null
            ? null
            : immichError(context, result.error!),
        kind: ToastKind.error,
      );
      return;
    }
    final options = [
      for (final item in (result.data as List).cast<Map>())
        ImmichNamed(id: '${item['id']}', name: '${item['name']}'),
    ];
    // Albums carry their size, which tells two similarly named ones apart.
    final details = {
      for (final item in (result.data as List).cast<Map>())
        if (item['count'] != null)
          '${item['id']}': l10n(
            context,
          ).screensaverMediaItems('${item['count']}'),
    };
    // A person hidden in Immich says so under a struck-out eye: the filter
    // still works on them (issue #382), so the line explains the name
    // rather than warning about it.
    final hidden = {
      for (final item in (result.data as List).cast<Map>())
        if (item['hidden'] == true) '${item['id']}',
    };
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final selected = {
      for (final n in decodeImmichNamed(c.settings.get(row.def))) n.id,
    };
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(row.def.localizedTitle(context)),
          content: SizedBox(
            width: 420,
            child: options.isEmpty
                ? Text(screensaverText(context, row.none))
                : EdgeFade(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final option in options)
                          CheckboxListTile(
                            value: selected.contains(option.id),
                            title: Text(option.name),
                            subtitle: details[option.id] != null
                                ? Text(details[option.id]!)
                                : hidden.contains(option.id)
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.visibility_off_outlined,
                                        size: 14,
                                        color: muted,
                                      ),
                                      SizedBox(width: 5),
                                      Text(screensaverText(context, 'Hidden')),
                                    ],
                                  )
                                : null,
                            onChanged: (on) => setState(() {
                              if (on == true) {
                                selected.add(option.id);
                              } else {
                                selected.remove(option.id);
                              }
                            }),
                          ),
                      ],
                    ),
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(screensaverText(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(screensaverText(context, 'Save')),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    // Rebuilt from the server's list, so renamed people and tags refresh
    // and merged or deleted ones drop out on every save.
    await c.settings.setFromJson(
      row.def.key,
      jsonEncode([
        for (final option in options)
          if (selected.contains(option.id)) option.toJson(),
      ]),
    );
    onChanged();
  }

  Future<void> _pickImmichSharedAlbums(BuildContext context) async {
    final result = await c.commands.execute('immichAlbums', {});
    if (!context.mounted) return;
    if (!result.ok) {
      showToast(
        context,
        title: screensaverText(context, 'Could not list the albums'),
        message: result.error == null
            ? null
            : immichError(context, result.error!),
        kind: ToastKind.error,
      );
      return;
    }
    final sharedItems = [
      for (final item in (result.data as List).cast<Map>())
        if (item['shared'] == true) item,
    ];
    final options = [
      for (final item in sharedItems)
        ImmichNamed(id: '${item['id']}', name: '${item['name']}'),
    ];
    final details = {
      for (final item in sharedItems)
        if (item['count'] != null)
          '${item['id']}': l10n(
            context,
          ).screensaverMediaItems('${item['count']}'),
    };
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final raw = c.settings.get(screensaverImmichSharedAlbums);
    var all = immichAllSharedAlbums(raw);
    final selected = {
      if (!all)
        for (final n in decodeImmichNamed(raw)) n.id,
    };
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(screensaverImmichSharedAlbums.localizedTitle(context)),
          content: SizedBox(
            width: 420,
            child: EdgeFade(
              child: ListView(
                shrinkWrap: true,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: all,
                    title: Text(screensaverText(context, 'All shared albums')),
                    subtitle: Text(
                      screensaverText(
                        context,
                        'Include every shared album, including ones shared later.',
                      ),
                    ),
                    onChanged: (on) => setState(() => all = on),
                  ),
                  const Divider(),
                  if (options.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        screensaverText(context, 'No shared albums yet.'),
                        style: TextStyle(color: muted),
                      ),
                    )
                  else
                    for (final option in options)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: all || selected.contains(option.id),
                        title: Text(option.name),
                        subtitle: details[option.id] != null
                            ? Text(details[option.id]!)
                            : null,
                        onChanged: all
                            ? null
                            : (on) => setState(() {
                                if (on == true) {
                                  selected.add(option.id);
                                } else {
                                  selected.remove(option.id);
                                }
                              }),
                      ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(screensaverText(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(screensaverText(context, 'Save')),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    await c.settings.setFromJson(
      screensaverImmichSharedAlbums.key,
      all
          ? immichSharedAlbumsAll
          : jsonEncode([
              for (final option in options)
                if (selected.contains(option.id)) option.toJson(),
            ]),
    );
    onChanged();
  }

  Future<void> _pickTime(BuildContext context, String current) async {
    final picked = await showKsTimePicker(
      context,
      title: def.localizedTitle(context),
      initial: current,
    );
    if (picked == null) return;
    await c.settings.setFromJson(def.key, picked);
    onChanged();
  }

  /// The From and To filter dates. Clear resolves to the empty string,
  /// which is the open end the placeholder names, and cancel to null.
  Future<void> _pickFilterDate(BuildContext context, String current) async {
    final picked = await showKsDatePicker(
      context,
      title: def.localizedTitle(context),
      initial: current,
    );
    if (picked == null) return;
    await c.settings.setFromJson(def.key, picked);
    onChanged();
  }

  /// Where Browse keeps its copy of the picked photo: the clock's
  /// background or the native dashboards', each in a folder of its own.
  Future<Directory> _photoCopies() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory(
      def.key == nativeDashboardsBackgroundImage.key
          ? '${docs.path}/dashboard_bg'
          : '${docs.path}/clock_bg',
    );
  }

  /// Remove Browse's copy behind a cleared photo, and only that: a raw
  /// device path or a URL written from the remote admin or Home Assistant
  /// is not the app's to delete.
  Future<void> _deletePhotoCopy(String path) async {
    try {
      final copies = await _photoCopies();
      if (path.startsWith('${copies.path}/')) {
        await copies.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<void> _editText(BuildContext context) async {
    final current = c.settings.get(def);
    final controller = TextEditingController(
      text: def.secret
          ? ''
          : (current is num ? _formatNum(current) : '$current'),
    );
    Object? parse(String text) =>
        def.type == SettingType.number ? num.tryParse(text) : text;
    // A definition's validator answers in the dialog, under the field,
    // and keeps it open: a rejected value used to close the dialog and
    // keep the old value without a word.
    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: settingTitle(context, def),
          content: SizedBox(
            width: def.multiline ? 560 : 420,
            child: TextField(
              controller: controller,
              obscureText: def.secret,
              autofocus: true,
              minLines: def.multiline ? 6 : 1,
              maxLines: def.multiline ? 14 : 1,
              keyboardType: def.type == SettingType.number
                  ? TextInputType.number
                  : def.multiline
                  ? TextInputType.multiline
                  : TextInputType.text,
              style: def.multiline
                  ? const TextStyle(fontFamily: 'monospace', fontSize: 13)
                  : null,
              onChanged: (_) {
                if (error != null) setDialogState(() => error = null);
              },
              decoration: InputDecoration(
                hintText:
                    def.localizedPlaceholder(context) ??
                    def.localizedDescription(context),
                hintMaxLines: def.multiline ? 4 : null,
                errorText: error == null
                    ? null
                    : screensaverError(
                        context,
                        cameraError(
                          context,
                          haText(
                            context,
                            deviceText(
                              context,
                              intercomError(
                                context,
                                esphomeText(
                                  context,
                                  mediaText(context, error!),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l10n(context).commonCancel),
            ),
            FilledButton(
              onPressed: () {
                final message = c.settings.validate(
                  def,
                  parse(controller.text),
                );
                if (message != null) {
                  setDialogState(() => error = message);
                  return;
                }
                Navigator.pop(context, controller.text);
              },
              child: Text(deviceText(context, 'Save')),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    final value = parse(result);
    if (value != null) {
      await c.settings.setFromJson(def.key, value);
      onChanged();
    }
  }
}

/// One Immich name-picker row: the setting it edits, the command that
/// lists the choices, and the words for an empty pick and an empty list.
class _ImmichNamedRow {
  const _ImmichNamedRow({
    required this.def,
    required this.command,
    required this.empty,
    required this.none,
    required this.errorTitle,
  });

  final SettingDef<String> def;
  final String command;
  final String empty;
  final String none;
  final String errorTitle;
}

class _RtspPage extends StatefulWidget {
  const _RtspPage({required this.container, required this.settingsCards});
  final List<Widget> Function(Widget url) settingsCards;
  final AppContainer container;
  @override
  State<_RtspPage> createState() => _RtspPageState();
}

class _RtspPageState extends State<_RtspPage> {
  Timer? _timer;
  Map<String, dynamic>? _status;
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    _read();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _read());
  }

  Future<void> _read() async {
    if (_reading) return;
    _reading = true;
    try {
      final result = await widget.container.commands.execute(
        'getRtspStatus',
        const {},
      );
      if (mounted) {
        setState(() {
          _status = result.ok && result.data is Map
              ? Map<String, dynamic>.from(result.data as Map)
              : null;
        });
      }
    } finally {
      _reading = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final st = _status;
    final active =
        st?['encoding'] == true &&
        (st?['clients'] as num? ?? 0) > 0 &&
        st?['error'] == null;
    final label = st == null
        ? cameraText(context, 'Unavailable')
        : st['error'] != null
        ? cameraText(context, 'Unavailable')
        : st['listening'] != true
        ? cameraText(context, 'Stopped')
        : active
        ? cameraText(context, 'Streaming')
        : cameraText(context, 'Idle');
    final text = st == null
        ? cameraText(context, 'Stream status unavailable.')
        : st['error'] != null
        ? cameraError(context, '${st['error']}')
        : st['listening'] != true
        ? cameraText(context, 'Listener is stopped.')
        : active
        ? (st['clients'] == 1
              ? l10n(context).cameraViewer
              : l10n(context).cameraViewers)(
            '${st['clients']}',
            '${st['resolution'] ?? ''}',
          )
        : cameraText(
            context,
            'Ready. The encoder starts when a viewer connects.',
          );
    final audioText = st?['audioEnabled'] != true
        ? ''
        : st?['audioError'] != null
        ? ' ${l10n(context).cameraAudioError('${st!['audioError']}')}'
        : st?['audioSuspended'] == true
        ? ' ${l10n(context).cameraAudioPaused}'
        : st?['audioEncoding'] == true
        ? ' ${l10n(context).cameraAudioStreaming}'
        : ' ${l10n(context).cameraAudioIdle}';
    final protocol = widget.container.settings.get(cameraStreamingProtocol);
    final onvif = protocol == 'onvif';
    final urls = (st?['protocol'] ?? 'rtsp') == protocol
        ? (st?[onvif ? 'onvifUrls' : 'urls'] as List?)?.cast<String>() ??
              const <String>[]
        : const <String>[];
    final clients = (st?['clientDetails'] as List?) ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...widget.settingsCards(
          Column(
            children: [
              for (final url in urls.isEmpty ? [''] : urls)
                SettingsRow(
                  stack: true,
                  title: Text(
                    onvif
                        ? cameraText(context, 'ONVIF URL')
                        : cameraText(context, 'Stream URL'),
                  ),
                  trailing: CopyBox(
                    value: url,
                    placeholder: cameraText(
                      context,
                      'Waiting for a network address',
                    ),
                  ),
                ),
            ],
          ),
        ),
        SectionHeading(cameraText(context, 'Stream Status')),
        SettingsCard(
          children: [
            SettingsRow(
              leading: Icon(
                Icons.circle,
                size: 20,
                color: active ? Colors.green : Colors.grey,
              ),
              title: Text(label),
              subtitle: Text(
                text +
                    (st?['resolutionFallback'] == true
                        ? ' ${l10n(context).cameraFallback('${st!['requestedResolution']}', '${st['captureResolution']}')}'
                        : '') +
                    audioText +
                    (st?['onvifDiscoveryError'] == null
                        ? ''
                        : ' ${l10n(context).cameraDiscoveryError('${st!["onvifDiscoveryError"]}')}'),
              ),
            ),
          ],
        ),
        SectionHeading(cameraText(context, 'Connected Clients')),
        SettingsCard(
          children: [
            if (clients.isEmpty)
              SettingsRow(
                title: Text(
                  st == null
                      ? cameraText(context, 'Client information unavailable.')
                      : cameraText(context, 'No connected clients.'),
                ),
              ),
            for (final client in clients)
              SettingsRow(
                leading: const Icon(Icons.devices_outlined),
                title: Text('${client['ip']}'),
                subtitle: Text(
                  [
                    if ((client['userAgent'] as String? ?? '').isNotEmpty)
                      '${client['userAgent']}',
                    l10n(context).cameraClientDetails(
                      cameraText(
                        context,
                        client['playing'] == true ? 'Streaming' : 'Connected',
                      ),
                      '${client['transport'] ?? 'TCP'}',
                      '${client['port']}',
                    ),
                    l10n(context).cameraConnectedFor(
                      _connectedFor(client['connectedSeconds'] as num? ?? 0),
                    ),
                  ].join('\n'),
                ),
              ),
          ],
        ),
      ],
    );
  }

  String _connectedFor(num seconds) {
    final s = seconds.toInt();
    if (s < 60) return l10n(context).cameraDurationSeconds('$s');
    if (s < 3600) {
      return l10n(context).cameraDurationMinutes('${s ~/ 60}', '${s % 60}');
    }
    return l10n(
      context,
    ).cameraDurationHours('${s ~/ 3600}', '${(s % 3600) ~/ 60}');
  }
}

/// The System group at the top of Settings > About: ROM identity, attribution
/// and OTA status, matching the remote admin's About > System card.
class _SystemAboutSection extends StatefulWidget {
  const _SystemAboutSection({
    required this.container,
    required this.githubMark,
    required this.onOpenLink,
  });

  final AppContainer container;
  final String githubMark;
  final void Function(String url) onOpenLink;

  @override
  State<_SystemAboutSection> createState() => _SystemAboutSectionState();
}

class _SystemAboutSectionState extends State<_SystemAboutSection> {
  bool _checking = false;
  bool _acting = false;

  Future<void> _checkNow() async {
    if (_checking) return;
    setState(() => _checking = true);
    final res = await widget.container.commands.execute(
      'checkSystemUpdateNow',
      const {},
    );
    if (!mounted) return;
    setState(() => _checking = false);
    final data = res.data is Map ? res.data as Map : const {};
    if (!res.ok || data['reachable'] == false) {
      showToast(
        context,
        title: deviceText(context, 'Updates'),
        message: supportText(
          context,
          'Update check failed. Can the device reach GitHub?',
        ),
        kind: ToastKind.error,
      );
    } else if (data['availableVersion'] == null) {
      showToast(
        context,
        title: deviceText(context, 'Updates'),
        message: supportText(context, 'You are on the latest version.'),
      );
    }
  }

  String _restartHelp(BuildContext context, String? rebootMode) {
    final strings = l10n(context);
    return switch (rebootMode) {
      'single' => strings.aboutSystemRestartSingleHelp,
      'seamless' => strings.aboutSystemRestartSeamlessHelp,
      _ => strings.aboutSystemRestartHelp,
    };
  }

  Future<void> _confirmAndInstall(String version, String notes) async {
    final sys = widget.container.systemUpdate;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n(context).deviceInstallVersion(version)),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 360),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  notes.trim().isEmpty
                      ? supportText(context, 'No release notes.')
                      : notes.trim(),
                ),
                const SizedBox(height: 12),
                Text(
                  _restartHelp(context, sys.rebootMode),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n(context).commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(deviceText(context, 'Install')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _acting = true);
    final res = await widget.container.commands.execute(
      'installSystemUpdate',
      const {},
    );
    if (!mounted) return;
    setState(() => _acting = false);
    if (!res.ok) {
      showToast(
        context,
        title: deviceText(context, 'Updates'),
        message: l10n(context).aboutDownloadFailed(
          res.error ?? supportText(context, 'device unreachable'),
        ),
        kind: ToastKind.error,
      );
    }
  }

  Future<void> _completeReboot() async {
    setState(() => _acting = true);
    final res = await widget.container.commands.execute(
      'completeSystemUpdateReboot',
      const {},
    );
    if (!mounted) return;
    setState(() => _acting = false);
    if (!res.ok) {
      showToast(
        context,
        title: deviceText(context, 'Updates'),
        message: l10n(context).aboutDownloadFailed(
          res.error ?? supportText(context, 'device unreachable'),
        ),
        kind: ToastKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final sys = widget.container.systemUpdate;
    final rom = widget.container.device.romInfo;
    final strings = l10n(context);
    final maxTrailing = MediaQuery.sizeOf(context).width * .48;

    Widget row(
      String name,
      String value, {
      String? subtitle,
      VoidCallback? onTap,
    }) => ListTile(
      title: Text(name),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxTrailing),
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: onTap == null ? null : Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
      onTap: onTap,
    );

    return ListenableBuilder(
      listenable: Listenable.merge([sys.status, sys.manual]),
      builder: (context, _) {
        final st = sys.status.value;
        final manual = sys.manual.value;
        final romName = rom?.name ?? sys.title;
        final version = (st != null && st.current.isNotEmpty)
            ? st.current
            : rom?.version;
        final repo = (rom?.repository?.isNotEmpty == true)
            ? rom!.repository!
            : (sys.repository ?? '');
        final tiles = <Widget>[];

        if (romName != null && romName.isNotEmpty) {
          tiles.add(row(strings.aboutSystemRom, romName));
        }
        if (rom?.device != null && rom!.device!.isNotEmpty) {
          tiles.add(row(strings.deviceModel, rom.device!));
        }
        if (version != null && version.isNotEmpty) {
          tiles.add(
            row(
              strings.aboutSystemVersion,
              _checking ? supportText(context, 'Checking…') : version,
              onTap: sys.supported && !_checking && st?.busy != true
                  ? _checkNow
                  : null,
            ),
          );
        }
        if (rom?.buildDate != null) {
          tiles.add(row(strings.aboutSystemBuildDate, rom!.buildDate!));
        }
        if (sys.supported && st != null) {
          final errText = st.error.isNotEmpty && !st.busy
              ? strings.aboutDownloadFailed(st.error)
              : null;
          if (st.busy) {
            final label = switch (st.state) {
              'downloading' => strings.aboutDownloadProgress(
                '${((st.progress ?? 0) * 100).round()}',
              ),
              'verifying' => strings.aboutSystemVerifying,
              _ => strings.aboutSystemInstalling,
            };
            tiles.add(row(deviceText(context, 'Updates'), label));
          } else if (st.rebootRequired) {
            tiles.add(
              SettingsRow(
                title: Text(supportText(context, 'Update available')),
                subtitle: errText == null ? null : Text(errText),
                trailing: OutlinedButton(
                  onPressed: _acting ? null : _completeReboot,
                  child: Text(strings.aboutSystemRestartNow),
                ),
              ),
            );
          } else if (st.available) {
            tiles.add(
              SettingsRow(
                title: Text(supportText(context, 'Update available')),
                subtitle: errText == null ? null : Text(errText),
                trailing: OutlinedButton(
                  onPressed: _acting
                      ? null
                      : () => _confirmAndInstall(st.latest, st.notes),
                  child: Text(strings.deviceInstallVersion(st.latest)),
                ),
              ),
            );
          } else if (manual != null) {
            tiles.add(
              row(
                strings.aboutSystemManual,
                deviceText(context, 'Open guide'),
                subtitle: strings.aboutSystemManualHelp(manual.version),
                onTap: () => widget.onOpenLink(manual.url),
              ),
            );
          } else {
            tiles.add(
              row(
                deviceText(context, 'Updates'),
                supportText(context, 'Up to date'),
                subtitle: errText,
              ),
            );
          }
        }
        if (rom?.maintainer != null) {
          tiles.add(
            row(
              supportText(context, 'Author'),
              rom!.maintainer!,
              onTap: rom.maintainerUrl == null
                  ? null
                  : () => widget.onOpenLink(rom.maintainerUrl!),
            ),
          );
        }
        if (rom?.website != null) {
          tiles.add(
            row(
              supportText(context, 'Website'),
              rom!.website!.replaceFirst(RegExp(r'^https?://'), ''),
              onTap: () => widget.onOpenLink(rom.website!),
            ),
          );
        }
        if (rom?.guideUrl != null) {
          tiles.add(
            row(
              strings.aboutSystemGuide,
              deviceText(context, 'Open guide'),
              onTap: () => widget.onOpenLink(rom!.guideUrl!),
            ),
          );
        }
        if (repo.isNotEmpty) {
          final isGithub = repo.startsWith('https://github.com/');
          final display = isGithub
              ? repo.substring('https://github.com/'.length)
              : repo.replaceFirst(RegExp(r'^https?://'), '');
          tiles.add(
            ListTile(
              title: Text(supportText(context, 'Source code')),
              trailing: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxTrailing),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isGithub) ...[
                      SvgPicture.string(
                        widget.githubMark,
                        height: 15,
                        colorFilter: ColorFilter.mode(
                          Theme.of(context).colorScheme.onSurface,
                          BlendMode.srcIn,
                        ),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Text(
                        display,
                        style: Theme.of(context).textTheme.bodyMedium,
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
              ),
              onTap: () => widget.onOpenLink(repo),
            ),
          );
        }
        if (rom?.license != null) {
          tiles.add(row(supportText(context, 'License'), rom!.license!));
        }
        if (tiles.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(strings.aboutSystem),
            SettingsCard(children: tiles),
          ],
        );
      },
    );
  }
}

/// Optional custom release feed URL row on Settings > Device > Updates for a
/// custom ROM updater that supports offline mirrors.
class _RomCustomUrlRow extends StatefulWidget {
  const _RomCustomUrlRow({required this.container});

  final AppContainer container;

  @override
  State<_RomCustomUrlRow> createState() => _RomCustomUrlRowState();
}

class _RomCustomUrlRowState extends State<_RomCustomUrlRow> {
  Future<void> _edit() async {
    final current = widget.container.systemUpdate.status.value?.customUrl ?? '';
    final controller = TextEditingController(text: current);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n(context).deviceRomUpdateUrlTitle),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            hintText: 'http://nas.local/rom-releases.json',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n(context).commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text(l10n(context).commonSave),
          ),
        ],
      ),
    );
    controller.dispose();
    if (next == null || !mounted) return;
    final res = await widget.container.commands.execute(
      'setSystemUpdateCustomUrl',
      {'url': next},
    );
    if (!mounted) return;
    if (!res.ok) {
      showToast(
        context,
        title: l10n(context).deviceRomUpdateUrlTitle,
        message: res.error,
        kind: ToastKind.error,
      );
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final sys = widget.container.systemUpdate;
    return ValueListenableBuilder(
      valueListenable: sys.status,
      builder: (context, st, _) {
        final url = st?.customUrl ?? '';
        return ListTile(
          title: Text(l10n(context).deviceRomUpdateUrlTitle),
          subtitle: Text(
            url.isNotEmpty ? url : l10n(context).deviceRomUpdateUrlHelp,
          ),
          trailing: const Icon(Icons.edit_outlined),
          onTap: _edit,
        );
      },
    );
  }
}

/// The Install from file row of Settings > Device > Updates: what the
/// remote admin uploaded, if anything, and an Install button for it. The
/// upload can only come from a browser, so with nothing waiting the row
/// says where to do it.
class _UploadedApkRow extends StatefulWidget {
  const _UploadedApkRow({required this.container});

  final AppContainer container;

  @override
  State<_UploadedApkRow> createState() => _UploadedApkRowState();
}

class _UploadedApkRowState extends State<_UploadedApkRow> {
  StreamSubscription<UpdateStateChanged>? _changes;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _changes = widget.container.bus.on<UpdateStateChanged>().listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  Future<void> _install() async {
    setState(() => _busy = true);
    final r = await widget.container.commands.execute('installUploadedApk', {});
    if (!mounted) return;
    setState(() => _busy = false);
    if (!r.ok) {
      showToast(
        context,
        title: deviceText(context, 'Install from file'),
        message: r.error == null
            ? null
            : deviceOperationError(context, r.error!),
        kind: ToastKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final update = widget.container.update;
    final up = update.uploaded;
    final installing = update.installing;
    return SettingsRow(
      title: Text(deviceText(context, 'Install from file')),
      subtitle: Text(
        up == null
            ? deviceText(
                context,
                'Upload a Kiosk Satellite APK from a computer through the '
                'remote admin, on this same page. For a kiosk that cannot '
                'reach GitHub or a custom repository.',
              )
            : l10n(context).deviceUploadedVersion(
                up.version,
                '${up.buildNumber}',
                (up.size / 1048576).toStringAsFixed(1),
              ),
      ),
      trailing: up == null
          ? null
          : OutlinedButton(
              onPressed: _busy || installing ? null : _install,
              child: Text(
                installing
                    ? deviceText(context, 'Installing…')
                    : deviceText(context, 'Install'),
              ),
            ),
    );
  }
}

String _subpageDisplayTitle(
  BuildContext context,
  AppContainer container,
  String category,
  String subpage,
) {
  if (category == 'Fleet') {
    final profile = container.fleetSync.profiles
        .where((p) => p.name == subpage)
        .firstOrNull;
    if (profile != null) return fleetProfileName(context, profile);
  }
  return settingsPageText(context, category, subpage);
}

/// The labels of Show system toast notifications' sources.
String _toastSourceLabel(BuildContext context, String source) =>
    deviceText(context, switch (source) {
      'back' => 'Back button hints',
      'gestures' => 'Gesture actions',
      'hold_mode' => 'Hold mode',
      'links' => 'Dashboard links',
      'downloads' => 'Downloads',
      'network' => 'Network status',
      'updates' => 'Update checks',
      'voice' => 'Voice Satellite notices',
      'timers' => 'Timers',
      'alarms' => 'Alarms',
      'music_library' => 'Music Library',
      'intercom' => 'Intercom',
      'app_launcher' => 'App Launcher',
      _ => 'Plugin actions',
    });

/// Show system toast notifications as a settings row: the toasts shown at
/// rest in a dropdown-style box, opening a dialog of checkboxes. The
/// setting stores the ones turned off.
class _ToastsHiddenRow extends StatelessWidget {
  const _ToastsHiddenRow({
    required this.container,
    required this.def,
    required this.value,
    required this.onChanged,
  });

  final AppContainer container;
  final SettingDef<Object> def;
  final String value;
  final VoidCallback onChanged;

  Future<void> _open(BuildContext context) async {
    final hidden = decodeToastsHidden(value);
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: settingTitle(context, def),
          content: SizedBox(
            width: 420,
            child: EdgeFade(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final source in toastSources)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: !hidden.contains(source),
                      title: Text(_toastSourceLabel(context, source)),
                      onChanged: (on) => setState(() {
                        if (on == true) {
                          hidden.remove(source);
                        } else {
                          hidden.add(source);
                        }
                      }),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(deviceText(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(deviceText(context, 'Save')),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    await container.settings.setFromJson(def.key, encodeToastsHidden(hidden));
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final hidden = decodeToastsHidden(value);
    final text = hidden.isEmpty
        ? deviceText(context, 'All')
        : hidden.length == toastSources.length
        ? deviceText(context, 'None')
        : [
            for (final source in toastSources)
              if (!hidden.contains(source)) _toastSourceLabel(context, source),
          ].join(', ');
    final field = ChoiceBox(text: text, onTap: () => _open(context));
    return SettingsRow(
      title: settingTitle(context, def),
      stack: true,
      subtitle: Text(def.localizedDescription(context)),
      trailing: tightPane(context) ? field : SizedBox(width: 300, child: field),
    );
  }
}

/// Show lists and folders as a settings row: how many are hidden at rest
/// in a dropdown-style box, opening a dialog of what each music source
/// lists, a box ticked per one shown. Mirrored on the remote
/// (pickers.js openLibraryHiddenPicker).
class _LibraryHiddenRow extends StatelessWidget {
  const _LibraryHiddenRow({
    required this.container,
    required this.def,
    required this.value,
    required this.onChanged,
  });

  final AppContainer container;
  final SettingDef<Object> def;
  final String value;
  final VoidCallback onChanged;

  Future<void> _open(BuildContext context) async {
    final encoded = await showLibraryHiddenDialog(
      context,
      container: container,
      title: settingTitle(context, def),
      initialValue: value,
    );
    if (encoded == null) return;
    await container.settings.setFromJson(def.key, encoded);
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final count = decodeLibraryHidden(
      value,
    ).values.fold(0, (sum, ids) => sum + ids.length);
    final field = ChoiceBox(
      text: count == 0
          ? deviceText(context, 'All')
          : l10n(context).libraryHiddenCount('$count'),
      onTap: () => _open(context),
    );
    return SettingsRow(
      title: settingTitle(context, def),
      stack: true,
      subtitle: Text(def.localizedDescription(context)),
      trailing: tightPane(context) ? field : SizedBox(width: 300, child: field),
    );
  }
}

/// Opens the Music Library lists-and-folders visibility dialog. Returns the
/// encoded `library.hidden` JSON on Save, `'default'` when [resetLabel] is
/// tapped, or null on Cancel.
Future<String?> showLibraryHiddenDialog(
  BuildContext context, {
  required AppContainer container,
  required Widget title,
  required String initialValue,
  String? resetLabel,
}) async {
  final hidden = decodeLibraryHidden(initialValue);
  final listed = container.musicLibrary.hideable();
  final outcome = await showDialog<String>(
    context: context,
    builder: (context) => _LibraryHiddenDialog(
      title: title,
      listed: listed,
      hidden: hidden,
      resetLabel: resetLabel,
    ),
  );
  if (outcome == 'reset') return 'default';
  if (outcome == 'save') return encodeLibraryHidden(hidden);
  return null;
}

/// The dialog of [_LibraryHiddenRow]: each source's lists, then the
/// entries at the root of its Browse. Unticking one adds it to [hidden],
/// which keeps what it holds for entries not listed now, such as another
/// Home Assistant speaker's.
class _LibraryHiddenDialog extends StatelessWidget {
  const _LibraryHiddenDialog({
    required this.title,
    required this.listed,
    required this.hidden,
    this.resetLabel,
  });

  final Widget title;
  final Future<List<HideableSource>> listed;
  final Map<String, Set<String>> hidden;
  final String? resetLabel;

  @override
  Widget build(BuildContext context) {
    final s = l10n(context);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return StatefulBuilder(
      builder: (context, setState) {
        Widget box(String source, String id, String name, String where) {
          final off = hidden[source]?.contains(id) ?? false;
          return CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: !off,
            title: Text(name),
            subtitle: Text(where),
            onChanged: (on) => setState(() {
              final ids = hidden.putIfAbsent(source, () => {});
              if (on == true) {
                ids.remove(id);
              } else {
                ids.add(id);
              }
            }),
          );
        }

        return AlertDialog(
          title: title,
          content: SizedBox(
            width: 460,
            child: FutureBuilder<List<HideableSource>>(
              future: listed,
              builder: (context, snap) {
                final sources = snap.data;
                if (sources == null) {
                  return const SizedBox(
                    height: 120,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (sources.isEmpty) return Text(s.libraryNoSource);
                return EdgeFade(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final source in sources) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 12, bottom: 4),
                          child: Text(
                            [
                              librarySourceName(s, source.key),
                              if (source.speaker.isNotEmpty) source.speaker,
                            ].join(' · '),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        if (source.error != null)
                          Text(
                            s.libraryLoadFailed,
                            style: TextStyle(color: muted),
                          ),
                        for (final key in source.categories)
                          box(
                            source.key,
                            LibrarySource.hiddenCategoryId(key),
                            libraryCategoryName(s, key),
                            s.libraryLibrary,
                          ),
                        for (final entry in source.entries)
                          box(
                            source.key,
                            entry.id,
                            entry.title,
                            s.libraryBrowse,
                          ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
          actions: [
            if (resetLabel != null)
              TextButton(
                onPressed: () => Navigator.pop(context, 'reset'),
                child: Text(resetLabel!),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(deviceText(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'save'),
              child: Text(deviceText(context, 'Save')),
            ),
          ],
        );
      },
    );
  }
}

/// The labels of Wake to screensaver's sources.
String _wakeSourceLabel(BuildContext context, String source) =>
    switch (source) {
      'motion' => screensaverText(context, 'Motion'),
      'face' => screensaverText(context, 'Face'),
      'proximity' => screensaverText(context, 'Proximity'),
      'person' => screensaverText(context, 'Person'),
      'power' => screensaverText(context, 'Power button'),
      _ => screensaverText(context, 'Touch'),
    };

/// Wake to screensaver as a settings row: the picks at rest in a
/// dropdown-style box, opening a dialog of checkboxes.
class _WakeToScreensaverRow extends StatelessWidget {
  const _WakeToScreensaverRow({
    required this.container,
    required this.def,
    required this.value,
    required this.onChanged,
  });

  final AppContainer container;
  final SettingDef<Object> def;
  final String value;
  final VoidCallback onChanged;

  Future<void> _open(BuildContext context) async {
    final picked = decodeWakeToScreensaver(value);
    // A powered-off panel takes no touches: Touch can only wake the black
    // screen that stands in for it.
    final settings = container.settings;
    final touchReady =
        settings.get(screensaverScreenOffMinutes) > 0 &&
        settings.get(screensaverScreenOffBlack);
    final hintColor = Theme.of(context).colorScheme.onSurfaceVariant;
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: settingTitle(context, def),
          content: SizedBox(
            width: 420,
            child: EdgeFade(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final source in wakeToScreensaverSources)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: picked.contains(source),
                      title: Text(_wakeSourceLabel(context, source)),
                      subtitle: source == 'touch' && !touchReady
                          ? Text(
                              screensaverText(
                                context,
                                'Requires both "Turn screen off after" and '
                                '"Use a black screen instead."',
                              ),
                              style: TextStyle(color: hintColor),
                            )
                          : null,
                      onChanged: source == 'touch' && !touchReady
                          ? null
                          : (on) => setState(() {
                              if (on == true) {
                                picked.add(source);
                              } else {
                                picked.remove(source);
                              }
                            }),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(screensaverText(context, 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(screensaverText(context, 'Save')),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    await container.settings.setFromJson(
      def.key,
      encodeWakeToScreensaver(picked),
    );
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final picked = decodeWakeToScreensaver(value);
    final text = picked.isEmpty
        ? screensaverText(context, 'Off')
        : picked.length == wakeToScreensaverSources.length
        ? screensaverText(context, 'All')
        : [
            for (final source in wakeToScreensaverSources)
              if (picked.contains(source)) _wakeSourceLabel(context, source),
          ].join(', ');
    final field = ChoiceBox(text: text, onTap: () => _open(context));
    return SettingsRow(
      title: settingTitle(context, def),
      stack: true,
      subtitle: Text(def.localizedDescription(context)),
      trailing: tightPane(context) ? field : SizedBox(width: 300, child: field),
    );
  }
}
