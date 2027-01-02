/// Declarative setting definitions.
///
/// Every setting is declared exactly once here. The local settings UI, the
/// remote admin UI (via GET /api/settings), and import/export all render or
/// serialize from these definitions — never from ad-hoc keys.
library;

import 'dart:convert';

import '../../l10n/generated/language_codes.dart';
import '../../l10n/generated/setting_ids.dart';
import '../../l10n/generated/setting_option_ids.dart';

import '../audio/adaptive_volume_curve.dart';
import '../btproxy/node_name.dart';
import '../music_library/library_hidden.dart';
import '../music_library/music_pick.dart';
import '../native_dashboards/dashboard_gradient.dart'
    show defaultGradient, isGradient;
import '../navigation/compass_layout.dart';
import '../screen/brightness_levels.dart' show brightnessPercent;
import '../todo/todo_model.dart' show validateTodoSources;
import '../users/user_model.dart'
    show
        validateAllowedProfilesJson,
        validateGuestUserJson,
        validateRolesJson,
        validateUserSecretsJson,
        validateUsersJson;

enum SettingType { string, boolean, number, select, password }

class SettingDef<T> {
  const SettingDef({
    required this.key,
    required this.type,
    required this.defaultValue,
    required this.title,
    required this.description,
    this.category = 'General',
    this.section,
    this.subpage,
    this.options,
    this.secret = false,
    this.perDevice = false,
    this.dependsOn,
    this.dependsOnValue = true,
    this.alsoDependsOn,
    this.alsoDependsOnValue = true,
    this.orDependsOn,
    this.orDependsOnValue = true,
    this.offWhen,
    this.offWhenValue = true,
    this.offNote,
    this.hidden = false,
    this.min,
    this.max,
    this.step,
    this.unit,
    this.optionLabels,
    this.validator,
    this.crossValidator,
    this.normalizer,
    this.multiline = false,
    this.placeholder,
    this.linksTo,
    this.groundControl,
  });

  final String key;
  final SettingType type;
  final T defaultValue;
  final String title;
  final String description;

  String? get titleMessageId => settingMessageIds[key]?['title'];
  String? get descriptionMessageId => settingMessageIds[key]?['description'];
  Map<String, String>? get optionMessageIds => settingOptionMessageIds[key];
  String? get placeholderMessageId => settingPlaceholderMessageIds[key];
  final String category;

  /// An optional subheading within [category]. Consecutive settings sharing a
  /// section render under one heading in both the on-device and remote UIs —
  /// e.g. the motion controls grouped under "Motion Detection" on the
  /// Screensaver page.
  final String? section;

  /// An optional second-level page within [category], One UI style. Settings
  /// sharing a subpage disappear from the category page, which shows a single
  /// entry row in their place (titled with the subpage name, hinted by
  /// [subpageHints]); tapping it opens a page of its own where the settings
  /// render in their usual [section] cards. Both UIs honor it, like [section].
  final String? subpage;

  /// Allowed values for [SettingType.select].
  final List<String>? options;

  /// Secrets are write-only over the remote API and masked in exports.
  final bool secret;

  /// Never pushed to another kiosk by Fleet Management: the device's
  /// identity (its name, its ESPHome node, its Sendspin player id, its
  /// Voice Satellite selection), a pick of its own hardware (a camera, a
  /// microphone, a renderer workaround), a followed speaker or state a
  /// manager keeps for itself. Everything else travels with its category.
  /// The fleet doc's "never synced" list is generated from this flag, and
  /// a test keeps the two in step.
  final bool perDevice;

  /// Key of another setting this one only makes sense under. Hidden — not
  /// disabled — unless that setting equals [dependsOnValue]: a control that
  /// cannot do anything is noise, and explaining why it is greyed out costs
  /// more words than it saves.
  ///
  /// Declared here rather than in a screen because there are two screens. The
  /// on-device settings and the remote admin both render from these
  /// definitions, and a rule that lives in one of them is a rule the other
  /// breaks.
  final String? dependsOn;

  /// The value [dependsOn] must hold. Defaults to `true` for the common
  /// boolean-switch case; set to a string to gate on a mode select, or to a
  /// list of them for a row that belongs to more than one mode (the Immich
  /// From date, which both Since and Timeframe want).
  /// A map with `gt` gates on a number greater than the supplied value, one
  /// with `ne` on any value but the supplied one (a picker set to anything),
  /// and with `neStartsWith` beside it on no value that starts with that
  /// prefix either.
  final Object dependsOnValue;

  /// Whether [value] satisfies [dependsOnValue], which is a list when the
  /// row belongs to several modes. Both UIs ask this same question, the
  /// remote's over the serialized definition.
  bool dependsSatisfiedBy(Object? value) => _satisfies(value, dependsOnValue);

  static bool _satisfies(Object? value, Object wanted) {
    if (wanted is List) return wanted.contains(value);
    if (wanted is Map && wanted['gt'] is num) {
      return value is num && value > (wanted['gt'] as num);
    }
    if (wanted is Map && wanted.containsKey('ne')) {
      final ne = wanted['ne'];
      // A prefix none of the values may start with either: every pick of
      // a kind, such as each plugin player's.
      final prefix = wanted['neStartsWith'];
      if (prefix is String && value is String && value.startsWith(prefix)) {
        return false;
      }
      return ne is List ? !ne.contains(value) : value != ne;
    }
    return value == wanted;
  }

  /// A second gate, for a row that only means anything under two settings
  /// at once (the flip clock's night card color: Night mode on AND the
  /// Flip style picked). Both must hold, each through its own chain, and
  /// both UIs read it beside [dependsOn]. Search and the subpage rules
  /// follow [dependsOn] alone, so that one is the row's parent.
  final String? alsoDependsOn;

  /// The value [alsoDependsOn] must hold, the shape of [dependsOnValue].
  final Object alsoDependsOnValue;

  bool alsoDependsSatisfiedBy(Object? value) =>
      _satisfies(value, alsoDependsOnValue);

  /// Another way to meet [dependsOn], for a row that means something under
  /// either of two settings (Answer with camera on: Answer automatically
  /// picked, OR a kiosk picked in Answer automatically for). One of the two
  /// has to hold, each through its own chain, and [alsoDependsOn] still has
  /// to hold beside them. Search and the subpage rules follow [dependsOn]
  /// alone.
  final String? orDependsOn;

  /// The value [orDependsOn] must hold, the shape of [dependsOnValue].
  final Object orDependsOnValue;

  bool orDependsSatisfiedBy(Object? value) =>
      _satisfies(value, orDependsOnValue);

  /// Key of a setting that switches this row off while it holds
  /// [offWhenValue]. Unlike [dependsOn] the row stays, greyed out with
  /// [offNote] under it: it belongs to a feature people may already use
  /// and would go looking for, such as pull to refresh under Compass
  /// navigation. Both UIs read it.
  final String? offWhen;

  /// The value [offWhen] holds while this row is off, the shape of
  /// [dependsOnValue].
  final Object offWhenValue;

  /// The message id of the line an off row shows under its description.
  final String? offNote;

  bool offBy(Object? value) =>
      offWhen != null && _satisfies(value, offWhenValue);

  /// Persisted and readable, but never shown as a settings row. For state the
  /// app tracks on the user's behalf — e.g. whether the chosen media is a
  /// folder — that other settings key their visibility off.
  final bool hidden;

  /// A [SettingType.string] holding free-form multi-line text (pasted
  /// JavaScript). Both UIs swap the one-line field for a code-friendly
  /// multi-line editor, and the row shows its description, not the blob.
  final bool multiline;

  /// The key of another setting this row opens instead of holding a value
  /// of its own: a standard row with a chevron, in both UIs, that goes to
  /// the target's page and lands on its row. Never stored, exported or
  /// synced; [defaultValue] only keeps the type.
  final String? linksTo;

  /// A setting outside Settings > Ground Control that only works with it:
  /// `vision` for Vision Match, `voice` for Voice Match. Both UIs mark its
  /// row with a GC tag in that feature's icon, and a tap on the tag says
  /// what Ground Control is. Shown only while the feature is on, through
  /// [dependsOn].
  final String? groundControl;

  /// Example text shown in the empty editor instead of [description] —
  /// a code sample reads better than prose where code is expected.
  final String? placeholder;

  /// Range for [SettingType.number]. With both [min] and [max] set, the
  /// setting renders as a slider — in the on-device settings and the remote
  /// admin alike — instead of a free-typed number.
  final num? min;
  final num? max;

  /// Slider increment; null means continuous.
  final num? step;

  /// Display suffix for the slider's value ('%'). A '%' unit with max <= 1
  /// means the stored value is a 0..1 fraction shown as a percentage.
  final String? unit;

  /// Display names for [options], keyed by stored value — 'media' can read
  /// "Home Assistant Media" without changing what is persisted. Both UIs
  /// fall back to capitalising the raw value when a label is missing.
  final Map<String, String>? optionLabels;

  /// Optional value check applied on every write (device UI, remote API,
  /// import all funnel through setFromJson). Returns an error message, or
  /// null for a valid value.
  final String? Function(Object? value)? validator;

  /// Like [validator], with the other settings in view, for a value whose
  /// sense depends on a sibling (the two ends of a range). `read(key)` is
  /// what that sibling will hold once this write lands: the value in the
  /// same batch where the batch carries one, else the stored value, so a
  /// batch moving both ends past each other's old positions passes. Runs
  /// after [validator] and only when that accepted the value.
  final String? Function(Object? value, Object? Function(String key) read)?
  crossValidator;

  /// Optional canonicalization applied to every accepted write, after
  /// [validator]. The stored value is the normalized one, so consumers
  /// never have to defend against equivalent spellings — e.g. a base URL
  /// keeps or drops its trailing slash depending on how it was typed, and
  /// only one of those survives `'$base/api/websocket'`.
  ///
  /// Takes and returns [Object] rather than [T]: most callers hold a
  /// `SettingDef<Object>` (via defByKey), and reading a `T`-typed function
  /// field through that covariant view throws at runtime.
  final Object Function(Object value)? normalizer;
}

/// The hint line each subpage's entry row shows on its parent page, keyed by
/// [SettingDef.subpage] — a short list of what moved inside, so the row still
/// says what it holds. Curated rather than generated from the titles, which
/// read clumsily strung together. Served to the remote UI with the
/// definitions.
/// Definitions hidden on this particular device, on top of the static
/// [SettingDef.hidden]: a page that only means something on one kind of
/// hardware (Person Detection, a person sensor the device itself runs) is
/// left out everywhere else rather than shown disabled. Filled once at
/// boot by the manager that knows (before any settings page or remote
/// request renders), and read by the device pages, the search index and
/// the remote's `describe()` alike, so both UIs hide the same rows.
final Set<String> deviceHiddenKeys = {};

/// Options of a select left out on this particular device, keyed by the
/// setting: a choice that cannot work here, such as a mode that needs the
/// screen on a device without one. Filled at boot like [deviceHiddenKeys]
/// and applied by [SettingsManager.optionsFor], which both UIs read.
final Map<String, Set<String>> deviceHiddenOptions = {};

/// Settings this device holds at one value whatever is saved, such as the
/// screensaver switch on a device without a screen. A fleet follower
/// leaves the leader's value for them out, or it would put its own back
/// after every push and look changed here, so the leader would push again.
final Set<String> devicePinnedKeys = {};

/// The hint for [subpage] on [category]'s page: the category's own when
/// two pages share a name, such as Theme.
String? subpageHintFor(String category, String subpage) =>
    subpageHints['$category/$subpage'] ?? subpageHints[subpage];

const Map<String, String> subpageHints = {
  'Localization Credits': 'Contributors by language',
  'User Interface': 'Kiosk mode, dashboard carousel, haptics, tap sounds',
  'Theme': 'Match the app, or switch dark and light on a schedule',
  // A subpage name two categories share takes its category first.
  'Native Dashboards/User Interface':
      'Skin, sizing, carousel, haptics and tap sounds',
  'Custom Pages': 'Your custom HTML pages served as a dashboard',
  // Web Browsing.
  'URL Filter': 'Block or allow pages by address pattern or regular expression',
  'Dashboard View Rotation': 'Cycle through views, dwell time, fade',
  'Return to home dashboard view': 'Go back to the home view when left idle',
  'Hold mode': 'Pin the current view, automatic release, menu entry',
  'Optimizations':
      'Background connection, dashboard and camera pause, update filter',
  // Voice Satellite. Both pages are mostly live rows from the
  // integration rather than settings, so the pages themselves are
  // placed by the Voice Satellite page; only their names live here.
  'Chimes': 'Wake, done, error and announcement sounds',
  'Wake Word': 'Engine, wake words, sensitivity, cached models',
  'Appearance': 'Overlay skin, theme, activity bar, text size',
  // Native Voice Satellite's own pages.
  'Assistant': 'Pipelines, follow-ups',
  'Realtime': 'OpenAI, xAI Grok, Gemini, tools, talk over answers',
  'Conversation': 'What the overlay shows and for how long',
  'Companion screens':
      'Show voice sessions on other kiosks or another kiosk\'s here',
  // Ground Control's feature pages.
  'Voice Match': 'Recognition, Trimming and Isolation',
  'Vision Match':
      'Face recognition, detection, hand gestures and presence detection',
  'Fleet Management': 'Settings Sync and Automatic Backups',
  // Its entry row sits under the tester, not with the three pages above.
  'Wake word diagnostics':
      'Recent activations and near misses with audio clips',
  // Screen & Audio.
  'Microphone settings': 'Echo cancellation, noise, gain, format, live level',
  'Equalizer': 'Bass, mids, treble, preamp',
  'Adaptive brightness': 'Follow the room light with the ambient light sensor',
  'Adaptive volume': 'Follow the room noise with the microphone',
  // Screensaver. The mode pages only exist while that mode is the
  // one selected, since every setting on them gates on it.
  'Clock screensaver':
      'Style, font, size, colors, night mode, background photo',
  'Home Assistant Media screensaver':
      'Media source, timing, shuffle, fill, metadata',
  'Local Media screensaver': 'Folder, timing, shuffle, transition, metadata',
  'Photo Gallery screensaver': 'Photos, timing, shuffle, transition',
  'Image URL screensaver': 'URL, timing, transition, metadata',
  'Immich Media screensaver': 'Server, media, slideshow, metadata, filters',
  'Camera Streams screensaver': 'Views to show, seconds per view, sound',
  'Weather Mood screensaver': 'Weather entity, lightning, preview',
  'Celestial screensaver': 'Location, landscape, sky, labels, controls',
  'Widgets': 'Corner overlays and their scale',
  'At a Glance': 'Entities shown over the screensaver',
  'RTSP & ONVIF Streaming': 'Share the device camera via RTSP or ONVIF',
  'Motion Sensor': 'Home Assistant motion sensor and shared detection settings',
  'Person Sensor':
      "Home Assistant occupancy sensor from the device's person sensor",
  'Motion Detection': 'Dismiss or postpone the screensaver on motion',
  'Face Detection': 'Dismiss the screensaver when someone looks at it',
  'Proximity Detection':
      'Dismiss or postpone the screensaver on the proximity sensor',
  'Person Detection':
      "Dismiss or postpone the screensaver on the device's person sensor",
  'Scheduled Screensavers':
      'Switch to a different screensaver at set times of day.',
  // Media Player.
  'Sendspin Player': 'Make this device a synchronized Music Assistant player',
  'Music Assistant': 'Server, token, Quick Controls shortcut',
  'Sonos': 'Speakers on the network, add one by address',
  'AirPlay': 'Play audio from an iPhone, iPad or Mac',
  'Floating Player': 'The small card over the dashboard',
  'Now Playing': 'Full-screen view while music plays',
  'Visualizer': 'Draw the music on Now Playing',
  'Music Library': 'Browse music and play it on a speaker',
  'Lyrics': 'Synchronized lyrics, their source and timing',
  // ESPHome.
  'Notifications': 'Transparency, blur, notification sound, test notification',
  'Announcements': 'Spoken announcements from Home Assistant',
  'Bluetooth Proxy': 'Relay nearby Bluetooth devices to Home Assistant',
  'iBeacon':
      'Broadcast a Bluetooth LE iBeacon for room presence and proxy calibration',
  'GPS Sensor': 'Expose GPS sensor data to Home Assistant',
  'Advanced settings': 'Real or spoofed Wi-Fi MAC address',
  // Timers. Full screen view and Pills show with their Show timers as
  // choice and carry its name.
  'Full screen view': 'When the Timers view opens, screensaver',
  'Pills': 'Timer name, size, finished timers',
  'Shared timers': 'Timers on other kiosks, timers they share',
  'When a timer ends': 'Sound, silence and dismiss, spoken phrase',
  // Device.
  'Kiosk Satellite Service':
      'Status, what keeps it running, required permissions',
  'Remote Administration': 'Manage this kiosk from a browser on your network',
  'Battery Saver Mode':
      'Release locks and pause background work to save battery',
  'TLS and mTLS': 'Server and client certificates for encrypted connections',
  'Updates': 'Where the app looks for new releases',
  'Shizuku': 'Connection, Android permissions and setup',
  'Optional update helper': 'Silent update status, ADB setup and instructions',
  'Kiosk Satellite Analytics':
      'Share anonymized information to help improve Kiosk Satellite',
  // Read-only reports the remote admin shows about the tablet; the
  // device's own settings page has no equivalent.
  'Hardware': 'Model, Android version, addresses, memory, uptime',
  'Home Assistant': 'Connection, version and what the kiosk shows',
  'WebView': 'Engine version, renderer and user agent',
};

/// A Home Assistant *base* URL: scheme + host (+ port), nothing after.
/// Dashboard paths belong to the dashboard picker, not here.
String? validateBaseUrl(Object? value) {
  if (value is! String || value.trim().isEmpty) return null; // empty = unset
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return 'Enter a valid URL, for example '
        'https://homeassistant.local:8123';
  }
  if (uri.path.isNotEmpty && uri.path != '/') {
    return 'Enter only the base URL, without a dashboard path. Example: '
        'https://homeassistant.local:8123';
  }
  if (uri.hasQuery || uri.hasFragment) {
    return 'Enter only the base URL, without anything after the port. '
        'Example: https://homeassistant.local:8123';
  }
  return null;
}

/// Canonical stored form of a base URL: the origin alone. The validator
/// tolerates a bare trailing slash (an easy paste of the address bar), but
/// storing it breaks every consumer that appends a path — the pipeline
/// socket would dial `http://ha:8123//api/websocket`.
String normalizeBaseUrl(String value) {
  final trimmed = value.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return trimmed;
  return uri.hasPort
      ? '${uri.scheme}://${uri.host}:${uri.port}'
      : '${uri.scheme}://${uri.host}';
}

/// [SettingDef.normalizer] adapter for [normalizeBaseUrl].
Object normalizeBaseUrlSetting(Object value) =>
    value is String ? normalizeBaseUrl(value) : value;

final _mtlsHostToken = RegExp(
  r'^(\*\.[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+|'
  r'[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*|'
  r'\[?[0-9a-f:]+\]?)$',
);

String _cleanMtlsHostToken(String raw) {
  var item = raw.trim().toLowerCase();
  if (item.isEmpty) return '';
  if (item.startsWith('http://') || item.startsWith('https://')) {
    final uri = Uri.tryParse(item);
    if (uri != null && uri.host.isNotEmpty) return uri.host.toLowerCase();
  }
  if (!item.startsWith('[') && item.contains(':')) {
    final parts = item.split(':');
    if (parts.length == 2 && int.tryParse(parts[1]) != null) {
      item = parts[0];
    }
  }
  if (item.startsWith('[') && item.endsWith(']')) {
    item = item.substring(1, item.length - 1);
  }
  return item;
}

/// Parses comma- or whitespace-separated mTLS hostnames or wildcard patterns
/// (e.g. `*.example.com, ma.example.com`).
List<String> parseMtlsHosts(String raw) {
  final seen = <String>{};
  final out = <String>[];
  for (final token in raw.split(RegExp(r'[,\s]+'))) {
    final clean = _cleanMtlsHostToken(token);
    if (clean.isNotEmpty && seen.add(clean)) out.add(clean);
  }
  return out;
}

String? validateMtlsHosts(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  for (final token in value.split(RegExp(r'[,\s]+'))) {
    if (token.trim().isEmpty) continue;
    final clean = _cleanMtlsHostToken(token);
    if (clean.isEmpty ||
        clean == '*' ||
        clean == '*.' ||
        (clean.contains('*') && !clean.startsWith('*.')) ||
        (clean.startsWith('*.') && clean.substring(2).contains('*')) ||
        !_mtlsHostToken.hasMatch(clean)) {
      return 'Enter hostnames or wildcard domains such as *.example.com, '
          'separated by commas.';
    }
  }
  return null;
}

Object normalizeMtlsHostsSetting(Object value) =>
    value is String ? parseMtlsHosts(value).join(', ') : value;

/// A custom update repository: the folder that holds `releases.json` and
/// the release APKs, on any web server the kiosk can reach. Unlike a Home
/// Assistant base URL a path is expected (the folder), so only the scheme,
/// the host and a clean tail are checked.
String? validateUpdateSourceUrl(Object? value) {
  if (value is! String || value.trim().isEmpty) return null; // empty = unset
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return 'Enter the folder URL, for example '
        'http://nas.local/kiosk-satellite';
  }
  if (uri.hasQuery || uri.hasFragment) {
    return 'Enter only the folder URL, without anything after the path. '
        'Example: http://nas.local/kiosk-satellite';
  }
  return null;
}

/// Canonical stored form of the repository folder: no trailing slash (the
/// updater appends `/releases.json` and `/<asset name>` itself) and, when
/// the file itself was pasted, the folder it sits in.
String normalizeUpdateSourceUrl(String value) {
  var trimmed = value.trim();
  if (trimmed.endsWith('/releases.json')) {
    trimmed = trimmed.substring(0, trimmed.length - '/releases.json'.length);
  }
  return trimmed.replaceFirst(RegExp(r'/+$'), '');
}

/// [SettingDef.normalizer] adapter for [normalizeUpdateSourceUrl].
Object normalizeUpdateSourceUrlSetting(Object value) =>
    value is String ? normalizeUpdateSourceUrl(value) : value;

final _adminHost = RegExp(
  r'^(?=.{1,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)*[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$',
);

/// The remote admin's address as another kiosk's switcher opens it, for
/// a kiosk behind a reverse proxy: `http(s)://host[:port]` and nothing
/// else, since the switcher appends the page itself. Null for anything
/// else, including a value that would not fit the 255-byte mDNS TXT
/// entry it travels in. Also checks what other kiosks announce.
String? adminUrlOrigin(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      !_adminHost.hasMatch(uri.host) ||
      uri.userInfo.isNotEmpty ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }
  final origin = uri.hasPort
      ? '${uri.scheme}://${uri.host}:${uri.port}'
      : '${uri.scheme}://${uri.host}';
  return origin.length > 240 ? null : origin;
}

String? validateAdminUrl(Object? value) {
  if (value is! String || value.trim().isEmpty) return null; // empty = unset
  if (adminUrlOrigin(value) != null) return null;
  final uri = Uri.tryParse(value.trim());
  if (uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty &&
      ((uri.path.isNotEmpty && uri.path != '/') ||
          uri.hasQuery ||
          uri.hasFragment)) {
    return 'Enter only the address, without a path. Example: '
        'https://kiosk.example.com';
  }
  return 'Enter a valid address, for example https://kiosk.example.com';
}

Object normalizeAdminUrlSetting(Object value) =>
    value is String ? adminUrlOrigin(value) ?? value.trim() : value;

/// The Immich album pick as the `[{id, name}]` list it is stored as. A
/// bare album id is the shape the setting had while it held one album; it
/// becomes a one-entry list, name left for the Immich manager to fill in
/// from the album name that shipped beside it. Blank means the library.
Object normalizeImmichAlbumsSetting(Object value) {
  if (value is! String) return value;
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '[]';
  if (trimmed.startsWith('[')) return trimmed;
  return jsonEncode([
    {'id': trimmed, 'name': ''},
  ]);
}

const immichSharedAlbumsAll = 'all';

/// The Immich shared-album pick for All media (issue #2183): `all` for
/// every shared album on the account or the `[{id, name}]` list of the
/// chosen shared albums.
Object normalizeImmichSharedAlbumsSetting(Object value) {
  if (value is! String) return value;
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '[]';
  if (trimmed == immichSharedAlbumsAll ||
      trimmed == '"$immichSharedAlbumsAll"') {
    return immichSharedAlbumsAll;
  }
  return trimmed;
}

// ── Browser ────────────────────────────────────────────────────────────

// Hidden: the dashboard picker (Home Assistant → Dashboard) owns this
// value now — the app is Home Assistant-oriented, and a free-typed URL is
// the setup wizard's job to avoid, not offer.
const startUrl = SettingDef<String>(
  key: 'browser.start_url',
  type: SettingType.string,
  defaultValue: '',
  title: 'Start URL',
  description: 'Page loaded on launch.',
  category: 'Browser',
  hidden: true,
);

// Hidden from the generic renderers: both UIs hand-build this row inside
// the Home Assistant connection card (below Validate connection), because
// its enabled/disabled state derives from the HA URL's scheme — a plain
// http URL enables it, https keeps it disabled and off.
const secureProxy = SettingDef<bool>(
  key: 'browser.secure_proxy',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Secure context proxy',
  description:
      'Routes a plain http Home Assistant through an in-app proxy so '
      'the browser unlocks the microphone and other https-only '
      'features. Only for http URLs.',
  category: 'Home Assistant',
  hidden: true,
);

/// Optimizations group: injected scripts that keep the Home Assistant
/// connection healthy and light. Rendered under one heading in both UIs.

/// Auto-disables Home Assistant's "Suspend background connections" preference
/// so the kiosk's socket is not dropped after a few minutes off screen (see
/// disable_suspend_script.dart). On by default: a wall tablet should stay
/// connected.
const disableSuspend = SettingDef<bool>(
  key: 'browser.disable_suspend',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Keep connected in the background',
  description:
      'Turns off Home Assistant\'s "Suspend background connections" setting, '
      'which would otherwise drop the connection a few minutes after the '
      'screen goes off.',
  category: 'Home Assistant',
  section: 'Optimizations',
  subpage: 'Optimizations',
);

/// Stops the dashboard WebView's rendering while the screensaver covers it,
/// by hiding the native view (see WebViewFreeze.kt) so Chromium stops
/// compositing a page nobody can see. The page itself drops to ordinary
/// hidden-document behavior: timers throttled but running, events delivered,
/// websocket consumed — only drawing stops. Enabling it also enables
/// [disableSuspend]: a hidden page is exactly what Home Assistant's suspend
/// preference reacts to. On by default since 0.28: proven across
/// Snapdragon and MediaTek hardware, and the savings (a Tab S8 dropped
/// from 152% to 57% CPU under the screensaver) are what a wall tablet is
/// for.
const freezeOnScreensaver = SettingDef<bool>(
  key: 'browser.freeze_on_screensaver',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Pause dashboard during screensaver',
  description:
      'Stops drawing the dashboard while the screensaver covers it, '
      'cutting CPU and GPU use; the connection stays live. Not for the '
      'Dim screensaver.',
  category: 'Home Assistant',
  section: 'Optimizations',
  subpage: 'Optimizations',
);

/// Filters the HA entity-update stream to just the current view's entities, so
/// low-powered tablets stop processing the whole firehose (see
/// ws_filter_script.dart / issue #8). On by default since 0.28: views whose
/// entities cannot be determined pass through unfiltered, so the worst case
/// is the stock behavior.
const wsFilter = SettingDef<bool>(
  key: 'browser.ws_filter',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Filter dashboard updates',
  description:
      'Only process updates for entities on the current view, cutting '
      'stutter on low-powered tablets. Views that cannot be resolved '
      'stay unfiltered.',
  category: 'Home Assistant',
  section: 'Optimizations',
  subpage: 'Optimizations',
);

const pauseDashboardCameras = SettingDef<bool>(
  key: 'browser.pause_dashboard_cameras',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Pause HA dashboard camera streams during screensaver',
  description:
      'Pauses supported muted camera streams on the Home Assistant dashboard '
      'while the screensaver covers it. Streams reconnect when it closes. '
      'Does not affect the device camera or the Camera Streams feature.',
  category: 'Home Assistant',
  section: 'Optimizations',
  subpage: 'Optimizations',
);

const autoReloadOnError = SettingDef<bool>(
  key: 'browser.auto_reload_on_error',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Auto-reload on error',
  description: 'Recover automatically from page failures and app crashes.',
  category: 'Browser',
);

/// The share of the screen's resolution a web page is drawn at (issue
/// #1846). Below 100 the dashboard page, a page opened over it and the
/// Website screensaver are laid out smaller and painted back up to their
/// place on the screen (RenderScaleBox), so a canvas, a 3D scene or a large
/// repaint costs the GPU that much less on a 2.5K or 4K panel. The page
/// keeps its layout: the viewport scale takes the factor in and
/// devicePixelRatio reports it (render_scale_script.dart). Read when a
/// WebView is created, so a change rebuilds it.
const browserRenderScale = SettingDef<num>(
  key: 'browser.render_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Render scale',
  description:
      'Draws dashboards and web pages at a lower resolution and scales them '
      'up to fill the screen. Lower values reduce GPU load and heat on high '
      'resolution screens and make text softer. Changing it reloads the page.',
  category: 'Browser',
  min: 50,
  max: 100,
  step: 5,
  unit: '%',
);

const browserZoom = SettingDef<num>(
  key: 'browser.zoom',
  type: SettingType.number,
  defaultValue: 1,
  title: 'Zoom level',
  description:
      'Scales the whole page. Above 1x for wall tablets viewed from a '
      'distance; below 1x fits more dashboard on a small screen.',
  category: 'Browser',
  min: 0.5,
  max: 4,
  step: 0.05,
  unit: 'x',
);

/// How the window treats a camera cutout (punch hole, notch). The kiosk
/// default is to claim the cutout row and withhold the safe-area inset from
/// the page (see CutoutLayout.kt), so Home Assistant never pads its header;
/// dashboards with controls at the very top can avoid the cutout instead
/// (discussion #102). Applied live through the kiosk_lock channel, and read
/// natively from SharedPreferences at Activity creation so the window is
/// right from the first frame. Lives on the Screen & Audio page: it shapes
/// the window, not the browser, even though the key predates the move.
const browserCutoutMode = SettingDef<String>(
  key: 'browser.cutout_mode',
  type: SettingType.select,
  defaultValue: 'always',
  title: 'Display cutout',
  description:
      'What to do with the screen area around a camera cutout or punch '
      'hole. Pick Avoid the cutout if the camera sits on top of buttons at '
      'the top of the dashboard.',
  category: 'Screen & Audio',
  section: 'Screen',
  options: ['always', 'short_edges', 'default', 'never'],
  optionLabels: {
    'always': 'Use the cutout area',
    'short_edges': 'Short edges only',
    'default': 'System default',
    'never': 'Avoid the cutout',
  },
);

/// Which way the screen faces. Devices without a rotation sensor, or ones
/// mounted in a frame that the sensor misreads, keep whatever orientation
/// Android picked at boot; forcing one here rotates the window regardless
/// (issue #541). Applied live through the kiosk_lock channel, and read
/// natively from SharedPreferences at Activity creation so the window is
/// right from the first frame.
const screenOrientation = SettingDef<String>(
  key: 'screen.orientation',
  type: SettingType.select,
  defaultValue: 'auto',
  title: 'Screen orientation',
  description:
      'Force the screen into one orientation. Use this on a device without '
      'a rotation sensor, or one mounted a way the sensor gets wrong.',
  category: 'Screen & Audio',
  section: 'Screen',
  options: [
    'auto',
    'landscape',
    'reverse_landscape',
    'portrait',
    'reverse_portrait',
  ],
  optionLabels: {
    'auto': 'Automatic',
    'landscape': 'Landscape',
    'reverse_landscape': 'Reverse landscape',
    'portrait': 'Portrait',
    'reverse_portrait': 'Reverse portrait',
  },
);

/// Whether the status bar stays hidden (issue #1102). Off, it stays up and
/// the app sits below it. With [screenHideNavigationBar] this replaced the
/// single Full screen switch of issue #1076 (screen.full_screen, migrated
/// in SettingsManager). Kiosk mode and lockdown hide both bars whatever
/// these say (see hidesStatusBar). Applied live through the kiosk_lock
/// channel, and read natively from SharedPreferences at Activity creation
/// so the window is right from the first frame.
const screenHideStatusBar = SettingDef<bool>(
  key: 'screen.hide_status_bar',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Hide status bar',
  description:
      'Turn off to keep the clock and notification icons at the top of the '
      'screen. Kiosk mode always hides it.',
  category: 'Screen & Audio',
  section: 'Screen',
);

/// Whether the navigation bar stays hidden. Off, it stays up and the app
/// sits above it, which keeps a tablet's taskbar one tap away (issue #1076).
const screenHideNavigationBar = SettingDef<bool>(
  key: 'screen.hide_navigation_bar',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Hide navigation bar',
  description:
      'Turn off to keep the navigation buttons on screen, along with the '
      'taskbar on tablets. Kiosk mode always hides it.',
  category: 'Screen & Audio',
  section: 'Screen',
);

/// Whether the app shows over a secured lock screen (discussion #1105).
/// Screen off is device-admin lockNow, which arms the lock screen, and a
/// wake clears only one with no PIN, pattern or password behind it. On,
/// MainActivity is flagged show-when-locked, so the dashboard comes back
/// over the lock screen while Home, Recents and every other app still ask
/// for the credential. Off by default: it opens the dashboard to anyone in
/// front of a locked device. Applied live through the kiosk_lock channel,
/// and read natively at Activity creation.
const screenShowOnLockScreen = SettingDef<bool>(
  key: 'screen.show_on_lock_screen',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show over lock screen',
  description:
      'Show the dashboard on top of a PIN, pattern or password lock screen. '
      'The rest of the device stays locked.',
  category: 'Screen & Audio',
  section: 'Screen',
);

const pinchToZoom = SettingDef<bool>(
  key: 'browser.pinch_to_zoom',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable pinch to zoom',
  description:
      'Zoom the page with a two-finger pinch. Off by default so a kiosk '
      'dashboard stays put under stray touches.',
  category: 'Browser',
);

const disableScrolling = SettingDef<bool>(
  key: 'browser.disable_scrolling',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Disable scrolling',
  description:
      'Lock the page in place so it cannot be scrolled in any direction. '
      'Taps and buttons keep working.',
  category: 'Browser',
);

const disableCache = SettingDef<bool>(
  key: 'browser.disable_cache',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Disable cache',
  description:
      'Always fetch from the network and drop cached page data on load, '
      'so a redeployed dashboard always comes back fresh. Slow; treat '
      'it as a development aid.',
  category: 'Browser',
);

const browserInjectJs = SettingDef<String>(
  key: 'browser.inject_js',
  type: SettingType.string,
  defaultValue: '',
  title: 'Inject JavaScript on the HA dashboard',
  description:
      'Run this JavaScript code after every load of the dashboard page. '
      'Useful to hide distracting elements or tweak a dashboard you do '
      'not control.',
  category: 'Browser',
  multiline: true,
  placeholder:
      "// Example: hide a distracting element\n"
      "document.querySelector('#banner').style.display = 'none';",
);

const browserInjectJsExternal = SettingDef<String>(
  key: 'browser.inject_js_external',
  type: SettingType.string,
  defaultValue: '',
  title: 'Inject JavaScript on external pages',
  description:
      'Run this JavaScript code after loading each external page: pages '
      'opened by a dashboard link, dashboard rotation pages and the '
      'website screensaver. The Music Assistant page is left alone.',
  category: 'Browser',
  multiline: true,
  placeholder:
      "// Example: zoom a site that ignores the dashboard zoom level\n"
      "document.documentElement.style.zoom = '1.25';",
);

const allowMixedContent = SettingDef<bool>(
  key: 'browser.allow_mixed_content',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Allow mixed content',
  description:
      'Let HTTPS pages load insecure HTTP resources. Helps when Home '
      'Assistant mixes http:// content into an https:// dashboard.',
  category: 'Browser',
);

const ignoreSslErrors = SettingDef<bool>(
  key: 'browser.ignore_ssl_errors',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Ignore SSL errors',
  description:
      'Accept untrusted or self-signed certificates. Use only on your own '
      'network, since it disables certificate verification.',
  category: 'Browser',
);

/// A user agent header value: one line, no control characters. The field
/// is a multiline editor, and a line break typed or pasted there is not
/// valid in a header, so each run of them becomes one space.
String normalizeUserAgent(String value) => value
    .replaceAll(RegExp(r'[\x00-\x1F\x7F]+'), ' ')
    .replaceAll(RegExp(' {2,}'), ' ')
    .trim();

/// [SettingDef.normalizer] adapter for [normalizeUserAgent].
Object normalizeUserAgentSetting(Object value) =>
    value is String ? normalizeUserAgent(value) : value;

/// The user agent the web views send in place of the WebView's own, for a
/// site that turns away the default one (issue #1425: a firewall that
/// refuses any user agent with the word Echo, which the Echo images carry
/// in their model name). Empty keeps the default. It covers the dashboard,
/// external pages and the Website screensaver. The app's own requests keep
/// [AppIdentity.userAgent].
const browserUserAgent = SettingDef<String>(
  key: 'browser.user_agent',
  type: SettingType.string,
  defaultValue: '',
  title: 'Custom user agent',
  description:
      'Sent to websites in place of the default user agent. Leave empty '
      'to use the default.',
  category: 'Browser',
  // A user agent runs well past a one-line field, so it gets the editor
  // with several lines. The normalizer folds any line break typed or
  // pasted there into a space.
  multiline: true,
  normalizer: normalizeUserAgentSetting,
);

// Hidden: the URL Filter page in both settings surfaces owns this value,
// a JSON array of {name, pattern, type, scope, action} rules for the
// addresses the web views block, or the only ones they open (see
// url_filter.dart). No subpage: both UIs place that page's entry row by
// hand, at the end of Web Browsing.
const browserUrlFilter = SettingDef<String>(
  key: 'browser.url_filter',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'URL Filter',
  description:
      'Addresses the dashboard and external pages block, or the only ones '
      'they open.',
  category: 'Browser',
  hidden: true,
);

// Hidden: drawn by hand as the switch on the URL Filter page on both
// surfaces. Off, a blocked navigation is only logged.
const browserUrlFilterNotice = SettingDef<bool>(
  key: 'browser.url_filter_notice',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show blocked page notice',
  description:
      "Show a short notice with the rule's name when a page is blocked.",
  category: 'Browser',
  hidden: true,
);

// ── Web content (permissions, à la Fully Kiosk) ────────────────────────

const webMicrophone = SettingDef<bool>(
  key: 'web.microphone',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable microphone access',
  description:
      'Let web pages use the microphone (required for Voice Satellite).',
  category: 'Web Content',
  hidden: true,
);

const webCamera = SettingDef<bool>(
  key: 'web.camera',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable webcam access',
  description: 'Let web pages use the camera.',
  category: 'Web Content',
  hidden: true,
);

/// Whether a page may read the device position through the HTML5
/// Geolocation API (issue #1383): a weather radar or map card centering on
/// the tablet. Off by default, and the one web grant with a row, in
/// its own group on the Web Browsing page with the Location grant under it.
/// Chromium offers the API to pages loaded over HTTPS only.
const webGeolocation = SettingDef<bool>(
  key: 'web.geolocation',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable geolocation access',
  description:
      'Lets pages read the device location, such as a weather radar or a '
      'map. Only pages loaded over HTTPS can ask for it.',
  category: 'Browser',
  section: 'HTML5 Geolocation',
);

const webAutoplay = SettingDef<bool>(
  key: 'web.autoplay',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Autoplay audio and video',
  description: 'Allow media to play without a user gesture.',
  category: 'Web Content',
  hidden: true,
);

const webPopups = SettingDef<bool>(
  key: 'web.popups',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable pop-ups',
  description: 'Allow pages to open new windows via JavaScript.',
  category: 'Web Content',
  hidden: true,
);

// ── Kiosk Mode ─────────────────────────────────────────────────────────
//
// Fully-style device lockdown. What Android lets an ordinary app do, it
// does; what it does not, the descriptions say honestly: the power button
// cannot be intercepted (the screen is re-woken instead), and the home
// button is only blocked through OS screen pinning.

const kioskEnabled = SettingDef<bool>(
  key: 'kiosk.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable kiosk mode',
  description:
      'Lock the tablet into Kiosk Satellite. The menu swipe is replaced '
      'by the exit gesture, the back button stays inside the kiosk, and '
      'the protections below arm.',
  category: 'Kiosk',
);

const kioskStartOnBoot = SettingDef<bool>(
  key: 'kiosk.start_on_boot',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Start on boot',
  description:
      'Launch Kiosk Satellite when the device powers on. On Android 10+ '
      'this needs the display over other apps permission; Android asks '
      'on first enable.',
  category: 'Kiosk',
);

const kioskExitGesture = SettingDef<String>(
  key: 'kiosk.exit_gesture',
  type: SettingType.select,
  defaultValue: 'taps7',
  title: 'Kiosk exit gesture',
  description:
      'Fast taps anywhere unlock Quick Controls (or open Settings when '
      'Quick Controls is not in the layout), after the PIN if one is set. '
      'Hold variants need the last tap held down. When disabled, only '
      'the remote admin can reach settings.',
  category: 'Kiosk',
  options: ['taps5', 'taps7', 'taps5hold', 'taps7hold', 'none'],
  optionLabels: {
    'taps5': '5 fast taps',
    'taps7': '7 fast taps',
    'taps5hold': '5 fast taps, holding the last',
    'taps7hold': '7 fast taps, holding the last',
    'none': 'Disabled (remote admin only)',
  },
  dependsOn: 'kiosk.enabled',
);

const kioskPin = SettingDef<String>(
  key: 'kiosk.pin',
  type: SettingType.password,
  defaultValue: '',
  title: 'Kiosk mode PIN',
  description:
      'Asked after the exit gesture before unlocking Quick Controls or '
      'Settings. Leave empty for no PIN.',
  category: 'Kiosk',
  secret: true,
  dependsOn: 'kiosk.enabled',
);

const kioskDisableStatusBar = SettingDef<bool>(
  key: 'kiosk.disable_status_bar',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Disable status bar',
  description:
      'Block the status bar pull-down with a shield over the top edge. '
      'Needs the display over other apps permission; Android asks on '
      'first enable.',
  category: 'Kiosk',
  dependsOn: 'kiosk.enabled',
);

const kioskDisableVolume = SettingDef<bool>(
  key: 'kiosk.disable_volume',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Disable volume buttons',
  description: 'Swallow the hardware volume keys.',
  category: 'Kiosk',
  dependsOn: 'kiosk.enabled',
);

const kioskDisablePower = SettingDef<bool>(
  key: 'kiosk.disable_power',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Disable power button',
  description:
      'Android cannot block the power button, so the screen turns right '
      'back on when it is pressed. Turning the screen off remotely '
      'still works.',
  category: 'Kiosk',
  dependsOn: 'kiosk.enabled',
);

const kioskDisableHome = SettingDef<bool>(
  key: 'kiosk.disable_home',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Disable home button',
  description:
      'Pin the app with Android screen pinning, which blocks the home and '
      'recents buttons. Android asks to confirm the first time.',
  category: 'Kiosk',
  dependsOn: 'kiosk.enabled',
);

const kioskDisableContextMenus = SettingDef<bool>(
  key: 'kiosk.disable_context_menus',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Disable context menus',
  description:
      'Suppress long-press menus and text selection inside the web view.',
  category: 'Kiosk',
  dependsOn: 'kiosk.enabled',
);

// ── Gestures (issue #99) ───────────────────────────────────────────────
//
// The configured mappings as a JSON list of
//   {"id": "...", "trigger": {"type": ..., ...}, "action": {"type": ..., ...}}
// entries. Hand-built editors on the device and in the remote admin write
// it; the generic settings renderer skips it. Trigger shapes and action
// types are documented in managers/gestures/gesture_mappings.dart.
const gestureMappings = SettingDef<String>(
  key: 'gestures.mappings',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Gestures',
  description: 'Gestures and the actions they trigger.',
  category: 'Gestures',
  hidden: true,
);

// Deliberateness thresholds for the clap detector (discussion #177: a child
// playing with toys near the device produced enough clap-shaped impulses to
// false-trigger). Standard already requires a quiet lead-in and consistent
// rhythm and loudness; Strict tightens all three and wants louder claps.
// Large room (#1026) gives a clap that is still ringing in a big, hard room
// time to fade instead of reading it as sustained sound.
const clapStrictness = SettingDef<String>(
  key: 'gestures.clap_strictness',
  type: SettingType.select,
  defaultValue: 'standard',
  options: ['standard', 'strict', 'large_room'],
  optionLabels: {
    'standard': 'Standard',
    'strict': 'Strict',
    'large_room': 'Large room',
  },
  title: 'Clap detection',
  description:
      'Strict needs louder, evenly spaced claps. Large room gives claps '
      'time to fade in an echoey room.',
  category: 'Gestures',
);

const handGestureHoldSeconds = SettingDef<num>(
  key: 'gestures.hand_hold_seconds',
  type: SettingType.number,
  defaultValue: 1,
  min: 0,
  max: 3,
  step: 0.5,
  unit: 's',
  normalizer: normalizeHandGestureHold,
  title: 'Hold duration',
  description:
      'Hold the same finger gesture for this long before its action runs. '
      'Increase this to reduce accidental triggers.',
  category: 'Gestures',
);

Object normalizeHandGestureHold(Object value) =>
    value is num && value.isFinite ? (value.clamp(0, 3) * 2).round() / 2 : 0;

// The quick-actions escape hatch (issue #64): a wall-mounted kiosk in
// lockdown still wants "back to the dashboard" and "show the camera" to
// be one swipe away. Off by default — kiosk mode keeps its full lock
// until the owner opts in — and the menu it opens is restricted to the
// harmless subset picked below; everything else stays behind the exit
// gesture and PIN.

const kioskAllowDrawer = SettingDef<bool>(
  key: 'kiosk.allow_drawer',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Allow Quick Controls while locked',
  description:
      'Allow swiping to Quick Controls without the exit gesture or PIN, '
      'limited to the active user\'s role permissions.',
  category: 'Kiosk',
  dependsOn: 'kiosk.enabled',
);

// ── Lockdown Mode (discussion #143) ────────────────────────────────────
// The house-is-empty switch: one toggle that makes the tablet untouchable
// and unhearable without dismantling the owner's kiosk configuration.
// While it holds, every kiosk protection arms whatever its individual
// switch says, and wake word detection is muted; the PIN stays the kiosk
// PIN. Setup stays in Remote Admin, with an opt-in menu shortcut for
// locking the screen at the device. While lockdown is on, its own exit
// gesture below replaces the kiosk one, so the two can share a value
// without ever being armed together.

// Per device (issue #1505): the switch is this kiosk's live state, and a
// fleet sync would unlock a follower locked on its own. The rest of the
// Lockdown setup still travels with its category.
const lockdownEnabled = SettingDef<bool>(
  key: 'lockdown.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable Lockdown Mode',
  description:
      'Disables screen interactions until turned off either from Home '
      'Assistant or with the exit gesture.',
  category: 'Lockdown',
  perDevice: true,
);

/// Where the kiosk menu's Lockdown Mode row had its own switch. A link to
/// Drawer menu items now (issue #1194), which decides every row.
const lockdownMenu = SettingDef<bool>(
  key: 'lockdown.menu',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Lockdown',
  linksTo: 'ui.drawer_items',
);

// A lock started from the kiosk menu is usually a screen wipe (issue
// #1367), so it can lift on its own. Locks from Home Assistant or the
// remote admin hold until turned off. Not gated on lockdown.enabled: it is
// set up while the screen is unlocked.
const lockdownAutoUnlockMinutes = SettingDef<num>(
  key: 'lockdown.auto_unlock_minutes',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Unlock automatically after',
  description:
      'Turns Lockdown Mode off after this long when it is started from '
      'Quick Controls. Set to 0 to stay locked.',
  category: 'Lockdown',
  min: 0,
  max: 10,
  step: 1,
  unit: 'min',
);

// The blackout variant: the same shield painted solid black. The panel
// stays lit (turning it off would freeze the app and the admin server
// with it, same reasoning as the screensaver's black mode) but the
// dashboard WebView stops compositing underneath via the covered-surface
// freeze, so a blacked-out lockdown costs less power than a visible one.
const lockdownBlackout = SettingDef<bool>(
  key: 'lockdown.blackout',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Blackout screen',
  description: 'Turns the screen black while locked.',
  category: 'Lockdown',
  dependsOn: 'lockdown.enabled',
);

const lockdownAllowScreensaver = SettingDef<bool>(
  key: 'lockdown.allow_screensaver',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Allow screensaver',
  description:
      'Lets the screensaver run while locked. Dismiss on motion stays '
      'deactivated until the lock lifts.',
  category: 'Lockdown',
  dependsOn: 'lockdown.enabled',
);

/// The At a Glance entities run their tap actions on the screensaver while
/// Lockdown Mode holds. The shield lets touches through while the
/// screensaver shows and the in-app shield passes only the ones that land
/// on an entity with a tap action; everything else stays locked. Off by
/// default: a locked tablet answers no touch.
const lockdownAllowGlance = SettingDef<bool>(
  key: 'lockdown.allow_glance',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Allow At a Glance tap actions',
  description:
      'Lets the At a Glance entities run their tap actions on the '
      'screensaver while locked. The rest of the screen stays locked.',
  category: 'Lockdown',
  dependsOn: 'lockdown.allow_screensaver',
);

/// Voice Satellite keeps listening while Lockdown Mode holds: the wake
/// word engine stays on, and the answer shows under the shield, which
/// still takes every touch. Off by default: a locked tablet answers
/// neither touch nor voice.
const lockdownAllowVoice = SettingDef<bool>(
  key: 'lockdown.allow_voice',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Allow Voice Satellite',
  description:
      'Keeps listening for the wake word while locked. Touches stay blocked.',
  category: 'Lockdown',
  dependsOn: 'lockdown.enabled',
);

const lockdownExitGesture = SettingDef<String>(
  key: 'lockdown.exit_gesture',
  type: SettingType.select,
  defaultValue: 'taps7',
  title: 'Lockdown exit gesture',
  description:
      'Fast taps anywhere turn Lockdown Mode off, after the kiosk PIN if '
      'one is set. Hold variants need the last tap held down. When '
      'disabled, only the remote admin or Home Assistant can turn it off.',
  category: 'Lockdown',
  options: ['taps5', 'taps7', 'taps5hold', 'taps7hold', 'none'],
  optionLabels: {
    'taps5': '5 fast taps',
    'taps7': '7 fast taps',
    'taps5hold': '5 fast taps, holding the last',
    'taps7hold': '7 fast taps, holding the last',
    'none': 'Disabled (remote only)',
  },
  dependsOn: 'lockdown.enabled',
);

/// Kiosk Mode > Ground Control Vision Match: the menu opens after the exit
/// gesture without the PIN while an allowed user with an Admin role is
/// recognized at the kiosk.
const kioskFaceSkipPin = SettingDef<bool>(
  key: 'kiosk.face_skip_pin',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Skip PIN when an admin is recognized',
  description:
      'Open the menu without asking for the PIN when an administrator is '
      'recognized at the screen.',
  category: 'Kiosk',
  section: 'Ground Control Vision Match',
  dependsOn: 'kiosk.enabled',
  alsoDependsOn: 'vision_match.face_recognition',
  groundControl: 'vision',
);

/// Lockdown Mode > Ground Control Vision Match: Lockdown Mode is turned off
/// when an allowed user whose role can disable Lockdown Mode arrives at the
/// kiosk, and the exit gesture skips the kiosk PIN while one of them is there.
/// Shown with Lockdown Mode off too, since it acts on a lock from Home
/// Assistant.
const lockdownFaceDisable = SettingDef<bool>(
  key: 'lockdown.face_disable',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Disable Lockdown Mode for allowed users',
  description:
      'Unlock the screen automatically when a user with permission to disable '
      'Lockdown Mode is recognized. Turn this off before cleaning the screen.',
  category: 'Lockdown',
  section: 'Ground Control Vision Match',
  alsoDependsOn: 'vision_match.face_recognition',
  groundControl: 'vision',
);

/// Lockdown Mode on again [lockdownFaceRelockAfter] after no allowed user who
/// can disable Lockdown Mode is in view. Off by default.
const lockdownFaceRelock = SettingDef<bool>(
  key: 'lockdown.face_relock',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Turn Lockdown Mode back on',
  description:
      'Lock the screen again 10 seconds after everyone with permission to '
      'disable Lockdown Mode leaves camera view.',
  category: 'Lockdown',
  section: 'Ground Control Vision Match',
  dependsOn: 'lockdown.face_disable',
  groundControl: 'vision',
);

/// How long after the last allowed user was in view Turn Lockdown Mode back on
/// locks again.
const lockdownFaceRelockAfter = Duration(seconds: 10);

/// Maps legacy `'people'` / `'recognized'` option values to `'allowed'`.
Object normalizeAllowedUsersOption(Object value) =>
    value == 'people' || value == 'recognized' ? 'allowed' : value;

// ── App Launcher ───────────────────────────────────────────────────────
// The minimal app selector (issue #114): a dedicated kiosk that doubles as
// a media player or alarm clock needs a sanctioned way into a few other
// apps without leaving lockdown. The owner picks the apps; the launcher
// overlay offers exactly those and nothing else. Its own settings page:
// the launcher works with or without kiosk mode, so it does not live
// under the lockdown settings.

// Master switch, off by default. While off the launcher is genuinely
// gone, not just empty: no menu entry, showAppLauncher refuses (which
// covers the remote API), and the ESPHome button refuses too.
const launcherEnabled = SettingDef<bool>(
  key: 'launcher.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable App Launcher',
  description: 'Open a picked set of installed apps from the kiosk.',
  category: 'Launcher',
);

// The chosen apps as a JSON list of {package, label}. Hand-built pickers
// on the device and in the remote admin write it; the generic settings
// renderer skips it (a raw JSON field is not something to type). Labels
// are cached at pick time so both UIs can show names offline.
const launcherApps = SettingDef<String>(
  key: 'launcher.apps',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Apps',
  description: 'The apps the launcher offers.',
  category: 'Launcher',
  dependsOn: 'launcher.enabled',
);

// Issue #1942: a kiosk with a second screen (a remote with a keypad panel,
// a tablet on HDMI) opens its apps there and stays on its own. The value
// is the display's name, because Android gives a display a new id each
// time it is connected, and empty is the kiosk's own display. The choices
// are the displays the device lists (AppLauncherManager), and the row is
// left out while the device has only one.
const launcherDisplay = SettingDef<String>(
  key: 'launcher.display',
  type: SettingType.select,
  defaultValue: '',
  options: [''],
  // Android's own names, filled in live (SettingsManager.optionLabel).
  optionLabels: {},
  title: 'Open apps in this display',
  description: 'The display where apps open.',
  category: 'Launcher',
  dependsOn: 'launcher.enabled',
);

/// What the row above says under its name while the saved display is not
/// connected, in both settings UIs.
const launcherDisplayMissingNotice =
    'This display is not connected. Apps open on the kiosk display.';

// The display of each launcher app that does not follow the one above: a
// JSON map of package to the display's name, with an empty name for the
// kiosk's own display. An app left out follows launcher.display. In a
// setting of its own, like the kiosk's allowed apps, so the apps list and
// its picker stay as they are. Hand-built on both UIs as a group of its
// own, a row per launcher app, shown with a second display connected.
const launcherAppDisplays = SettingDef<String>(
  key: 'launcher.app_displays',
  type: SettingType.string,
  defaultValue: '{}',
  title: 'Display per app',
  description: 'Default follows the display picked above.',
  category: 'Launcher',
  dependsOn: 'launcher.enabled',
  hidden: true,
);

// The way back by hand on a device with no Home key and no gesture
// navigation (issue #2076): a button over an app opened through launchApp.
// Independent of Return automatically and shown on the same trigger. It
// needs the same draw-over-apps grant.
const launcherReturnButton = SettingDef<bool>(
  key: 'launcher.return_button',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show return button',
  description:
      'Shows a button over the other app that brings the kiosk back. Drag '
      'it to move it.',
  category: 'Launcher',
  dependsOn: 'launcher.enabled',
);

// The way back without a gesture or a hand: after an app opened through
// launchApp (the launcher, a gesture, an ESPHome button), an idle clock brings the
// kiosk to the front again. Idle, not elapsed (issue #317): a touch
// watch window restarts the clock on every touch in the other app, so
// someone using it is not pulled out mid-task. Uses the same bringToFront
// as the wake word, so on Android 10+ it needs the draw-over-apps grant,
// which the touch watch rides too; enabling this fires the grant screen
// when it is missing (see AppLauncherManager).
const launcherAutoReturn = SettingDef<bool>(
  key: 'launcher.auto_return',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Return automatically',
  description:
      'Come back to the kiosk once the other app has gone untouched for '
      'a while.',
  category: 'Launcher',
  dependsOn: 'launcher.enabled',
);

const launcherAutoReturnSeconds = SettingDef<num>(
  key: 'launcher.auto_return_seconds',
  type: SettingType.number,
  defaultValue: 300,
  min: 10,
  title: 'Return after (seconds)',
  description:
      'Time without a touch in the other app before the kiosk comes back.',
  category: 'Launcher',
  dependsOn: 'launcher.auto_return',
);

// Issue #1055: a video or song in another app is someone using it even
// without a touch, so the idle clock holds while any app's media session
// plays and starts over once it stops. Reading other apps' sessions needs
// the Notification access grant; without it nothing reads as playing.
const launcherAutoReturnMedia = SettingDef<bool>(
  key: 'launcher.auto_return_media',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Wait during media and calls',
  description: 'Do not come back during video, music or calls.',
  category: 'Launcher',
  dependsOn: 'launcher.auto_return',
);

/// The kiosk menu's Apps row, decided in Drawer menu items like every other
/// row (issue #1194). A link to it, where the launcher is set up.
const launcherMenu = SettingDef<bool>(
  key: 'launcher.menu',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Launcher',
  dependsOn: 'launcher.enabled',
  linksTo: 'ui.drawer_items',
);

// ── Home Launcher ──────────────────────────────────────────────────────
// The HOME role (issue #219): the kiosk registers as the device's home
// app and replaces the OEM launcher outright. The system starts it at
// boot itself (no stock-launcher flash) and every HOME press lands on the
// kiosk with no pinning and no consent dialog. The safety net is native
// (HomeFuse): a kiosk that crash-loops while holding HOME hands the role
// back to the OEM launcher on its own, so nobody is ever stranded.

const homeLauncherEnabled = SettingDef<bool>(
  key: 'home.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Act as the home screen',
  description:
      'Register Kiosk Satellite as the device home screen: the kiosk starts '
      'at boot and every home press returns to it. Turns itself off and '
      'restores the previous launcher if the app fails to start '
      'repeatedly.',
  category: 'Home',
);

// The role already makes HOME land on the kiosk, so on devices without
// device ownership the consent-gated pin is skipped by default; this
// turns it back on for the native recents/back blocking it still buys.
// Device-owner installs pin silently either way and ignore this.
const homeKeepPinning = SettingDef<bool>(
  key: 'home.keep_pinning',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Keep screen pinning',
  description:
      'Pin the screen even while Kiosk Satellite is the home screen. Blocks '
      'recents and back natively, but brings back the pinning '
      'confirmation dialog on devices without device ownership.',
  category: 'Home',
  dependsOn: 'home.enabled',
);

// ── Screen & Audio ─────────────────────────────────────────────────────

// What the last screen-off actually did to the panel: on some devices the
// display never goes dark, because the ROM lights an always-on clock the
// moment lockNow puts the device to sleep (issue #51). Learned by looking
// rather than asked, because the setting behind it reads as "unset" while
// the ROM default has it on. Hidden: it reports the device, it does not
// configure it.
const screenAmbientDisplay = SettingDef<bool>(
  key: 'screen.ambient_display',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Device keeps the panel lit',
  description:
      'Whether turning the screen off leaves this device showing an ambient '
      'lock screen.',
  category: 'Screen & Audio',
  hidden: true,
  perDevice: true,
);

const keepScreenOn = SettingDef<bool>(
  key: 'screen.keep_on',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Keep screen on',
  description: 'Prevent the OS from turning the screen off.',
  category: 'Screen & Audio',
  section: 'Screen',
);

// Off by default: a slider with no gate would override every device's
// OS-managed brightness the moment it upgrades.
const setBrightnessOnLaunch = SettingDef<bool>(
  key: 'screen.set_brightness_on_launch',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Set brightness on launch',
  description: 'Apply the default brightness whenever the app starts.',
  category: 'Screen & Audio',
  section: 'Screen',
);

const defaultBrightness = SettingDef<num>(
  key: 'screen.default_brightness',
  type: SettingType.number,
  defaultValue: 0.8,
  title: 'Default brightness',
  description:
      'Screen brightness applied when the app starts. Moving the slider '
      'applies it immediately.',
  category: 'Screen & Audio',
  section: 'Screen',
  min: 0,
  max: 1,
  step: 0.01,
  unit: '%',
  dependsOn: 'screen.set_brightness_on_launch',
);

// Adaptive brightness (issue #343): the room's light sets the screen
// brightness on the device itself, so the mapping keeps working with Home
// Assistant unreachable. Its own page: the switch, the live sensor reading
// and the curve (issue #742), four points both UIs draw as one editor. The
// ends are the four settings below; the middle two points are hidden
// settings of their own. The screensaver and Dim sliders keep their
// meaning as the level in a bright room and scale with the curve; Default
// brightness stands down while the switch is on.
const adaptiveBrightness = SettingDef<bool>(
  key: 'screen.adaptive_brightness',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Adaptive brightness',
  description:
      'Dim the screen as the room gets darker, using the ambient light '
      'sensor.',
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Adaptive brightness',
);

// The light level can come from a Home Assistant entity instead of the
// device's own sensor (issue #911): a tablet without one, or a sensor
// better placed than the one behind the bezel. The device sensor is the
// default. The reading is followed live over a subscription of this
// app's own while adaptive brightness is on.
const adaptiveUseEntity = SettingDef<bool>(
  key: 'screen.adaptive_use_entity',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Use Home Assistant entity',
  description: "Read the room's light level from a Home Assistant sensor.",
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Adaptive brightness',
  dependsOn: 'screen.adaptive_brightness',
);

// Picked with the entity search on both UIs, never typed.
const adaptiveLightEntity = SettingDef<String>(
  key: 'screen.adaptive_light_entity',
  type: SettingType.string,
  defaultValue: '',
  title: 'Light sensor entity',
  description: 'The Home Assistant sensor that reports the light level in lux.',
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Adaptive brightness',
  dependsOn: 'screen.adaptive_use_entity',
);

// A hand reaching for a button or tapping the screen shades a bezel light
// sensor for a second or two (discussion #2004). Waiting before dimming
// lets passing shadows clear without moving the panel, while brightening
// still happens right away when room lights come on.
const adaptiveResponseDelay = SettingDef<num>(
  key: 'screen.adaptive_response_delay',
  type: SettingType.number,
  defaultValue: 4,
  min: 0,
  max: 15,
  step: 1,
  unit: 's',
  title: 'Response delay',
  description:
      'Wait this long after the light drops before dimming the screen, so '
      'passing shadows do not dim it. Set to 0 to dim right away.',
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Adaptive brightness',
  dependsOn: 'screen.adaptive_brightness',
);

const adaptiveMinBrightness = SettingDef<num>(
  key: 'screen.adaptive_min_brightness',
  type: SettingType.number,
  defaultValue: 0.15,
  title: 'Minimum brightness',
  description: 'Screen brightness in a dark room.',
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Brightness curve',
  min: 0,
  max: 1,
  step: 0.01,
  unit: '%',
  dependsOn: 'screen.adaptive_brightness',
  crossValidator: validateMinBelowMax,
);

const adaptiveMaxBrightness = SettingDef<num>(
  key: 'screen.adaptive_max_brightness',
  type: SettingType.number,
  defaultValue: 0.8,
  title: 'Maximum brightness',
  description: 'Screen brightness in a bright room.',
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Brightness curve',
  min: 0,
  max: 1,
  step: 0.01,
  unit: '%',
  dependsOn: 'screen.adaptive_brightness',
  crossValidator: validateMaxAboveMin,
);

// Light sensors disagree wildly about what a lit room reads (an Echo Show 8
// reports about 50 lx with every light on, a tablet by a window
// thousands), so the curve editor marks the live reading on the chart and
// takes typed values as well as drags.
const adaptiveDarkLux = SettingDef<num>(
  key: 'screen.adaptive_dark_lux',
  type: SettingType.number,
  defaultValue: 5,
  title: 'Dark room (lx)',
  description:
      'Light level at or below which the screen sits at Minimum brightness.',
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Brightness curve',
  dependsOn: 'screen.adaptive_brightness',
  validator: validateLux,
  crossValidator: validateDarkBelowBright,
);

const adaptiveBrightLux = SettingDef<num>(
  key: 'screen.adaptive_bright_lux',
  type: SettingType.number,
  defaultValue: 300,
  title: 'Bright room (lx)',
  description:
      'Light level at or above which the screen sits at Maximum brightness.',
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Brightness curve',
  dependsOn: 'screen.adaptive_brightness',
  validator: validateLux,
  crossValidator: validateBrightAboveDark,
);

// The curve's middle two points (issue #742), hidden: the editor on both
// UIs draws and writes them. Stored as shares of the span between the
// ends, not as absolute values: a position is the point's light level
// along the log scale from Dark room to Bright room, a level its
// brightness on the way from the Dark room end's to the Bright room
// end's. That way Home Assistant's Screen light, which turns Maximum
// brightness, stretches the curve rather than pushing its top under the
// middle, and an inverted curve keeps its shape. A third and two thirds
// on both axes is the straight line the curve was before these existed.
const adaptivePoint2Position = SettingDef<num>(
  key: 'screen.adaptive_point2_position',
  type: SettingType.number,
  defaultValue: 1 / 3,
  title: 'Curve point 2 light level',
  description:
      'Share of the way from Dark room to Bright room, on a log '
      'scale.',
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Brightness curve',
  hidden: true,
  validator: validateCurvePosition,
  crossValidator: validatePoint2Position,
);

const adaptivePoint2Level = SettingDef<num>(
  key: 'screen.adaptive_point2_level',
  type: SettingType.number,
  defaultValue: 1 / 3,
  title: 'Curve point 2 brightness',
  description:
      'Share of the way from the Dark room brightness to the Bright room '
      'brightness.',
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Brightness curve',
  hidden: true,
  validator: validateCurveShare,
  crossValidator: validatePoint2Level,
);

const adaptivePoint3Position = SettingDef<num>(
  key: 'screen.adaptive_point3_position',
  type: SettingType.number,
  defaultValue: 2 / 3,
  title: 'Curve point 3 light level',
  description:
      'Share of the way from Dark room to Bright room, on a log '
      'scale.',
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Brightness curve',
  hidden: true,
  validator: validateCurvePosition,
  crossValidator: validatePoint3Position,
);

const adaptivePoint3Level = SettingDef<num>(
  key: 'screen.adaptive_point3_level',
  type: SettingType.number,
  defaultValue: 2 / 3,
  title: 'Curve point 3 brightness',
  description:
      'Share of the way from the Dark room brightness to the Bright room '
      'brightness.',
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Brightness curve',
  hidden: true,
  validator: validateCurveShare,
  crossValidator: validatePoint3Level,
);

// Which way the curve runs (issue #923), hidden: the editors on both UIs
// set it when the Dark room point is dragged above the Bright room point.
// Off, the screen brightens with the room. On, Dark room sits at Maximum
// brightness and Bright room at Minimum, so the screen dims as the room
// gets brighter (an e-ink reader's backlight). Minimum and Maximum stay
// the curve's lowest and highest levels either way, so Home Assistant's
// Screen light still turns the top of the curve.
const adaptiveInverted = SettingDef<bool>(
  key: 'screen.adaptive_inverted',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Curve inverted',
  description: 'The screen dims as the room gets brighter.',
  category: 'Screen & Audio',
  subpage: 'Adaptive brightness',
  section: 'Brightness curve',
  hidden: true,
);

/// A middle point sits strictly between the ends: at either one it would
/// share a light level with it.
String? validateCurvePosition(Object? value) {
  final share = _asNum(value);
  if (share == null || share <= 0 || share >= 1) {
    return 'Enter a share between 0 and 1';
  }
  return null;
}

String? validateCurveShare(Object? value) {
  final share = _asNum(value);
  if (share == null || share < 0 || share > 1) {
    return 'Enter a share from 0 to 1';
  }
  return null;
}

/// The middle points keep their order: point 2 below point 3 in light,
/// and never further than it on the way from the Dark room brightness to
/// the Bright room brightness.
String? validatePoint2Position(
  Object? value,
  Object? Function(String key) read,
) {
  final own = _asNum(value);
  final other = _asNum(read(adaptivePoint3Position.key));
  if (own == null || other == null || own < other) return null;
  return 'Point 2 must be below point 3';
}

String? validatePoint3Position(
  Object? value,
  Object? Function(String key) read,
) {
  final own = _asNum(value);
  final other = _asNum(read(adaptivePoint2Position.key));
  if (own == null || other == null || own > other) return null;
  return 'Point 3 must be above point 2';
}

String? validatePoint2Level(Object? value, Object? Function(String key) read) {
  final own = _asNum(value);
  final other = _asNum(read(adaptivePoint3Level.key));
  if (own == null || other == null || own <= other) return null;
  return 'Point 2 must sit between the Dark room point and point 3';
}

String? validatePoint3Level(Object? value, Object? Function(String key) read) {
  final own = _asNum(value);
  final other = _asNum(read(adaptivePoint2Level.key));
  if (own == null || other == null || own >= other) return null;
  return 'Point 3 must sit between point 2 and the Bright room point';
}

/// A light level the curve can take a log of: a positive number.
String? validateLux(Object? value) {
  final lux = value is num ? value : num.tryParse('${value ?? ''}'.trim());
  if (lux == null || lux <= 0 || lux > 200000) {
    return 'Enter a light level above 0 lx';
  }
  return null;
}

/// The curve's ends must not cross or meet: Dark room below Bright room.
String? validateDarkBelowBright(
  Object? value,
  Object? Function(String key) read,
) {
  final dark = _asNum(value);
  final bright = _asNum(read(adaptiveBrightLux.key));
  if (dark == null || bright == null || dark < bright) return null;
  return 'Dark room must be below Bright room (${_formatLux(bright)} lx)';
}

String? validateBrightAboveDark(
  Object? value,
  Object? Function(String key) read,
) {
  final bright = _asNum(value);
  final dark = _asNum(read(adaptiveDarkLux.key));
  if (dark == null || bright == null || bright > dark) return null;
  return 'Bright room must be above Dark room (${_formatLux(dark)} lx)';
}

/// The curve's brightness ends, the same way: Minimum below Maximum, or
/// the room's light has nothing to move between.
String? validateMinBelowMax(Object? value, Object? Function(String key) read) {
  final min = _asNum(value);
  final max = _asNum(read(adaptiveMaxBrightness.key));
  if (min == null || max == null || min < max) return null;
  return 'Minimum brightness must be below Maximum brightness '
      '(${brightnessPercent(max)}%)';
}

String? validateMaxAboveMin(Object? value, Object? Function(String key) read) {
  final max = _asNum(value);
  final min = _asNum(read(adaptiveMinBrightness.key));
  if (min == null || max == null || max > min) return null;
  return 'Maximum brightness must be above Minimum brightness '
      '(${brightnessPercent(min)}%)';
}

num? _asNum(Object? value) =>
    value is num ? value : num.tryParse('${value ?? ''}'.trim());

String _formatLux(num lux) =>
    lux == lux.roundToDouble() ? lux.toInt().toString() : lux.toString();

// ── Audio ──────────────────────────────────────────────────────────────
// The mixer model (issue #79): the master volume is the device's own (a
// live hardware level, not a setting - the Audio page hand-builds its
// slider), and these two faders scale under it, independent of each other.

const mediaVolume = SettingDef<num>(
  key: 'audio.media_volume',
  type: SettingType.number,
  defaultValue: 100,
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  title: 'Media volume',
  description:
      'Music and video play at this share of the master volume. The '
      'Sendspin player volume in Music Assistant moves this slider.',
  category: 'Screen & Audio',
  section: 'Audio Volume',
);

const assistantVolume = SettingDef<num>(
  key: 'audio.assistant_volume',
  type: SettingType.number,
  defaultValue: 100,
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  title: 'Assistant volume',
  description:
      'Voice responses and chimes play at this share of the master '
      'volume, independent of the media volume.',
  category: 'Screen & Audio',
  section: 'Audio Volume',
);

// Adaptive volume (issue #1450): the room's noise sets how loud the kiosk
// plays, the way its light sets the screen brightness. Its own page: the
// switch, the room's level as the curve follows it, a switch per volume
// and the curve, four points both UIs draw as one editor. A point holds a
// noise level and the share of its own slider each volume plays at there,
// so the sliders, the Home Assistant volume entities and the Music
// Assistant player volume keep their meaning as the level in a loud room.
// The room is only measured while the kiosk is silent: a volume is picked
// before a sound starts and holds until it ends.
const adaptiveVolume = SettingDef<bool>(
  key: 'audio.adaptive_volume',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable adaptive volume',
  description:
      'Lower the volume as the room gets quieter, using the microphone.',
  category: 'Screen & Audio',
  subpage: 'Adaptive volume',
  section: 'Adaptive volume',
);

const adaptiveVolumeAssistant = SettingDef<bool>(
  key: 'audio.adaptive_volume_assistant',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Assistant',
  description: 'Voice responses and chimes.',
  category: 'Screen & Audio',
  subpage: 'Adaptive volume',
  section: 'Volumes',
  dependsOn: 'audio.adaptive_volume',
);

const adaptiveVolumeMedia = SettingDef<bool>(
  key: 'audio.adaptive_volume_media',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Media',
  description: 'Music and video. Set when playback starts.',
  category: 'Screen & Audio',
  subpage: 'Adaptive volume',
  section: 'Volumes',
  dependsOn: 'audio.adaptive_volume',
);

const adaptiveVolumeIntercom = SettingDef<bool>(
  key: 'audio.adaptive_volume_intercom',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Intercom',
  description: 'Calls. Set when a call starts.',
  category: 'Screen & Audio',
  subpage: 'Adaptive volume',
  section: 'Volumes',
  dependsOn: 'audio.adaptive_volume',
  alsoDependsOn: 'intercom.enabled',
);

// The curve's four points as one value (AdaptiveVolumeCurve): a JSON list
// of [noise in dBFS, assistant, media, intercom in percent] rows. Both UIs
// draw the editor in this row's place and write a whole curve at a time.
const adaptiveVolumeCurve = SettingDef<String>(
  key: 'audio.adaptive_volume_curve',
  type: SettingType.string,
  defaultValue: AdaptiveVolumeCurve.defaultJson,
  title: 'Volume curve',
  description:
      'The volume at each room noise level, as a percentage of that '
      "volume's slider under Screen & Audio.",
  category: 'Screen & Audio',
  subpage: 'Adaptive volume',
  section: 'Volume curve',
  dependsOn: 'audio.adaptive_volume',
  validator: AdaptiveVolumeCurve.check,
);

// ── Screensaver ────────────────────────────────────────────────────────

const screensaverEnabled = SettingDef<bool>(
  key: 'screensaver.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Screensaver',
  description: 'Dim or blank the screen after a period of inactivity.',
  category: 'Screensaver',
);

const screensaverTimeoutSeconds = SettingDef<num>(
  key: 'screensaver.timeout_seconds',
  type: SettingType.number,
  defaultValue: 300,
  title: 'Idle timeout (seconds)',
  description: 'Inactivity period before the screensaver starts.',
  category: 'Screensaver',
);

// A crossfade between the dashboard and the screensaver at both ends of a
// session. The modes Flutter draws fade with an opacity. Android ignores
// opacity on a platform view, so the plugin modes fade through a picture
// of the screen and the web and camera modes cut as before
// (ScreensaverManager.fadesView).
const screensaverFade = SettingDef<bool>(
  key: 'screensaver.fade',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Fade in and out',
  description:
      'The screensaver fades in over the dashboard and fades out when '
      'dismissed. Not for the Home Assistant Media, Website or Camera '
      'Streams screensavers.',
  category: 'Screensaver',
);

// The four corners an overlay can sit in, shared by the screensaver widgets
// and the Immich metadata panel — one vocabulary, and their dropdowns stay
// in step.
const cornerOptions = ['top_left', 'top_right', 'bottom_left', 'bottom_right'];
const cornerLabels = {
  'top_left': 'Top left',
  'top_right': 'Top right',
  'bottom_left': 'Bottom left',
  'bottom_right': 'Bottom right',
};

// ── Widgets (small corner overlays, over every mode their type allows) ──
//
// One JSON list drives the whole group; both UIs edit it in place (see
// screensaver_widgets.dart for the shape). Replaces the mini clock settings
// below, which migrate into a clock entry on startup.

// Hides every widget and keeps the list, so an automation can clear the
// screen and bring the same widgets back. Each entry's own switch (its
// enabled key) works under this one, and a schedule entry's Widgets
// override cannot turn widgets on while this is off.
const screensaverWidgetsEnabled = SettingDef<bool>(
  key: 'screensaver.widgets_enabled',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable screensaver widgets',
  description: 'Small overlays in the corners of the screensaver.',
  category: 'Screensaver',
  section: 'Widgets',
  subpage: 'Widgets',
);

const screensaverWidgets = SettingDef<String>(
  key: 'screensaver.widgets',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Widgets',
  description: 'Small overlays in the corners of the screensaver.',
  category: 'Screensaver',
  section: 'Widgets',
  subpage: 'Widgets',
);

// One knob over every widget, for the panel: the corners all sit on the
// same screen, so they want the same correction. Each widget's own Scale
// slider (its config's scale key) then sets its size relative to the
// others, and this slider multiplies the lot.
const screensaverWidgetScale = SettingDef<num>(
  key: 'screensaver.widget_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Global widget scaling',
  description:
      'Scale all widgets together to better fit your screen size. '
      'Each widget keeps its own scale relative to the others.',
  category: 'Screensaver',
  section: 'Widgets',
  subpage: 'Widgets',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
);

// The typeface and weight every widget is drawn in unless its own Font
// family or Font weight (its config's font and font_weight keys, Default
// by default) says otherwise: the clock screensaver's vocabulary, so a
// clock face and its corner widgets can wear the same font.
const screensaverWidgetFont = SettingDef<String>(
  key: 'screensaver.widget_font',
  type: SettingType.select,
  defaultValue: 'rubik',
  title: 'Global font family',
  description:
      'The typeface every widget is drawn in. A widget can pick its own.',
  category: 'Screensaver',
  section: 'Widgets',
  subpage: 'Widgets',
  options: fontFamilyOptions,
  optionLabels: fontFamilyLabels,
);

const screensaverWidgetFontWeight = SettingDef<String>(
  key: 'screensaver.widget_font_weight',
  type: SettingType.select,
  defaultValue: 'default',
  title: 'Global font weight',
  description:
      "How heavy every widget's text is drawn. Default is each line's own "
      'weight. A widget can pick its own.',
  category: 'Screensaver',
  section: 'Widgets',
  subpage: 'Widgets',
  options: fontWeightOptions,
  optionLabels: fontWeightLabels,
);

const screensaverWidgetTextShadow = SettingDef<bool>(
  key: 'screensaver.widget_text_shadow',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Text drop shadow',
  description: 'Add a drop shadow to widget text for readability on photos.',
  category: 'Screensaver',
  section: 'Widgets',
  subpage: 'Widgets',
);

// One knob for every widget's corner vignette: the corners all sit on the
// same panel, so they want the same darkness. The value is the darkness at
// the corner itself; 80 is the look every install had before the slider,
// and 0 paints nothing at all. The Immich metadata overlay has its own
// slider (screensaverImmichVignetteStrength): a photo frame may want the
// clock backed and the photo's details bare, or the other way around.
const screensaverVignetteStrength = SettingDef<num>(
  key: 'screensaver.vignette_strength',
  type: SettingType.number,
  defaultValue: 40,
  title: 'Vignette strength',
  description:
      'Darkness of the shading behind the widgets, for readability on '
      'bright photos. 0 turns it off.',
  category: 'Screensaver',
  section: 'Widgets',
  subpage: 'Widgets',
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
);

// ── Small clock (legacy; now a Widgets entry) ──
//
// Hidden since the Widgets group replaced these rows: they stay registered
// so old backups still import, and the screensaver manager folds an enabled
// small clock into a clock widget on startup and after an import.

const screensaverMiniClock = SettingDef<bool>(
  key: 'screensaver.mini_clock',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Small clock',
  description:
      'Show a small clock in a corner of the screensaver. Not for the '
      'Clock and Camera Streams modes.',
  category: 'Screensaver',
  hidden: true,
);

const screensaverMiniClockPosition = SettingDef<String>(
  key: 'screensaver.mini_clock_position',
  type: SettingType.select,
  defaultValue: 'top_right',
  title: 'Clock position',
  description: 'Which corner the clock sits in.',
  category: 'Screensaver',
  options: cornerOptions,
  optionLabels: cornerLabels,
  dependsOn: 'screensaver.mini_clock',
  hidden: true,
);

const screensaverMiniClockColor = SettingDef<String>(
  key: 'screensaver.mini_clock_color',
  type: SettingType.string,
  // Stored as "r,g,b"; both UIs render a real color picker for it.
  defaultValue: '250,250,250',
  title: 'Clock color',
  description: 'The color of the clock text.',
  category: 'Screensaver',
  dependsOn: 'screensaver.mini_clock',
  hidden: true,
);

const screensaverMiniClock24h = SettingDef<bool>(
  key: 'screensaver.mini_clock_24h',
  type: SettingType.boolean,
  defaultValue: false,
  title: '24-hour clock',
  description: 'Show a 24-hour time instead of AM/PM.',
  category: 'Screensaver',
  dependsOn: 'screensaver.mini_clock',
  hidden: true,
);

const screensaverMiniClockDate = SettingDef<bool>(
  key: 'screensaver.mini_clock_date',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show date',
  description: 'Add a short date under the clock.',
  category: 'Screensaver',
  dependsOn: 'screensaver.mini_clock',
  hidden: true,
);

/// Stable renderer identity, retained across plugin updates and unavailable sessions.
bool isPluginScreensaver(Object? value) =>
    value is String &&
    RegExp(
      r'^plugin:[a-z][a-z0-9_-]{0,63}:[a-z][a-z0-9_]{0,39}$',
    ).hasMatch(value);

const screensaverMode = SettingDef<String>(
  key: 'screensaver.mode',
  type: SettingType.select,
  defaultValue: 'black',
  title: 'Screensaver mode',
  description:
      'What the screensaver shows after the idle timeout. Dim only '
      'lowers the backlight and leaves the dashboard on screen.',
  category: 'Screensaver',
  options: [
    'dim',
    'black',
    'clock',
    'weather_mood',
    'celestial',
    'calendar',
    'media',
    'local',
    'gallery',
    'url',
    'immich',
    'website',
    'camera',
    'dashboard',
    'native_dashboard',
  ],
  optionLabels: {
    'dim': 'Dim',
    'black': 'Black',
    'clock': 'Clock',
    'weather_mood': 'Weather Mood',
    'celestial': 'Celestial',
    'calendar': 'Calendar',
    'media': 'Home Assistant Media',
    'local': 'Local Media',
    'gallery': 'Photo Gallery',
    'url': 'Image URL',
    'immich': 'Immich Media',
    'website': 'Website',
    'camera': 'Camera Streams',
    'dashboard': 'Home Assistant Dashboard',
    'native_dashboard': 'Native Dashboard',
  },
);

// The Native Dashboard mode shows this view of a native dashboard, its
// ks://dashboard link, drawn by the kiosk with no WebView. Picked from the
// native dashboards in both UIs, never typed. Empty shows black.
const screensaverNativeDashboard = SettingDef<String>(
  key: 'screensaver.native_dashboard',
  type: SettingType.string,
  defaultValue: '',
  title: 'Native dashboard',
  description: 'The native dashboard view the screensaver shows.',
  category: 'Screensaver',
  section: 'Native Dashboard screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'native_dashboard',
);

// Single taps reach the native dashboard's cards, as on the Home Assistant
// Dashboard mode, and a double tap dismisses.
const screensaverNativeDashboardDoubleTap = SettingDef<bool>(
  key: 'screensaver.native_dashboard_double_tap',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Double tap to dismiss',
  description: 'Single taps interact with the dashboard instead of dismissing.',
  category: 'Screensaver',
  section: 'Native Dashboard screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'native_dashboard',
);

// The Home Assistant Dashboard mode shows this view in the dashboard's own
// WebView: a soft navigation there and back, never a second page load.
// Picked from the instance's dashboards in both UIs, never typed. Empty
// leaves whatever the dashboard shows on screen.
const screensaverDashboardView = SettingDef<String>(
  key: 'screensaver.dashboard_view',
  type: SettingType.string,
  defaultValue: '',
  title: 'Dashboard view',
  description: 'The Home Assistant dashboard view the screensaver shows.',
  category: 'Screensaver',
  section: 'Home Assistant Dashboard screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'dashboard',
);

// Single taps reach the dashboard's cards (discussion #1069). The same
// chain as the website's toggle, run in the screensaver manager.
const screensaverDashboardDoubleTap = SettingDef<bool>(
  key: 'screensaver.dashboard_double_tap',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Double tap to dismiss',
  description: 'Single taps interact with the dashboard instead of dismissing.',
  category: 'Screensaver',
  section: 'Home Assistant Dashboard screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'dashboard',
);

// The screensaver's own header and sidebar choice (issue #1183), applied
// only while the mode shows and whatever HA kiosk mode says. Off follows
// HA kiosk mode, as the screensaver always did.
const screensaverDashboardKiosk = SettingDef<bool>(
  key: 'screensaver.dashboard_kiosk',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'HA kiosk mode override',
  description:
      'Choose what the screensaver hides, separate from HA kiosk mode.',
  category: 'Screensaver',
  section: 'Home Assistant Dashboard screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'dashboard',
);

const screensaverDashboardHideHeader = SettingDef<bool>(
  key: 'screensaver.dashboard_hide_header',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Hide the header',
  description: 'Hide the dashboard toolbar and view tabs on the screensaver.',
  category: 'Screensaver',
  section: 'Home Assistant Dashboard screensaver',
  dependsOn: 'screensaver.dashboard_kiosk',
);

const screensaverDashboardHideSidebar = SettingDef<bool>(
  key: 'screensaver.dashboard_hide_sidebar',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Hide the sidebar',
  description: 'Hide the navigation sidebar on the screensaver.',
  category: 'Screensaver',
  section: 'Home Assistant Dashboard screensaver',
  dependsOn: 'screensaver.dashboard_kiosk',
);

// The Calendar mode opens on this view, on today. Its own setting, not
// the calendar's Default view, so the kiosk menu can open on one view and
// the screensaver show another.
const screensaverCalendarView = SettingDef<String>(
  key: 'screensaver.calendar_view',
  type: SettingType.select,
  defaultValue: 'week',
  title: 'Calendar view',
  description: 'The calendar view the screensaver opens on.',
  category: 'Screensaver',
  section: 'Calendar screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'calendar',
  options: ['day', 'week', 'month', 'schedule'],
  optionLabels: {
    'day': 'Day',
    'week': 'Week',
    'month': 'Month',
    'schedule': 'Schedule',
  },
);

// Weather Mood follows the selected weather entity and sun.sun.
const screensaverWeatherEntity = SettingDef<String>(
  key: 'screensaver.weather_entity',
  type: SettingType.string,
  defaultValue: '',
  title: 'Weather entity',
  description:
      'The Home Assistant weather entity that controls the animated scene. Day, dawn/dusk and night follow sun.sun, with local time as a fallback.',
  category: 'Screensaver',
  section: 'Weather Mood screensaver',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'weather_mood',
);

const screensaverWeatherLightning = SettingDef<bool>(
  key: 'screensaver.weather_lightning',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Lightning flashes',
  description: 'Show lightning strikes and cloud flashes during thunderstorms.',
  category: 'Screensaver',
  section: 'Weather Mood screensaver',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'weather_mood',
);

const screensaverWeatherBlur = SettingDef<num>(
  key: 'screensaver.weather_blur',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Scene blur',
  description:
      'Soften the animated weather scene while keeping the clock, weather bar and widgets sharp.',
  category: 'Screensaver',
  section: 'Weather Mood screensaver',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'weather_mood',
  min: 0,
  max: 30,
  step: 1,
  unit: 'px',
);

const screensaverWeatherClock = SettingDef<bool>(
  key: 'screensaver.weather_clock',
  type: SettingType.boolean,
  defaultValue: true,
  title: "Enable clock",
  description: "Show a digital clock over the weather scene.",
  category: 'Screensaver',
  section: 'Clock',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'weather_mood',
);

/// The Weather Mood twin of [screensaverClockVertical].
const screensaverWeatherClockVertical = SettingDef<bool>(
  key: 'screensaver.weather_clock_vertical',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Vertical mode',
  description: 'Stack the hours above the minutes, for portrait screens.',
  category: 'Screensaver',
  section: 'Clock',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_clock',
);

const screensaverWeatherClockFont = SettingDef<String>(
  key: 'screensaver.weather_clock_font',
  type: SettingType.select,
  defaultValue: 'rubik',
  title: 'Font Family',
  description: 'The typeface the clock is drawn in.',
  category: 'Screensaver',
  section: 'Clock',
  subpage: 'Weather Mood screensaver',
  options: fontFamilyOptions,
  optionLabels: fontFamilyLabels,
  dependsOn: 'screensaver.weather_clock',
);

const screensaverWeatherClockFontWeight = SettingDef<String>(
  key: 'screensaver.weather_clock_font_weight',
  type: SettingType.select,
  defaultValue: 'default',
  title: 'Font weight',
  description:
      "How heavy the clock's digits are drawn. Default is each face's own "
      'weight.',
  category: 'Screensaver',
  section: 'Clock',
  subpage: 'Weather Mood screensaver',
  options: fontWeightOptions,
  optionLabels: fontWeightLabels,
  dependsOn: 'screensaver.weather_clock',
);

const screensaverWeatherClock24h = SettingDef<bool>(
  key: 'screensaver.weather_clock_24h',
  type: SettingType.boolean,
  defaultValue: false,
  title: '24-hour clock',
  description: 'Show a 24-hour time instead of AM/PM.',
  category: 'Screensaver',
  section: 'Clock',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_clock',
);

const screensaverWeatherClockAmPm = SettingDef<bool>(
  key: 'screensaver.weather_clock_ampm',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show AM/PM',
  description: 'Add AM or PM after the time.',
  category: 'Screensaver',
  section: 'Clock',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_clock_24h',
  dependsOnValue: false,
);

const screensaverWeatherClockSeconds = SettingDef<bool>(
  key: 'screensaver.weather_clock_seconds',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show seconds',
  description: 'Include seconds in the clock.',
  category: 'Screensaver',
  section: 'Clock',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_clock',
);

const screensaverWeatherClockDate = SettingDef<bool>(
  key: 'screensaver.weather_clock_show_date',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show date',
  description: 'Show the weekday and date under the clock.',
  category: 'Screensaver',
  section: 'Clock',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_clock',
);

const screensaverWeatherClockScale = SettingDef<num>(
  key: 'screensaver.weather_clock_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Clock size',
  description: 'Scale the clock from 50 to 300 percent for this screen.',
  category: 'Screensaver',
  section: 'Clock',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_clock',
  min: 50,
  max: 300,
  step: 5,
  unit: '%',
);

const screensaverWeatherClockColor = SettingDef<String>(
  key: 'screensaver.weather_clock_color',
  type: SettingType.string,
  // Stored as "r,g,b"; both UIs render a real color picker for it.
  defaultValue: '250,250,250',
  title: 'Clock color',
  description: 'The color of the clock text.',
  category: 'Screensaver',
  section: 'Clock',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_clock',
);

const screensaverWeatherClockShadow = SettingDef<bool>(
  key: 'screensaver.weather_clock_shadow',
  type: SettingType.boolean,
  defaultValue: true,
  title: "Text drop shadow",
  description:
      "Add a drop shadow to text for readability over the weather scene.",
  category: 'Screensaver',
  section: 'Clock',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_clock',
);

const screensaverWeatherBar = SettingDef<bool>(
  key: 'screensaver.weather_bar',
  type: SettingType.boolean,
  defaultValue: true,
  title: "Enable weather bar",
  description: "Show live weather information along the bottom of the screen.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'weather_mood',
);

const screensaverWeatherBarScale = SettingDef<num>(
  key: 'screensaver.weather_bar_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: "Text scale",
  description: "Scale the weather information from 50 to 200 percent.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_bar',

  min: 50,
  max: 200,
  step: 5,
  unit: '%',
);

const screensaverWeatherBarColor = SettingDef<String>(
  key: 'screensaver.weather_bar_color',
  type: SettingType.string,
  defaultValue: '255,255,255',
  title: "Text color",
  description: "The color of the weather information.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_bar',
);

const screensaverWeatherBarOpacity = SettingDef<num>(
  key: 'screensaver.weather_bar_opacity',
  type: SettingType.number,
  defaultValue: 50,
  title: "Background opacity",
  description: "Darken the bottom bar to keep weather information readable.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_bar',

  min: 0,
  max: 100,
  step: 5,
  unit: '%',
);

const screensaverWeatherBarShadow = SettingDef<bool>(
  key: 'screensaver.weather_bar_shadow',
  type: SettingType.boolean,
  defaultValue: true,
  title: "Text drop shadow",
  description:
      "Add a drop shadow to text for readability over the weather scene.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_bar',
);

const screensaverWeatherBarTitles = SettingDef<bool>(
  key: 'screensaver.weather_bar_titles',
  type: SettingType.boolean,
  defaultValue: false,
  title: "Show titles",
  description:
      "Name each reading above its value. When off, values match the temperature size.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_bar',
);

const screensaverWeatherBarLocation = SettingDef<String>(
  key: 'screensaver.weather_bar_location',
  type: SettingType.string,
  defaultValue: '',
  title: "Location name",
  description: "Leave empty to hide the location line.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_bar',
);

const screensaverWeatherBarFeelsLike = SettingDef<bool>(
  key: 'screensaver.weather_bar_feels_like',
  type: SettingType.boolean,
  defaultValue: false,
  title: "Feels like",
  description:
      "Show the apparent temperature instead of the actual temperature when available.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_bar',
);

const screensaverWeatherBarForecast = SettingDef<bool>(
  key: 'screensaver.weather_bar_forecast',
  type: SettingType.boolean,
  defaultValue: true,
  title: "Forecast",
  description: "The conditions, with a matching icon.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_bar',
);

const screensaverWeatherBarHighLow = SettingDef<bool>(
  key: 'screensaver.weather_bar_high_low',
  type: SettingType.boolean,
  defaultValue: true,
  title: "High and low",
  description:
      "Show today's high and low when the weather entity has a daily forecast.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_bar',
);

const screensaverWeatherBarHumidity = SettingDef<bool>(
  key: 'screensaver.weather_bar_humidity',
  type: SettingType.boolean,
  defaultValue: true,
  title: "Humidity",
  description: "Show humidity when the weather entity reports it.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_bar',
);

const screensaverWeatherBarWind = SettingDef<bool>(
  key: 'screensaver.weather_bar_wind',
  type: SettingType.boolean,
  defaultValue: true,
  title: "Wind speed",
  description: "Show wind speed when the weather entity reports it.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_bar',
);

const screensaverWeatherBarVisibility = SettingDef<bool>(
  key: 'screensaver.weather_bar_visibility',
  type: SettingType.boolean,
  defaultValue: true,
  title: "Visibility",
  description: "Show visibility when the weather entity reports it.",
  category: 'Screensaver',
  section: 'Weather information',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_bar',
);

const screensaverWeatherPreview = SettingDef<bool>(
  key: 'screensaver.weather_preview',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable weather preview',
  description:
      'Show the selected scene instead of live weather. Turn off to follow Home Assistant again.',
  category: 'Screensaver',
  section: 'Weather Preview',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'weather_mood',
  perDevice: true,
);

const screensaverWeatherPreviewCondition = SettingDef<String>(
  key: 'screensaver.weather_preview_condition',
  type: SettingType.select,
  defaultValue: 'sunny',
  title: 'Weather type',
  description: 'The animated weather scene to preview.',
  category: 'Screensaver',
  section: 'Weather Preview',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_preview',
  perDevice: true,
  options: [
    'sunny',
    'partlycloudy',
    'cloudy',
    'rainy',
    'pouring',
    'snowy',
    'snowy-rainy',
    'fog',
    'hail',
    'lightning',
    'lightning-rainy',
    'windy',
    'windy-variant',
    'exceptional',
  ],
  optionLabels: {
    'sunny': 'Clear',
    'partlycloudy': 'Partly cloudy',
    'cloudy': 'Cloudy',
    'rainy': 'Rain',
    'pouring': 'Heavy rain',
    'snowy': 'Snow',
    'snowy-rainy': 'Snow and rain',
    'fog': 'Fog',
    'hail': 'Hail',
    'lightning': 'Lightning',
    'lightning-rainy': 'Lightning and rain',
    'windy': 'Wind',
    'windy-variant': 'Wind and clouds',
    'exceptional': 'Exceptional weather',
  },
);

const screensaverWeatherPreviewPeriod = SettingDef<String>(
  key: 'screensaver.weather_preview_period',
  type: SettingType.select,
  defaultValue: 'day',
  title: 'Time of day',
  description: 'Choose the day, dawn/dusk or night version of the scene.',
  category: 'Screensaver',
  section: 'Weather Preview',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.weather_preview',
  perDevice: true,
  options: ['day', 'twilight', 'night'],
  optionLabels: {'day': 'Day', 'twilight': 'Dawn/Dusk', 'night': 'Night'},
);

/// The Weather Mood twin of [screensaverClockAlarmTakeover]: the weather
/// bar makes way for Snooze and Stop in its glass.
const screensaverWeatherAlarmTakeover = SettingDef<bool>(
  key: 'screensaver.weather_alarm_takeover',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Let alarms take over',
  description:
      'A ringing alarm shows on this screensaver, in its style, instead '
      'of on its own screen.',
  category: 'Screensaver',
  section: 'Weather Mood screensaver',
  subpage: 'Weather Mood screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'weather_mood',
);

// ── Celestial (mode: celestial) ──

/// Where the Celestial sky is seen from. Each source reveals its own row:
/// the GPS and the home zone a status line, the entity a picker and
/// Manual the coordinates field.
const screensaverCelestialLocation = SettingDef<String>(
  key: 'screensaver.celestial_location',
  type: SettingType.select,
  defaultValue: 'ha_home',
  title: 'Location',
  description: 'Where the sky is seen from.',
  category: 'Screensaver',
  section: 'Celestial screensaver',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
  options: ['gps', 'ha_home', 'ha_entity', 'manual'],
  optionLabels: {
    'gps': 'GPS',
    'ha_home': 'Home Assistant home',
    'ha_entity': 'Home Assistant entity',
    'manual': 'Manual',
  },
);

/// A person, device tracker or zone whose latitude and longitude place
/// the sky.
const screensaverCelestialEntity = SettingDef<String>(
  key: 'screensaver.celestial_entity',
  type: SettingType.string,
  defaultValue: '',
  title: 'Entity',
  description: 'A person, device tracker or zone with a location.',
  category: 'Screensaver',
  section: 'Celestial screensaver',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.celestial_location',
  dependsOnValue: 'ha_entity',
);

/// Typed coordinates for the Celestial sky, "latitude, longitude" in
/// decimal degrees.
const screensaverCelestialCoordinates = SettingDef<String>(
  key: 'screensaver.celestial_coordinates',
  type: SettingType.string,
  defaultValue: '',
  title: 'Coordinates',
  description: 'Latitude and longitude, like 40.71, -74.01.',
  category: 'Screensaver',
  section: 'Celestial screensaver',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.celestial_location',
  dependsOnValue: 'manual',
  placeholder: '40.71, -74.01',
  validator: validateCoordinates,
);

/// Null for empty or valid "latitude, longitude", an error otherwise.
String? validateCoordinates(Object? value) {
  final text = '${value ?? ''}'.trim();
  if (text.isEmpty || parseCoordinates(text) != null) return null;
  return 'Enter a latitude and longitude, like 40.71, -74.01';
}

/// "40.71, -74.01" as latitude and longitude, or null.
({double latitude, double longitude})? parseCoordinates(String text) {
  final parts = text.split(RegExp(r'[,;\s]+')).where((p) => p.isNotEmpty);
  final values = parts.map(double.tryParse).toList();
  if (values.length != 2 || values.contains(null)) return null;
  final lat = values[0]!, lon = values[1]!;
  if (lat.abs() > 90 || lon.abs() > 180) return null;
  return (latitude: lat, longitude: lon);
}

const screensaverCelestialTerrain = SettingDef<String>(
  key: 'screensaver.celestial_terrain',
  type: SettingType.select,
  defaultValue: 'hills',
  title: 'Landscape',
  description: 'The ground along the horizon.',
  category: 'Screensaver',
  section: 'Celestial screensaver',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
  options: ['hills', 'mountains', 'plains', 'none'],
  optionLabels: {
    'hills': 'Hills',
    'mountains': 'Mountains',
    'plains': 'Plains',
    'none': 'None',
  },
);

/// Point at the sky: the view turns with the device's compass and tilt,
/// so a tablet held up to the sky names what is in front of it. Any
/// location source works; the GPS one also follows the device as it moves.
const screensaverCelestialFollowDevice = SettingDef<bool>(
  key: 'screensaver.celestial_follow_device',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Point at the sky',
  description:
      'Hold the device up and the sky on screen turns with it, so you can '
      'name what you are looking at. Needs a compass sensor.',
  category: 'Screensaver',
  section: 'Celestial screensaver',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialDaytime = SettingDef<bool>(
  key: 'screensaver.celestial_daytime',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Daytime sky',
  description:
      'Brighten the sky and fade the stars while the Sun is up. Turn off '
      'to show the night sky all day.',
  category: 'Screensaver',
  section: 'Sky',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialMilkyWay = SettingDef<bool>(
  key: 'screensaver.celestial_milky_way',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Milky Way',
  description: 'Show the glow of our galaxy across the night sky.',
  category: 'Screensaver',
  section: 'Sky',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialPlanets = SettingDef<bool>(
  key: 'screensaver.celestial_planets',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Planets',
  description: 'Show the planets where they are tonight.',
  category: 'Screensaver',
  section: 'Sky',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialDeepSky = SettingDef<bool>(
  key: 'screensaver.celestial_deep_sky',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Galaxies and nebulae',
  description:
      'Show the Andromeda Galaxy, the Orion Nebula and other objects you '
      'can see without a telescope.',
  category: 'Screensaver',
  section: 'Sky',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialLightPollution = SettingDef<num>(
  key: 'screensaver.celestial_light_pollution',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Light pollution',
  description:
      'Simulate the glow of city lights. Higher values hide the fainter '
      'stars and the Milky Way.',
  category: 'Screensaver',
  section: 'Sky',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
);

const screensaverCelestialTwinkle = SettingDef<bool>(
  key: 'screensaver.celestial_twinkle',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Twinkling stars',
  description:
      'Let the stars shimmer, most of all near the horizon. Turn off to '
      'save power.',
  category: 'Screensaver',
  section: 'Sky',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialLargeMoon = SettingDef<bool>(
  key: 'screensaver.celestial_large_moon',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Larger Moon',
  description:
      'Draw the Moon at three times its real size and the Sun at twice, '
      'so the phase is easy to see.',
  category: 'Screensaver',
  section: 'Sky',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialLines = SettingDef<bool>(
  key: 'screensaver.celestial_lines',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Constellation lines',
  description: 'Connect the stars of each constellation.',
  category: 'Screensaver',
  section: 'Labels',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialConstellationNames = SettingDef<bool>(
  key: 'screensaver.celestial_constellation_names',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Constellation names',
  description: 'Name the constellations. More appear as you zoom in.',
  category: 'Screensaver',
  section: 'Labels',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialNames = SettingDef<bool>(
  key: 'screensaver.celestial_names',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Star and planet names',
  description:
      'Name the Sun, the Moon, the planets, the brightest stars and the '
      'galaxies. '
      'More stars get names as you zoom in.',
  category: 'Screensaver',
  section: 'Labels',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialCompass = SettingDef<bool>(
  key: 'screensaver.celestial_compass',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Compass points',
  description: 'Mark north, east, south and west on the horizon.',
  category: 'Screensaver',
  section: 'Labels',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialLabelScale = SettingDef<num>(
  key: 'screensaver.celestial_label_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Label size',
  description: 'Scale the labels on the sky from 50 to 200 percent.',
  category: 'Screensaver',
  section: 'Labels',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
);

// The readouts and buttons a touch brings up along the bottom of the sky,
// each with its own switch.

const screensaverCelestialControlCoordinates = SettingDef<bool>(
  key: 'screensaver.celestial_control_coordinates',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Position',
  description: 'Show the latitude and longitude the sky is seen from.',
  category: 'Screensaver',
  section: 'Controls',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialControlAzimuth = SettingDef<bool>(
  key: 'screensaver.celestial_control_azimuth',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Azimuth',
  description: 'Show the compass direction the center of the screen faces.',
  category: 'Screensaver',
  section: 'Controls',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialControlAltitude = SettingDef<bool>(
  key: 'screensaver.celestial_control_altitude',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Altitude',
  description: 'Show how high above the horizon the center of the screen is.',
  category: 'Screensaver',
  section: 'Controls',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialControlFov = SettingDef<bool>(
  key: 'screensaver.celestial_control_fov',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Field of view',
  description: 'Show how much of the sky the screen spans, in degrees.',
  category: 'Screensaver',
  section: 'Controls',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialControlTime = SettingDef<bool>(
  key: 'screensaver.celestial_control_time',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Time',
  description: 'Show the time of the sky, with a Now button after a timelapse.',
  category: 'Screensaver',
  section: 'Controls',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialControlTimelapse = SettingDef<bool>(
  key: 'screensaver.celestial_control_timelapse',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Timelapse',
  description: 'Speed up time to watch the sky turn. Tap to change the speed.',
  category: 'Screensaver',
  section: 'Controls',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialControlPointAtSky = SettingDef<bool>(
  key: 'screensaver.celestial_control_point_at_sky',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Point at the sky switch',
  description:
      'Turn Point at the sky on and off. Shows only on devices with a compass.',
  category: 'Screensaver',
  section: 'Controls',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialControlMoonPhase = SettingDef<bool>(
  key: 'screensaver.celestial_control_moon_phase',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Moon phase',
  description: 'Show the phase of the Moon and how much of it is lit.',
  category: 'Screensaver',
  section: 'Controls',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
);

const screensaverCelestialControlScale = SettingDef<num>(
  key: 'screensaver.celestial_control_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Controls size',
  description: 'Scale the controls from 50 to 200 percent.',
  category: 'Screensaver',
  section: 'Controls',
  subpage: 'Celestial screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'celestial',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
);

/// Where the Celestial view was left: "azimuth,altitude,fov" in degrees.
/// Each kiosk faces its own way, so the view never travels with Fleet.
const screensaverCelestialView = SettingDef<String>(
  key: 'screensaver.celestial_view',
  type: SettingType.string,
  defaultValue: '',
  title: 'Celestial view',
  description: 'The direction and zoom the Celestial screensaver shows.',
  category: 'Screensaver',
  hidden: true,
  perDevice: true,
);

/// The last GPS fix the Celestial sky was placed at, "latitude, longitude",
/// for when the receiver has none yet. Where a kiosk is never travels with
/// Fleet.
const screensaverCelestialLastGps = SettingDef<String>(
  key: 'screensaver.celestial_last_gps',
  type: SettingType.string,
  defaultValue: '',
  title: 'Celestial last GPS position',
  description: 'The last GPS fix the Celestial screensaver placed the sky at.',
  category: 'Screensaver',
  hidden: true,
  perDevice: true,
);

// ── Black (mode: black) ──

// The Black panel's one control (issue #151): people schedule Black
// overnight and expect a dark panel, but the small clock and the At a
// Glance row deliberately ride over Black. One switch blanks the overlays
// rather than making each of them schedule-aware.
const screensaverBlackHideExtras = SettingDef<bool>(
  key: 'screensaver.black_hide_extras',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Hide all extras',
  description:
      'Keeps the screen fully black: no small clock, At a Glance '
      'entities, or other overlays.',
  category: 'Screensaver',
  section: 'Black screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'black',
);

// ── Clock (mode: clock) ──

// The face the clock draws (issue #56). Digital is the original text clock;
// Flip is the split-flap card clock; Roller is the oversized cropped digits
// that roll upward as time advances (as on the Lenovo Smart Clock 2); Hand
// is a classic dial with hands, ticks and numbers. The digital-only rows
// (seconds, date, color) key their visibility off this, and each of the
// other faces brings its own color pair.
const screensaverClockStyle = SettingDef<String>(
  key: 'screensaver.clock_style',
  type: SettingType.select,
  defaultValue: 'digital',
  title: 'Style',
  description: 'How the clock is drawn.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  options: ['digital', 'flip', 'roller', 'hand'],
  optionLabels: {
    'digital': 'Digital Clock',
    'flip': 'Flip Clock',
    'roller': 'Roller Clock',
    'hand': 'Hand Clock',
  },
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'clock',
);

// Hours above minutes for a portrait panel (issue #767), so the digits
// can grow into the height instead of being capped by the width. Digital
// and Flip only: the roller's digits are cropped to the screen's width on
// purpose and have nothing to stack.
const screensaverClockVertical = SettingDef<bool>(
  key: 'screensaver.clock_vertical',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Vertical mode',
  description: 'Stack the hours above the minutes, for portrait screens.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: ['digital', 'flip'],
);

// The typeface, any face (issue #391): the app's own Rubik plus Android's
// generic families, resolved through the platform font manager. What each
// generic maps to is the ROM's call (AOSP serves Noto Serif, Dancing
// Script, Coming Soon; Fire OS substitutes Amazon's faces), which is the
// point: the clock wears the device's own serif, not a specific one. Two
// bundled exceptions for looks no system font has: Nunito (the rounded
// Apple StandBy face the issue's screenshot shows) and LCD, DSEG14
// (28 KB), the LED alarm clock. clockFontFamily (clock_faces.dart) maps
// the stored value to the family name.
/// The font family vocabulary, shared by the clock and the widgets: the
/// stored values and their picker labels.
const fontFamilyOptions = [
  'rubik',
  'nunito',
  'inter',
  'oswald',
  'roboto_slab',
  'system',
  'serif',
  'condensed',
  'monospace',
  'casual',
  'cursive',
  'lcd',
];

const fontFamilyLabels = {
  'rubik': 'Rubik',
  'nunito': 'Nunito',
  'inter': 'Inter',
  'oswald': 'Oswald',
  'roboto_slab': 'Roboto Slab',
  'system': 'System',
  'serif': 'Serif',
  'condensed': 'Condensed',
  'monospace': 'Monospace',
  'casual': 'Casual',
  'cursive': 'Cursive',
  'lcd': 'LCD',
};

/// The font weight vocabulary, shared the same way. Default leaves the
/// weight to whatever is drawn.
const fontWeightOptions = [
  'default',
  'light',
  'regular',
  'medium',
  'bold',
  'black',
];

const fontWeightLabels = {
  'default': 'Default',
  'light': 'Light',
  'regular': 'Regular',
  'medium': 'Medium',
  'bold': 'Bold',
  'black': 'Black',
};

const screensaverClockFont = SettingDef<String>(
  key: 'screensaver.clock_font',
  type: SettingType.select,
  defaultValue: 'rubik',
  title: 'Font Family',
  description: 'The typeface the clock is drawn in.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  options: fontFamilyOptions,
  optionLabels: fontFamilyLabels,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'clock',
);

/// How heavy the digits are drawn, on every face. Default is each face's
/// own weight (the digital face light, or heavy in Nunito; the flip cards
/// regular; the roller heavy), the rest a fixed weight. Rubik and Nunito
/// are variable fonts, so every step is real; the LCD segments have one
/// weight and ignore this.
const screensaverClockFontWeight = SettingDef<String>(
  key: 'screensaver.clock_font_weight',
  type: SettingType.select,
  defaultValue: 'default',
  title: 'Font weight',
  description:
      "How heavy the clock's digits are drawn. Default is each face's own "
      'weight.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  options: fontWeightOptions,
  optionLabels: fontWeightLabels,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'clock',
);

// Every face but the hand clock, whose dial only goes around once in 12
// hours.
const screensaverClock24h = SettingDef<bool>(
  key: 'screensaver.clock_24h',
  type: SettingType.boolean,
  defaultValue: false,
  title: '24-hour clock',
  description: 'Show a 24-hour time instead of AM/PM.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: ['digital', 'flip', 'roller'],
);

// A 12-hour clock without the period (issue #1038): the room already
// knows whether it is morning. Only the digital face draws one, so the row
// leaves with the other faces.
const screensaverClockAmPm = SettingDef<bool>(
  key: 'screensaver.clock_ampm',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show AM/PM',
  description: 'Add AM or PM after the time.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_24h',
  dependsOnValue: false,
  alsoDependsOn: 'screensaver.clock_style',
  alsoDependsOnValue: 'digital',
);

const screensaverClockSeconds = SettingDef<bool>(
  key: 'screensaver.clock_seconds',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show seconds',
  description: 'Include seconds in the clock.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'digital',
);

// The Flip Clock's seconds (issue #1866), a third card after the minutes.
// A switch of its own, like the hand clock's: a kiosk that had seconds on
// for the digital face and now shows the flip face keeps its two cards.
const screensaverFlipSeconds = SettingDef<bool>(
  key: 'screensaver.flip_seconds',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show seconds',
  description: 'Include seconds in the clock.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'flip',
);

const screensaverClockDate = SettingDef<bool>(
  key: 'screensaver.clock_show_date',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show date',
  description: 'Show the weekday and date under the clock.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'digital',
);

const screensaverClockScale = SettingDef<num>(
  key: 'screensaver.clock_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Clock size',
  description: 'Scale the clock from 50 to 300 percent for this screen.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'clock',
  min: 50,
  max: 300,
  step: 5,
  unit: '%',
);

const screensaverClockColor = SettingDef<String>(
  key: 'screensaver.clock_color',
  type: SettingType.string,
  // Stored as "r,g,b"; both UIs render a real color picker for it.
  defaultValue: '250,250,250',
  title: 'Clock color',
  description: 'The color of the clock text.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'digital',
);

// The color behind the digital clock (issue #173): e-ink panels want the
// whole face inverted, black digits on white, and until this setting the
// backdrop was hardcoded black. Flip and Roller already have their own.
const screensaverClockBgColor = SettingDef<String>(
  key: 'screensaver.clock_bg_color',
  type: SettingType.string,
  defaultValue: '0,0,0',
  title: 'Background color',
  description: 'The color behind the clock.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'digital',
);

// A photo behind the clock (issue #132), any face: a device path or an
// http(s) URL the app fetches itself (issue #464). The device picker
// stores the path of a copy in app documents, made when the photo is
// picked; the original may live in picker cache the OS purges. The remote
// admin and the ESPHome Clock background entity (issue #150) write the
// raw value into the same setting instead. The renderer fails soft on a
// missing file or an unreachable URL, so beyond the validator below an
// unresolved value costs nothing.
const screensaverClockBackground = SettingDef<String>(
  key: 'screensaver.clock_background',
  type: SettingType.string,
  defaultValue: '',
  title: 'Background photo',
  description:
      'Show a photo behind the clock instead of the solid color. A path '
      'to an image on the device, or an image URL the device fetches.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'clock',
  placeholder: 'Path to an image on the device, or an image URL',
  validator: validateClockBackground,
);

/// Home Assistant caps a text entity's state at this many characters, so
/// the same cap holds on every writer: a longer value set from the remote
/// admin would never read back over the ESPHome Clock background entity.
const clockBackgroundMaxLength = 255;

/// Whether a Clock background value is fetched over the network rather
/// than read from the device. Both UIs and the renderer key off this.
bool isClockBackgroundUrl(String value) {
  final v = value.trim().toLowerCase();
  return v.startsWith('http://') || v.startsWith('https://');
}

String? validateClockBackground(Object? value) {
  final text = '${value ?? ''}'.trim();
  if (text.length > clockBackgroundMaxLength) {
    return 'Use at most $clockBackgroundMaxLength characters';
  }
  if (isClockBackgroundUrl(text)) {
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) return 'Enter a full image URL';
  }
  return null;
}

// How often a URL background is fetched again on its own (issue #464): a
// daily photo service or a dashboard image rendered on a schedule keeps
// the same URL, so nothing else would ever reload it. Rewriting the
// setting, over ESPHome or the remote admin, fetches at once regardless.
// A free-typed number rather than a slider: a day in minutes makes a
// useless slider.
const screensaverClockBackgroundRefresh = SettingDef<num>(
  key: 'screensaver.clock_background_refresh',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Refresh URL background',
  description:
      'Minutes between fetches of a URL background. 0 fetches it only '
      'when the setting is written.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'clock',
  validator: validateClockBackgroundRefresh,
);

String? validateClockBackgroundRefresh(Object? value) {
  final n = value is num ? value : num.tryParse('${value ?? ''}'.trim());
  if (n == null || n < 0 || n > 1440 || n != n.roundToDouble()) {
    return 'Enter whole minutes from 0 to 1440';
  }
  return null;
}

// One color set per face rather than a shared one: visibility can only
// key off a single setting value, and each face wants its own defaults.
// Flip defaults to the OLED-friendly look of the issue #391 reference,
// light digits on near-black cards over a pure black wall.

const screensaverFlipDigitColor = SettingDef<String>(
  key: 'screensaver.flip_digit_color',
  type: SettingType.string,
  defaultValue: '250,250,250',
  title: 'Digit color',
  description: 'The color of the flip digits.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'flip',
);

// Key says bg for historical reasons; this is the card face. The wall
// behind the cards is flip_backdrop_color below, its own picker since the
// derived shade the wall used to take read as an unwanted gradient on
// OLED panels (issue #391).
const screensaverFlipBgColor = SettingDef<String>(
  key: 'screensaver.flip_bg_color',
  type: SettingType.string,
  defaultValue: '20,20,20',
  title: 'Card color',
  description: 'The color of the cards.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'flip',
);

const screensaverFlipBackdropColor = SettingDef<String>(
  key: 'screensaver.flip_backdrop_color',
  type: SettingType.string,
  defaultValue: '0,0,0',
  title: 'Background color',
  description: 'The color behind the cards.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'flip',
);

const screensaverRollerDigitColor = SettingDef<String>(
  key: 'screensaver.roller_digit_color',
  type: SettingType.string,
  defaultValue: '250,250,250',
  title: 'Digit color',
  description: 'The color of the rolling digits.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'roller',
);

const screensaverRollerBgColor = SettingDef<String>(
  key: 'screensaver.roller_bg_color',
  type: SettingType.string,
  defaultValue: '0,0,0',
  title: 'Background color',
  description: 'The color behind the digits.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'roller',
);

// The hand clock's own rows: which hours the dial numbers, the seconds
// hand (on by default, unlike the digital face's seconds: a sweeping hand
// is what makes a dial read as a clock) and its color pair.
const screensaverHandNumbers = SettingDef<String>(
  key: 'screensaver.hand_numbers',
  type: SettingType.select,
  defaultValue: 'quarters',
  title: 'Numbers',
  description: 'Which hours the dial shows as numbers.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  options: ['quarters', 'all'],
  optionLabels: {'quarters': '12, 3, 6 and 9', 'all': 'All hours'},
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'hand',
);

const screensaverHandSeconds = SettingDef<bool>(
  key: 'screensaver.hand_seconds',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show seconds hand',
  description: 'Draw a seconds hand on the dial.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'hand',
);

const screensaverHandColor = SettingDef<String>(
  key: 'screensaver.hand_color',
  type: SettingType.string,
  defaultValue: '250,250,250',
  title: 'Clock color',
  description: 'The color of the hands, numbers and ticks.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'hand',
);

const screensaverHandBgColor = SettingDef<String>(
  key: 'screensaver.hand_bg_color',
  type: SettingType.string,
  defaultValue: '0,0,0',
  title: 'Background color',
  description: 'The color behind the clock.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_style',
  dependsOnValue: 'hand',
);

// ── Night mode (issue #391) ──
//
// In a dark room the digits take a color of their own, dim red by
// default, the way a bedside clock stays readable without lighting the
// room. Driven by the ambient light sensor: on a device without one the
// switch renders disabled with the reason (settings_screen.dart and
// notices.js both key off the same probe adaptive brightness uses).

const screensaverClockNight = SettingDef<bool>(
  key: 'screensaver.clock_night',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Night mode',
  description: 'Recolor the clock while the room is dark.',
  category: 'Screensaver',
  section: 'Night mode',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'clock',
);

// A slider, unlike the adaptive curve's typed ends: this threshold only
// has to mean "dark", and 1 to 100 lx covers what any sensor calls a dark
// room, where the curve's bright end has no usable fixed scale.
const screensaverClockNightLux = SettingDef<num>(
  key: 'screensaver.clock_night_lux',
  type: SettingType.number,
  defaultValue: 5,
  title: 'Light level',
  description: 'At or below this light level the clock takes the night color.',
  category: 'Screensaver',
  section: 'Night mode',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_night',
  min: 1,
  max: 100,
  step: 1,
  unit: ' lx',
);

const screensaverClockNightColor = SettingDef<String>(
  key: 'screensaver.clock_night_color',
  type: SettingType.string,
  defaultValue: '130,34,34',
  title: 'Night color',
  description: 'The color of the clock and the widgets in the dark.',
  category: 'Screensaver',
  section: 'Night mode',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_night',
);

// The backdrop in the dark, pure black by default: a face tuned for a lit
// room (an inverted e-ink pair, the flip clock's shaded wall) should not
// keep glowing at night. Takes the whole screen behind any face; the flip
// cards keep their own color on top of it.
const screensaverClockNightBgColor = SettingDef<String>(
  key: 'screensaver.clock_night_bg_color',
  type: SettingType.string,
  defaultValue: '0,0,0',
  title: 'Night background',
  description: 'The color behind the clock in the dark.',
  category: 'Screensaver',
  section: 'Night mode',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_night',
);

const screensaverClockNightHideBackground = SettingDef<bool>(
  key: 'screensaver.clock_night_hide_background',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Hide background photo',
  description:
      'Use the night background color instead of the photo while Night mode is active.',
  category: 'Screensaver',
  section: 'Night mode',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_night',
);

// A bare face at night (issue #784): the corner widgets and the At a Glance
// row stand down while Night mode holds, and come back with the light.
const screensaverClockNightHideWidgets = SettingDef<bool>(
  key: 'screensaver.clock_night_hide_widgets',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Hide widgets and At a Glance',
  description: 'Show only the clock while Night mode is active.',
  category: 'Screensaver',
  section: 'Night mode',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_night',
);

// The flip cards in the dark: the one part of a face the night background
// does not cover, and a card color tuned for daylight kept glowing on the
// night's black wall. Near-black by default, the day card default, so a
// stock flip clock looks the same at night with or without this row. Only
// with the Flip style picked, since no other face has cards.
const screensaverClockNightCardColor = SettingDef<String>(
  key: 'screensaver.clock_night_card_color',
  type: SettingType.string,
  defaultValue: '20,20,20',
  title: 'Night card color',
  description: 'The color of the flip cards in the dark.',
  category: 'Screensaver',
  section: 'Night mode',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_night',
  alsoDependsOn: 'screensaver.clock_style',
  alsoDependsOnValue: 'flip',
);

// Turn screen off at night (issue #1060): even the darkest night colors
// leave a bedroom panel glowing, so Night mode can take the screen off
// altogether, by the same two means as Turn screen off after. The room
// brightening past Night mode's threshold brings the clock back.
const screensaverClockNightTurnOffMinutes = SettingDef<num>(
  key: 'screensaver.clock_night_turn_off_minutes',
  type: SettingType.number,
  defaultValue: 0,
  min: 0,
  max: 60,
  step: 1,
  unit: ' min',
  title: 'Turn screen off at night after',
  description:
      'Turns the screen off once Night mode has lasted the set time and back '
      'on when the room brightens. Set to 0 to keep the screen on. Requires '
      'Device Administrator permission.',
  category: 'Screensaver',
  section: 'Night mode',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_night',
);

const screensaverClockNightTurnOffBlack = SettingDef<bool>(
  key: 'screensaver.clock_night_turn_off_black',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Use a black screen instead',
  description:
      'Show a plain black screen at zero brightness instead of powering off '
      'the display. Hides widgets and Now Playing. No Device Administrator '
      'permission is needed.',
  category: 'Screensaver',
  section: 'Night mode',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.clock_night_turn_off_minutes',
  dependsOnValue: {'gt': 0},
);

/// A ringing alarm shows on the Clock screensaver in its own style (the
/// date line becomes the label, Snooze and Stop come in under the face)
/// instead of on the alarm's own full screen view.
const screensaverClockAlarmTakeover = SettingDef<bool>(
  key: 'screensaver.clock_alarm_takeover',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Let alarms take over',
  description:
      'A ringing alarm shows on this screensaver, in its style, instead '
      'of on its own screen.',
  category: 'Screensaver',
  section: 'Clock screensaver',
  subpage: 'Clock screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'clock',
);

// ── Media (mode: media) ──

const screensaverMediaId = SettingDef<String>(
  key: 'screensaver.media_id',
  type: SettingType.string,
  defaultValue: '',
  // 'Media source', not 'Home Assistant Media': the row now sits under a
  // panel already titled with the mode name.
  title: 'Media source',
  description:
      'A Home Assistant media item, folder, or camera. Use Browse to '
      'pick one.',
  category: 'Screensaver',
  section: 'Home Assistant Media screensaver',
  subpage: 'Home Assistant Media screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'media',
);

// Set by the media picker: true when a folder was chosen, false for a single
// image, video, or camera. The playlist settings key their visibility off it —
// shuffle and subfolders mean nothing for one file.
const screensaverMediaIsFolder = SettingDef<bool>(
  key: 'screensaver.media_is_folder',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Media is a folder',
  description: '',
  category: 'Screensaver',
  section: 'Home Assistant Media screensaver',
  subpage: 'Home Assistant Media screensaver',
  hidden: true,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'media',
);

const screensaverMediaInterval = SettingDef<num>(
  key: 'screensaver.media_interval_seconds',
  type: SettingType.number,
  defaultValue: 10,
  title: 'Seconds per image',
  description: 'How long each image shows before the next.',
  category: 'Screensaver',
  section: 'Home Assistant Media screensaver',
  subpage: 'Home Assistant Media screensaver',
  dependsOn: 'screensaver.media_is_folder',
);

const screensaverMediaVideoLength = SettingDef<String>(
  key: 'screensaver.media_video_length',
  type: SettingType.select,
  defaultValue: 'full',
  title: 'Video length',
  description: _videoLengthDescription,
  category: 'Screensaver',
  section: 'Home Assistant Media screensaver',
  subpage: 'Home Assistant Media screensaver',
  options: _videoLengthOptions,
  optionLabels: _videoLengthLabels,
  dependsOn: 'screensaver.media_is_folder',
);

const screensaverMediaShuffle = SettingDef<bool>(
  key: 'screensaver.media_shuffle',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Shuffle',
  description: 'Play a folder in random order.',
  category: 'Screensaver',
  section: 'Home Assistant Media screensaver',
  subpage: 'Home Assistant Media screensaver',
  dependsOn: 'screensaver.media_is_folder',
);

const screensaverMediaRecursive = SettingDef<bool>(
  key: 'screensaver.media_recursive',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Include subfolders',
  description: 'Descend into subfolders when a folder is chosen.',
  category: 'Screensaver',
  section: 'Home Assistant Media screensaver',
  subpage: 'Home Assistant Media screensaver',
  dependsOn: 'screensaver.media_is_folder',
);

// How long a video slide plays (issue #1298). Videos play to their end by
// default, as they always have. 'interval' cuts one off once the slideshow's
// seconds per photo run out, so a long clip does not hold the screen for
// minutes. The numbers are a cap in seconds of their own (issue #1500): a
// short clip still plays to its end and a long one stops at the cap, without
// tying videos to how long photos show. Each slideshow mode has its own row,
// like its interval.
const _videoLengthOptions = [
  'full',
  'interval',
  '15',
  '30',
  '60',
  '120',
  '300',
];
const _videoLengthLabels = {
  'full': 'Whole video',
  'interval': 'Same as photos',
  '15': 'Up to 15 seconds',
  '30': 'Up to 30 seconds',
  '60': 'Up to 1 minute',
  '120': 'Up to 2 minutes',
  '300': 'Up to 5 minutes',
};
const _videoLengthDescription = 'How long each video plays before the next.';

// One set of transitions shared by every slideshow mode — a person who
// switches modes should not have to relearn the vocabulary. 'Ken Burns'
// is the slow drifting zoom of documentary photo pans; stills only —
// motion on top of motion just looks broken, so videos fall back to a
// crossfade.
// 'random' rolls one of the real transitions per hand-off ('none' is
// excluded from the pool — a surprise hard cut just reads as a glitch).
const _transitionOptions = [
  'none',
  'fade',
  'slide',
  'zoom',
  'kenburns',
  'random',
];
const _transitionLabels = {
  'none': 'None',
  'fade': 'Crossfade',
  'slide': 'Slide',
  'zoom': 'Zoom',
  'kenburns': 'Ken Burns',
  'random': 'Random',
};

// How far a photo may be cropped to reach the edges of the panel, shared by
// every photo mode. 'smart' is the old "Fill the screen" switch on: crop
// only a photo already shaped close to the panel, and frame the rest over a
// blurred copy of themselves. 'always' takes the crop whatever it costs,
// which is what someone showing 4:3 camera shots on a 2:1 panel is asking
// for when they say the bars bother them more than the missing sky.
const _fillOptions = ['off', 'smart', 'always'];
const _fillLabels = {'off': 'Off', 'smart': 'Smart', 'always': 'Always'};
const _fillDescription =
    'Off keeps the whole photo between black bars. Smart enlarges photos '
    'shaped close to the screen, framing the rest over a blurred backdrop. '
    'Always enlarges every photo, cutting off what does not fit.';

const screensaverMediaTransition = SettingDef<String>(
  key: 'screensaver.media_transition',
  type: SettingType.select,
  defaultValue: 'fade',
  title: 'Transition',
  description: 'How one item hands off to the next.',
  category: 'Screensaver',
  section: 'Home Assistant Media screensaver',
  subpage: 'Home Assistant Media screensaver',
  options: _transitionOptions,
  optionLabels: _transitionLabels,
  dependsOn: 'screensaver.media_is_folder',
);

// Gates on the mode, not on the folder flag: a single image wants filling
// as much as a folder of them does. Videos and camera streams keep their
// frame, as in every other mode.
const screensaverMediaFill = SettingDef<String>(
  key: 'screensaver.media_fill',
  type: SettingType.select,
  defaultValue: 'smart',
  title: 'Fill the screen',
  description: _fillDescription,
  category: 'Screensaver',
  section: 'Home Assistant Media screensaver',
  subpage: 'Home Assistant Media screensaver',
  options: _fillOptions,
  optionLabels: _fillLabels,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'media',
);

// A tap on the outer fifth of either side steps the slideshow instead of
// dismissing it (issue #453): a photo frame on a wall wants "back to that
// one" without a Home Assistant button press. The middle three fifths
// still dismiss, so the toggle costs nothing a person would miss, which
// is why it is on by default; off, every tap dismisses as before. One
// switch per slideshow mode, since each has its own page.
const _edgeTapsDescription =
    'A tap on the left or right fifth of the screen shows the previous or '
    'next slide instead of dismissing.';

const screensaverMediaEdgeTaps = SettingDef<bool>(
  key: 'screensaver.media_edge_taps',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Tap edges to change slides',
  description: _edgeTapsDescription,
  category: 'Screensaver',
  section: 'Home Assistant Media screensaver',
  subpage: 'Home Assistant Media screensaver',
  dependsOn: 'screensaver.media_is_folder',
);

// The photo details panel Immich has, read from the photo's own EXIF
// (issue #953): the date and the camera, never the place, since turning
// GPS coordinates into a place name takes a lookup service. The same rows
// and look as the Immich panel, on their own page. Gated on the mode, not
// the folder flag: a single photo carries its details too.
const screensaverMediaMetadata = SettingDef<bool>(
  key: 'screensaver.media_metadata',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show metadata',
  description: 'Date and camera details over the photo.',
  category: 'Screensaver',
  section: 'Home Assistant Media metadata',
  subpage: 'Home Assistant Media screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'media',
);

const screensaverMediaMetadataDate = SettingDef<bool>(
  key: 'screensaver.media_metadata_date',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Date taken',
  description: 'Show when the photo was taken.',
  category: 'Screensaver',
  section: 'Home Assistant Media metadata',
  subpage: 'Home Assistant Media screensaver',
  dependsOn: 'screensaver.media_metadata',
);

const screensaverMediaMetadataCamera = SettingDef<bool>(
  key: 'screensaver.media_metadata_camera',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Camera details',
  description: 'Show focal length, aperture and ISO.',
  category: 'Screensaver',
  section: 'Home Assistant Media metadata',
  subpage: 'Home Assistant Media screensaver',
  dependsOn: 'screensaver.media_metadata',
);

const screensaverMediaMetadataPosition = SettingDef<String>(
  key: 'screensaver.media_metadata_position',
  type: SettingType.select,
  defaultValue: 'bottom_left',
  title: 'Metadata position',
  description: 'Which corner the details sit in.',
  category: 'Screensaver',
  options: cornerOptions,
  optionLabels: cornerLabels,
  section: 'Home Assistant Media metadata',
  subpage: 'Home Assistant Media screensaver',
  dependsOn: 'screensaver.media_metadata',
);

const screensaverMediaMetadataTextShadow = SettingDef<bool>(
  key: 'screensaver.media_metadata_text_shadow',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Text drop shadow',
  description: 'Add a drop shadow to metadata text for readability on photos.',
  category: 'Screensaver',
  section: 'Home Assistant Media metadata',
  subpage: 'Home Assistant Media screensaver',
  dependsOn: 'screensaver.media_metadata',
);

const screensaverMediaMetadataScale = SettingDef<num>(
  key: 'screensaver.media_metadata_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Text scaling',
  description: 'Scale the photo details to better fit your screen size.',
  category: 'Screensaver',
  section: 'Home Assistant Media metadata',
  subpage: 'Home Assistant Media screensaver',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
  dependsOn: 'screensaver.media_metadata',
);

const screensaverMediaVignetteStrength = SettingDef<num>(
  key: 'screensaver.media_vignette_strength',
  type: SettingType.number,
  defaultValue: 40,
  title: 'Vignette strength',
  description:
      'Darkness of the shading behind the details, for readability on '
      'bright photos. 0 turns it off.',
  category: 'Screensaver',
  section: 'Home Assistant Media metadata',
  subpage: 'Home Assistant Media screensaver',
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  dependsOn: 'screensaver.media_metadata',
);

// ── Website (mode: website) ──

const screensaverWebsiteUrl = SettingDef<String>(
  key: 'screensaver.website_url',
  type: SettingType.string,
  defaultValue: '',
  title: 'Website URL',
  description: 'A page to show full-screen. It must allow being embedded.',
  category: 'Screensaver',
  section: 'Website screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'website',
);

// The website's own zoom level, since a page built for a monitor lands a
// little large on a wall tablet (a Magic Frame at 1x). The same viewport
// scale the Browser page's Zoom level uses, applied to this WebView only.
const screensaverWebsiteZoom = SettingDef<num>(
  key: 'screensaver.website_zoom',
  type: SettingType.number,
  defaultValue: 1,
  title: 'Zoom level',
  description: 'Scales the whole external screensaver webview.',
  category: 'Screensaver',
  section: 'Website screensaver',
  min: 0.5,
  max: 4,
  step: 0.05,
  unit: 'x',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'website',
);

const screensaverWebsiteDoubleTap = SettingDef<bool>(
  key: 'screensaver.website_double_tap',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Double tap to dismiss',
  description: 'Single taps interact with the website instead of dismissing.',
  category: 'Screensaver',
  section: 'Website screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'website',
);

// ── Burn-in ──

// ── Photo gallery (mode: gallery) ──
//
// Hand-picked photos and videos, chosen with the system gallery picker on
// the device (permissionless — the picker grants access per item) and
// copied into app storage so the selection survives reboots and permission
// changes. The value is a JSON array of those copies' paths: not a thing a
// person edits, but not hidden either — both UIs special-case the row to
// show the count.

const screensaverGalleryItems = SettingDef<String>(
  key: 'screensaver.gallery_items',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Photos',
  description:
      'The photos and videos this screensaver cycles. Picked from the '
      'gallery on the device; picking again replaces the selection.',
  category: 'Screensaver',
  section: 'Photo Gallery screensaver',
  subpage: 'Photo Gallery screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'gallery',
);

const screensaverGalleryInterval = SettingDef<num>(
  key: 'screensaver.gallery_interval_seconds',
  type: SettingType.number,
  defaultValue: 10,
  title: 'Seconds per photo',
  description: 'How long each photo shows before the next.',
  category: 'Screensaver',
  section: 'Photo Gallery screensaver',
  subpage: 'Photo Gallery screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'gallery',
);

const screensaverGalleryVideoLength = SettingDef<String>(
  key: 'screensaver.gallery_video_length',
  type: SettingType.select,
  defaultValue: 'full',
  title: 'Video length',
  description: _videoLengthDescription,
  category: 'Screensaver',
  section: 'Photo Gallery screensaver',
  subpage: 'Photo Gallery screensaver',
  options: _videoLengthOptions,
  optionLabels: _videoLengthLabels,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'gallery',
);

const screensaverGalleryShuffle = SettingDef<bool>(
  key: 'screensaver.gallery_shuffle',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Shuffle',
  description: 'Cycle the selection in random order.',
  category: 'Screensaver',
  section: 'Photo Gallery screensaver',
  subpage: 'Photo Gallery screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'gallery',
);

const screensaverGalleryTransition = SettingDef<String>(
  key: 'screensaver.gallery_transition',
  type: SettingType.select,
  defaultValue: 'fade',
  title: 'Transition',
  description: 'How one photo hands off to the next.',
  category: 'Screensaver',
  section: 'Photo Gallery screensaver',
  subpage: 'Photo Gallery screensaver',
  options: _transitionOptions,
  optionLabels: _transitionLabels,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'gallery',
);

const screensaverGalleryFill = SettingDef<String>(
  key: 'screensaver.gallery_fill',
  type: SettingType.select,
  defaultValue: 'smart',
  title: 'Fill the screen',
  description: _fillDescription,
  category: 'Screensaver',
  section: 'Photo Gallery screensaver',
  subpage: 'Photo Gallery screensaver',
  options: _fillOptions,
  optionLabels: _fillLabels,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'gallery',
);

const screensaverGalleryEdgeTaps = SettingDef<bool>(
  key: 'screensaver.gallery_edge_taps',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Tap edges to change slides',
  description: _edgeTapsDescription,
  category: 'Screensaver',
  section: 'Photo Gallery screensaver',
  subpage: 'Photo Gallery screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'gallery',
);

// ── Local media (mode: local) ──

const screensaverLocalFolder = SettingDef<String>(
  key: 'screensaver.local_folder',
  type: SettingType.string,
  defaultValue: '',
  title: 'Local folder',
  description:
      'Folder on this device whose photos and videos the screensaver '
      'cycles through. Picked on the device; the path can also be typed '
      'here remotely.',
  category: 'Screensaver',
  section: 'Local Media screensaver',
  subpage: 'Local Media screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'local',
);

const screensaverLocalInterval = SettingDef<num>(
  key: 'screensaver.local_interval_seconds',
  type: SettingType.number,
  defaultValue: 10,
  title: 'Seconds per photo',
  description: 'How long each photo shows before the next.',
  category: 'Screensaver',
  section: 'Local Media screensaver',
  subpage: 'Local Media screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'local',
);

const screensaverLocalVideoLength = SettingDef<String>(
  key: 'screensaver.local_video_length',
  type: SettingType.select,
  defaultValue: 'full',
  title: 'Video length',
  description: _videoLengthDescription,
  category: 'Screensaver',
  section: 'Local Media screensaver',
  subpage: 'Local Media screensaver',
  options: _videoLengthOptions,
  optionLabels: _videoLengthLabels,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'local',
);

const screensaverLocalShuffle = SettingDef<bool>(
  key: 'screensaver.local_shuffle',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Shuffle',
  description: 'Cycle the folder in random order instead of by name.',
  category: 'Screensaver',
  section: 'Local Media screensaver',
  subpage: 'Local Media screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'local',
);

const screensaverLocalRecursive = SettingDef<bool>(
  key: 'screensaver.local_recursive',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Include subfolders',
  description: 'Also cycle photos and videos inside subfolders.',
  category: 'Screensaver',
  section: 'Local Media screensaver',
  subpage: 'Local Media screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'local',
);

const screensaverLocalTransition = SettingDef<String>(
  key: 'screensaver.local_transition',
  type: SettingType.select,
  defaultValue: 'fade',
  title: 'Transition',
  description: 'How one photo hands off to the next.',
  category: 'Screensaver',
  section: 'Local Media screensaver',
  subpage: 'Local Media screensaver',
  options: _transitionOptions,
  optionLabels: _transitionLabels,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'local',
);

const screensaverLocalFill = SettingDef<String>(
  key: 'screensaver.local_fill',
  type: SettingType.select,
  defaultValue: 'smart',
  title: 'Fill the screen',
  description: _fillDescription,
  category: 'Screensaver',
  section: 'Local Media screensaver',
  subpage: 'Local Media screensaver',
  options: _fillOptions,
  optionLabels: _fillLabels,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'local',
);

const screensaverLocalEdgeTaps = SettingDef<bool>(
  key: 'screensaver.local_edge_taps',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Tap edges to change slides',
  description: _edgeTapsDescription,
  category: 'Screensaver',
  section: 'Local Media screensaver',
  subpage: 'Local Media screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'local',
);

// The same EXIF panel as Home Assistant Media's (issue #953).
const screensaverLocalMetadata = SettingDef<bool>(
  key: 'screensaver.local_metadata',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show metadata',
  description: 'Date and camera details over the photo.',
  category: 'Screensaver',
  section: 'Local Media metadata',
  subpage: 'Local Media screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'local',
);

const screensaverLocalMetadataDate = SettingDef<bool>(
  key: 'screensaver.local_metadata_date',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Date taken',
  description: 'Show when the photo was taken.',
  category: 'Screensaver',
  section: 'Local Media metadata',
  subpage: 'Local Media screensaver',
  dependsOn: 'screensaver.local_metadata',
);

const screensaverLocalMetadataCamera = SettingDef<bool>(
  key: 'screensaver.local_metadata_camera',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Camera details',
  description: 'Show focal length, aperture and ISO.',
  category: 'Screensaver',
  section: 'Local Media metadata',
  subpage: 'Local Media screensaver',
  dependsOn: 'screensaver.local_metadata',
);

const screensaverLocalMetadataPosition = SettingDef<String>(
  key: 'screensaver.local_metadata_position',
  type: SettingType.select,
  defaultValue: 'bottom_left',
  title: 'Metadata position',
  description: 'Which corner the details sit in.',
  category: 'Screensaver',
  options: cornerOptions,
  optionLabels: cornerLabels,
  section: 'Local Media metadata',
  subpage: 'Local Media screensaver',
  dependsOn: 'screensaver.local_metadata',
);

const screensaverLocalMetadataTextShadow = SettingDef<bool>(
  key: 'screensaver.local_metadata_text_shadow',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Text drop shadow',
  description: 'Add a drop shadow to metadata text for readability on photos.',
  category: 'Screensaver',
  section: 'Local Media metadata',
  subpage: 'Local Media screensaver',
  dependsOn: 'screensaver.local_metadata',
);

const screensaverLocalMetadataScale = SettingDef<num>(
  key: 'screensaver.local_metadata_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Text scaling',
  description: 'Scale the photo details to better fit your screen size.',
  category: 'Screensaver',
  section: 'Local Media metadata',
  subpage: 'Local Media screensaver',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
  dependsOn: 'screensaver.local_metadata',
);

const screensaverLocalVignetteStrength = SettingDef<num>(
  key: 'screensaver.local_vignette_strength',
  type: SettingType.number,
  defaultValue: 40,
  title: 'Vignette strength',
  description:
      'Darkness of the shading behind the details, for readability on '
      'bright photos. 0 turns it off.',
  category: 'Screensaver',
  section: 'Local Media metadata',
  subpage: 'Local Media screensaver',
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  dependsOn: 'screensaver.local_metadata',
);

// ── Image URL (mode: url) ──
//
// One address that answers with a different image on every request (a
// random photo endpoint, a camera snapshot, a rendered dashboard image),
// fetched again for every slide (issue #1038). Nothing to list up front,
// so the slideshow only knows the photos it has already fetched.

const screensaverUrlImage = SettingDef<String>(
  key: 'screensaver.url_image',
  type: SettingType.string,
  defaultValue: '',
  title: 'Image URL',
  description: 'An image address the device fetches again for every slide.',
  category: 'Screensaver',
  section: 'Image URL screensaver',
  subpage: 'Image URL screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'url',
  validator: validateScreensaverUrlImage,
);

String? validateScreensaverUrlImage(Object? value) {
  final text = '${value ?? ''}'.trim();
  if (text.isEmpty) return null;
  final uri = Uri.tryParse(text);
  if (!isClockBackgroundUrl(text) || uri == null || uri.host.isEmpty) {
    return 'Enter a full image URL';
  }
  return null;
}

const screensaverUrlInterval = SettingDef<num>(
  key: 'screensaver.url_interval_seconds',
  type: SettingType.number,
  defaultValue: 60,
  title: 'Seconds per photo',
  description: 'How long each photo shows before the next fetch.',
  category: 'Screensaver',
  section: 'Image URL screensaver',
  subpage: 'Image URL screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'url',
);

const screensaverUrlTransition = SettingDef<String>(
  key: 'screensaver.url_transition',
  type: SettingType.select,
  defaultValue: 'fade',
  title: 'Transition',
  description: 'How one photo hands off to the next.',
  category: 'Screensaver',
  section: 'Image URL screensaver',
  subpage: 'Image URL screensaver',
  options: _transitionOptions,
  optionLabels: _transitionLabels,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'url',
);

const screensaverUrlFill = SettingDef<String>(
  key: 'screensaver.url_fill',
  type: SettingType.select,
  defaultValue: 'smart',
  title: 'Fill the screen',
  description: _fillDescription,
  category: 'Screensaver',
  section: 'Image URL screensaver',
  subpage: 'Image URL screensaver',
  options: _fillOptions,
  optionLabels: _fillLabels,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'url',
);

const screensaverUrlEdgeTaps = SettingDef<bool>(
  key: 'screensaver.url_edge_taps',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Tap edges to change slides',
  description: _edgeTapsDescription,
  category: 'Screensaver',
  section: 'Image URL screensaver',
  subpage: 'Image URL screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'url',
);

// The same EXIF panel as Local Media's, read from the fetched bytes.
const screensaverUrlMetadata = SettingDef<bool>(
  key: 'screensaver.url_metadata',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show metadata',
  description: 'Date and camera details over the photo.',
  category: 'Screensaver',
  section: 'Image URL metadata',
  subpage: 'Image URL screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'url',
);

const screensaverUrlMetadataDate = SettingDef<bool>(
  key: 'screensaver.url_metadata_date',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Date taken',
  description: 'Show when the photo was taken.',
  category: 'Screensaver',
  section: 'Image URL metadata',
  subpage: 'Image URL screensaver',
  dependsOn: 'screensaver.url_metadata',
);

const screensaverUrlMetadataCamera = SettingDef<bool>(
  key: 'screensaver.url_metadata_camera',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Camera details',
  description: 'Show focal length, aperture and ISO.',
  category: 'Screensaver',
  section: 'Image URL metadata',
  subpage: 'Image URL screensaver',
  dependsOn: 'screensaver.url_metadata',
);

const screensaverUrlMetadataPosition = SettingDef<String>(
  key: 'screensaver.url_metadata_position',
  type: SettingType.select,
  defaultValue: 'bottom_left',
  title: 'Metadata position',
  description: 'Which corner the details sit in.',
  category: 'Screensaver',
  options: cornerOptions,
  optionLabels: cornerLabels,
  section: 'Image URL metadata',
  subpage: 'Image URL screensaver',
  dependsOn: 'screensaver.url_metadata',
);

const screensaverUrlMetadataTextShadow = SettingDef<bool>(
  key: 'screensaver.url_metadata_text_shadow',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Text drop shadow',
  description: 'Add a drop shadow to metadata text for readability on photos.',
  category: 'Screensaver',
  section: 'Image URL metadata',
  subpage: 'Image URL screensaver',
  dependsOn: 'screensaver.url_metadata',
);

const screensaverUrlMetadataScale = SettingDef<num>(
  key: 'screensaver.url_metadata_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Text scaling',
  description: 'Scale the photo details to better fit your screen size.',
  category: 'Screensaver',
  section: 'Image URL metadata',
  subpage: 'Image URL screensaver',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
  dependsOn: 'screensaver.url_metadata',
);

const screensaverUrlVignetteStrength = SettingDef<num>(
  key: 'screensaver.url_vignette_strength',
  type: SettingType.number,
  defaultValue: 40,
  title: 'Vignette strength',
  description:
      'Darkness of the shading behind the details, for readability on '
      'bright photos. 0 turns it off.',
  category: 'Screensaver',
  section: 'Image URL metadata',
  subpage: 'Image URL screensaver',
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  dependsOn: 'screensaver.url_metadata',
);

// ── Immich Media (mode: immich) ──
//
// Photos and videos straight from an Immich server over its HTTP API. The
// connection is validated explicitly (a URL typo should fail at the button,
// not silently at 2am): the source, playlist and cache settings all gate on
// immich_validated, which the manager clears whenever the URL or key change.

const screensaverImmichUrl = SettingDef<String>(
  key: 'screensaver.immich_url',
  type: SettingType.string,
  defaultValue: '',
  title: 'Server address',
  description: 'The address of your Immich server, with its port.',
  placeholder: 'http://immich.local:2283',
  category: 'Screensaver',
  section: 'Server Connection',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'immich',
);

const screensaverImmichApiKey = SettingDef<String>(
  key: 'screensaver.immich_api_key',
  type: SettingType.password,
  defaultValue: '',
  title: 'API key',
  description: 'Created in Immich under Account Settings → API Keys.',
  category: 'Screensaver',
  section: 'Server Connection',
  subpage: 'Immich Media screensaver',
  secret: true,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'immich',
);

// Set by the immichValidate command, cleared by the manager when the URL or
// key change. Every row below gates on it, so the picker and playlist
// controls only exist once the server has actually answered.
const screensaverImmichValidated = SettingDef<bool>(
  key: 'screensaver.immich_validated',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Connection validated',
  description: '',
  category: 'Screensaver',
  section: 'Server Connection',
  subpage: 'Immich Media screensaver',
  hidden: true,
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'immich',
  perDevice: true,
);

// The albums as [{id, name}], or an empty list for the whole library.
// Ticked off the immichAlbums command's list in both UIs, never typed. Older
// installs stored one bare album id here; the normalizer folds that into
// the list and the manager fills in its name.
const screensaverImmichAlbum = SettingDef<String>(
  key: 'screensaver.immich_album',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Media source',
  description: 'The whole library, or the albums you pick.',
  normalizer: normalizeImmichAlbumsSetting,
  category: 'Screensaver',
  section: 'Media',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

// Shared albums to include alongside All media (issue #2183): '[]' for none,
// 'all' for every shared album on the account or [{id, name}] for the ones
// picked from immichAlbums. Hidden when specific albums are picked in
// immich_album, since shared albums are already in that list.
const screensaverImmichSharedAlbums = SettingDef<String>(
  key: 'screensaver.immich_shared_albums',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Shared albums',
  description: 'Also include albums shared with or by this account.',
  normalizer: normalizeImmichSharedAlbumsSetting,
  category: 'Screensaver',
  section: 'Media',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_album',
  dependsOnValue: '[]',
);

// Motion/Live photos often land in Immich as short video assets, which make
// for a choppy slideshow next to stills (issue #32).
const screensaverImmichPhotosOnly = SettingDef<bool>(
  key: 'screensaver.immich_photos_only',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Photos only',
  description: 'Skip videos in the slideshow.',
  category: 'Screensaver',
  section: 'Media',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

// The name of the one album older installs stored in immich_album, kept so
// a migrated or imported pick keeps its name. Nothing writes it any more.
const screensaverImmichAlbumName = SettingDef<String>(
  key: 'screensaver.immich_album_name',
  type: SettingType.string,
  defaultValue: '',
  title: 'Album name',
  description: '',
  category: 'Screensaver',
  section: 'Media',
  subpage: 'Immich Media screensaver',
  hidden: true,
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichInterval = SettingDef<num>(
  key: 'screensaver.immich_interval_seconds',
  type: SettingType.number,
  defaultValue: 10,
  title: 'Seconds per image',
  description: 'How long each image shows before the next.',
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichVideoLength = SettingDef<String>(
  key: 'screensaver.immich_video_length',
  type: SettingType.select,
  defaultValue: 'full',
  title: 'Video length',
  description: _videoLengthDescription,
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  options: _videoLengthOptions,
  optionLabels: _videoLengthLabels,
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichShuffle = SettingDef<bool>(
  key: 'screensaver.immich_shuffle',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Shuffle',
  description: 'Cycle the media in random order.',
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichTransition = SettingDef<String>(
  key: 'screensaver.immich_transition',
  type: SettingType.select,
  defaultValue: 'fade',
  title: 'Transition',
  description: 'How one item hands off to the next.',
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  options: _transitionOptions,
  optionLabels: _transitionLabels,
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichFill = SettingDef<String>(
  key: 'screensaver.immich_fill',
  type: SettingType.select,
  defaultValue: 'smart',
  title: 'Fill the screen',
  description: _fillDescription,
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  options: _fillOptions,
  optionLabels: _fillLabels,
  dependsOn: 'screensaver.immich_validated',
);

// A photo cropped to fill the screen slides so the faces Immich detected in
// it stay in view, instead of keeping the middle and cutting off heads
// (issue #1552). The boxes come from the face.read endpoint, so a key
// without that permission keeps the centered crop.
const screensaverImmichCropFaces = SettingDef<bool>(
  key: 'screensaver.immich_crop_faces',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Crop around faces',
  description:
      'Photos cropped to fill the screen keep the faces Immich found in '
      'view. Needs the face.read permission.',
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_fill',
  dependsOnValue: ['smart', 'always'],
);

// Videos follow Fill the screen like photos (issue #1298), and with Always
// a portrait video on a landscape screen loses most of its frame. Off shows
// every video whole between black bars while photos keep filling the
// screen (issue #1586).
const screensaverImmichCropVideos = SettingDef<bool>(
  key: 'screensaver.immich_crop_videos',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Crop videos',
  description:
      'Videos are cropped to fill the screen like photos. Turn off to show '
      'every video whole.',
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_fill',
  dependsOnValue: ['smart', 'always'],
);

// Two portrait photos side by side instead of one framed by empty screen:
// the pair fills a landscape panel the way a single portrait shot never
// can. On by default, like Fill the screen's Smart setting, since filling
// the panel is what people want from a photo frame.
const screensaverImmichPairPortrait = SettingDef<bool>(
  key: 'screensaver.immich_pair_portrait',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Pair portrait photos',
  description: 'Show two portrait photos side by side so they fill the screen.',
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

// The same for a portrait panel: two landscape photos one above the other
// (issue #644). Each setting only ever acts on the panel shape it names,
// so both stay on by default and the frame does the right thing whichever
// way it is mounted.
const screensaverImmichPairLandscape = SettingDef<bool>(
  key: 'screensaver.immich_pair_landscape',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Pair landscape photos',
  description:
      'Show two landscape photos one above the other so they fill a portrait screen.',
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichEdgeTaps = SettingDef<bool>(
  key: 'screensaver.immich_edge_taps',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Tap edges to change slides',
  description: _edgeTapsDescription,
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

// A photo frame that only shows Immich should not close on a stray touch
// (issue #1692). The same chain as the Website and Home Assistant Dashboard
// toggles, run in the screensaver manager. The edge zones still step the
// slides.
const screensaverImmichDoubleTap = SettingDef<bool>(
  key: 'screensaver.immich_double_tap',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Double tap to dismiss',
  description:
      'A single tap does nothing and a double tap dismisses the screensaver.',
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

// A bar along the top or bottom edge that fills over each slide's hold, so a
// photo worth calling someone over for says how long it has left (issue
// #1522). Videos fill it over their own length unless Video length holds
// them to Seconds per image.
const screensaverImmichProgressBar = SettingDef<bool>(
  key: 'screensaver.immich_progress_bar',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show progress bar',
  description: 'A thin bar shows the time left before the next slide.',
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichProgressBarPosition = SettingDef<String>(
  key: 'screensaver.immich_progress_bar_position',
  type: SettingType.select,
  defaultValue: 'bottom',
  title: 'Progress bar position',
  description: 'The edge of the screen the progress bar runs along.',
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  options: ['top', 'bottom'],
  optionLabels: {'top': 'Top', 'bottom': 'Bottom'},
  dependsOn: 'screensaver.immich_progress_bar',
);

const screensaverImmichProgressBarColor = SettingDef<String>(
  key: 'screensaver.immich_progress_bar_color',
  type: SettingType.string,
  defaultValue: '255,255,255',
  title: 'Progress bar color',
  description: 'The color of the progress bar.',
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_progress_bar',
);

// Stops short of 100 percent, which would hide the bar the switch shows.
const screensaverImmichProgressBarTransparency = SettingDef<num>(
  key: 'screensaver.immich_progress_bar_transparency',
  type: SettingType.number,
  defaultValue: 20,
  title: 'Progress bar transparency',
  description: 'How much of the photo shows through the progress bar.',
  category: 'Screensaver',
  section: 'Slideshow',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_progress_bar',
  min: 0,
  max: 90,
  step: 5,
  unit: '%',
);

const screensaverImmichCache = SettingDef<bool>(
  key: 'screensaver.immich_cache',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Cache media locally',
  description: 'Keep copies on the device so images load instantly.',
  category: 'Screensaver',
  section: 'Media',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichCacheMax = SettingDef<num>(
  key: 'screensaver.immich_cache_max_items',
  type: SettingType.number,
  defaultValue: 500,
  title: 'Cache size (items)',
  description: 'The oldest items are deleted once the cache is full.',
  category: 'Screensaver',
  section: 'Media',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_cache',
);

const screensaverImmichMetadata = SettingDef<bool>(
  key: 'screensaver.immich_metadata',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show metadata',
  description: 'Album, date, camera and location over the media.',
  category: 'Screensaver',
  section: 'Metadata',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

// Which lines the overlay carries (issue #268): people who point the
// screensaver at one album do not need its name on every photo, and the
// same goes for any other line. All on, so the overlay reads exactly as
// it always did until someone turns a line off.
const screensaverImmichMetadataAlbum = SettingDef<bool>(
  key: 'screensaver.immich_metadata_album',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Album name',
  description: 'Show which album the photo comes from.',
  category: 'Screensaver',
  section: 'Metadata',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_metadata',
);

const screensaverImmichMetadataDate = SettingDef<bool>(
  key: 'screensaver.immich_metadata_date',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Date taken',
  description: 'Show when the photo was taken.',
  category: 'Screensaver',
  section: 'Metadata',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_metadata',
);

const screensaverImmichMetadataCamera = SettingDef<bool>(
  key: 'screensaver.immich_metadata_camera',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Camera details',
  description: 'Show focal length, aperture and ISO.',
  category: 'Screensaver',
  section: 'Metadata',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_metadata',
);

const screensaverImmichMetadataLocation = SettingDef<bool>(
  key: 'screensaver.immich_metadata_location',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Location',
  description: 'Show the place the photo was taken.',
  category: 'Screensaver',
  section: 'Metadata',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_metadata',
);

// The description written for the photo in Immich (issue #1290). It reads
// as a caption, a sentence or two the corner panel has no width for, so it
// sits centered at the bottom of the screen and the At a Glance row rises
// above it. Off by default, so nothing moves until someone asks for it.
const screensaverImmichMetadataDescription = SettingDef<bool>(
  key: 'screensaver.immich_metadata_description',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Description',
  description: "Show the photo's description at the bottom of the screen.",
  category: 'Screensaver',
  section: 'Metadata',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_metadata',
);

const screensaverImmichMetadataPosition = SettingDef<String>(
  key: 'screensaver.immich_metadata_position',
  type: SettingType.select,
  // Opposite default corner to the small clock, so turning both on does not
  // stack them.
  defaultValue: 'bottom_left',
  title: 'Metadata position',
  description: 'Which corner the details sit in.',
  category: 'Screensaver',
  options: cornerOptions,
  optionLabels: cornerLabels,
  section: 'Metadata',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_metadata',
);

const screensaverImmichMetadataTextShadow = SettingDef<bool>(
  key: 'screensaver.immich_metadata_text_shadow',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Text drop shadow',
  description: 'Add a drop shadow to metadata text for readability on photos.',
  category: 'Screensaver',
  section: 'Metadata',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_metadata',
);

// The metadata overlay's own text size, the Global widget scaling
// slider's twin: the panel's fixed pixel sizes read right on a tablet and
// too small on a wall display, and this corrects them for the panel.
const screensaverImmichMetadataScale = SettingDef<num>(
  key: 'screensaver.immich_metadata_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Text scaling',
  description: 'Scale the photo details to better fit your screen size.',
  category: 'Screensaver',
  section: 'Metadata',
  subpage: 'Immich Media screensaver',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
  dependsOn: 'screensaver.immich_metadata',
);

// The metadata overlay's own vignette, the widgets' slider's twin (same
// range, same default, same meaning) so the two can be set apart.
const screensaverImmichVignetteStrength = SettingDef<num>(
  key: 'screensaver.immich_vignette_strength',
  type: SettingType.number,
  defaultValue: 40,
  title: 'Vignette strength',
  description:
      'Darkness of the shading behind the details, for readability on '
      'bright photos. 0 turns it off.',
  category: 'Screensaver',
  section: 'Metadata',
  subpage: 'Immich Media screensaver',
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  dependsOn: 'screensaver.immich_metadata',
);

// ── Immich filters ──
//
// Narrow the source (the whole library or an album) to what a photo frame
// should actually show (issue #345). Each filter is one field of the same
// metadata search the playlist already runs, so they combine as AND with
// the source and with each other. The people and tag lists are picked by
// name from the server, stored as [{id, name}] like the launcher's apps so
// both UIs can show the names without asking the server again.

const screensaverImmichPeople = SettingDef<String>(
  key: 'screensaver.immich_people',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'People',
  description: 'Show only media with any of these people.',
  category: 'Screensaver',
  section: 'Filters',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichExcludePeople = SettingDef<String>(
  key: 'screensaver.immich_exclude_people',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Exclude people',
  description: 'Skip media with any of these people.',
  category: 'Screensaver',
  section: 'Filters',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichTags = SettingDef<String>(
  key: 'screensaver.immich_tags',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Tags',
  description: 'Show only media with any of these tags.',
  category: 'Screensaver',
  section: 'Filters',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichExcludeTags = SettingDef<String>(
  key: 'screensaver.immich_exclude_tags',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Exclude tags',
  description: 'Skip media with any of these tags.',
  category: 'Screensaver',
  section: 'Filters',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichFavoritesOnly = SettingDef<bool>(
  key: 'screensaver.immich_favorites_only',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Favorites only',
  description: 'Show only media marked as favorite.',
  category: 'Screensaver',
  section: 'Filters',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

/// The "Taken within" choices: the value is the number of days back, as a
/// string, with the empty string for no limit. Days rather than calendar
/// months, so the cutoff is the same arithmetic on both UIs and the server.
///
/// The last two are the fixed windows (issue #383) and carry no days: a
/// rolling window moves forward every night, which is wrong for a frame
/// pinned to a wedding or to the year a scanned album starts. `since`
/// reads the From date, `range` reads From and To.
const immichTakenWithinOptions = [
  '',
  '30',
  '90',
  '365',
  '730',
  '1825',
  '3650',
  immichTakenSince,
  immichTakenRange,
];
const immichTakenSince = 'since';
const immichTakenRange = 'range';
const immichTakenWithinLabels = {
  '': 'Any time',
  '30': 'Past month',
  '90': 'Past 3 months',
  '365': 'Past year',
  '730': 'Past 2 years',
  '1825': 'Past 5 years',
  '3650': 'Past 10 years',
  immichTakenSince: 'Since',
  immichTakenRange: 'Timeframe',
};

/// A date filter's value: "YYYY-MM-DD", or empty for no bound. Both UIs
/// pick it from a calendar, so the format is never typed.
final _immichDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
String? immichDateValidator(Object? value) {
  final text = '${value ?? ''}';
  if (text.isEmpty) return null;
  if (!_immichDatePattern.hasMatch(text)) return 'Use YYYY-MM-DD.';
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return 'That is not a date.';
  return null;
}

const screensaverImmichTakenWithin = SettingDef<String>(
  key: 'screensaver.immich_taken_within',
  type: SettingType.select,
  defaultValue: '',
  options: immichTakenWithinOptions,
  optionLabels: immichTakenWithinLabels,
  title: 'Taken within',
  description: 'Only show media taken in this window.',
  category: 'Screensaver',
  section: 'Filters',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_validated',
);

const screensaverImmichTakenFrom = SettingDef<String>(
  key: 'screensaver.immich_taken_from',
  type: SettingType.string,
  defaultValue: '',
  title: 'From',
  description: 'Skip media taken before this date.',
  placeholder: 'Any time',
  category: 'Screensaver',
  section: 'Filters',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_taken_within',
  dependsOnValue: [immichTakenSince, immichTakenRange],
  validator: immichDateValidator,
);

const screensaverImmichTakenTo = SettingDef<String>(
  key: 'screensaver.immich_taken_to',
  type: SettingType.string,
  defaultValue: '',
  title: 'To',
  description: 'Skip media taken after this date. The day itself counts.',
  placeholder: 'Today',
  category: 'Screensaver',
  section: 'Filters',
  subpage: 'Immich Media screensaver',
  dependsOn: 'screensaver.immich_taken_within',
  dependsOnValue: immichTakenRange,
  validator: immichDateValidator,
);

const screensaverPixelShift = SettingDef<bool>(
  key: 'screensaver.pixel_shift',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Pixel shift',
  description:
      'Nudge the image every minute to protect OLED panels. Not for '
      'the black screensaver, whose pixels are already off.',
  category: 'Screensaver',
);

/// Where the kiosk menu's Start Screensaver row had its own switch. A link to
/// Drawer menu items now (issue #1194), which decides every row.
const screensaverMenu = SettingDef<bool>(
  key: 'screensaver.menu',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Screensaver',
  linksTo: 'ui.drawer_items',
);

/// Off by default: an animated screensaver is meant to move, and kiosk
/// setup guides often zero Android's animation scales for speed (#864).
/// On, Weather Mood holds a still frame while Android's transition
/// animation scale is off, which saves CPU on low-power devices (#870).
const screensaverFollowAnimationScale = SettingDef<bool>(
  key: 'screensaver.follow_animation_scale',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Follow Android animation settings',
  description: 'Pause animated screensavers when Android animations are off.',
  category: 'Screensaver',
);

// ── Camera Streams (mode: camera) ──
// The views the screensaver cycles through, as a JSON array of view ids in
// rotation order. Picked from the views configured under Camera Streams in
// both UIs (see decodeCameraViewIds in camera/models.dart), never typed.
const screensaverCameraViews = SettingDef<String>(
  key: 'screensaver.camera_views',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Camera views',
  description: 'The camera views the screensaver shows, in this order.',
  category: 'Screensaver',
  section: 'Camera Streams screensaver',
  subpage: 'Camera Streams screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'camera',
);

// The dwell per view. Every change tears one grid's streams down and
// negotiates the next view's from scratch, so the floor keeps a rotation
// from turning into a permanent reconnect; it means nothing with one view.
const screensaverCameraViewSeconds = SettingDef<num>(
  key: 'screensaver.camera_view_seconds',
  type: SettingType.number,
  defaultValue: 30,
  title: 'Seconds per camera view',
  description:
      'How long each view stays on screen before the next one. With a '
      'single view selected nothing rotates.',
  category: 'Screensaver',
  section: 'Camera Streams screensaver',
  subpage: 'Camera Streams screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'camera',
  validator: validateCameraViewSeconds,
);

// The screensaver is scenery, and a single-camera view left on overnight
// with "Play sound for a single camera" on (issue #235) would talk to an
// empty room; the mute is the screensaver's own say over that switch. On
// by default, and it also drops the audio track from the streams it fetches.
const screensaverCameraMute = SettingDef<bool>(
  key: 'screensaver.camera_mute',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Mute all views',
  description: 'Keeps every view silent, even a single camera.',
  category: 'Screensaver',
  section: 'Camera Streams screensaver',
  subpage: 'Camera Streams screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'camera',
);

/// The shortest dwell a rotation may run at (see [screensaverCameraViewSeconds]).
const screensaverCameraViewSecondsMin = 5;

String? validateCameraViewSeconds(Object? value) {
  if (value is! num || value < screensaverCameraViewSecondsMin) {
    return 'Enter at least $screensaverCameraViewSecondsMin seconds.';
  }
  return null;
}

// The single view the mode showed before it rotated. Hidden: kept so old
// backups still import, and the screensaver manager folds a value here
// into the list above on startup and after an import, then clears it.
const screensaverCameraView = SettingDef<String>(
  key: 'screensaver.camera_view',
  type: SettingType.string,
  defaultValue: '',
  title: 'Camera view',
  description: 'Which camera view the screensaver shows.',
  category: 'Screensaver',
  hidden: true,
);

const screensaverCameraViewName = SettingDef<String>(
  key: 'screensaver.camera_view_name',
  type: SettingType.string,
  defaultValue: '',
  title: 'Camera view name',
  description: 'The name of the selected camera view.',
  category: 'Screensaver',
  hidden: true,
);

const screensaverDimLevel = SettingDef<num>(
  key: 'screensaver.dim_level',
  type: SettingType.number,
  defaultValue: 0.1,
  title: 'Dim level',
  description: 'Screen brightness while the screensaver is dimming.',
  category: 'Screensaver',
  section: 'Dim screensaver',
  dependsOn: 'screensaver.mode',
  dependsOnValue: 'dim',
  min: 0,
  max: 1,
  step: 0.01,
  unit: '%',
);

// Content modes (clock, photos, website) hold normal brightness by default:
// dimming a display someone reads is opt-in, unlike Dim/Black whose whole
// point is darkness (issue #31: a clock that glows all night).
const screensaverBrightnessEnabled = SettingDef<bool>(
  key: 'screensaver.brightness_enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Screensaver brightness',
  description: 'Use a separate brightness while the screensaver is showing.',
  category: 'Screensaver',
);

const screensaverBrightnessLevel = SettingDef<num>(
  key: 'screensaver.brightness_level',
  type: SettingType.number,
  defaultValue: 0.2,
  title: 'Brightness level',
  description: 'Applies to every mode except Dim and Black.',
  category: 'Screensaver',
  dependsOn: 'screensaver.brightness_enabled',
  min: 0,
  max: 1,
  step: 0.01,
  unit: '%',
);

/// A dimmed panel is unreadable at arm's length, which is exactly the
/// moment a notification arrives and asks to be read. On by default: the
/// dimming exists so a screensaver does not glow all night, not so that
/// messages sent to this kiosk go unseen. Off suits a bedroom, where a
/// notification lighting the room at 3am is worse than missing it.
const screensaverNotificationBrightness = SettingDef<bool>(
  key: 'screensaver.notification_brightness',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Brighten for notifications',
  description:
      'Lift the screensaver dimming while a notification is on screen.',
  category: 'Screensaver',
  // Shown under the switch it qualifies. Dim and Black dim without it, so
  // their lift is governed by a row that is out of sight there; on is the
  // right thing for both, and the two dark modes are where an unreadable
  // notification is most likely in the first place.
  dependsOn: 'screensaver.brightness_enabled',
);

/// A touch the screensaver keeps, on a plugin card, a notification or the
/// first tap of a double tap, is someone using the panel, and a dimmed one
/// is hard to use. The lift lasts this long after the last such touch.
/// 0 turns it off.
const screensaverTouchBrightnessSeconds = SettingDef<num>(
  key: 'screensaver.touch_brightness_seconds',
  type: SettingType.number,
  defaultValue: 5,
  min: 0,
  max: 15,
  step: 1,
  unit: 's',
  title: 'Brighten for touch interactions',
  description:
      'Lift the screensaver dimming for this long after a touch that does '
      'not dismiss it. Set to 0 to turn it off.',
  category: 'Screensaver',
  // Under the switch it qualifies, as Brighten for notifications is.
  dependsOn: 'screensaver.brightness_enabled',
);

// The screensaver deliberately holds the panel awake (see the manager's
// start()), so the OS idle timeout can never fire under it; this timer is
// the one sanctioned way a session ends in a truly dark panel. Wake paths
// exist for every dismiss source: motion, the ESPHome dismiss button and the
// wake word all light the panel back up. Real power-off is device-admin
// lockNow, hence the permission note.
const screensaverScreenOffMinutes = SettingDef<num>(
  key: 'screensaver.screen_off_minutes',
  type: SettingType.number,
  defaultValue: 0,
  min: 0,
  max: 120,
  step: 1,
  unit: ' min',
  title: 'Turn screen off after',
  description:
      'Powers down the display panel once the screensaver has run for the '
      'set duration. Set to 0 to keep the screen on indefinitely. Requires '
      'Device Administrator permission.',
  category: 'Screensaver',
);

const screensaverScreenOffBlack = SettingDef<bool>(
  key: 'screensaver.screen_off_black',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Use a black screen instead',
  description:
      'Show a plain black screen at zero brightness instead of powering off '
      'the display. Hides widgets and Now Playing. No Device Administrator '
      'permission is needed.',
  category: 'Screensaver',
  dependsOn: 'screensaver.screen_off_minutes',
  dependsOnValue: {'gt': 0},
);

// Every wake from a dark panel lands on the dashboard, which is wrong for a
// photo frame: someone walking into the room wants the photos back. The
// ways of waking picked here only light the screen, the way the ESPHome
// Screen light does, so the session stays up and the screen-off countdown
// starts over. The value is a JSON list of [wakeToScreensaverSources].
// 'power' is every wake the app did not ask for (power button, double-tap
// to wake), since Android does not say which one it was. 'touch' only
// reaches a black screen (Use a black screen instead): a powered-off panel
// takes no touches. The wake word and the ESPHome dismiss still land on
// the dashboard.
const screensaverScreenOffWakeToScreensaver = SettingDef<String>(
  key: 'screensaver.screen_off_wake_to_screensaver',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Wake to screensaver',
  description:
      'Choose what brings the screensaver back instead of the dashboard '
      'after the screen has turned off. The Turn screen off after countdown '
      'starts over.',
  category: 'Screensaver',
  validator: _validateWakeToScreensaver,
  normalizer: _normalizeWakeToScreensaver,
);

/// Everything Wake to screensaver can pick, in the order both pickers list
/// them.
const wakeToScreensaverSources = [
  'motion',
  'face',
  'proximity',
  'person',
  'power',
  'touch',
];

/// What the switch this setting used to be stood for when on: every
/// detection and every wake the app did not start. Touch was never part of
/// it, so an upgrade keeps touch opening the dashboard.
const wakeToScreensaverSwitchedOn = [
  'motion',
  'face',
  'proximity',
  'person',
  'power',
];

/// The picked sources, unknown ones and a malformed value dropped.
Set<String> decodeWakeToScreensaver(String value) {
  try {
    final decoded = json.decode(value);
    if (decoded is List) {
      return decoded
          .whereType<String>()
          .where(wakeToScreensaverSources.contains)
          .toSet();
    }
  } catch (_) {}
  return {};
}

/// [sources] as stored: known ones only, in [wakeToScreensaverSources]
/// order.
String encodeWakeToScreensaver(Iterable<String> sources) => jsonEncode([
  for (final source in wakeToScreensaverSources)
    if (sources.contains(source)) source,
]);

/// The switch this setting used to be, as the list it stands for. Imports,
/// fleet pushes and API calls from older versions still send a bool.
String wakeToScreensaverFromSwitch(bool on) =>
    encodeWakeToScreensaver(on ? wakeToScreensaverSwitchedOn : const []);

String? _validateWakeToScreensaver(Object? value) {
  try {
    final decoded = json.decode(value as String);
    if (decoded is List &&
        decoded.every(
          (source) =>
              source is String && wakeToScreensaverSources.contains(source),
        )) {
      return null;
    }
  } catch (_) {}
  return 'Choose from ${wakeToScreensaverSources.join(', ')}.';
}

Object _normalizeWakeToScreensaver(Object value) => value is String
    ? encodeWakeToScreensaver(decodeWakeToScreensaver(value))
    : value;

/// The brightness to restore when the screensaver ends, persisted so a
/// process death mid-screensaver cannot turn the dim level into the new
/// normal. -1 means no restore pending.
const screensaverSavedBrightness = SettingDef<num>(
  key: 'screensaver.saved_brightness',
  type: SettingType.number,
  defaultValue: -1,
  title: 'Saved screensaver brightness',
  description: 'Internal restore point for the screensaver brightness.',
  category: 'Screensaver',
  hidden: true,
  perDevice: true,
);

// Motion detection exists only to wake the screensaver for now, so this one
// switch is its whole on/off — no separate "motion detection" toggle. Off by
// ── At a Glance (every mode but the camera grid) ──
// A row of entity states on the screensaver, for the things people check in
// passing: is the garage still open, is the door locked (issue #37). Every
// mode carries it except the camera grid, where a status row would sit over
// a live feed, the same line the corner widgets draw. The default card
// style brings its own backdrop, which is what lets the row ride the photo
// modes at all: bare text over a bright photo is unreadable.
const screensaverGlanceEnabled = SettingDef<bool>(
  key: 'screensaver.glance_enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'At a glance',
  description: 'Show a row of Home Assistant entity states on the screensaver.',
  category: 'Screensaver',
  section: 'At a Glance',
  subpage: 'At a Glance',
);

// The chosen entities as a JSON list of {entity_id, name} plus optional
// custom_name and attribute. Hand-built pickers
// on the device and in the remote admin write it; the generic settings
// renderer skips it (a raw JSON field is not something to type).
const screensaverGlanceEntities = SettingDef<String>(
  key: 'screensaver.glance_entities',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Entities',
  description:
      'Up to four entities to show, each with an optional custom '
      'name.',
  category: 'Screensaver',
  // Its own group under the switches, a list the way Views to rotate is.
  section: 'Entities',
  subpage: 'At a Glance',
  dependsOn: 'screensaver.glance_enabled',
);

// The Appearance group: how the row draws, as opposed to what it shows.
// Its rows sit at the end of the At a Glance subpage under their own
// heading, the User Interface / Haptics precedent.
//
// One knob for the whole row, the Widget scaling precedent: the chips all
// sit on the same panel, so they want the same correction. Applied inside
// GlanceRow, on top of each surface's own computed scale, so the clock,
// black, photo and Now Playing placements all follow it alike.
const screensaverGlanceScale = SettingDef<num>(
  key: 'screensaver.glance_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Row scaling',
  description: 'Scale the row to better fit your screen size.',
  category: 'Screensaver',
  section: 'Appearance',
  subpage: 'At a Glance',
  min: 50,
  max: 150,
  step: 5,
  unit: '%',
  dependsOn: 'screensaver.glance_enabled',
);

// Icon and value only. On a small panel read from across the room the
// name is the line that costs the most and says the least: an icon
// already names a temperature or a humidity. Without the name the value
// grows into the room the name took, so the reading gets bigger, not the
// chip smaller. The custom names are kept, only not drawn.
const screensaverGlanceFont = SettingDef<String>(
  key: 'screensaver.glance_font',
  type: SettingType.select,
  defaultValue: 'rubik',
  title: 'Font family',
  description: 'The typeface the row is drawn in.',
  category: 'Screensaver',
  section: 'Appearance',
  subpage: 'At a Glance',
  dependsOn: 'screensaver.glance_enabled',
  options: fontFamilyOptions,
  optionLabels: fontFamilyLabels,
);

const screensaverGlanceFontWeight = SettingDef<String>(
  key: 'screensaver.glance_font_weight',
  type: SettingType.select,
  defaultValue: 'default',
  title: 'Font weight',
  description:
      "How heavy the row's text is drawn. Default is each line's own "
      'weight: regular names, semibold values.',
  category: 'Screensaver',
  section: 'Appearance',
  subpage: 'At a Glance',
  dependsOn: 'screensaver.glance_enabled',
  options: fontWeightOptions,
  optionLabels: fontWeightLabels,
);

const screensaverGlanceHideNames = SettingDef<bool>(
  key: 'screensaver.glance_hide_names',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Hide names',
  description: 'Show only the icon and the value, with the value drawn larger.',
  category: 'Screensaver',
  section: 'Appearance',
  subpage: 'At a Glance',
  dependsOn: 'screensaver.glance_enabled',
);

// The chip circles follow the entity's state color by default (a lit light
// glows amber); this keeps them in the neutral grey for a quieter row.
const screensaverGlanceBwIcons = SettingDef<bool>(
  key: 'screensaver.glance_bw_icons',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Monochromatic icons',
  description:
      'Keep every icon in the neutral grey instead of its state '
      'color.',
  category: 'Screensaver',
  section: 'Appearance',
  subpage: 'At a Glance',
  dependsOn: 'screensaver.glance_enabled',
);

// The original floating-text look, kept for the people who chose the row
// when it was the only look. The cards became the default when the row
// started riding the photo modes, whose imagery no single text color can
// stay readable over.
const screensaverGlanceTextOnly = SettingDef<bool>(
  key: 'screensaver.glance_text_only',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Floating text style',
  description: 'Show the entities as floating text instead of chips.',
  category: 'Screensaver',
  section: 'Appearance',
  subpage: 'At a Glance',
  dependsOn: 'screensaver.glance_enabled',
);

// Opt-in (issue #209): the full-screen Now Playing view was designed as
// art alone, so the row only joins it for people who ask. It stays out of
// the lyrics layouts, which already spend every free pixel on the words.
const screensaverGlanceNowPlaying = SettingDef<bool>(
  key: 'screensaver.glance_now_playing',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show on Now Playing',
  description:
      'Show the row on the full-screen Now Playing view. It stays hidden '
      'while lyrics are showing.',
  category: 'Screensaver',
  section: 'At a Glance',
  subpage: 'At a Glance',
  dependsOn: 'screensaver.glance_enabled',
);

/// The most entities the row will hold: past four the labels stop being
/// readable across a room, which is the whole point of the row.
const screensaverGlanceMax = 4;

// A tap on a chip that has a tap action runs it, and the screensaver stays
// up. This adds a buzz to that tap, at the strength the dashboard's
// Haptics use. On by default: the tap runs something in the room, and the
// buzz says it landed without anyone looking at the chip. A device
// without a vibration motor ignores it.
const screensaverGlanceHaptics = SettingDef<bool>(
  key: 'screensaver.glance_haptics',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Haptic feedback',
  description:
      'Vibrate when you tap an entity that has a tap action. Requires a '
      'vibration motor.',
  category: 'Screensaver',
  section: 'At a Glance',
  subpage: 'At a Glance',
  dependsOn: 'screensaver.glance_enabled',
);

// The audible twin of Haptic feedback, for the devices without a
// vibration motor: a short wooden tock when a tap runs an action. It plays
// on the media stream, the volume slider being a share of the media
// volume.
const screensaverGlanceTapSound = SettingDef<bool>(
  key: 'screensaver.glance_tap_sound',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Play tap sounds',
  description:
      'Play a short sound when you tap an entity that has a tap action.',
  category: 'Screensaver',
  section: 'At a Glance',
  subpage: 'At a Glance',
  dependsOn: 'screensaver.glance_enabled',
);

const screensaverGlanceTapSoundVolume = SettingDef<num>(
  key: 'screensaver.glance_tap_sound_volume',
  type: SettingType.number,
  defaultValue: 50,
  min: 5,
  max: 100,
  step: 5,
  unit: '%',
  title: 'Tap sound volume',
  description: 'How loud the tap sound plays, as a share of the media volume.',
  category: 'Screensaver',
  section: 'At a Glance',
  subpage: 'At a Glance',
  dependsOn: 'screensaver.glance_tap_sound',
);

// default because turning it on asks for the camera. When on, the camera runs
// only while the screensaver is showing.
const screensaverDismissOnMotion = SettingDef<bool>(
  key: 'screensaver.dismiss_on_motion',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Dismiss on motion',
  description:
      'Watch the camera while the screensaver is up and wake the screen '
      'when someone approaches. The camera runs only during the '
      'screensaver.',
  category: 'Screensaver',
  section: 'Motion Detection',
  subpage: 'Motion Detection',
);

const screensaverDismissOnMotionScreenOffOnly = SettingDef<bool>(
  key: 'screensaver.dismiss_on_motion_screen_off_only',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Only when screen is off',
  description:
      'Keep the screensaver visible when motion is detected while the screen '
      'is on. Once the screen turns off, detection wakes the dashboard. '
      'Touch still dismisses the screensaver.',
  category: 'Screensaver',
  section: 'Motion Detection',
  subpage: 'Motion Detection',
  dependsOn: 'screensaver.dismiss_on_motion',
);

// Opt-in because it is the expensive direction (discussion #126): unlike
// dismiss_on_motion, the camera must run the whole time the screensaver is
// NOT showing, which is most of the day. An extension of Dismiss on
// motion, not a sibling: it only shows (and only acts) with that switch
// on, so motion detection has exactly one master toggle.
const screensaverPostponeOnMotion = SettingDef<bool>(
  key: 'screensaver.postpone_on_motion',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Postpone screensaver on motion',
  description:
      'Delay activating the screensaver when motion is detected. '
      'WARNING: Keeps the camera running permanently.',
  category: 'Screensaver',
  section: 'Motion Detection',
  subpage: 'Motion Detection',
  dependsOn: 'screensaver.dismiss_on_motion',
);

// Legacy: superseded by [cameraDevice] when the Camera category arrived —
// one camera choice for every camera feature, picked there. Kept hidden so
// old exports still import and the one-time migration can read the choice.
const motionCamera = SettingDef<String>(
  key: 'motion.camera',
  type: SettingType.select,
  defaultValue: 'front',
  title: 'Motion camera',
  description: 'Which camera watches for motion.',
  category: 'Screensaver',
  section: 'Motion Detection',
  subpage: 'Motion Detection',
  options: ['front', 'back'],
  optionLabels: {'front': 'Front', 'back': 'Back'},
  hidden: true,
  perDevice: true,
);

// ── Screensaver: External Motion Sensor ───────────────────────────────
// Motion can come from a Home Assistant occupancy, motion or presence
// sensor instead of the camera (issue #973): a tablet whose camera does
// not work, or a room with a sensor already in it. With the switch on,
// the entity drives Dismiss on motion and Postpone on motion in the
// camera's place, and the camera no longer runs for them. The Motion
// sensor entity, faces and hands stay on the camera. Not gated on the
// Camera switch, since replacing the camera is the point.
const motionUseEntity = SettingDef<bool>(
  key: 'motion.use_entity',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Use Home Assistant entity',
  description:
      'Detect motion with a Home Assistant sensor instead of the camera.',
  category: 'Screensaver',
  section: 'External Motion Sensor',
  subpage: 'Motion Detection',
);

// Picked with the entity search on both UIs, never typed.
const motionEntity = SettingDef<String>(
  key: 'motion.entity',
  type: SettingType.string,
  defaultValue: '',
  title: 'Motion sensor entity',
  description:
      'The Home Assistant occupancy, motion or presence sensor to follow.',
  category: 'Screensaver',
  section: 'External Motion Sensor',
  subpage: 'Motion Detection',
  dependsOn: 'motion.use_entity',
);

// ── Screensaver: Face Detection ────────────────────────────────────────
// Fully Kiosk's "face detection" (issue #304): wake only when someone is
// looking at the kiosk, so a room full of movement leaves the screensaver
// up. Detection, not recognition: nothing is identified or stored. The
// detector rides the motion camera session (same camera, frame rate and
// startup delay, all tuned in the Camera settings) and runs only during
// the screensaver, like Dismiss on motion. Dismiss on motion takes
// precedence: with both on, the motion switch owns the wake-up and the
// face leg stays idle, which both settings UIs say under this switch. The
// schedule's per-entry override exists so a daytime entry can wake on
// faces while a night entry falls back to motion: faces need light,
// motion does not.
const screensaverDismissOnFace = SettingDef<bool>(
  key: 'screensaver.dismiss_on_face',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Dismiss on face',
  description:
      'Wake the screen when someone looks at the kiosk, not on movement '
      'alone. The camera runs only during the screensaver. WARNING: Needs '
      'a lit face; in the dark, schedule motion detection instead.',
  category: 'Screensaver',
  section: 'Face Detection',
  subpage: 'Face Detection',
);

const screensaverDismissOnFaceScreenOffOnly = SettingDef<bool>(
  key: 'screensaver.dismiss_on_face_screen_off_only',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Only when screen is off',
  description:
      'Keep the screensaver visible when a face is detected while the screen '
      'is on. Once the screen turns off, detection wakes the dashboard. '
      'Touch still dismisses the screensaver.',
  category: 'Screensaver',
  section: 'Face Detection',
  subpage: 'Face Detection',
  dependsOn: 'screensaver.dismiss_on_face',
);

// The face counterpart of Postpone screensaver on motion, with the same
// rules: an extension of Dismiss on face (hidden and inert without it),
// the camera runs the whole time the screensaver is NOT showing, and the
// face detector runs on top of it. The detector is gated on the motion
// grid natively (an empty room costs no inference), which is what makes
// this affordable at all on the low-powered devices most kiosks are.
const screensaverPostponeOnFace = SettingDef<bool>(
  key: 'screensaver.postpone_on_face',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Postpone screensaver on face',
  description:
      'Delay activating the screensaver while someone is looking at the '
      'kiosk. WARNING: Keeps the camera running permanently, with face '
      'detection and its CPU cost on top.',
  category: 'Screensaver',
  section: 'Face Detection',
  subpage: 'Face Detection',
  dependsOn: 'screensaver.dismiss_on_face',
);

// Mapped to a minimum face size by faceMinWidthFor (native_motion.dart):
// a face fills more of the frame the closer it is, so the slider is
// really a maximum distance.
const faceSensitivity = SettingDef<num>(
  key: 'face.sensitivity',
  type: SettingType.number,
  defaultValue: 50,
  title: 'Face sensitivity',
  description:
      'Higher wakes on smaller, more distant faces. 1 needs a face close '
      'to the screen; 100 reacts to any face the camera can make out.',
  category: 'Screensaver',
  section: 'Face Detection',
  subpage: 'Face Detection',
  dependsOn: 'screensaver.dismiss_on_face',
  min: 1,
  max: 100,
  step: 1,
);

// ── Screensaver: Face Detection: Camera Preview ────────────────────────
// A glimpse of what the camera saw (discussion #371): when a face
// dismisses the screensaver, a small circular live preview sits in a
// corner of the dashboard for a few seconds and goes away on its own. It
// shows the frames the detector itself is looking at, so someone tuning
// Face sensitivity, the camera pick or the placement of the device can see
// what the kiosk sees, and a person who did not expect the screen to wake
// can see why it did. Only on a dismissal: a face that postpones the next
// screensaver is a face every second or so, and a preview on each would
// never leave. The frames are drawn and dropped; nothing is stored or
// sent anywhere. The three knobs under the switch are hidden and inert
// without it.
const facePreview = SettingDef<bool>(
  key: 'face.preview',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show camera preview',
  description:
      'Show a small round live view of the camera in a corner of the screen '
      'for a few seconds when a face wakes the kiosk.',
  category: 'Screensaver',
  section: 'Camera Preview',
  subpage: 'Face Detection',
  dependsOn: 'screensaver.dismiss_on_face',
);

/// Ground Control Vision Match > Detect faces: whose face dismisses or
/// postpones the screensaver, anyone or allowed users on this kiosk.
const screensaverFaceWho = SettingDef<String>(
  key: 'screensaver.face_who',
  type: SettingType.select,
  defaultValue: 'anyone',
  title: 'Detect faces',
  description:
      'Choose whether any face or only recognized users allowed on this kiosk '
      'can dismiss or postpone the screensaver.',
  category: 'Screensaver',
  section: 'Ground Control Vision Match',
  subpage: 'Face Detection',
  options: ['anyone', 'allowed'],
  optionLabels: {
    'anyone': 'Anyone',
    'allowed': 'Allowed users on this kiosk',
  },
  normalizer: normalizeAllowedUsersOption,
  dependsOn: 'screensaver.dismiss_on_face',
  alsoDependsOn: 'vision_match.face_recognition',
  groundControl: 'vision',
);

/// On Allowed users on this kiosk, nothing at the kiosk but an allowed user's
/// face dismisses the screensaver: touch, keys, motion, the other sensors and
/// gestures from anyone else are ignored and the screensaver takes no touches.
/// Kiosk Satellite's own features and Home Assistant still dismiss it. It
/// stays locked while Face Recognition can't run.
const screensaverFaceLock = SettingDef<bool>(
  key: 'screensaver.face_lock',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Only allowed users dismiss it',
  description:
      'Touch, buttons, motion, sensors and gestures from anyone else no '
      'longer dismiss the screensaver. Kiosk Satellite and Home Assistant '
      'still can.',
  category: 'Screensaver',
  section: 'Ground Control Vision Match',
  subpage: 'Face Detection',
  dependsOn: 'screensaver.face_who',
  dependsOnValue: 'allowed',
  groundControl: 'vision',
);

/// Ground Control Vision Match > Look for faces in the dark: a face look a
/// second goes to Ground Control while the camera's frame is dark, with
/// nothing moving. The motion gate needs a change a person standing in a
/// dark room does not make, so the kiosk did not look at someone waiting in
/// front of it until they moved. Off by default: a kiosk in a dark room
/// then sends looks all night.
const screensaverFaceDarkLooks = SettingDef<bool>(
  key: 'screensaver.face_dark_looks',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Look for faces in the dark',
  description:
      'Check for faces every second while the room is dark, even when '
      'nothing moves.',
  category: 'Screensaver',
  section: 'Ground Control Vision Match',
  subpage: 'Face Detection',
  alsoDependsOn: 'vision_match.face_detection',
  groundControl: 'vision',
);

/// Ground Control Vision Match > Face light: a light for a face that is too
/// dark to recognize (FaceLight). Ground Control asks for it when a face
/// looking at the kiosk is close, dark and partly matches someone enrolled
/// but still has no name. A touch on a screensaver only chosen people
/// dismiss turns it on in a dark room too. Off by default and per device,
/// with its brightness and its fade: a light that comes on by itself is
/// chosen room by room, and what is gentle on one panel is not on another.
const screensaverFaceLight = SettingDef<bool>(
  key: 'screensaver.face_light',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Face light',
  description:
      'Turn on a light when a face looking at the kiosk is too dark to '
      'recognize.',
  category: 'Screensaver',
  section: 'Ground Control Vision Match',
  subpage: 'Face Detection',
  alsoDependsOn: 'vision_match.face_recognition',
  perDevice: true,
  groundControl: 'vision',
);

/// The light the face light turns on: a soft white view over the
/// screensaver or the camera flash. Hidden where the device has no flash
/// (deviceHiddenKeys, filled at boot by FaceLight), which leaves the screen
/// light. Per device: it is a pick of this kiosk's hardware and of where
/// its flash points.
const screensaverFaceLightSource = SettingDef<String>(
  key: 'screensaver.face_light_source',
  type: SettingType.select,
  defaultValue: 'screen',
  title: 'Light',
  description:
      'The screen light shows over the screensaver. The flashlight is the '
      'camera flash.',
  category: 'Screensaver',
  section: 'Ground Control Vision Match',
  subpage: 'Face Detection',
  options: ['screen', 'flashlight'],
  optionLabels: {'screen': 'Screen light', 'flashlight': 'Flashlight'},
  perDevice: true,
  dependsOn: 'screensaver.face_light',
  groundControl: 'vision',
);

/// The panel brightness the screen light stops at. Low by default: it comes
/// on in a dark room, where a little light is a lot.
const screensaverFaceLightBrightness = SettingDef<num>(
  key: 'screensaver.face_light_brightness',
  type: SettingType.number,
  defaultValue: 0.25,
  title: 'Screen light brightness',
  description: 'The brightest the screen light gets.',
  category: 'Screensaver',
  section: 'Ground Control Vision Match',
  subpage: 'Face Detection',
  min: 0.05,
  max: 1,
  step: 0.01,
  unit: '%',
  dependsOn: 'screensaver.face_light_source',
  dependsOnValue: 'screen',
  alsoDependsOn: 'screensaver.face_light',
  perDevice: true,
  groundControl: 'vision',
);

/// How long the screen light takes to fade in, so it never comes on as a
/// flash.
const screensaverFaceLightFade = SettingDef<num>(
  key: 'screensaver.face_light_fade',
  type: SettingType.number,
  defaultValue: 3,
  title: 'Screen light fade-in',
  description: 'How long the screen light takes to reach its brightness.',
  category: 'Screensaver',
  section: 'Ground Control Vision Match',
  subpage: 'Face Detection',
  min: 0,
  max: 10,
  step: 0.5,
  unit: 's',
  dependsOn: 'screensaver.face_light_source',
  dependsOnValue: 'screen',
  alsoDependsOn: 'screensaver.face_light',
  perDevice: true,
  groundControl: 'vision',
);

const facePreviewSeconds = SettingDef<num>(
  key: 'face.preview_seconds',
  type: SettingType.number,
  defaultValue: 5,
  title: 'Preview duration',
  description: 'How long the preview stays on screen.',
  category: 'Screensaver',
  section: 'Camera Preview',
  subpage: 'Face Detection',
  dependsOn: 'face.preview',
  min: 3,
  max: 10,
  step: 1,
  unit: 's',
);

// Widget scaling's percentage of the base size rather than a
// bare factor, so the slider reads the same as the screensaver's other
// size knob on both surfaces.
const facePreviewScale = SettingDef<num>(
  key: 'face.preview_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Preview scaling',
  description: 'Scale the preview to better fit your screen size.',
  category: 'Screensaver',
  section: 'Camera Preview',
  subpage: 'Face Detection',
  dependsOn: 'face.preview',
  min: 50,
  max: 150,
  step: 10,
  unit: '%',
);

const facePreviewPosition = SettingDef<String>(
  key: 'face.preview_position',
  type: SettingType.select,
  defaultValue: 'top_right',
  title: 'Preview position',
  description: 'Which corner the preview sits in.',
  category: 'Screensaver',
  section: 'Camera Preview',
  subpage: 'Face Detection',
  dependsOn: 'face.preview',
  options: cornerOptions,
  optionLabels: cornerLabels,
);

// ── Screensaver: Proximity Detection ───────────────────────────────────
// Motion Detection's shape on the device's proximity sensor instead of
// the camera: dismiss while the screensaver shows, postpone between
// screensavers. No camera, no permission and next to no CPU, but only as
// good as the sensor. Kiosk-class tablets mostly have none, and modern
// phones tend to expose a virtual "palm" sensor that only reacts to a
// hand on the screen during a call and never to someone walking up.
// The switch is disabled where there is no sensor, and where there is
// one, a row under it names the sensor so a person can tell which kind
// they have (ProximityManager answers both).

const screensaverDismissOnProximity = SettingDef<bool>(
  key: 'screensaver.dismiss_on_proximity',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Dismiss on proximity',
  description:
      'Watch the proximity sensor while the screensaver is up and wake the '
      'screen when something comes close to the device. A device with only '
      'sensors made for calls ("palm", "touch") will not work.',
  category: 'Screensaver',
  section: 'Proximity Detection',
  subpage: 'Proximity Detection',
);

const screensaverDismissOnProximityScreenOffOnly = SettingDef<bool>(
  key: 'screensaver.dismiss_on_proximity_screen_off_only',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Only when screen is off',
  description:
      'Keep the screensaver visible when something approaches while the '
      'screen is on. Once the screen turns off, detection wakes the dashboard. '
      'Touch still dismisses the screensaver.',
  category: 'Screensaver',
  section: 'Proximity Detection',
  subpage: 'Proximity Detection',
  dependsOn: 'screensaver.dismiss_on_proximity',
);

// An extension of Dismiss on proximity, like Postpone on motion is of
// Dismiss on motion: shown and acting only with that switch on, so
// proximity detection has exactly one master toggle. Cheap where the
// camera leg is not: the sensor runs between screensavers at no
// noticeable cost.
const screensaverPostponeOnProximity = SettingDef<bool>(
  key: 'screensaver.postpone_on_proximity',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Postpone screensaver on proximity',
  description:
      'Delay activating the screensaver while something is close to the '
      'sensor.',
  category: 'Screensaver',
  section: 'Proximity Detection',
  subpage: 'Proximity Detection',
  dependsOn: 'screensaver.dismiss_on_proximity',
);

// ── Screensaver: Person Detection ───────────────────────────────────────
// Motion Detection's shape on a person sensor the device itself runs:
// today the Meta Portal's, whose Smart Camera people tracker runs all the
// time on a virtual camera feed that never lights the camera LED and logs
// a heartbeat every 30 seconds while someone is in view (discussion
// #353). Bodies at any angle, not faces: someone reading at the kiosk
// with their back to it counts. No camera session of the app's, no face
// model, next to no CPU. The page exists only where the person sensor
// manager finds such a sensor (deviceHiddenKeys, filled at boot) and, on
// the Portal, needs the READ_LOGS grant, which only adb can give.
const screensaverDismissOnPerson = SettingDef<bool>(
  key: 'screensaver.dismiss_on_person',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Dismiss on person',
  description:
      "Read the device's person sensor while the screensaver is up and "
      'wake the screen when someone is in front of it. Needs the Log '
      'access grant below.',
  category: 'Screensaver',
  section: 'Person Detection',
  subpage: 'Person Detection',
);

const screensaverDismissOnPersonScreenOffOnly = SettingDef<bool>(
  key: 'screensaver.dismiss_on_person_screen_off_only',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Only when screen is off',
  description:
      'Keep the screensaver visible when someone arrives while the screen '
      'is on. Once the screen turns off, detection wakes the dashboard. '
      'Touch still dismisses the screensaver.',
  category: 'Screensaver',
  section: 'Person Detection',
  subpage: 'Person Detection',
  dependsOn: 'screensaver.dismiss_on_person',
);

// An extension of Dismiss on person, like Postpone on motion is of
// Dismiss on motion: shown and acting only with that switch on. The
// sensor reports every few seconds while someone stays, so the postpone
// leg holds the idle clock continuously.
const screensaverPostponeOnPerson = SettingDef<bool>(
  key: 'screensaver.postpone_on_person',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Postpone screensaver on person',
  description:
      'Delay activating the screensaver while someone is in front of the '
      'device.',
  category: 'Screensaver',
  section: 'Person Detection',
  subpage: 'Person Detection',
  dependsOn: 'screensaver.dismiss_on_person',
);

// ── Camera ─────────────────────────────────────────────────────────────
// The device's own camera as a Home Assistant feature (discussion #72):
// snapshots published to Home Assistant, and the sensor the screensaver's motion
// detection watches. One master switch so a kiosk that does not need the
// camera never spends a cycle (or a degree) on it; livestreaming will build
// on this same section.

const cameraEnabled = SettingDef<bool>(
  key: 'camera.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable camera',
  description:
      'Camera use adds CPU load and heat, which can shorten the battery '
      'and device lifespan.',
  category: 'Camera',
);

const cameraDevice = SettingDef<String>(
  key: 'camera.device',
  type: SettingType.select,
  defaultValue: 'front',
  title: 'Camera',
  description: 'Which camera to use.',
  category: 'Camera',
  // Only the cameras the device has are offered (SettingsManager.optionsFor).
  options: ['front', 'back', 'external'],
  optionLabels: {'front': 'Front', 'back': 'Back', 'external': 'External'},
  dependsOn: 'camera.enabled',
  perDevice: true,
);

final RegExp _cameraDevicePattern = RegExp(
  r'^(front|back|external)(:[A-Za-z0-9._-]+)?$',
);

bool isCameraDeviceOption(String value) => _cameraDevicePattern.hasMatch(value);

String cameraBaseFacing(String value) {
  final colon = value.indexOf(':');
  final base = colon >= 0 ? value.substring(0, colon) : value;
  return switch (base) {
    'back' || 'external' || 'front' => base,
    _ => 'front',
  };
}

/// Whether the barcode scanner lights the code with a white screen around
/// a smaller preview, for a front camera with little light on the code
/// (issue #1148). Hidden: set from the button in the scanner, which
/// remembers it for the next scan, the setup token scan and plugin scans
/// alike. Per device, because it depends on where the kiosk hangs.
const cameraScanScreenLight = SettingDef<bool>(
  key: 'camera.scan_screen_light',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Screen light for scans',
  description: 'Internal: whether the barcode scanner lights the code.',
  category: 'Camera',
  hidden: true,
  perDevice: true,
);

/// Extra clockwise turn on top of the orientation the camera reports
/// (issue #1616). Some vendor HALs report one fixed orientation for every
/// USB webcam, so the frames arrive sideways and cannot be fixed on the
/// device. Applied natively to every frame reader: face and hand
/// detection, Vision Match, the camera preview, plugins, snapshots and the
/// RTSP and intercom video. Per device, since it depends on how the camera
/// is mounted.
const cameraRotation = SettingDef<String>(
  key: 'camera.rotation',
  type: SettingType.select,
  defaultValue: '0',
  title: 'Camera rotation',
  description: 'Turn the camera image if it shows sideways or upside down.',
  category: 'Camera',
  options: ['0', '90', '180', '270'],
  optionLabels: {
    '0': 'Automatic',
    '90': '90° clockwise',
    '180': '180°',
    '270': '90° counterclockwise',
  },
  dependsOn: 'camera.enabled',
  perDevice: true,
);

/// The [cameraRotation] value in degrees, 0 for anything unknown.
int cameraRotationDegrees(String value) => switch (value) {
  '90' => 90,
  '180' => 180,
  '270' => 270,
  _ => 0,
};

// The tiers are the standard 4:3 ladder (640x480, 960x720, 1440x1080)
// that Android cameras virtually always offer, so the "p" labels match
// what actually comes out; CameraX still lands on the nearest size on
// hardware missing a rung. 480p by default, the lightest tier: ~30 KB a
// frame, and motion detection is unaffected either way (it has its own
// fixed low-resolution analysis stream).
const cameraSnapshotResolution = SettingDef<String>(
  key: 'camera.snapshot_resolution',
  type: SettingType.select,
  defaultValue: '480',
  title: 'Snapshot resolution',
  description: 'Higher looks sharper but costs more CPU and bandwidth.',
  category: 'Camera',
  options: ['480', '720', '1080'],
  optionLabels: {'480': '480p', '720': '720p', '1080': '1080p'},
  dependsOn: 'camera.enabled',
);

const cameraDisableDetectionSnapshots = SettingDef<bool>(
  key: 'camera.disable_detection_snapshots',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Disable snapshots on detection',
  description:
      'Prevent automatic snapshots triggered by detection. Motion, face, '
      'presence and gesture detection keep working. Manual requests and '
      'Continuous snapshots can still capture images.',
  category: 'Camera',
  dependsOn: 'camera.enabled',
);

const cameraSnapshots = SettingDef<bool>(
  key: 'camera.snapshots',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Continuous snapshots',
  description:
      'Publish a fresh camera snapshot to Home Assistant at a fixed '
      'interval.',
  category: 'Camera',
  dependsOn: 'camera.enabled',
);

const cameraSnapshotInterval = SettingDef<num>(
  key: 'camera.snapshot_interval',
  type: SettingType.number,
  defaultValue: 60,
  title: 'Snapshot interval',
  description: 'Seconds between snapshots.',
  category: 'Camera',
  dependsOn: 'camera.snapshots',
  min: 5,
  max: 300,
  step: 5,
  unit: 's',
);

// Camera: Motion Sensor
// Motion detection's home: the standalone sensor and the shared tuning.
// The sensor is motion exposed as its own HA binary sensor, independent
// of the screensaver's motion features. Users asked for the sensor without
// the screensaver strings attached, and its natural use (motion turns the
// panel on) needs the camera watching while the screen is dark, which no
// screensaver leg does. A third leg in MotionManager, deliberately NOT
// gated on the dismiss switch. The tuning rows (frame rate, sensitivity)
// moved here from the Screensaver section when the sensor arrived: they
// tune every motion leg, so they belong with the camera, not with one
// consumer of it.

const motionSensor = SettingDef<bool>(
  key: 'motion.sensor',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Motion sensor',
  description:
      'Expose motion as a Home Assistant sensor. WARNING: Keeps the '
      'camera running permanently, even with the screen off.',
  category: 'Camera',
  section: 'Motion Sensor',
  subpage: 'Motion Sensor',
  dependsOn: 'camera.enabled',
);

// The sensor clears itself after this many seconds: the app only ever
// reports motion, never its absence.
const motionSensorOffDelay = SettingDef<num>(
  key: 'motion.sensor_off_delay',
  type: SettingType.number,
  defaultValue: 5,
  title: 'Clear after',
  description: 'Seconds without motion before the sensor reads clear.',
  category: 'Camera',
  section: 'Motion Sensor',
  subpage: 'Motion Sensor',
  dependsOn: 'motion.sensor',
  min: 1,
  max: 300,
  step: 1,
  unit: 's',
);

const motionFps = SettingDef<num>(
  key: 'motion.fps',
  type: SettingType.number,
  defaultValue: 2,
  title: 'Motion frame rate',
  description:
      'Frames per second the camera checks for motion. Lower is lighter '
      'on the CPU; 2 is plenty to notice someone approaching.',
  category: 'Camera',
  section: 'Motion Sensor',
  subpage: 'Motion Sensor',
  dependsOn: 'camera.enabled',
);

/// Seconds of blindness after the camera stream starts, on top of the
/// analyzer's own auto-exposure warm-up (see CameraMotion.kt). For hardware
/// whose camera physically moves as it opens: a pop-up module rising on its
/// motor sweeps the lens through the scene, which is a real, both-signed
/// change no lighting veto can reject, so it reads as a body and dismisses
/// the screensaver that just started the camera (discussion #159). Anchored
/// to the stream start rather than the screensaver's, so every path that
/// binds the camera is covered: schedule boundaries, screen on/off and
/// tuning changes all deploy the same lens.
const motionStartDelay = SettingDef<num>(
  key: 'motion.start_delay',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Startup delay',
  description:
      'Ignore motion for this long after the camera starts, for devices '
      'whose camera physically moves as it opens.',
  category: 'Camera',
  section: 'Motion Sensor',
  subpage: 'Motion Sensor',
  dependsOn: 'camera.enabled',
  min: 0,
  max: 15,
  step: 1,
  unit: 's',
);

const motionSensitivity = SettingDef<num>(
  key: 'motion.sensitivity',
  type: SettingType.number,
  defaultValue: 70,
  title: 'Motion sensitivity',
  description:
      'Higher trips on smaller movements. 1 needs a large change across '
      'the frame; 100 reacts to the slightest motion.',
  category: 'Camera',
  section: 'Motion Sensor',
  subpage: 'Motion Sensor',
  dependsOn: 'camera.enabled',
  min: 1,
  max: 100,
  step: 1,
);

// Camera: Person Sensor
// The device's own person sensor (today the Meta Portal's, see Person
// Detection under Screensaver) exposed as a Home Assistant occupancy
// sensor on its own, with no screensaver behavior attached (issue #734).
// It needs no camera session of the app's, so it does not gate on the
// Camera switch. Hidden where the device has no such sensor
// (deviceHiddenKeys, filled at boot by the person sensor manager).
const personSensorEnabled = SettingDef<bool>(
  key: 'person.sensor',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable person sensor',
  description:
      "Expose the device's person sensor to Home Assistant as an occupancy "
      'sensor. Needs the Log access grant below.',
  category: 'Camera',
  section: 'Person Sensor',
  subpage: 'Person Sensor',
);

const cameraRtspEnabled = SettingDef<bool>(
  key: 'camera.rtsp.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable camera streaming',
  description:
      'Share H.264 video with RTSP or ONVIF clients. Video encoding runs only while a viewer is connected. Hardware encoding is preferred with software fallback when needed. Uses the camera selected in Camera settings.',
  category: 'Camera',
  section: 'RTSP & ONVIF Streaming',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.enabled',
);

const cameraStreamingProtocol = SettingDef<String>(
  key: 'camera.rtsp.protocol',
  type: SettingType.select,
  defaultValue: 'rtsp',
  title: 'Streaming protocol',
  description:
      'ONVIF lets compatible clients discover the camera and connect to its stream.',
  category: 'Camera',
  section: 'RTSP & ONVIF Streaming',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.enabled',
  options: ['rtsp', 'onvif'],
  optionLabels: {'rtsp': 'RTSP', 'onvif': 'ONVIF'},
);

const cameraRtspTls = SettingDef<bool>(
  key: 'camera.rtsp.tls',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Encrypt stream',
  description:
      'Use TLS to encrypt video and audio. Requires a compatible viewer.',
  category: 'Camera',
  section: 'TLS',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.enabled',
  perDevice: true,
);

const cameraRtspPort = SettingDef<num>(
  key: 'camera.rtsp.port',
  type: SettingType.number,
  defaultValue: 8554,
  title: 'Port',
  description: 'RTSP server port.',
  category: 'Camera',
  section: 'RTSP & ONVIF Streaming',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.protocol',
  dependsOnValue: 'rtsp',
  validator: validateRtspPort,
);

const cameraOnvifPort = SettingDef<num>(
  key: 'camera.onvif.port',
  type: SettingType.number,
  defaultValue: 8080,
  title: 'Port',
  description: 'ONVIF server port.',
  category: 'Camera',
  section: 'RTSP & ONVIF Streaming',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.protocol',
  dependsOnValue: 'onvif',
  validator: validateRtspPort,
);

const cameraRtspResolution = SettingDef<String>(
  key: 'camera.rtsp.resolution',
  type: SettingType.select,
  defaultValue: '640x480',
  title: 'Resolution',
  description:
      'Supported streaming sizes for the selected camera and encoder. Video follows the device orientation.',
  category: 'Camera',
  section: 'RTSP & ONVIF Streaming',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.enabled',
  options: [],
  optionLabels: {},
  perDevice: true,
);

const cameraRtspAnalysis = SettingDef<bool>(
  key: 'camera.rtsp.analysis',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Motion analysis while streaming',
  description:
      'Keep motion detection, face detection and hand gestures available while viewers are connected. Turning this off can allow higher resolutions. Snapshots then use video frames at the streaming resolution.',
  category: 'Camera',
  section: 'RTSP & ONVIF Streaming',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.enabled',
  perDevice: true,
);

const cameraRtspFps = SettingDef<num>(
  key: 'camera.rtsp.fps',
  type: SettingType.number,
  defaultValue: 10,
  title: 'Frame rate',
  description:
      'Target video frames per second. Motion keeps its separate analysis rate. Actual delivery depends on the camera.',
  category: 'Camera',
  section: 'RTSP & ONVIF Streaming',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.enabled',
  min: 5,
  max: 30,
  step: 1,
  unit: 'fps',
);

const cameraRtspBitrate = SettingDef<num>(
  key: 'camera.rtsp.bitrate',
  type: SettingType.number,
  defaultValue: 500,
  title: 'Bitrate',
  description:
      'Target video bitrate. Higher improves detail and uses more network bandwidth.',
  category: 'Camera',
  section: 'RTSP & ONVIF Streaming',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.enabled',
  min: 100,
  max: 8000,
  step: 100,
  unit: 'kbps',
);

const cameraRtspAudio = SettingDef<bool>(
  key: 'camera.rtsp.audio',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Include microphone audio',
  description:
      'Include microphone audio in the camera stream. Shares your microphone settings. WARNING: Increased CPU usage.',
  category: 'Camera',
  section: 'RTSP & ONVIF Streaming',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.enabled',
);

const cameraRtspAuth = SettingDef<bool>(
  key: 'camera.rtsp.auth',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Require authentication',
  description:
      'Require a username and password to view the stream. Authentication does not enable encryption.',
  category: 'Camera',
  section: 'RTSP & ONVIF Streaming',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.enabled',
);

const cameraRtspUsername = SettingDef<String>(
  key: 'camera.rtsp.username',
  type: SettingType.string,
  defaultValue: 'kiosk',
  title: 'Username',
  description: 'Username for streaming clients.',
  category: 'Camera',
  section: 'RTSP & ONVIF Streaming',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.auth',
  validator: validateRtspUsername,
);

const cameraRtspPassword = SettingDef<String>(
  key: 'camera.rtsp.password',
  type: SettingType.password,
  defaultValue: '',
  title: 'Password',
  description: 'Set a password to start the authenticated stream.',
  category: 'Camera',
  section: 'RTSP & ONVIF Streaming',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.auth',
  secret: true,
);

// ── Camera: ONVIF Motion Events ─────────────────────────────────────────
// Motion as ONVIF events (issue #1098), so an NVR such as UniFi Protect
// can record on motion. The source is any one sensor the app already has:
// the camera's motion sensor, the device's person sensor or a Home
// Assistant sensor. Picking a source does not turn its sensor on; the
// page says so under the picker instead (both UIs).
const cameraOnvifEvents = SettingDef<bool>(
  key: 'camera.onvif.events',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Send motion events',
  description: 'Let ONVIF clients such as NVRs know when motion is detected.',
  category: 'Camera',
  section: 'Motion Events',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.protocol',
  dependsOnValue: 'onvif',
);

// Person is left out where the device has no person sensor
// (deviceHiddenOptions, filled at boot by the person sensor manager).
const cameraOnvifEventsSource = SettingDef<String>(
  key: 'camera.onvif.events_source',
  type: SettingType.select,
  defaultValue: 'camera',
  title: 'Motion source',
  description: 'The sensor that sends motion events.',
  category: 'Camera',
  section: 'Motion Events',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.onvif.events',
  options: ['camera', 'person', 'entity'],
  optionLabels: {
    'camera': 'Camera motion sensor',
    'person': 'Person sensor',
    'entity': 'Home Assistant sensor',
  },
);

// Picked with the entity search on both UIs, never typed.
const cameraOnvifEventsEntity = SettingDef<String>(
  key: 'camera.onvif.events_entity',
  type: SettingType.string,
  defaultValue: '',
  title: 'Motion sensor entity',
  description:
      'The Home Assistant occupancy, motion or presence sensor to follow.',
  category: 'Camera',
  section: 'Motion Events',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.onvif.events_source',
  dependsOnValue: 'entity',
);

const cameraRtspDateTime = SettingDef<bool>(
  key: 'camera.rtsp.datetime',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show date and time',
  description:
      'Show the device date and time in the upper-left corner of the video using its date format.',
  category: 'Camera',
  section: 'Overlays',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.enabled',
);

const cameraRtspDateTimeBackground = SettingDef<bool>(
  key: 'camera.rtsp.datetime_background',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Black background',
  description:
      'Add a black background behind the date and time for visibility.',
  category: 'Camera',
  section: 'Overlays',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.datetime',
);

/// The stream's time in 24 hours or with AM/PM, apart from Android's clock
/// (issue #1953). Seeded once from Android's clock (see
/// SettingsManager.init) so an update keeps what the stream showed.
const cameraRtspDateTime24h = SettingDef<bool>(
  key: 'camera.rtsp.datetime_24h',
  type: SettingType.boolean,
  defaultValue: false,
  title: '24-hour clock',
  description: 'Show a 24-hour time instead of AM/PM.',
  category: 'Camera',
  section: 'Overlays',
  subpage: 'RTSP & ONVIF Streaming',
  dependsOn: 'camera.rtsp.datetime',
);

// The camera flash as a steady light (issue #1574), for example to watch
// a 3D printer on the camera stream at night. It needs no camera session of
// the app's, so it does not gate on the Camera switch. Hidden where the
// device has no flash (deviceHiddenKeys, filled at boot by the flashlight
// manager). Per device: the light belongs to the spot this kiosk watches.
const cameraFlashlight = SettingDef<bool>(
  key: 'camera.flashlight',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Turn on flashlight',
  description: 'Use the camera flash as a steady light.',
  category: 'Camera',
  section: 'Flashlight',
  perDevice: true,
);

String? validateRtspPort(Object? value) {
  final port = value is num ? value : num.tryParse('$value');
  return port == null ||
          port != port.roundToDouble() ||
          port < 1024 ||
          port > 65535
      ? 'Enter a whole port number from 1024 to 65535.'
      : null;
}

String? validateRtspUsername(Object? value) {
  final text = '$value';
  return text.isEmpty || text.length > 64 || RegExp(r'[\s:"\\]').hasMatch(text)
      ? 'Use 1 to 64 characters without spaces, quotes, colons or backslashes.'
      : null;
}

// ── Schedule ───────────────────────────────────────────────────────────
// Time-of-day screensaver switching, the same idea as the Home Assistant
// theme schedule: each entry names a time, the mode to show from then on,
// and optionally the brightness to hold while it is active. The entry list
// is custom UI in both settings surfaces (times, mode dropdowns and sliders
// per row), so only the JSON list is stored.

const screensaverScheduleEnabled = SettingDef<bool>(
  key: 'screensaver.schedule_enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable scheduled screensavers',
  description: 'Switch to a different screensaver at set times of day.',
  category: 'Screensaver',
  section: 'Scheduled Screensavers',
  subpage: 'Scheduled Screensavers',
);

/// JSON list of `{"at": "HH:MM", "mode": "...", "brightness": 0..1,
/// "screen_off": 0..120}` entries, kept sorted by time. Each entry applies
/// from its time until the next entry's; the latest entry of the day
/// carries over past midnight. The brightness, when present, overrides the
/// global screensaver brightness while the entry is active; absent (issue
/// #411) the entry follows the Screensaver brightness switch, which may
/// leave the panel to the device or adaptive brightness. The screen-off
/// minutes (issue #437) do the same for Turn screen off after: present,
/// the entry's own countdown, 0 keeping the panel on through its hours;
/// absent, the slider outside the schedule.
const screensaverSchedule = SettingDef<String>(
  key: 'screensaver.schedule',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Times',
  description: 'Each time switches the screensaver from then on.',
  category: 'Screensaver',
  section: 'Scheduled Screensavers',
  subpage: 'Scheduled Screensavers',
  dependsOn: 'screensaver.schedule_enabled',
);

// ── Microphone ─────────────────────────────────────────────────────────
//
// The capture is the raw microphone, the path a recorder app uses, with
// the app's own echo cancellation over it. Gain, format and channel are
// escape hatches for devices whose audio stack does not behave: cheap
// tablets and custom ROMs where the microphone reads far quieter through
// the app than through a recorder app, or in a format the app has to ask
// for by name.

/// The Android capture source. The raw microphone is what every kiosk
/// records from by default. Some OEM ROMs only deliver a working
/// microphone on the call path (#809: a FengHuo panel on an MT8167 went
/// silent after every sound on the raw source), so that path stays one
/// pick away. Capture still falls back to the other sources on its own
/// when every format reads silence (#808). A new key rather than the old
/// audio.mic_source, so a value stored before 2026.10.2 cannot come back.
/// The Echo images hide it and keep it on the raw microphone
/// (echo_image_settings.dart).
const micCaptureMode = SettingDef<String>(
  key: 'audio.mic_capture_mode',
  type: SettingType.select,
  defaultValue: 'mic',
  options: ['mic', 'voice_communication'],
  optionLabels: {
    'mic': 'Raw microphone (default)',
    'voice_communication': 'Voice communication',
  },
  title: 'Capture mode',
  description:
      'Pick Voice communication when the microphone goes silent here, or '
      'stops after the kiosk plays a sound. Some devices only record '
      'properly on their call audio path.',
  category: 'Screen & Audio',
  section: 'Microphone settings',
  subpage: 'Microphone settings',
  perDevice: true,
);

/// The kiosk's echo canceller over the microphone, fed everything the
/// kiosk plays itself (SoftwareEcho.kt, EchoReference.kt), with the one it
/// runs picked by [micEchoCancellationMethod]. The platform's
/// own canceller is gone: it needed the call capture path, which came in
/// 20 dB quieter on some ROMs, and on most devices it let the assistant
/// hear itself anyway. Off is the escape hatch for a microphone that does
/// its own cancellation and sounds worse with a second one over it. The
/// Echo images hide it and keep it on (echo_image_settings.dart).
const micSoftwareEchoCancellation = SettingDef<bool>(
  key: 'audio.software_echo_cancellation',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Echo cancellation',
  description:
      'Removes the kiosk\'s own sounds from the microphone so the wake '
      'word and the assistant do not hear them. Leave it on unless a '
      'microphone that cancels its own echo sounds worse with it.',
  category: 'Screen & Audio',
  section: 'Microphone settings',
  subpage: 'Microphone settings',
  perDevice: true,
);

/// Which echo canceller runs (SoftwareEcho.kt): KS-AEC or WebRTC's AEC3.
/// Automatic runs KS-AEC and judges it while the kiosk plays: a microphone
/// that comes through a vendor's own adaptive canceller can leave a moving
/// residual echo. Its verdict is stored as `auto:gtcrn` or `auto:aec3` and
/// shown as "(detected)" (SettingsManager.optionsFor) and picking Automatic
/// again starts the test over. A system update starts it over too, since it
/// can change the microphone path (AudioRoutingManager).
const micEchoCancellationMethod = SettingDef<String>(
  key: 'audio.echo_cancellation_method',
  type: SettingType.select,
  defaultValue: 'auto',
  options: ['auto', 'gtcrn', 'aec3'],
  optionLabels: {
    'auto': 'Automatic (default)',
    'gtcrn': 'KS-AEC',
    'aec3': 'AEC3',
    'auto:gtcrn': 'KS-AEC (detected)',
    'auto:aec3': 'AEC3 (detected)',
  },
  title: 'Echo cancellation method',
  description:
      'Automatic tests KS-AEC while the kiosk plays sounds and switches to '
      'AEC3 if it leaves too much echo. Pick Automatic to test again.',
  category: 'Screen & Audio',
  section: 'Microphone settings',
  subpage: 'Microphone settings',
  dependsOn: 'audio.software_echo_cancellation',
  perDevice: true,
);

/// Automatic's verdict landing in [micEchoCancellationMethod]: the
/// canceller already runs it, so the capture does not reopen for it.
bool isEchoMethodVerdict(Object? previous, Object? value) =>
    previous == 'auto' && value is String && value.startsWith('auto:');

/// Voice-tap noise cleanup (SoftwareEcho.kt): KS-AEC neural denoising,
/// dereverberation and 50/60 Hz hum removal when KS-AEC is active, falling
/// back to WebRTC's noise suppressor on the voice tap otherwise. Off by
/// default because neural speech recognition and voiceprint matching perform
/// best on un-denoised microphone audio.
const micNoiseSuppression = SettingDef<bool>(
  key: 'audio.mic_noise_suppression',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Noise suppression',
  description:
      'Reduces steady microphone hiss and mains hum in calls, streams and '
      'voice commands without changing wake word detection. Leave it off for '
      'best speech recognition accuracy unless microphone hiss is noticeable '
      'in intercom calls or camera streams.',
  category: 'Screen & Audio',
  section: 'Microphone settings',
  subpage: 'Microphone settings',
  perDevice: true,
);

// Hidden: rendered as a hand-built dropdown (device settings screen and the
// remote UI both) because its options depend on live hardware - the row only
// exists when the selected microphone reports more than one channel, and the
// option list runs to that count. Multichannel arrays put differently
// processed signals on each channel (the reSpeaker XVF3800 sends its
// call-tuned output on channel 1 and its raw ASR output on channel 2, the one
// its docs recommend for recognition engines), while Android's default mono
// capture averages them all together. 0 = that downmix (the app's historical
// behavior), 1..N = listen to that channel alone.
const micChannel = SettingDef<num>(
  key: 'audio.mic_channel',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Microphone channel',
  description:
      'Multichannel microphones often reserve one channel for speech '
      'recognition; picking it can improve detection.',
  category: 'Screen & Audio',
  section: 'Microphone settings',
  subpage: 'Microphone settings',
  hidden: true,
  perDevice: true,
);

/// A fixed gain after the echo canceller (MicRecorder.kt). On the Echo
/// images it moves from each device's base gain (echo_image_settings.dart).
const micGainDb = SettingDef<num>(
  key: 'audio.mic_gain_db',
  type: SettingType.number,
  defaultValue: 0,
  min: -24,
  max: 36,
  step: 1,
  unit: ' dB',
  title: 'Microphone gain',
  description:
      'Boost or cut the microphone before anything hears it. Aim for a '
      'level near 0.05 in the wake word tester; too much gain distorts '
      'speech and hurts detection.',
  category: 'Screen & Audio',
  section: 'Microphone settings',
  subpage: 'Microphone settings',
  perDevice: true,
);

// The rate and channel count capture asks the platform for. 16 kHz mono is
// what the engines consume and what the app has always requested, leaving
// Android to convert from whatever the microphone does. Some sound cards
// record at 48 kHz stereo and nothing else (an I2S codec on a Raspberry
// Pi, most USB interfaces), and a ROM whose audio HAL hands the requested
// format straight to the card then refuses the open, reads nothing, or
// delivers the card's frames misread as 16 kHz mono, which sounds like
// crackle. Capture walks a ladder (16 kHz mono, 48 kHz stereo, 48 kHz
// mono) and steps down it on a refused open, two seconds of zeros or
// errors, or a delivered frame rate that does not match the one opened;
// this starts the ladder at the card's format. The app converts to 16 kHz
// mono itself. The Echo images hide it and keep it on Automatic
// (echo_image_settings.dart).
const micCaptureFormat = SettingDef<String>(
  key: 'audio.mic_capture_format',
  type: SettingType.select,
  defaultValue: 'auto',
  options: ['auto', 'hardware'],
  optionLabels: {'auto': 'Automatic (default)', 'hardware': '48 kHz stereo'},
  title: 'Capture format',
  description:
      'Pick 48 kHz stereo when the microphone works in other apps but '
      'not here: some sound cards record in that format only and the app '
      'converts it itself.',
  category: 'Screen & Audio',
  section: 'Microphone settings',
  subpage: 'Microphone settings',
  perDevice: true,
);

// The speaker equalizer (Equalizer.kt): five fixed bands and a preamp over
// everything the kiosk plays from its own PCM, which is everything except
// video, the dashboard's own sounds, touch sounds and the Bluetooth call
// route. Each player equalizes its samples before it taps them for the echo
// canceller, so the canceller's reference is the equalized sound and a band
// moved while music plays costs it nothing. Per device: it corrects that
// device's speaker.

const equalizerEnabled = SettingDef<bool>(
  key: 'audio.equalizer_enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable equalizer',
  description:
      'Shapes the sound of music, the assistant, chimes and the intercom. '
      'Video and dashboard sounds are not equalized.',
  category: 'Screen & Audio',
  section: 'Equalizer',
  subpage: 'Equalizer',
  perDevice: true,
);

const equalizerBand1 = SettingDef<num>(
  key: 'audio.equalizer_bass',
  type: SettingType.number,
  defaultValue: 0,
  min: -12,
  max: 12,
  step: 1,
  unit: ' dB',
  title: '100 Hz',
  description: 'Bass. Small speakers distort early with a boost here.',
  category: 'Screen & Audio',
  section: 'Equalizer',
  subpage: 'Equalizer',
  dependsOn: 'audio.equalizer_enabled',
  perDevice: true,
);

const equalizerBand2 = SettingDef<num>(
  key: 'audio.equalizer_low_mid',
  type: SettingType.number,
  defaultValue: 0,
  min: -12,
  max: 12,
  step: 1,
  unit: ' dB',
  title: '300 Hz',
  description: 'Low mids. A cut takes out a boxy or boomy sound.',
  category: 'Screen & Audio',
  section: 'Equalizer',
  subpage: 'Equalizer',
  dependsOn: 'audio.equalizer_enabled',
  perDevice: true,
);

const equalizerBand3 = SettingDef<num>(
  key: 'audio.equalizer_mid',
  type: SettingType.number,
  defaultValue: 0,
  min: -12,
  max: 12,
  step: 1,
  unit: ' dB',
  title: '1 kHz',
  description: 'Mids, where most of a voice sits.',
  category: 'Screen & Audio',
  section: 'Equalizer',
  subpage: 'Equalizer',
  dependsOn: 'audio.equalizer_enabled',
  perDevice: true,
);

const equalizerBand4 = SettingDef<num>(
  key: 'audio.equalizer_high_mid',
  type: SettingType.number,
  defaultValue: 0,
  min: -12,
  max: 12,
  step: 1,
  unit: ' dB',
  title: '3 kHz',
  description: 'High mids. A boost makes speech clearer.',
  category: 'Screen & Audio',
  section: 'Equalizer',
  subpage: 'Equalizer',
  dependsOn: 'audio.equalizer_enabled',
  perDevice: true,
);

const equalizerBand5 = SettingDef<num>(
  key: 'audio.equalizer_treble',
  type: SettingType.number,
  defaultValue: 0,
  min: -12,
  max: 12,
  step: 1,
  unit: ' dB',
  title: '10 kHz',
  description: 'Treble.',
  category: 'Screen & Audio',
  section: 'Equalizer',
  subpage: 'Equalizer',
  dependsOn: 'audio.equalizer_enabled',
  perDevice: true,
);

/// The bands in the order Equalizer.kt's frequencies run.
const equalizerBands = [
  equalizerBand1,
  equalizerBand2,
  equalizerBand3,
  equalizerBand4,
  equalizerBand5,
];

/// Lowers the whole signal by the most the bands raise any frequency. On by
/// default on every device: a boost pushes the device's own amplifier or
/// limiter harder, and what that does to the sound is past the canceller's
/// reference, so it costs echo cancellation as well as sound quality.
const equalizerPreamp = SettingDef<bool>(
  key: 'audio.equalizer_preamp',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Automatic preamp',
  description:
      'Lowers the level by the largest boost so the speaker does not '
      'distort and echo cancellation keeps working.',
  category: 'Screen & Audio',
  section: 'Equalizer',
  subpage: 'Equalizer',
  dependsOn: 'audio.equalizer_enabled',
  perDevice: true,
);

// ── Wake word ──────────────────────────────────────────────────────────

/// [SettingDef.normalizer] for the retired master switch: any write lands
/// as on, so an import of an old config cannot strand a device off.
Object alwaysOnSetting(Object _) => true;

/// The old wake word master switch, retired: with Voice Satellite installed
/// the app always takes detection over (turning that down was never the
/// right call, and the Wake word engine select in Home Assistant is the
/// real off switch). Hidden and forced on; the key survives for old
/// configs and the readers that gate on it.
const wakeWordEnabled = SettingDef<bool>(
  key: 'wake_word.enabled',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Wake word detection',
  description: 'Always on. The Wake word engine select is the off switch.',
  category: 'Voice Satellite',
  hidden: true,
  normalizer: alwaysOnSetting,
);

const wakeWordBackground = SettingDef<bool>(
  key: 'wake_word.background',
  type: SettingType.boolean,
  // Off: it costs a permanent notification and two more OS grants, which is a
  // poor trade for a kiosk that is never behind another app — the normal case.
  defaultValue: false,
  title: 'Keep listening in the background',
  description:
      'Keep hearing the wake word while another app is in front, and '
      'return on a detection. Needs a permanent notification and '
      'display over other apps.',
  category: 'Voice Satellite',
  dependsOn: 'wake_word.enabled',
);

const wakeWordReturnToBackground = SettingDef<bool>(
  key: 'wake_word.return_to_background',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Return to the previous app',
  description:
      'Return to the previous app or home screen after a voice interaction '
      'brings Kiosk Satellite forward and finishes.',
  category: 'Voice Satellite',
  dependsOn: 'wake_word.background',
);

/// Keeps the last 10 wake word activations with a short clip of each, for
/// telling a false trigger from a real one and hearing what the microphone
/// picked up. Audio stays on the device and goes away with the switch.
const wakeWordDiagnostics = SettingDef<bool>(
  key: 'wake_word.diagnostics',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable wake word diagnostics',
  description:
      'Records the last 10 wake word activations and near misses with their '
      'scores and a 3 second audio clip of each. Turning this off deletes '
      'them.',
  category: 'Voice Satellite',
  subpage: 'Wake word diagnostics',
  dependsOn: 'wake_word.enabled',
  perDevice: true,
);

// ── Native Voice Satellite ─────────────────────────────────────────────
//
// The kiosk as an Assist satellite of its own: its ESPHome device carries
// the satellite in Home Assistant and the app runs every turn.

/// The native satellite's master switch. On, the kiosk's ESPHome device
/// becomes an Assist satellite in Home Assistant and the microphone listens
/// for the wake word; off, neither. Off for a new install: a kiosk that
/// never wanted voice must not start listening on an update.
const voiceEnabled = SettingDef<bool>(
  key: 'voice.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable Voice Satellite',
  description:
      'Turns this kiosk into a voice assistant for Home Assistant through '
      'its ESPHome server.',
  category: 'Voice Satellite',
);

const voiceMute = SettingDef<bool>(
  key: 'voice.mute',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Mute microphone',
  description: 'Stop listening for the wake word.',
  category: 'Voice Satellite',
  dependsOn: 'voice.enabled',
);

const voiceSeamlessWake = SettingDef<bool>(
  key: 'voice.seamless_wake',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Talk right after the wake word',
  description:
      'Skip the wake sound and keep what you say right after the wake word. '
      'Only for Assist pipelines, not realtime conversations.',
  category: 'Voice Satellite',
  subpage: 'Assistant',
  section: 'Wake word and command',
  dependsOn: 'voice.enabled',
);

const voiceFollowupDelayMs = SettingDef<num>(
  key: 'voice.followup_delay_ms',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Follow-up delay',
  description: 'A pause before listening for the answer to a question.',
  category: 'Voice Satellite',
  subpage: 'Assistant',
  section: 'Follow-up',
  min: 0,
  max: 1000,
  step: 50,
  unit: 'ms',
  dependsOn: 'voice.enabled',
);

const voiceFollowupChime = SettingDef<bool>(
  key: 'voice.followup_chime',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Chime before a follow-up',
  description: 'Play the wake sound when it starts listening again.',
  category: 'Voice Satellite',
  subpage: 'Assistant',
  section: 'Follow-up',
  dependsOn: 'voice.enabled',
);

/// The media player all of Voice Satellite's sounds play on, or empty for
/// the kiosk itself: its TTS output.
const voiceTtsOutput = SettingDef<String>(
  key: 'voice.tts_output',
  type: SettingType.string,
  defaultValue: '',
  title: 'Play sounds on',
  description:
      'Chimes, answers, announcements and timer alerts play on this speaker.',
  category: 'Voice Satellite',
  subpage: 'Assistant',
  section: 'Speaker',
  dependsOn: 'voice.enabled',
);

/// How the speaker plays them, Voice Satellite's TTS output mode.
const voiceTtsOutputMode = SettingDef<String>(
  key: 'voice.tts_output_mode',
  type: SettingType.select,
  defaultValue: 'announcement',
  options: ['announcement', 'normal_playback'],
  optionLabels: {
    'announcement': 'Announcement',
    'normal_playback': 'Normal playback',
  },
  title: 'Play as',
  description:
      'An announcement lets the speaker pause its music and resume it. '
      'Normal playback starts the music again afterward, for speakers that '
      'ignore announcements.',
  category: 'Voice Satellite',
  subpage: 'Assistant',
  section: 'Speaker',
  dependsOn: 'voice.tts_output',
  dependsOnValue: {'ne': ''},
);

/// The volume the speaker plays the kiosk's sounds at as announcements
/// (issue #1882), or 0 for the speaker's own volume. Home Assistant's
/// Sonos integration takes it as `extra.volume` and Music Assistant's as
/// `extra.announce_volume`. Both put the speaker's volume back after the
/// sound. Other speakers ignore it, and normal playback never sends it.
const voiceTtsOutputVolume = SettingDef<num>(
  key: 'voice.tts_output_volume',
  type: SettingType.number,
  defaultValue: 0,
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  title: 'Announcement volume',
  description:
      'Sonos and Music Assistant speakers play the sounds at this volume, '
      'then go back to their own. Set to 0 to keep the speaker volume.',
  category: 'Voice Satellite',
  subpage: 'Assistant',
  section: 'Speaker',
  dependsOn: 'voice.tts_output_mode',
  dependsOnValue: 'announcement',
  alsoDependsOn: 'voice.tts_output',
  alsoDependsOnValue: {'ne': ''},
);

const voiceWakeWordEngine = SettingDef<String>(
  key: 'voice.wake_word_engine',
  type: SettingType.select,
  defaultValue: 'ks_wake',
  title: 'Wake word engine',
  description: 'Which engine listens. All models ship with the app.',
  category: 'Voice Satellite',
  subpage: 'Wake Word',
  // pryon is Amazon's engine, only on the Echo images (PryonCatalog
  // hides it everywhere else).
  options: [
    'ks_wake',
    'vswakeword',
    'microwakeword',
    'openwakeword',
    'pryon',
  ],
  optionLabels: {
    'ks_wake': 'KS-Wake',
    'vswakeword': 'vsWakeWord',
    'microwakeword': 'microWakeWord',
    'openwakeword': 'openWakeWord',
    'pryon': 'Amazon',
  },
  dependsOn: 'voice.enabled',
);

/// The locale of Amazon's wake word models, under the Amazon engine. The
/// options are the locales the Echo image's service lists (PryonCatalog), so
/// SettingsManager fills them in. Empty, or a locale the service does not
/// have, reads as its first one.
const voiceAmazonLocale = SettingDef<String>(
  key: 'voice.amazon_locale',
  type: SettingType.select,
  defaultValue: '',
  title: 'Wake word language',
  description:
      "The language of Amazon's wake word models. The wake word selects "
      'offer the wake words it has.',
  category: 'Voice Satellite',
  subpage: 'Wake Word',
  options: [],
  dependsOn: 'voice.wake_word_engine',
  dependsOnValue: 'pryon',
);

/// The active wake words as a JSON list of model ids, slot 1 first. Home
/// Assistant owns the choice through its Wake word selects on the kiosk's
/// device; the kiosk keeps the last set it was told for when Home
/// Assistant is away.
const voiceWakeWords = SettingDef<String>(
  key: 'voice.wake_words',
  type: SettingType.string,
  defaultValue: '["ok_nabu"]',
  title: 'Active wake words',
  description: 'The wake words Home Assistant set on this kiosk.',
  category: 'Voice Satellite',
  hidden: true,
  // Home Assistant's pick for this satellite, not a setting of the fleet's.
  perDevice: true,
);

// Home Assistant's selects on the kiosk's device, mirrored here from their
// state: the Assistant and Wake word selects and Finished speaking
// detection live in Home Assistant, not on the kiosk. The copies carry a
// leader's picks to its followers, which set their own selects to match,
// and a follower's own pick reads as drift. Hidden: the Voice Satellite
// pages draw the selects themselves.

const voiceHaPipeline = SettingDef<String>(
  key: 'voice.ha_pipeline',
  type: SettingType.string,
  defaultValue: '',
  title: 'Assistant 1',
  description: 'Answers wake word 1.',
  category: 'Voice Satellite',
  hidden: true,
);

const voiceHaPipeline2 = SettingDef<String>(
  key: 'voice.ha_pipeline_2',
  type: SettingType.string,
  defaultValue: '',
  title: 'Assistant 2',
  description: 'Answers wake word 2.',
  category: 'Voice Satellite',
  hidden: true,
);

const voiceHaVadSensitivity = SettingDef<String>(
  key: 'voice.ha_vad_sensitivity',
  type: SettingType.string,
  defaultValue: '',
  title: 'Finished speaking detection',
  description: 'How long a pause ends a voice command.',
  category: 'Voice Satellite',
  hidden: true,
);

const voiceHaWakeWord = SettingDef<String>(
  key: 'voice.ha_wake_word',
  type: SettingType.string,
  defaultValue: '',
  title: 'Wake word 1',
  description: 'The word that starts a voice command.',
  category: 'Voice Satellite',
  hidden: true,
);

const voiceHaWakeWord2 = SettingDef<String>(
  key: 'voice.ha_wake_word_2',
  type: SettingType.string,
  defaultValue: '',
  title: 'Wake word 2',
  description: 'A second wake word, answered by Assistant 2.',
  category: 'Voice Satellite',
  hidden: true,
);

/// Picks for Home Assistant's selects made before Home Assistant has the
/// kiosk (at onboarding, or migrating then), JSON of select key to option:
/// set once its selects appear, then cleared. Hidden and per kiosk.
const voicePendingSelects = SettingDef<String>(
  key: 'voice.pending_selects',
  type: SettingType.string,
  defaultValue: '',
  title: 'Pending Home Assistant picks',
  description: 'Set on the selects once Home Assistant adds this kiosk.',
  category: 'Voice Satellite',
  hidden: true,
  perDevice: true,
);

/// What answers each wake word: Home Assistant's Assist pipeline
/// ('assist'), or a realtime conversation with a provider ('openai',
/// 'xai', 'gemini'). Hidden: the Assistant selects offer every validated provider as
/// one more choice and set these.
const voiceEngine1 = SettingDef<String>(
  key: 'voice.engine_1',
  type: SettingType.select,
  defaultValue: 'assist',
  title: 'Wake word 1',
  description: 'What answers wake word 1.',
  category: 'Voice Satellite',
  options: ['assist', 'openai', 'xai', 'gemini', 'vercel'],
  hidden: true,
);

const voiceEngine2 = SettingDef<String>(
  key: 'voice.engine_2',
  type: SettingType.select,
  defaultValue: 'assist',
  title: 'Wake word 2',
  description: 'What answers wake word 2.',
  category: 'Voice Satellite',
  options: ['assist', 'openai', 'xai', 'gemini', 'vercel'],
  hidden: true,
);

// Realtime: wake words answered by a speech to speech model, full duplex.
// OpenAI, xAI Grok, Google Gemini and Vercel AI Gateway side by side, each
// with its own connection, and the
// conversation and the tools shared. A provider's settings are edited in
// its Configure dialog, which saves them only once they connect: the
// Providers group shows one row per provider in their place
// (realtimeProviderSettings), in both UIs.

const voiceRealtimeOpenAiApiKey = SettingDef<String>(
  key: 'voice.realtime_openai_api_key',
  type: SettingType.password,
  defaultValue: '',
  title: 'API key',
  description: 'Leave empty when a relay adds it.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  secret: true,
  dependsOn: 'voice.enabled',
);

/// OpenAI's models (SettingsManager's realtime catalog); '' is its default.
const voiceRealtimeOpenAiModel = SettingDef<String>(
  key: 'voice.realtime_openai_model',
  type: SettingType.select,
  defaultValue: '',
  title: 'Model',
  description: 'The speech to speech model that answers.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  options: [''],
  optionLabels: {'': 'Provider default'},
  dependsOn: 'voice.enabled',
);

/// OpenAI's voices; '' is its default.
const voiceRealtimeOpenAiVoice = SettingDef<String>(
  key: 'voice.realtime_openai_voice',
  type: SettingType.select,
  defaultValue: '',
  title: 'Voice',
  description: 'How the assistant sounds.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  options: [''],
  optionLabels: {'': 'Provider default'},
  dependsOn: 'voice.enabled',
);

/// OpenAI only, and only its gpt-realtime-2 models: the older ones refuse
/// a session that sets it, which Save & Validate reports. xAI refuses the
/// field outright. Empty leaves it to the model.
const voiceRealtimeOpenAiReasoning = SettingDef<String>(
  key: 'voice.realtime_openai_reasoning',
  type: SettingType.select,
  defaultValue: '',
  title: 'Reasoning effort',
  description:
      'More effort answers harder questions better. Needs a gpt-realtime-2 '
      'model.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  options: ['', 'minimal', 'low', 'medium', 'high', 'xhigh'],
  optionLabels: {
    '': 'Model default',
    'minimal': 'Minimal',
    'low': 'Low',
    'medium': 'Medium',
    'high': 'High',
    'xhigh': 'Extra high',
  },
  dependsOn: 'voice.enabled',
);

const voiceRealtimeOpenAiEndpoint = SettingDef<String>(
  key: 'voice.realtime_openai_endpoint',
  type: SettingType.string,
  defaultValue: '',
  title: 'Endpoint',
  description:
      'Leave empty to use the provider. Use a relay on your network to keep '
      'this kiosk offline.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  placeholder: 'Provider default',
  dependsOn: 'voice.enabled',
);

/// OpenAI's semantic turn detection (`semantic_vad`): keeps a turn open
/// longer when what was said sounds unfinished instead of ending after
/// 500 ms of silence. Not used while Ground Control Trimming ends the turns.
const voiceRealtimeOpenAiSemanticVad = SettingDef<bool>(
  key: 'voice.realtime_openai_semantic_vad',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Semantic turn detection',
  description:
      'Turns stay open longer when a sentence sounds unfinished instead of '
      'ending after a fixed pause. Not used when Ground Control Trimming is '
      'on.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  dependsOn: 'voice.enabled',
);

/// What OpenAI's last successful Save & Validate checked: a hash of
/// its endpoint and key. The Assistant selects offer it only while that
/// still matches. Per device: each kiosk reaches the provider on its own.
const voiceRealtimeOpenAiValidated = SettingDef<String>(
  key: 'voice.realtime_openai_validated',
  type: SettingType.string,
  defaultValue: '',
  title: 'Realtime connection validated',
  description: '',
  category: 'Voice Satellite',
  hidden: true,
  perDevice: true,
);

const voiceRealtimeXaiApiKey = SettingDef<String>(
  key: 'voice.realtime_xai_api_key',
  type: SettingType.password,
  defaultValue: '',
  title: 'API key',
  description: 'Leave empty when a relay adds it.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  secret: true,
  dependsOn: 'voice.enabled',
);

/// xAI's models (SettingsManager's realtime catalog); '' is its default.
const voiceRealtimeXaiModel = SettingDef<String>(
  key: 'voice.realtime_xai_model',
  type: SettingType.select,
  defaultValue: '',
  title: 'Model',
  description: 'The speech to speech model that answers.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  options: [''],
  optionLabels: {'': 'Provider default'},
  dependsOn: 'voice.enabled',
);

/// xAI's voices; '' is its default.
const voiceRealtimeXaiVoice = SettingDef<String>(
  key: 'voice.realtime_xai_voice',
  type: SettingType.select,
  defaultValue: '',
  title: 'Voice',
  description: 'How the assistant sounds.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  options: [''],
  optionLabels: {'': 'Provider default'},
  dependsOn: 'voice.enabled',
);

const voiceRealtimeXaiEndpoint = SettingDef<String>(
  key: 'voice.realtime_xai_endpoint',
  type: SettingType.string,
  defaultValue: '',
  title: 'Endpoint',
  description:
      'Leave empty to use the provider. Use a relay on your network to keep '
      'this kiosk offline.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  placeholder: 'Provider default',
  dependsOn: 'voice.enabled',
);

/// xAI's own web search, next to the Home Assistant tools. xAI runs it
/// and bills it as part of the conversation.
const voiceRealtimeXaiSearch = SettingDef<bool>(
  key: 'voice.realtime_xai_search',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Web Search',
  description: 'Lets the model look things up on the web.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  dependsOn: 'voice.enabled',
);

/// xAI's own X search: posts, users and threads on X.
const voiceRealtimeXaiXSearch = SettingDef<bool>(
  key: 'voice.realtime_xai_x_search',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'X Search',
  description: 'Lets the model search posts on X.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  dependsOn: 'voice.enabled',
);

/// What xAI's last successful Save & Validate checked: a hash of
/// its endpoint and key. The Assistant selects offer it only while that
/// still matches. Per device: each kiosk reaches the provider on its own.
const voiceRealtimeXaiValidated = SettingDef<String>(
  key: 'voice.realtime_xai_validated',
  type: SettingType.string,
  defaultValue: '',
  title: 'Realtime connection validated',
  description: '',
  category: 'Voice Satellite',
  hidden: true,
  perDevice: true,
);

const voiceRealtimeGeminiApiKey = SettingDef<String>(
  key: 'voice.realtime_gemini_api_key',
  type: SettingType.password,
  defaultValue: '',
  title: 'API key',
  description: 'Leave empty when a relay adds it.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  secret: true,
  dependsOn: 'voice.enabled',
);

/// Gemini's Live API models (SettingsManager's realtime catalog); '' is
/// its default.
const voiceRealtimeGeminiModel = SettingDef<String>(
  key: 'voice.realtime_gemini_model',
  type: SettingType.select,
  defaultValue: '',
  title: 'Model',
  description: 'The speech to speech model that answers.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  options: [''],
  optionLabels: {'': 'Provider default'},
  dependsOn: 'voice.enabled',
);

/// Gemini's voices; '' is its default.
const voiceRealtimeGeminiVoice = SettingDef<String>(
  key: 'voice.realtime_gemini_voice',
  type: SettingType.select,
  defaultValue: '',
  title: 'Voice',
  description: 'How the assistant sounds.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  options: [''],
  optionLabels: {'': 'Provider default'},
  dependsOn: 'voice.enabled',
);

const voiceRealtimeGeminiEndpoint = SettingDef<String>(
  key: 'voice.realtime_gemini_endpoint',
  type: SettingType.string,
  defaultValue: '',
  title: 'Endpoint',
  description:
      'Leave empty to use the provider. Use a relay on your network to keep '
      'this kiosk offline.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  placeholder: 'Provider default',
  dependsOn: 'voice.enabled',
);

/// Gemini's thinking level, under the title OpenAI's reasoning effort
/// has: only the models that think take it (3.8 Live Extended Thinking
/// from low up, 3.1 Flash Live from minimal), and the others refuse the
/// session, which Save & Validate reports. Empty leaves it to the model.
const voiceRealtimeGeminiReasoning = SettingDef<String>(
  key: 'voice.realtime_gemini_reasoning',
  type: SettingType.select,
  defaultValue: '',
  title: 'Reasoning effort',
  description:
      'More effort answers harder questions better. Needs a model that '
      'thinks, such as gemini-3.8-live-extended-thinking.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  options: ['', 'minimal', 'low', 'medium', 'high'],
  optionLabels: {
    '': 'Model default',
    'minimal': 'Minimal',
    'low': 'Low',
    'medium': 'Medium',
    'high': 'High',
  },
  dependsOn: 'voice.enabled',
);

/// Gemini's own Google Search tool, next to the Home Assistant ones. A
/// free tier key is refused with a quota error until billing is on.
const voiceRealtimeGeminiSearch = SettingDef<bool>(
  key: 'voice.realtime_gemini_search',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Google Search',
  description:
      'Lets the model look things up on the web. Needs billing turned on for '
      'the API key.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  dependsOn: 'voice.enabled',
);

/// Gemini's proactive audio: the model may stay quiet when what it heard
/// was not meant for it. Only Google's v1alpha API has it, which the
/// backend connects to while it is on.
const voiceRealtimeGeminiProactive = SettingDef<bool>(
  key: 'voice.realtime_gemini_proactive',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Ignore talk not meant for it',
  description:
      'The model stays quiet when what it hears is not addressed to it. '
      'Experimental at Google.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  dependsOn: 'voice.enabled',
);

/// What Gemini's last successful Save & Validate checked: a hash of
/// its endpoint and key. The Assistant selects offer it only while that
/// still matches. Per device: each kiosk reaches the provider on its own.
const voiceRealtimeGeminiValidated = SettingDef<String>(
  key: 'voice.realtime_gemini_validated',
  type: SettingType.string,
  defaultValue: '',
  title: 'Realtime connection validated',
  description: '',
  category: 'Voice Satellite',
  hidden: true,
  perDevice: true,
);

const voiceRealtimeVercelApiKey = SettingDef<String>(
  key: 'voice.realtime_vercel_api_key',
  type: SettingType.password,
  defaultValue: '',
  title: 'API key',
  description: 'Leave empty when a relay adds it.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  secret: true,
  dependsOn: 'voice.enabled',
);

/// The gateway's realtime models, each named after its provider
/// (SettingsManager's realtime catalog); '' is its default.
const voiceRealtimeVercelModel = SettingDef<String>(
  key: 'voice.realtime_vercel_model',
  type: SettingType.select,
  defaultValue: '',
  title: 'Model',
  description: 'The speech to speech model that answers.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  options: [''],
  optionLabels: {'': 'Provider default'},
  dependsOn: 'voice.enabled',
);

/// The voices of the model's provider; '' is that provider's default.
const voiceRealtimeVercelVoice = SettingDef<String>(
  key: 'voice.realtime_vercel_voice',
  type: SettingType.select,
  defaultValue: '',
  title: 'Voice',
  description: 'How the assistant sounds.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  options: [''],
  optionLabels: {'': 'Provider default'},
  dependsOn: 'voice.enabled',
);

/// OpenAI's reasoning effort, which reaches only the gateway's OpenAI
/// models: Gemini read its thinking aloud and the others have none.
const voiceRealtimeVercelReasoning = SettingDef<String>(
  key: 'voice.realtime_vercel_reasoning',
  type: SettingType.select,
  defaultValue: '',
  title: 'Reasoning effort',
  description:
      'More effort answers harder questions better. Only for '
      'openai/gpt-realtime-2 models.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  options: ['', 'minimal', 'low', 'medium', 'high', 'xhigh'],
  optionLabels: {
    '': 'Model default',
    'minimal': 'Minimal',
    'low': 'Low',
    'medium': 'Medium',
    'high': 'High',
    'xhigh': 'Extra high',
  },
  dependsOn: 'voice.enabled',
);

const voiceRealtimeVercelEndpoint = SettingDef<String>(
  key: 'voice.realtime_vercel_endpoint',
  type: SettingType.string,
  defaultValue: '',
  title: 'Endpoint',
  description:
      'Leave empty to use the provider. Use a relay on your network to keep '
      'this kiosk offline.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Providers',
  placeholder: 'Provider default',
  dependsOn: 'voice.enabled',
);

/// What Vercel's last successful Save & Validate checked: a hash of
/// its endpoint and key. The Assistant selects offer it only while that
/// still matches. Per device: each kiosk reaches the provider on its own.
const voiceRealtimeVercelValidated = SettingDef<String>(
  key: 'voice.realtime_vercel_validated',
  type: SettingType.string,
  defaultValue: '',
  title: 'Realtime connection validated',
  description: '',
  category: 'Voice Satellite',
  hidden: true,
  perDevice: true,
);

/// The settings each provider's Configure dialog holds, by provider id.
/// Neither UI draws them as rows: the first one's place in the Providers
/// group takes the provider's row, the others add nothing.
const realtimeProviderSettings = <String, List<SettingDef<String>>>{
  'openai': [
    voiceRealtimeOpenAiApiKey,
    voiceRealtimeOpenAiModel,
    voiceRealtimeOpenAiVoice,
    voiceRealtimeOpenAiEndpoint,
    voiceRealtimeOpenAiReasoning,
  ],
  'xai': [
    voiceRealtimeXaiApiKey,
    voiceRealtimeXaiModel,
    voiceRealtimeXaiVoice,
    voiceRealtimeXaiEndpoint,
  ],
  'gemini': [
    voiceRealtimeGeminiApiKey,
    voiceRealtimeGeminiModel,
    voiceRealtimeGeminiVoice,
    voiceRealtimeGeminiEndpoint,
    voiceRealtimeGeminiReasoning,
  ],
  'vercel': [
    voiceRealtimeVercelApiKey,
    voiceRealtimeVercelModel,
    voiceRealtimeVercelVoice,
    voiceRealtimeVercelEndpoint,
    voiceRealtimeVercelReasoning,
  ],
};

/// The switches each provider's Configure dialog holds after the settings
/// above, by provider id. Hidden from the page the same way.
const realtimeProviderSwitches = <String, List<SettingDef<bool>>>{
  'openai': [voiceRealtimeOpenAiSemanticVad],
  'xai': [voiceRealtimeXaiSearch, voiceRealtimeXaiXSearch],
  'gemini': [voiceRealtimeGeminiSearch, voiceRealtimeGeminiProactive],
};

const voiceRealtimeInstructions = SettingDef<String>(
  key: 'voice.realtime_instructions',
  type: SettingType.string,
  defaultValue: '',
  title: 'Instructions',
  description: 'How the assistant behaves. Leave empty for a short default.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Conversation',
  multiline: true,
  dependsOn: 'voice.enabled',
);

const voiceRealtimeIdleSeconds = SettingDef<num>(
  key: 'voice.realtime_idle_seconds',
  type: SettingType.number,
  defaultValue: 10,
  title: 'End after silence',
  description: 'The conversation ends after this long with nobody talking.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Conversation',
  min: 2,
  max: 60,
  step: 1,
  unit: 's',
  dependsOn: 'voice.enabled',
);

/// OpenAI (and Azure) accept 0.25 to 1.5 and refuse the session above
/// that. xAI goes to 2, but one range keeps the setting the same for both.
const voiceRealtimeSpeed = SettingDef<num>(
  key: 'voice.realtime_speed',
  type: SettingType.number,
  defaultValue: 1,
  title: 'Speech speed',
  description: 'How fast the assistant talks.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Conversation',
  min: 0.5,
  max: 1.5,
  step: 0.05,
  unit: 'x',
  dependsOn: 'voice.enabled',
);

/// How long what was said carries into the next realtime conversation, in
/// hours. Each conversation is a new session with the provider: the kiosk
/// keeps the exchanges and hands the ones within this time to the next.
const voiceRealtimeHistoryHours = SettingDef<num>(
  key: 'voice.realtime_history_hours',
  type: SettingType.number,
  defaultValue: 1,
  title: 'Session duration',
  description:
      'What was said within this time carries into the next conversation.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Conversation',
  min: 0.5,
  max: 12,
  step: 0.5,
  unit: 'h',
  normalizer: normalizeRealtimeHistoryHours,
  dependsOn: 'voice.enabled',
);

Object normalizeRealtimeHistoryHours(Object value) =>
    value is num && value.isFinite ? (value.clamp(0.5, 12) * 2).round() / 2 : 1;

/// Needs the echo canceller: off, the microphone is shut while the answer
/// plays and the stop word interrupts it.
const voiceRealtimeTalkOver = SettingDef<bool>(
  key: 'voice.realtime_talk_over',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Talk over answers',
  description:
      'Interrupt an answer by speaking. Turn off if it interrupts itself.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Conversation',
  dependsOn: 'voice.enabled',
);

/// How loud speech over an answer has to be to interrupt it. Per device:
/// the level that works depends on the microphone and its echo canceller.
/// 50 is the level every device used before the setting, see
/// [RealtimeSession.talkOverLevel].
const voiceRealtimeTalkOverSensitivity = SettingDef<num>(
  key: 'voice.realtime_talk_over_sensitivity',
  type: SettingType.number,
  defaultValue: 50,
  min: 0,
  max: 100,
  step: 5,
  title: 'Talk over sensitivity',
  description:
      'How easily speaking interrupts an answer. Raise it if interrupting '
      'does not work on a quiet microphone. Higher values can make it '
      'interrupt itself.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Conversation',
  perDevice: true,
  dependsOn: 'voice.realtime_talk_over',
);

const voiceRealtimeTools = SettingDef<String>(
  key: 'voice.realtime_tools',
  type: SettingType.select,
  defaultValue: 'home_assistant',
  title: 'Tools',
  description:
      'What the assistant can control. Home Assistant uses its MCP Server '
      'integration and the entities exposed to Assist.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Home Assistant tools',
  options: ['home_assistant', 'custom', 'none'],
  optionLabels: {
    'home_assistant': 'Home Assistant',
    'custom': 'Custom MCP server',
    'none': 'None',
  },
  dependsOn: 'voice.enabled',
);

const voiceRealtimeMcpUrl = SettingDef<String>(
  key: 'voice.realtime_mcp_url',
  type: SettingType.string,
  defaultValue: '',
  title: 'MCP server URL',
  description: 'The server\'s Streamable HTTP address.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Home Assistant tools',
  placeholder: 'http://homeassistant.local:8123/api/mcp',
  dependsOn: 'voice.realtime_tools',
  dependsOnValue: 'custom',
);

const voiceRealtimeMcpToken = SettingDef<String>(
  key: 'voice.realtime_mcp_token',
  type: SettingType.password,
  defaultValue: '',
  title: 'MCP token',
  description:
      'Sent as a bearer token. Leave empty when the server needs none.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Home Assistant tools',
  secret: true,
  dependsOn: 'voice.realtime_tools',
  dependsOnValue: 'custom',
);

const voiceRealtimeCamera = SettingDef<bool>(
  key: 'voice.realtime_camera',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Camera snapshots',
  description:
      'Lets the model take a snapshot from this kiosk\'s camera or your '
      'configured cameras when asked.',
  category: 'Voice Satellite',
  subpage: 'Realtime',
  section: 'Camera',
  dependsOn: 'voice.enabled',
);

// Ground Control: Kiosk Satellite Ground Control, a Home Assistant app or
// Docker container, runs what is too heavy for a kiosk on a capable machine.
// The kiosk signs in with its Home Assistant token and finds it by mDNS
// unless an address is set. Its features have their own pages: Voice Match
// under Voice Satellite.

const groundControlEnabled = SettingDef<bool>(
  key: 'ground_control.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable Ground Control',
  description:
      'Connect to Kiosk Satellite Ground Control, which runs Voice Match, '
      'Vision Match and Fleet Management on a capable machine.',
  category: 'Ground Control',
);

const groundControlAddress = SettingDef<String>(
  key: 'ground_control.address',
  type: SettingType.string,
  defaultValue: '',
  title: 'Address',
  description:
      'Leave empty to find Ground Control on the network. Enter one for '
      'Ground Control on another network.',
  category: 'Ground Control',
  placeholder: '192.168.1.10:10900',
  dependsOn: 'ground_control.enabled',
);

// Ground Control's feature pages, Voice Match, Vision Match and Fleet
// Management, follow Connection on its page.

const groundControlFleetEnabled = SettingDef<bool>(
  key: 'ground_control.fleet_enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable Fleet Management',
  description: 'Settings Sync and Automatic Backups. Needs Ground Control.',
  category: 'Ground Control',
  subpage: 'Fleet Management',
  dependsOn: 'ground_control.enabled',
);

const groundControlFleetSync = SettingDef<bool>(
  key: 'ground_control.fleet_sync',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable Settings Sync',
  description:
      'Sync fleet settings, profiles, plugins and Native Dashboards through '
      'Ground Control so followers stay in sync even when the leader kiosk '
      'is offline.',
  category: 'Ground Control',
  subpage: 'Fleet Management',
  section: 'Settings Sync',
  dependsOn: 'ground_control.fleet_enabled',
);

const groundControlFleetBackups = SettingDef<bool>(
  key: 'ground_control.fleet_backups',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable Automatic Backups',
  description:
      "Allow Ground Control to back up this kiosk's settings, credentials "
      'and Native Dashboards on its backup schedule.',
  category: 'Ground Control',
  subpage: 'Fleet Management',
  section: 'Automatic Backups',
  dependsOn: 'ground_control.fleet_enabled',
);

/// When Ground Control last stored a configuration backup from this kiosk,
/// milliseconds since the epoch, for the Ground Control Fleet Sync card.
const groundControlLastBackupAt = SettingDef<num>(
  key: 'ground_control.last_backup_at',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Last Ground Control backup',
  description: 'Internal: when Ground Control last stored a backup.',
  category: 'Ground Control',
  hidden: true,
  perDevice: true,
);

// Vision Match, with Ground Control: the camera's face and hand looks run on
// Ground Control instead of this device, each feature by its own switch. The
// camera and motion detection stay here, and motion still decides when a
// frame is worth sending. A feature on Ground Control waits for it when it
// doesn't answer: the models on this device stand in only with it off.

const visionMatchEnabled = SettingDef<bool>(
  key: 'vision_match.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable Vision Match',
  description:
      'Face Detection, Hand Gestures and Face Recognition. Needs Ground '
      'Control.',
  category: 'Ground Control',
  subpage: 'Vision Match',
  dependsOn: 'camera.enabled',
  alsoDependsOn: 'ground_control.enabled',
);

/// Dismiss and Postpone on face, on Ground Control.
const visionMatchFaceDetection = SettingDef<bool>(
  key: 'vision_match.face_detection',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable Face Detection',
  description:
      'Run face detection on Ground Control. Disable to run on-device.',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Face Detection',
  dependsOn: 'vision_match.enabled',
);

/// Vision Match > Face Detection > Presence sensors: the Presence and
/// Looking at the kiosk binary sensors in Home Assistant, from Ground
/// Control's face looks (VisionPresence). Off by default: with it on the
/// camera stays bound and faces are looked for after motion with the screen
/// off too.
const visionMatchPresenceSensors = SettingDef<bool>(
  key: 'vision_match.presence_sensors',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Presence sensors',
  description:
      'Add the Presence and Looking at the kiosk sensors to Home Assistant. '
      'The camera stays on and faces are checked whenever something moves, '
      'even with the screen off.',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Face Detection',
  dependsOn: 'vision_match.enabled',
  alsoDependsOn: 'vision_match.face_detection',
);

/// Who is looking at the kiosk, from the faces enrolled on Ground Control,
/// in the Face sensor. Needs Face Detection on Ground Control: its looks are
/// what Ground Control recognizes.
const visionMatchFaceRecognition = SettingDef<bool>(
  key: 'vision_match.face_recognition',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable Face Recognition',
  description:
      'Recognize who is looking at the kiosk and show it in the Face sensor. '
      'Needs Face Detection on Ground Control.',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Face Recognition',
  dependsOn: 'vision_match.enabled',
  alsoDependsOn: 'vision_match.face_detection',
);

/// Confirm voices with faces: a voice under the recognition threshold is
/// taken for the person Face Recognition sees at the kiosk, when they are
/// also the closest voiceprint. Off by default: a guest talking while
/// someone enrolled stands at the kiosk can then be taken for them now and
/// then.
const visionMatchFaceConfirmsVoice = SettingDef<bool>(
  key: 'vision_match.face_confirms_voice',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Confirm voices with faces',
  description:
      "Accept a close voice match when the same person's face is recognized "
      'at the kiosk. Only the person with the closest voiceprint can be '
      'matched this way.',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Face Recognition',
  dependsOn: 'vision_match.face_recognition',
  alsoDependsOn: 'voice_match.enabled',
);

/// Vision Match > Recognition cards: a card with the person's picture and
/// name when someone arrives at the kiosk (RecognitionCards). Shown again
/// for the same person after [recognitionArrivalAway] away.
const visionMatchShowArrivals = SettingDef<bool>(
  key: 'vision_match.show_arrivals',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show arrivals',
  description:
      "Show a card with the person's picture and name when someone is "
      'recognized at the kiosk. It shows again for the same person after they '
      'have been away for a minute.',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Recognition cards',
  dependsOn: 'vision_match.face_recognition',
);

/// A small card each time a recognized face lets something through: the
/// kiosk PIN skipped, Lockdown Mode turned off, a voice confirmed.
const visionMatchShowActions = SettingDef<bool>(
  key: 'vision_match.show_actions',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show face actions',
  description:
      'Show a small card each time something on the kiosk changes because a '
      'face was recognized.',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Recognition cards',
  dependsOn: 'vision_match.face_recognition',
);

/// The corner both cards show in. While the camera preview shows, they show
/// beside it in the preview's corner instead.
const visionMatchCardPosition = SettingDef<String>(
  key: 'vision_match.card_position',
  type: SettingType.select,
  defaultValue: 'bottom_left',
  title: 'Card position',
  description:
      'The corner of the screen where both cards show. While the camera '
      'preview shows, they show next to it.',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Recognition cards',
  options: cornerOptions,
  optionLabels: cornerLabels,
  dependsOn: 'vision_match.face_recognition',
);

/// How long someone has to be out of view before their arrival card shows
/// again.
const recognitionArrivalAway = Duration(minutes: 1);

/// Vision Match > Used in other settings: rows to the settings outside
/// Ground Control that react to Face Recognition, with their value.
const visionMatchLinkUsersSwitch = SettingDef<String>(
  key: 'vision_match.link_users_switch',
  type: SettingType.string,
  defaultValue: '',
  title: 'Switch profile with Vision Match',
  description: 'Users & Roles > This Kiosk',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Used in other settings',
  dependsOn: 'vision_match.face_recognition',
  linksTo: 'users.vision_switch',
);

const visionMatchLinkFaceWho = SettingDef<String>(
  key: 'vision_match.link_face_who',
  type: SettingType.string,
  defaultValue: '',
  title: 'Detect faces',
  description: 'Screensaver > Face Detection > Ground Control Vision Match',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Used in other settings',
  dependsOn: 'vision_match.face_recognition',
  linksTo: 'screensaver.face_who',
);

const visionMatchLinkScreensaverLock = SettingDef<String>(
  key: 'vision_match.link_screensaver_lock',
  type: SettingType.string,
  defaultValue: '',
  title: 'Only allowed users dismiss it',
  description: 'Screensaver > Face Detection > Ground Control Vision Match',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Used in other settings',
  dependsOn: 'vision_match.face_recognition',
  linksTo: 'screensaver.face_lock',
);

const visionMatchLinkFaceDarkLooks = SettingDef<String>(
  key: 'vision_match.link_face_dark_looks',
  type: SettingType.string,
  defaultValue: '',
  title: 'Look for faces in the dark',
  description: 'Screensaver > Face Detection > Ground Control Vision Match',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Used in other settings',
  dependsOn: 'vision_match.face_detection',
  linksTo: 'screensaver.face_dark_looks',
);

const visionMatchLinkFaceLight = SettingDef<String>(
  key: 'vision_match.link_face_light',
  type: SettingType.string,
  defaultValue: '',
  title: 'Face light',
  description: 'Screensaver > Face Detection > Ground Control Vision Match',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Used in other settings',
  dependsOn: 'vision_match.face_recognition',
  linksTo: 'screensaver.face_light',
);

const visionMatchLinkKioskPin = SettingDef<String>(
  key: 'vision_match.link_kiosk_pin',
  type: SettingType.string,
  defaultValue: '',
  title: 'Skip PIN when an admin is recognized',
  description: 'Kiosk Mode > Ground Control Vision Match',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Used in other settings',
  dependsOn: 'vision_match.face_recognition',
  linksTo: 'kiosk.face_skip_pin',
);

const visionMatchLinkLockdownDisable = SettingDef<String>(
  key: 'vision_match.link_lockdown_disable',
  type: SettingType.string,
  defaultValue: '',
  title: 'Disable Lockdown Mode for allowed users',
  description: 'Lockdown Mode > Ground Control Vision Match',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Used in other settings',
  dependsOn: 'vision_match.face_recognition',
  linksTo: 'lockdown.face_disable',
);

const visionMatchLinkLockdownRelock = SettingDef<String>(
  key: 'vision_match.link_lockdown_relock',
  type: SettingType.string,
  defaultValue: '',
  title: 'Turn Lockdown Mode back on',
  description: 'Lockdown Mode > Ground Control Vision Match',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Used in other settings',
  dependsOn: 'vision_match.face_recognition',
  linksTo: 'lockdown.face_relock',
);

const visionMatchLinkCalendarFocus = SettingDef<String>(
  key: 'vision_match.link_calendar_focus',
  type: SettingType.string,
  defaultValue: '',
  title: 'Focus on who is at the kiosk',
  description: 'Calendar > Ground Control Vision Match',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Used in other settings',
  dependsOn: 'vision_match.face_recognition',
  linksTo: 'calendar.face_focus',
);

const visionMatchLinkTodoFocus = SettingDef<String>(
  key: 'vision_match.link_todo_focus',
  type: SettingType.string,
  defaultValue: '',
  title: 'Focus on who is at the kiosk',
  description: 'To-do > Ground Control Vision Match',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Used in other settings',
  dependsOn: 'vision_match.face_recognition',
  linksTo: 'todo.face_focus',
);

/// Show fingers gestures, on Ground Control.
const visionMatchHandGestures = SettingDef<bool>(
  key: 'vision_match.hand_gestures',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable Hand Gestures',
  description:
      'Run palm and fingers gestures detection on Ground Control. Disable to '
      'run on-device.',
  category: 'Ground Control',
  subpage: 'Vision Match',
  section: 'Hand Gestures',
  dependsOn: 'vision_match.enabled',
);

// Voice Match, with Ground Control: Recognition (who is talking), Trimming
// (other voices cut out between the user's words, and the command ends when
// they stop) and Isolation (other voices removed under their words too).

const voiceMatchEnabled = SettingDef<bool>(
  key: 'voice_match.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable Voice Match',
  description:
      'Who is talking, and only their voice in the command. Needs Ground '
      'Control.',
  category: 'Ground Control',
  subpage: 'Voice Match',
  dependsOn: 'voice.enabled',
  alsoDependsOn: 'ground_control.enabled',
);

/// Who this kiosk answers: anyone, or only users allowed on this kiosk under
/// Settings > Users & Roles.
const voiceMatchPolicy = SettingDef<String>(
  key: 'voice_match.policy',
  type: SettingType.select,
  defaultValue: 'anyone',
  title: 'Answer',
  description:
      'Choose who can use voice commands on this kiosk. Restricting to allowed '
      'users ignores the TV and unrecognized voices.',
  category: 'Ground Control',
  subpage: 'Voice Match',
  section: 'Recognition',
  options: ['anyone', 'allowed'],
  optionLabels: {
    'anyone': 'Anyone',
    'allowed': 'Allowed users on this kiosk',
  },
  normalizer: normalizeAllowedUsersOption,
  dependsOn: 'voice_match.enabled',
);

const voiceMatchRejected = SettingDef<String>(
  key: 'voice_match.rejected',
  type: SettingType.select,
  defaultValue: 'quiet',
  title: 'Voice not allowed',
  description: 'What happens when someone else says the wake word.',
  category: 'Ground Control',
  subpage: 'Voice Match',
  section: 'Recognition',
  options: ['quiet', 'chime'],
  optionLabels: {'quiet': 'Stay quiet', 'chime': 'Play the error chime'},
  dependsOn: 'voice_match.policy',
  dependsOnValue: 'allowed',
);

/// A Speaker text sensor on this kiosk's ESPHome device, for automations
/// and LLM agents (they read it with GetLiveContext on each turn).
const voiceMatchSpeakerSensor = SettingDef<bool>(
  key: 'voice_match.speaker_sensor',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Speaker sensor',
  description:
      'Adds a Speaker sensor to this kiosk in Home Assistant, for automations '
      'and agent instructions.',
  category: 'Ground Control',
  subpage: 'Voice Match',
  section: 'Recognition',
  dependsOn: 'voice_match.enabled',
);

const voiceMatchShowSpeaker = SettingDef<bool>(
  key: 'voice_match.show_speaker',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show who is talking',
  description:
      'Shows the person talking on the voice overlay, in their color. On a '
      'device with a light ring, the listening arc takes the color.',
  category: 'Ground Control',
  subpage: 'Voice Match',
  section: 'Recognition',
  dependsOn: 'voice_match.enabled',
);

const voiceMatchAllowEnroll = SettingDef<bool>(
  key: 'voice_match.allow_enroll',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Allow enrollment here',
  description:
      "Lets the Ground Control app record a person's voice with this kiosk's "
      'microphone. The kiosk shows the text to read, or the light ring '
      'shows the progress.',
  category: 'Ground Control',
  subpage: 'Voice Match',
  section: 'Recognition',
  dependsOn: 'voice_match.enabled',
);

/// Trimming: in follow mode Ground Control sends back only the user's
/// speech. The key predates the name.
const voiceMatchEndOnOtherVoice = SettingDef<bool>(
  key: 'voice_match.end_on_other_voice',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable Trimming',
  description:
      'Other voices, like a TV or other people, are cut out between the '
      'words of the person who said the wake word, and the command ends '
      'when they stop.',
  category: 'Ground Control',
  subpage: 'Voice Match',
  section: 'Trimming',
  dependsOn: 'voice_match.enabled',
);

/// The Wake Word Aligner: with Talk right after the wake word on, Ground
/// Control leaves the end of the wake word out of the command, when the
/// Wake Word Aligner is on in its own settings too. Sent with each Trimming
/// session as `wake_word_aligner`.
const voiceMatchWakeWordAligner = SettingDef<bool>(
  key: 'voice_match.wake_word_aligner',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable Wake Word Aligner',
  description:
      'The end of the wake word, like the "xa" of "Alexa", is left out of '
      'the command. Needs the Wake Word Aligner on in Ground Control.',
  category: 'Ground Control',
  subpage: 'Voice Match',
  section: 'Wake Word Aligner',
  dependsOn: 'voice_match.end_on_other_voice',
  alsoDependsOn: 'voice.seamless_wake',
);

/// Isolation: Ground Control also removes other voices under the user's
/// words, when Isolation is on in its own settings too. Sent with each
/// Trimming session as `isolation`.
const voiceMatchIsolation = SettingDef<bool>(
  key: 'voice_match.isolation',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable Isolation',
  description:
      'Other voices talking over the words of the person who said the wake '
      'word are removed too. The command waits for it once they stop. Needs '
      'Isolation on in Ground Control.',
  category: 'Ground Control',
  subpage: 'Voice Match',
  section: 'Isolation',
  dependsOn: 'voice_match.end_on_other_voice',
);

/// The mirrored selects by the key the kiosk's device gives each one.
const voiceHaSelectSettings = <String, SettingDef<String>>{
  'pipeline': voiceHaPipeline,
  'pipeline_2': voiceHaPipeline2,
  'vad_sensitivity': voiceHaVadSensitivity,
  'wake_word': voiceHaWakeWord,
  'wake_word_2': voiceHaWakeWord2,
};

const voiceWakeWordSensitivity = SettingDef<String>(
  key: 'voice.wake_word_sensitivity',
  type: SettingType.select,
  defaultValue: 'moderately',
  title: 'Wake word sensitivity',
  description: 'How easily the wake word triggers.',
  category: 'Voice Satellite',
  subpage: 'Wake Word',
  options: ['slightly', 'moderately', 'very'],
  optionLabels: {
    'slightly': 'Slightly sensitive',
    'moderately': 'Moderately sensitive',
    'very': 'Very sensitive',
  },
  dependsOn: 'voice.enabled',
);

/// Moves the wake words' gates between and past the Sensitivity presets,
/// see [wakeTuneFor]. Per device: how loud the wake word reaches the model
/// depends on the microphone. The presets stay a select because Home
/// Assistant's sensitivity entities offer only those three.
const voiceWakeWordFineTune = SettingDef<num>(
  key: 'voice.wake_word_fine_tune',
  type: SettingType.number,
  defaultValue: 0,
  min: -10,
  max: 10,
  step: 1,
  title: 'Fine-tune sensitivity',
  description:
      'Adjusts the wake word sensitivity in smaller steps. Raise it if you '
      'often have to repeat the wake word, lower it if it wakes by mistake.',
  category: 'Voice Satellite',
  subpage: 'Wake Word',
  perDevice: true,
  dependsOn: 'voice.enabled',
);

const voiceNoiseGate = SettingDef<bool>(
  key: 'voice.noise_gate',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Wake word noise gate',
  description: 'Skip wake word inference while the room is quiet, saving CPU.',
  category: 'Voice Satellite',
  subpage: 'Wake Word',
  dependsOn: 'voice.enabled',
);

const voiceStopWord = SettingDef<bool>(
  key: 'voice.stop_word',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Stop word interruption',
  description:
      'Listen for the stop word whenever there is something to interrupt.',
  category: 'Voice Satellite',
  subpage: 'Wake Word',
  dependsOn: 'voice.enabled',
);

/// [voiceWakeWordFineTune] for the stop word, which keeps a slider of its
/// own: a stop word that fires too easily cuts answers short, so raising
/// the wake words must not raise it too. Per device for the same reason.
const voiceStopWordFineTune = SettingDef<num>(
  key: 'voice.stop_word_fine_tune',
  type: SettingType.number,
  defaultValue: 0,
  min: -10,
  max: 10,
  step: 1,
  title: 'Fine-tune stop word sensitivity',
  description:
      'Adjusts the stop word sensitivity in smaller steps. Raise it if you '
      'often have to repeat the stop word, lower it if answers stop by '
      'mistake.',
  category: 'Voice Satellite',
  subpage: 'Wake Word',
  perDevice: true,
  dependsOn: 'voice.stop_word',
);

/// Kiosks that hear the same wake word settle which one answers: each
/// broadcasts how loud the wake word reached it and the loudest one goes on
/// while the others go back to listening. Off by default: a single kiosk
/// gains nothing and every wake would wait out the window.
const voiceWakeArbitration = SettingDef<bool>(
  key: 'voice.wake_arbitration',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable wake word arbitration',
  description:
      'When several kiosks hear the wake word, the closest one answers. '
      'Increases detection latency.',
  category: 'Voice Satellite',
  subpage: 'Wake Word',
  section: 'Wake Word Arbitration',
  dependsOn: 'voice.enabled',
);

/// How long a kiosk listens for the others' claims before it decides. It
/// has to cover the gap between the fastest and the slowest kiosk to detect
/// the same wake word plus the claim's trip over Wi-Fi, where access points
/// hold broadcast frames for sleeping clients: claims landed up to 325 ms
/// after detection between a Tab S8 and an Echo Show 8.
const voiceWakeArbitrationWindowMs = SettingDef<num>(
  key: 'voice.wake_arbitration_window_ms',
  type: SettingType.number,
  defaultValue: 400,
  title: 'Arbitration window',
  description:
      'How long to wait for the other kiosks. Raise it if a slower kiosk '
      'loses when it is closer.',
  category: 'Voice Satellite',
  subpage: 'Wake Word',
  section: 'Wake Word Arbitration',
  min: 100,
  max: 500,
  step: 50,
  unit: 'ms',
  dependsOn: 'voice.wake_arbitration',
);

/// Added to how loud this kiosk claims it heard a wake word. Hardware
/// that processes its microphone before the app sees it (a Portal Go's
/// array) hears a wake word far louder over its floor than a plain
/// microphone at the same distance, which no measurement here can undo.
/// It describes this kiosk's hardware, so it stays out of fleet syncs.
const voiceWakeArbitrationOffsetDb = SettingDef<num>(
  key: 'voice.wake_arbitration_offset_db',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Arbitration offset',
  description:
      'Added to how loud this kiosk heard the wake word. Raise it if this '
      'kiosk loses when it is closer, lower it if it answers from too far '
      'away.',
  category: 'Voice Satellite',
  subpage: 'Wake Word',
  section: 'Wake Word Arbitration',
  min: -30,
  max: 30,
  step: 1,
  unit: 'dB',
  dependsOn: 'voice.wake_arbitration',
  perDevice: true,
);

/// A plugin's voice skin: `plugin:` and the plugin's id. While that plugin
/// runs, it draws the turn and the overlay draws none of its own.
bool isPluginVoiceSkin(Object? value) =>
    value is String &&
    RegExp(r'^plugin:[a-z][a-z0-9_-]{0,63}$').hasMatch(value);

const _voiceSkins = [
  'kiosk-satellite',
  'aurora',
  'default',
  'google-home',
  'home-assistant',
  'alexa',
  'siri',
  'retro-terminal',
  'waveform',
  'lens-flares',
  'ink-blobs',
  'jarvis',
  'kitt',
  'hal-9000',
  'voice-only',
];

const _voiceSkinLabels = {
  'kiosk-satellite': 'Kiosk Satellite',
  'aurora': 'Aurora',
  'default': 'Default',
  'google-home': 'Google Home',
  'home-assistant': 'Home Assistant',
  'alexa': 'Alexa',
  'siri': 'Siri',
  'retro-terminal': 'Retro Terminal',
  'waveform': 'Waveform',
  'lens-flares': 'Lens Flares',
  'ink-blobs': 'Ink Blobs',
  'jarvis': 'Jarvis',
  'kitt': 'KITT',
  'hal-9000': 'HAL 9000',
  'voice-only': 'Voice Only',
};

const voiceSkin = SettingDef<String>(
  key: 'voice.skin',
  type: SettingType.select,
  defaultValue: 'kiosk-satellite',
  title: 'Assistant 1 skin',
  description: 'The look of the overlay when Assistant 1 answers.',
  category: 'Voice Satellite',
  subpage: 'Appearance',
  options: _voiceSkins,
  optionLabels: _voiceSkinLabels,
  dependsOn: 'voice.enabled',
);

/// The skin of a turn Assistant 2 answers: one that wake word 2 starts,
/// or a vs_show on pipeline 2. Every other turn wears [voiceSkin].
const voiceSkin2 = SettingDef<String>(
  key: 'voice.skin_2',
  type: SettingType.select,
  defaultValue: 'kiosk-satellite',
  title: 'Assistant 2 skin',
  description: 'The look of the overlay when Assistant 2 answers.',
  category: 'Voice Satellite',
  subpage: 'Appearance',
  options: _voiceSkins,
  optionLabels: _voiceSkinLabels,
  dependsOn: 'voice.enabled',
);

/// The Skin setting of [assistant], 1 or 2.
SettingDef<String> voiceSkinOf(int assistant) =>
    assistant == 2 ? voiceSkin2 : voiceSkin;

/// Whether [key] is a Skin setting, which also takes plugin skins.
bool isVoiceSkinSetting(String key) =>
    key == voiceSkin.key || key == voiceSkin2.key;

const voiceTheme = SettingDef<String>(
  key: 'voice.theme',
  type: SettingType.select,
  defaultValue: 'auto',
  title: 'Theme',
  description: 'Auto follows the Home Assistant theme.',
  category: 'Voice Satellite',
  subpage: 'Appearance',
  options: ['auto', 'light', 'dark'],
  optionLabels: {'auto': 'Auto', 'light': 'Light', 'dark': 'Dark'},
  dependsOn: 'voice.enabled',
);

/// Where the assistant shows: the full screen overlay, or a bubble docked
/// over the dashboard, which leaves it visible and usable. Assist turns and
/// realtime conversations alike.
const voiceOverlayMode = SettingDef<String>(
  key: 'voice.overlay_mode',
  type: SettingType.select,
  defaultValue: 'full',
  title: 'Overlay mode',
  description:
      'Docked shows a small bubble over the dashboard. It does not show '
      'rich results such as images, weather or videos.',
  category: 'Voice Satellite',
  subpage: 'Appearance',
  options: ['full', 'docked'],
  optionLabels: {'full': 'Full screen', 'docked': 'Docked'},
  dependsOn: 'voice.enabled',
);

/// The docked bubble's position as "x,y" fractions of the free area.
/// Saved by dragging it and kept local to this device.
const voiceDockPosition = SettingDef<String>(
  key: 'voice.dock_position',
  type: SettingType.string,
  defaultValue: '0.5,1',
  title: 'Docked bubble position',
  description: 'Saved position of the docked bubble.',
  category: 'Voice Satellite',
  hidden: true,
  perDevice: true,
);

/// The overlay's backdrop opacity in percent; -1 keeps the skin's own.
const voiceBackgroundOpacity = SettingDef<num>(
  key: 'voice.background_opacity',
  type: SettingType.number,
  defaultValue: -1,
  title: 'Background',
  description: 'How much of the dashboard shows through. Skin default at -1.',
  category: 'Voice Satellite',
  subpage: 'Appearance',
  min: -1,
  max: 100,
  step: 1,
  unit: '%',
  dependsOn: 'voice.enabled',
);

const voiceTextScale = SettingDef<num>(
  key: 'voice.text_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Text size',
  description: 'The size of the overlay text.',
  category: 'Voice Satellite',
  subpage: 'Appearance',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
  dependsOn: 'voice.enabled',
);

const voiceReactiveBar = SettingDef<bool>(
  key: 'voice.reactive_bar',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Reactive activity bar',
  description: 'The bar follows your voice and the answer.',
  category: 'Voice Satellite',
  subpage: 'Appearance',
  dependsOn: 'voice.enabled',
);

/// Appearance > Ground Control Voice Match: what the overlay shows of the
/// person talking while Show who is talking ([voiceMatchShowSpeaker]) is on.
const voiceShowSpeakerName = SettingDef<bool>(
  key: 'voice.show_speaker_name',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show speaker name',
  description: 'The name of the person talking before their command.',
  category: 'Voice Satellite',
  subpage: 'Appearance',
  section: 'Ground Control Voice Match',
  dependsOn: 'voice.enabled',
  alsoDependsOn: 'voice_match.show_speaker',
  groundControl: 'voice',
);

const voiceShowSpeakerPicture = SettingDef<bool>(
  key: 'voice.show_speaker_picture',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show speaker profile picture',
  description:
      'Their Home Assistant picture or their initial, with a border in their '
      'color.',
  category: 'Voice Satellite',
  subpage: 'Appearance',
  section: 'Ground Control Voice Match',
  dependsOn: 'voice.enabled',
  alsoDependsOn: 'voice_match.show_speaker',
  groundControl: 'voice',
);

const voiceShowCommand = SettingDef<bool>(
  key: 'voice.show_command',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show what you said',
  description: 'Your command above the answer.',
  category: 'Voice Satellite',
  subpage: 'Conversation',
  section: 'On screen',
  dependsOn: 'voice.enabled',
);

const voiceShowAnswer = SettingDef<bool>(
  key: 'voice.show_answer',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show the answer',
  description: 'The answer as it is spoken.',
  category: 'Voice Satellite',
  subpage: 'Conversation',
  section: 'On screen',
  dependsOn: 'voice.enabled',
);

const voiceShowTools = SettingDef<bool>(
  key: 'voice.show_tools',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show tool use',
  description: 'A line for each action the assistant takes.',
  category: 'Voice Satellite',
  subpage: 'Conversation',
  section: 'On screen',
  dependsOn: 'voice.enabled',
);

const voiceHideSentimentTags = SettingDef<bool>(
  key: 'voice.hide_sentiment_tags',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Hide sentiment tags',
  description: 'Leave out tags like [happy] that some assistants add.',
  category: 'Voice Satellite',
  subpage: 'Conversation',
  section: 'On screen',
  dependsOn: 'voice.enabled',
);

const voiceAnswerLinger = SettingDef<num>(
  key: 'voice.answer_linger',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Keep the answer on screen',
  description: 'After the answer is spoken.',
  category: 'Voice Satellite',
  subpage: 'Conversation',
  section: 'How long it stays',
  min: 0,
  max: 15,
  step: 1,
  unit: 's',
  dependsOn: 'voice.enabled',
);

const voiceResultsLinger = SettingDef<num>(
  key: 'voice.results_linger',
  type: SettingType.number,
  defaultValue: 30,
  title: 'Keep results on screen',
  description:
      'Images, weather and other results. 0 keeps them until you dismiss '
      'them.',
  category: 'Voice Satellite',
  subpage: 'Conversation',
  section: 'How long it stays',
  min: 0,
  max: 180,
  step: 5,
  unit: 's',
  dependsOn: 'voice.enabled',
);

const voiceAnnouncementLinger = SettingDef<num>(
  key: 'voice.announcement_linger',
  type: SettingType.number,
  defaultValue: 5,
  title: 'Announcement time',
  description: 'After an announcement is spoken.',
  category: 'Voice Satellite',
  subpage: 'Conversation',
  section: 'How long it stays',
  min: 1,
  max: 60,
  step: 1,
  unit: 's',
  dependsOn: 'voice.enabled',
);

/// Companion screen mode: this kiosk stops being a voice satellite and
/// shows the voice sessions of the kiosk that invited it instead. No
/// microphone, no wake word and no Assist satellite in Home Assistant.
///
/// Nothing declares a dependency on it: the rows it hides are hidden by
/// hand on both settings UIs, so flipping it never re-renders the page.
const voiceCompanionMode = SettingDef<bool>(
  key: 'voice.companion_mode',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable companion screen mode',
  description:
      'Display Voice Satellite sessions of another kiosk on this screen '
      'instead of running Voice Satellite here.',
  category: 'Voice Satellite',
  subpage: 'Companion screens',
  dependsOn: 'voice.enabled',
  perDevice: true,
);

/// The Voice Satellite settings a companion screen hides: the kiosk whose
/// session it is decides them. Everything else a companion screen hides is
/// a whole page or a row of the Voice Satellite page, by hand on both UIs.
const companionHiddenSettings = {
  'voice.answer_linger',
  'voice.results_linger',
  'voice.announcement_linger',
};

/// Every companion screen setting. All of it belongs to the device: Fleet
/// never syncs it and a clone of the kiosk does not take it along.
const companionSettings = {
  'voice.companion_mode',
  'voice.companion_of',
  'voice.companion_invite',
  'voice.companion_screens',
};

/// The kiosk this companion screen shows, JSON `{id, name, address, port,
/// tls, nonce, at}`; empty for none. The nonce of the accepted invitation
/// is what the stream presents to it.
const voiceCompanionOf = SettingDef<String>(
  key: 'voice.companion_of',
  type: SettingType.string,
  defaultValue: '',
  title: 'Companion of',
  description: 'Internal: the kiosk this companion screen shows.',
  category: 'Voice Satellite',
  hidden: true,
  perDevice: true,
  secret: true,
);

/// The invitation waiting on this companion screen, JSON `{nonce, from:
/// {id, name, address, port, tls}, at, status}`: pending until answered,
/// then accepted or declined until the inviting kiosk has read the answer.
const voiceCompanionInvite = SettingDef<String>(
  key: 'voice.companion_invite',
  type: SettingType.string,
  defaultValue: '',
  title: 'Companion screen invitation',
  description: 'Internal: the invitation waiting for an answer.',
  category: 'Voice Satellite',
  hidden: true,
  perDevice: true,
  secret: true,
);

/// The companion screens of this kiosk, JSON list of `{id, name, address,
/// port, tls, nonce, status, addedAt}` with status `pending`, `accepted`,
/// `declined` or `left`.
const voiceCompanionScreens = SettingDef<String>(
  key: 'voice.companion_screens',
  type: SettingType.string,
  defaultValue: '',
  title: 'Companion screens',
  description: 'Internal: the kiosks that show this one\'s voice sessions.',
  category: 'Voice Satellite',
  hidden: true,
  perDevice: true,
  secret: true,
);

/// The master switch for timers on this kiosk. Off, the ESPHome voice
/// assistant stops offering timers, so Home Assistant's timer intents and
/// its LLM timer tools leave this kiosk to your own setup (issue #1508).
/// The Timers view, the pills, shared timers and the timer entities and
/// actions go with it. Home Assistant reads the feature at connect, so a
/// flip restarts the ESPHome server.
const timersEnabled = SettingDef<bool>(
  key: 'timers.enabled',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable timers',
  description: 'Set timers on this kiosk by voice and by hand.',
  category: 'Timers',
);

/// The picks of [timersDisplay].
const timersDisplayView = 'view';
const timersDisplayPills = 'pills';
const timersDisplayNone = 'none';

/// How timers show on this kiosk: the full screen Timers view that opens by
/// itself, the floating pills or Audio only, which draws nothing (issue
/// #1808). With Audio only, a timer still runs, rings and answers to the
/// stop word, and the Timers view still opens by hand. That is for a dashboard that draws the timers
/// itself through the JS API. It replaced the Show timers as pills switch:
/// [SettingsManager] rewrites a stored or imported switch to the matching
/// pick.
const timersDisplay = SettingDef<String>(
  key: 'timers.display',
  type: SettingType.select,
  defaultValue: timersDisplayView,
  title: 'Show timers as',
  description:
      'How timers show on screen. With Audio only, they ring and show '
      'nothing.',
  category: 'Timers',
  options: [timersDisplayView, timersDisplayPills, timersDisplayNone],
  optionLabels: {
    timersDisplayView: 'Full screen view',
    timersDisplayPills: 'Pills',
    timersDisplayNone: 'Audio only',
  },
  dependsOn: 'timers.enabled',
);

/// The Show timers as pills switch [timersDisplay] replaced, as the pick
/// it stands for.
const timersRetiredPillsKey = 'voice.timer_pills';
String timersDisplayFromSwitch(bool pills) =>
    pills ? timersDisplayPills : timersDisplayView;

const voiceTimerNameInPill = SettingDef<bool>(
  key: 'voice.timer_name_in_pill',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show the timer name',
  description: 'The name beside the time in a pill.',
  category: 'Timers',
  subpage: 'Pills',
  dependsOn: 'timers.display',
  dependsOnValue: timersDisplayPills,
  alsoDependsOn: 'voice.enabled',
);

/// The pills draw for both runtimes (the dashboard's integration pushes
/// its timers to the same overlay), so this row shows for both.
const voiceTimerPillScale = SettingDef<num>(
  key: 'voice.timer_pill_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Timer pill scale',
  description: 'The size of the timer pills.',
  category: 'Timers',
  subpage: 'Pills',
  min: 50,
  max: 300,
  step: 5,
  unit: '%',
  dependsOn: 'timers.display',
  dependsOnValue: timersDisplayPills,
);

const voiceTimerAlertPill = SettingDef<bool>(
  key: 'voice.timer_alert_pill',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show finished timer pills',
  description: 'Tap the pill to stop the alert.',
  category: 'Timers',
  subpage: 'Pills',
  dependsOn: 'timers.display',
  dependsOnValue: timersDisplayPills,
  alsoDependsOn: 'voice.enabled',
);

const voiceMuteTimers = SettingDef<bool>(
  key: 'voice.mute_timers',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Mute timer alerts',
  description: 'Show the alert without the sound.',
  category: 'Timers',
  subpage: 'When a timer ends',
  section: 'When a timer ends',
  dependsOn: 'voice.enabled',
  alsoDependsOn: 'timers.enabled',
);

/// The choices of Silence after and Dismiss after, in seconds. 0 never
/// does it.
const _timerAlertLimits = [
  '0',
  '15',
  '30',
  '60',
  '120',
  '300',
  '600',
  '900',
  '1800',
];
const _timerAlertLimitLabels = {
  '0': 'Never',
  '15': '15 seconds',
  '30': '30 seconds',
  '60': '1 minute',
  '120': '2 minutes',
  '300': '5 minutes',
  '600': '10 minutes',
  '900': '15 minutes',
  '1800': '30 minutes',
};

/// How long a finished timer rings before the sound stops. The alert stays
/// on screen until it is dismissed. It counts from the last timer that
/// finished, and covers the timers other kiosks share too.
const timersSilenceAfter = SettingDef<String>(
  key: 'timers.silence_after',
  type: SettingType.select,
  defaultValue: '0',
  title: 'Silence after',
  description: 'The finished timer stays on screen until it is dismissed.',
  category: 'Timers',
  subpage: 'When a timer ends',
  section: 'When a timer ends',
  dependsOn: 'timers.enabled',
  options: _timerAlertLimits,
  optionLabels: _timerAlertLimitLabels,
);

/// How long this kiosk's own finished timers stay before they are
/// dismissed as a tap on Dismiss does. A timer another kiosk shares
/// follows the setting of the kiosk it came from.
const timersDismissAfter = SettingDef<String>(
  key: 'timers.dismiss_after',
  type: SettingType.select,
  defaultValue: '0',
  title: 'Dismiss after',
  description: 'Clears a finished timer as if Dismiss was tapped.',
  category: 'Timers',
  subpage: 'When a timer ends',
  section: 'When a timer ends',
  dependsOn: 'timers.enabled',
  options: _timerAlertLimits,
  optionLabels: _timerAlertLimitLabels,
);

const voiceTimerNameOnAlert = SettingDef<bool>(
  key: 'voice.timer_name_on_alert',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show the name on the alert',
  description: 'The timer name under the alert.',
  category: 'Timers',
  subpage: 'Pills',
  dependsOn: 'voice.timer_alert_pill',
);

const voiceTimerSpeak = SettingDef<bool>(
  key: 'voice.timer_speak',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Speak when a timer ends',
  description: 'Say a phrase between the alert sounds.',
  category: 'Timers',
  subpage: 'When a timer ends',
  section: 'When a timer ends',
  dependsOn: 'voice.enabled',
  alsoDependsOn: 'timers.enabled',
);

const voiceTimerPhrase = SettingDef<String>(
  key: 'voice.timer_phrase',
  type: SettingType.string,
  defaultValue: 'Your timer is up.',
  title: 'Phrase',
  description: 'Spoken for a timer without a name.',
  category: 'Timers',
  subpage: 'When a timer ends',
  section: 'When a timer ends',
  dependsOn: 'voice.timer_speak',
);

const voiceTimerNamedPhrase = SettingDef<String>(
  key: 'voice.timer_named_phrase',
  type: SettingType.string,
  defaultValue: 'Your {name} timer is up.',
  title: 'Phrase for named timers',
  description: '{name} is replaced with the timer name.',
  category: 'Timers',
  subpage: 'When a timer ends',
  section: 'When a timer ends',
  dependsOn: 'voice.timer_speak',
);

/// Whether a timer that starts opens the full screen timers view. Off, the
/// view waits for the near completion mark or the finish. The view opens
/// by itself only with Show timers as on Full screen view, so the row shows
/// with that pick alone.
const timersShowOnStart = SettingDef<bool>(
  key: 'timers.show_on_start',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show Timers view when a timer starts',
  description: 'Open the Timers view each time a timer is started.',
  category: 'Timers',
  subpage: 'Full screen view',
  dependsOn: 'timers.display',
  dependsOnValue: timersDisplayView,
);

/// Show Timers view when near completion: how long before a running timer
/// ends the full screen timers view comes back, for someone who closed it
/// or moved to another view after the timer started. The row shows only
/// with Show timers as on Full screen view.
const timersShowBeforeEnd = SettingDef<num>(
  key: 'timers.show_before_end',
  type: SettingType.number,
  defaultValue: 60,
  title: 'Show Timers view when near completion',
  description: 'How long before a timer ends the Timers view opens.',
  category: 'Timers',
  subpage: 'Full screen view',
  min: 30,
  max: 300,
  step: 30,
  unit: 's',
  dependsOn: 'timers.display',
  dependsOnValue: timersDisplayView,
);

/// Keeps the screensaver from starting while the timers view is open with
/// a running timer on it. Off, only a timer near its end or finished holds
/// the screensaver. The row shows only with Show timers as on Full screen
/// view.
const timersPauseScreensaver = SettingDef<bool>(
  key: 'timers.pause_screensaver',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Pause screensaver while a timer runs',
  description:
      'Keep the screensaver from starting while the Timers view shows a '
      'running timer.',
  category: 'Timers',
  subpage: 'Full screen view',
  dependsOn: 'timers.display',
  dependsOnValue: timersDisplayView,
);

/// The size of the names, buttons and other timers in the full screen
/// Timers view (issue #1544). The time of the first timer takes the room
/// they leave. On a small screen the view grows them only as far as the
/// room allows, so the time stays large and nothing overlaps. Unlike the
/// rows above, it applies with every Show timers as pick: the view still
/// opens from the menu, a gesture or Compass.
const timersViewScale = SettingDef<num>(
  key: 'timers.view_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Timers view scale',
  description: 'The size of the timer names and buttons in the Timers view.',
  category: 'Timers',
  min: 75,
  max: 200,
  step: 5,
  unit: '%',
  dependsOn: 'timers.enabled',
);

/// The kiosk menu's Timers row: a link to Drawer menu items, which decides
/// every row, as on the Alarms page.
const timersMenu = SettingDef<bool>(
  key: 'timers.menu',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Timers',
  dependsOn: 'timers.enabled',
  linksTo: 'ui.drawer_items',
);

/// The Home Assistant text to speech entity that speaks the timer phrase;
/// empty picks the first one Home Assistant has. Picked from the list,
/// never typed, like the Alarms engine.
const timersTtsEngine = SettingDef<String>(
  key: 'timers.tts_engine',
  type: SettingType.string,
  defaultValue: '',
  title: 'Text to speech engine',
  description: 'The Home Assistant text to speech entity that speaks timers.',
  category: 'Timers',
  subpage: 'When a timer ends',
  section: 'Text to Speech',
  dependsOn: 'voice.timer_speak',
  placeholder: 'First available',
);

/// The language timers are spoken in, the Alarms language's twin.
const timersTtsLanguage = SettingDef<String>(
  key: 'timers.tts_language',
  type: SettingType.string,
  defaultValue: '',
  title: 'Language',
  description: 'The language timers are spoken in.',
  category: 'Timers',
  subpage: 'When a timer ends',
  section: 'Text to Speech',
  dependsOn: 'timers.tts_engine',
  dependsOnValue: {'ne': ''},
  placeholder: 'Default',
);

/// The voice timers are spoken with, the Alarms voice's twin.
const timersTtsVoice = SettingDef<String>(
  key: 'timers.tts_voice',
  type: SettingType.string,
  defaultValue: '',
  title: 'Voice',
  description: 'The voice that speaks timers.',
  category: 'Timers',
  subpage: 'When a timer ends',
  section: 'Text to Speech',
  dependsOn: 'timers.tts_engine',
  dependsOnValue: {'ne': ''},
  placeholder: 'Default',
);

/// Shared timers: this kiosk's timers also run on the kiosks it picks.
const voiceTimersShare = SettingDef<bool>(
  key: 'voice.timers_share',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Share timers',
  description: 'Timers started on this kiosk also run on the kiosks you pick.',
  category: 'Timers',
  subpage: 'Shared timers',
  section: 'Shared timers',
  dependsOn: 'voice.enabled',
  alsoDependsOn: 'timers.enabled',
);

/// The kiosks this one shares its timers with: a JSON list of
/// `{id, name}`, the ids the discovery knows them by. Each kiosk picks its
/// own, so it never travels with a fleet profile.
const voiceTimersShareWith = SettingDef<String>(
  key: 'voice.timers_share_with',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Share with',
  description: 'The kiosks that show and ring the timers of this one.',
  category: 'Timers',
  subpage: 'Shared timers',
  section: 'Shared timers',
  dependsOn: 'voice.timers_share',
  perDevice: true,
);

const voiceTimersReceive = SettingDef<bool>(
  key: 'voice.timers_receive',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show shared timers',
  description: 'Timers shared by other kiosks show and ring here.',
  category: 'Timers',
  subpage: 'Shared timers',
  section: 'Shared timers',
  dependsOn: 'timers.enabled',
);

const voiceWakeSound = SettingDef<bool>(
  key: 'voice.wake_sound',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Play chimes',
  description: 'The wake, done and error sounds.',
  category: 'Voice Satellite',
  subpage: 'Chimes',
  dependsOn: 'voice.enabled',
);

// Sounds stored on this kiosk, shared by the device and Remote Admin.
const voiceChimeWake = SettingDef<String>(
  key: 'voice_chimes.wake',
  type: SettingType.string,
  defaultValue: '',
  title: 'Wake sound',
  description: 'Plays when Voice Satellite starts listening.',
  category: 'Voice Satellite',
  subpage: 'Chimes',
  perDevice: true,
  validator: validateNotificationSound,
);

const voiceChimeDone = SettingDef<String>(
  key: 'voice_chimes.done',
  type: SettingType.string,
  defaultValue: '',
  title: 'Done sound',
  description: 'Plays when a voice interaction finishes.',
  category: 'Voice Satellite',
  subpage: 'Chimes',
  perDevice: true,
  validator: validateNotificationSound,
);

const voiceChimeError = SettingDef<String>(
  key: 'voice_chimes.error',
  type: SettingType.string,
  defaultValue: '',
  title: 'Error sound',
  description: 'Plays when a voice interaction fails.',
  category: 'Voice Satellite',
  subpage: 'Chimes',
  perDevice: true,
  validator: validateNotificationSound,
);

const voiceChimeTimer = SettingDef<String>(
  key: 'voice_chimes.alert',
  type: SettingType.string,
  defaultValue: '',
  title: 'Timer sound',
  description: 'Repeats when a timer finishes until you dismiss it.',
  category: 'Timers',
  subpage: 'When a timer ends',
  section: 'When a timer ends',
  dependsOn: 'timers.enabled',
  perDevice: true,
  validator: validateNotificationSound,
);

const voiceChimeAnnounce = SettingDef<String>(
  key: 'voice_chimes.announce',
  type: SettingType.string,
  defaultValue: '',
  title: 'Announcement sound',
  description:
      'Plays before a Voice Satellite announcement unless it supplies its own sound.',
  category: 'Voice Satellite',
  subpage: 'Chimes',
  perDevice: true,
  validator: validateNotificationSound,
);

const voiceChimeSettings = <String, SettingDef<String>>{
  'wake': voiceChimeWake,
  'done': voiceChimeDone,
  'error': voiceChimeError,
  'alert': voiceChimeTimer,
  'announce': voiceChimeAnnounce,
};

// Each chime's level as a share of the assistant volume (issue #998), so a
// loud custom sound can sit under the voice responses.
const voiceChimeWakeVolume = SettingDef<num>(
  key: 'voice_chimes.wake_volume',
  type: SettingType.number,
  defaultValue: 100,
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  title: 'Wake sound volume',
  description: 'A share of the assistant volume.',
  category: 'Voice Satellite',
  subpage: 'Chimes',
);

const voiceChimeDoneVolume = SettingDef<num>(
  key: 'voice_chimes.done_volume',
  type: SettingType.number,
  defaultValue: 100,
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  title: 'Done sound volume',
  description: 'A share of the assistant volume.',
  category: 'Voice Satellite',
  subpage: 'Chimes',
);

const voiceChimeErrorVolume = SettingDef<num>(
  key: 'voice_chimes.error_volume',
  type: SettingType.number,
  defaultValue: 100,
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  title: 'Error sound volume',
  description: 'A share of the assistant volume.',
  category: 'Voice Satellite',
  subpage: 'Chimes',
);

const voiceChimeTimerVolume = SettingDef<num>(
  key: 'voice_chimes.alert_volume',
  type: SettingType.number,
  defaultValue: 100,
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  title: 'Timer sound volume',
  description: 'A share of the assistant volume.',
  category: 'Timers',
  subpage: 'When a timer ends',
  section: 'When a timer ends',
  dependsOn: 'timers.enabled',
);

/// The timer sound and the spoken phrase on Android's alarm stream (issue
/// #2157), the timers' own [notificationsAlarmStream]: a kiosk left quiet
/// after the morning radio still has to be heard over the cooking. Neither
/// the master volume nor the assistant volume reaches them there, so Timer
/// sound volume is the whole of their loudness. Off by default: a kiosk
/// turned down keeps its timers turned down.
const timersAlarmStream = SettingDef<bool>(
  key: 'timers.alarm_stream',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Ignore master volume',
  description:
      'Play the timer sound and the phrase on the alarm stream. Only Timer '
      'sound volume then sets how loud they are.',
  category: 'Timers',
  subpage: 'When a timer ends',
  section: 'When a timer ends',
  dependsOn: 'timers.enabled',
);

const voiceChimeAnnounceVolume = SettingDef<num>(
  key: 'voice_chimes.announce_volume',
  type: SettingType.number,
  defaultValue: 100,
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  title: 'Announcement sound volume',
  description: 'A share of the assistant volume.',
  category: 'Voice Satellite',
  subpage: 'Chimes',
);

const voiceChimeVolumes = <String, SettingDef<num>>{
  'wake': voiceChimeWakeVolume,
  'done': voiceChimeDoneVolume,
  'error': voiceChimeErrorVolume,
  'alert': voiceChimeTimerVolume,
  'announce': voiceChimeAnnounceVolume,
};

// Hidden: rendered as hand-built dropdowns (device settings screen and the
// remote UI both) because the option lists are live hardware, not constants.
// Value is AudioRouting's stable selector "type|address|name"; empty means
// automatic (Android routes).
const audioMicDevice = SettingDef<String>(
  key: 'audio.mic_device',
  type: SettingType.string,
  defaultValue: '',
  title: 'Microphone',
  description:
      'The microphone wake word detection and voice turns capture from.',
  category: 'Screen & Audio',
  hidden: true,
  perDevice: true,
);

const audioSpeakerDevice = SettingDef<String>(
  key: 'audio.speaker_device',
  type: SettingType.string,
  defaultValue: '',
  title: 'Speaker',
  description:
      'Output for Voice Satellite sounds; media playback follows the system '
      'route.',
  category: 'Screen & Audio',
  hidden: true,
  perDevice: true,
);

// ── Home Assistant ─────────────────────────────────────────────────────

const haUrl = SettingDef<String>(
  key: 'ha.url',
  type: SettingType.string,
  defaultValue: '',
  title: 'Home Assistant base URL',
  description:
      'e.g. https://homeassistant.local:8123, without a dashboard path.',
  category: 'Home Assistant',
  validator: validateBaseUrl,
  normalizer: normalizeBaseUrlSetting,
);

const haToken = SettingDef<String>(
  key: 'ha.token',
  type: SettingType.password,
  defaultValue: '',
  title: 'Long-lived access token',
  description: 'Created under your HA profile → Security.',
  category: 'Home Assistant',
  secret: true,
);

// Hidden: edited on Settings > Device > TLS and mTLS (both device and remote
// admin). Master switch to enable or disable outbound mTLS without removing
// the stored client certificate.
const haMtlsEnabled = SettingDef<bool>(
  key: 'ha.mtls_enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable mTLS',
  description:
      'Present the client certificate to configured hosts that request mutual TLS.',
  category: 'Home Assistant',
  hidden: true,
);

// Hidden: edited on Settings > Device > TLS and mTLS (both device and remote
// admin). Controls whether the Home Assistant HTTPS host automatically
// receives the device's mTLS client certificate.
const haMtlsUseForHa = SettingDef<bool>(
  key: 'ha.mtls_use_for_ha',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Use for Home Assistant',
  description:
      'Present this certificate when connecting to Home Assistant over HTTPS.',
  category: 'Home Assistant',
  hidden: true,
);

// Hidden: edited on Settings > Device > TLS and mTLS (both device and remote
// admin). Additional hostnames or wildcard domains (such as *.example.com or
// ma.example.com) behind mTLS that receive the client certificate.
const haMtlsHosts = SettingDef<String>(
  key: 'ha.mtls_hosts',
  type: SettingType.string,
  defaultValue: '',
  title: 'Additional hosts',
  description:
      'Other hosts behind mTLS, such as *.example.com or ma.example.com.',
  category: 'Home Assistant',
  hidden: true,
  validator: validateMtlsHosts,
  normalizer: normalizeMtlsHostsSetting,
);

/// Sign the dashboard in with the long-lived access token the app already
/// holds: the token is seeded as the frontend's session (localStorage
/// `hassTokens`, see ha_session_script.dart) at document start, so a fresh
/// kiosk never shows the Home Assistant login form. A login someone did by
/// hand always wins over the seed; a session the seed wrote for an earlier
/// token is replaced when the token changes. Turning this off removes the
/// seeded session, so the dashboard shows the login form; a login done by
/// hand stays.
const haAutoLogin = SettingDef<bool>(
  key: 'ha.auto_login',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Log in automatically',
  description:
      'Sign in to the dashboard with the access token above instead of '
      'showing the Home Assistant login page.',
  category: 'Home Assistant',
);

// Hidden: the Custom Pages page in both settings surfaces owns this value,
// a JSON array of {name, path} for the person's own HTML pages under
// /local/ (see custom_pages.dart). The pickers offer them as one more
// dashboard. No subpage: both UIs place that page's entry row by hand,
// under the Default dashboard card.
const haCustomPages = SettingDef<String>(
  key: 'ha.custom_pages',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Custom Pages',
  description:
      'Your own HTML pages from the Home Assistant www folder or another '
      'server.',
  category: 'Home Assistant',
  hidden: true,
);

// Hidden: drawn by hand as the first row of the Custom Pages page on both
// surfaces. Lets custom pages open Home Assistant sockets through the
// kiosk's own connection (kioskSatellite.ha, see page_ha_socket.dart).
const haCustomPagesSocket = SettingDef<bool>(
  key: 'ha.custom_pages_socket',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Share Home Assistant connection',
  description:
      "Custom pages talk to Home Assistant through the kiosk's connection, "
      'with no token in the page.',
  category: 'Home Assistant',
  hidden: true,
);

const haKioskMode = SettingDef<bool>(
  key: 'ha.kiosk_mode',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'HA kiosk mode',
  description:
      'Hide the Home Assistant header and sidebar. Applies immediately.',
  category: 'Home Assistant',
  section: 'User Interface',
  subpage: 'User Interface',
);

// What kiosk mode actually hides. Both default on (the classic full
// kiosk), but they are separate choices: plenty of dashboards use the
// header tabs as their only navigation.
const haKioskHideHeader = SettingDef<bool>(
  key: 'ha.kiosk_hide_header',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Hide the header',
  description:
      'Hide the dashboard toolbar and view tabs while HA kiosk mode is '
      'on. Leave off if you switch views from the header.',
  category: 'Home Assistant',
  section: 'User Interface',
  subpage: 'User Interface',
);

const haKioskHideSidebar = SettingDef<bool>(
  key: 'ha.kiosk_hide_sidebar',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Hide the sidebar',
  description: 'Hide the navigation sidebar while HA kiosk mode is on.',
  category: 'Home Assistant',
  section: 'User Interface',
  subpage: 'User Interface',
);

/// Where the kiosk menu's HA Kiosk Mode row had its own switch. A link to
/// Drawer menu items now (issue #1194), which decides every row.
const haKioskMenu = SettingDef<bool>(
  key: 'ha.kiosk_menu',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Home Assistant',
  section: 'User Interface',
  subpage: 'User Interface',
  linksTo: 'ui.drawer_items',
);

/// Swipe navigation between the current dashboard's views (in-page script,
/// see carousel_script.dart), the twin of [nativeDashboardsCarousel]. The
/// natural companion to hiding the header: on a small screen the view tabs
/// are the last navigation left, and this gives their job to the whole
/// screen instead. Past the first or last view the swipe is Compass's.
const haDashboardCarousel = SettingDef<bool>(
  key: 'ha.dashboard_carousel',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable dashboard carousel',
  description:
      'Swipe left or right on the dashboard to move between its views. '
      'Swipes on sliders, maps and scrolling cards are left alone.',
  category: 'Home Assistant',
  section: 'User Interface',
  subpage: 'User Interface',
);

/// Carousel priority over gesture-handling cards (#238). By default a
/// swipe that starts on a media element or a card that handles swipes
/// itself is never claimed, which makes a fullscreen camera card (a
/// fullscreen video under the finger) a dead zone for view navigation.
/// With this on, the carousel claims those swipes and eats the touch and
/// pointer streams once a drag locks, so the card cannot also react.
/// Sliders, dialogs, maps, form controls and natively scrolling cards
/// stay protected either way: a natively scrolling card cannot be
/// silenced (only preventDefault stops native scroll, and the carousel's
/// listeners are passive), and a slider swallowing a swipe is exactly
/// the regression the reporter warned about.
const haCarouselOverCards = SettingDef<bool>(
  key: 'ha.carousel_over_cards',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Capture swipe gestures over cards',
  description:
      'Switch views even when the swipe starts on a card that reacts '
      'to swipes. Sliders still work normally.',
  category: 'Home Assistant',
  section: 'User Interface',
  subpage: 'User Interface',
  dependsOn: 'ha.dashboard_carousel',
);

/// Haptic feedback for the dashboard (in-page script, see
/// haptics_script.dart): a short native click whenever a tap lands on
/// something button-shaped, and a lighter tick per step while a slider
/// or thermostat wheel drags, so a wall panel answers like a physical
/// switch. Uses the platform vibrator directly, so it works even where
/// the system's own touch-feedback setting is off; devices without a
/// vibrator (most Fire tablets, Echo Shows) leave the toggle a no-op.
const haHaptics = SettingDef<bool>(
  key: 'ha.haptics',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable haptics',
  description:
      'Vibrate when buttons, switches, cards, sliders and thermostat '
      'dials are used. Requires a vibration motor.',
  category: 'Home Assistant',
  section: 'Haptics',
  subpage: 'User Interface',
);

/// How hard the buzz hits. Read Dart-side per tap (never seeded into the
/// page), so a change applies to the very next touch with no reload and
/// no page contract. Buttons get the chosen level; slider ticks always
/// sit one level softer so a drag reads as texture, not as taps.
const haHapticsStrength = SettingDef<String>(
  key: 'ha.haptics_strength',
  type: SettingType.select,
  defaultValue: 'medium',
  title: 'Vibration strength',
  description: 'How strong the vibration feels.',
  category: 'Home Assistant',
  section: 'Haptics',
  subpage: 'User Interface',
  options: ['light', 'medium', 'strong'],
  optionLabels: {'light': 'Light', 'medium': 'Medium', 'strong': 'Strong'},
  dependsOn: 'ha.haptics',
);

/// The system tap sound for the dashboard, riding the same in-page
/// detector as the haptics above (see haptics_script.dart): the standard
/// Android click on every accepted button tap, and a quieter one per
/// slider step. TapSoundBridge.kt plays the platform's own click sample
/// from an app-owned SoundPool, so it matches the sound the app's Flutter
/// buttons make while the system's separate "touch sounds" setting cannot
/// silently veto it.
const haTapSound = SettingDef<bool>(
  key: 'ha.tap_sound',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Play tap sounds',
  description:
      'Play the standard tap sound when buttons, switches, cards, sliders '
      'and thermostat dials are used.',
  category: 'Home Assistant',
  section: 'Haptics',
  subpage: 'User Interface',
);

/// Gain applied to the click, read Dart-side per event like the
/// vibration strength, so the slider applies to the very next tap with no
/// reload. The platform never plays its own touch sounds at full scale;
/// it attenuates them by a per-device config value, so 100% here lands
/// startlingly loud next to the app's own Flutter clicks. 50% is the
/// default because it matched the Flutter interface's loudness by ear on
/// every device tried (Echo Show and Samsung tablet alike, -6 dB, the
/// AOSP default attenuation); slider ticks keep their fixed fraction of
/// whatever this says.
const haTapSoundVolume = SettingDef<num>(
  key: 'ha.tap_sound_volume',
  type: SettingType.number,
  defaultValue: 50,
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  title: 'Tap sound volume',
  description: 'How loud the tap sound plays.',
  category: 'Home Assistant',
  section: 'Haptics',
  subpage: 'User Interface',
  dependsOn: 'ha.tap_sound',
);

/// The theme pinned from Home Assistant: a select entity on the ESPHome
/// surface (and the first row of the Theme page), so an automation can
/// drive light and dark from a sun trigger and a person can override it by
/// hand across every kiosk. Light and Dark outrank the schedule and the
/// mirror below; Auto hands control back to them.
const haTheme = SettingDef<String>(
  key: 'ha.theme',
  type: SettingType.select,
  defaultValue: 'auto',
  title: 'Theme',
  description:
      'Light or dark for the Home Assistant dashboard, also set from the '
      'Theme entity in Home Assistant. Auto follows the settings below.',
  category: 'Home Assistant',
  section: 'Theme',
  subpage: 'Theme',
  options: ['auto', 'light', 'dark'],
  optionLabels: {'auto': 'Auto', 'light': 'Light', 'dark': 'Dark'},
);

/// Mirror the app's effective theme onto the Home Assistant dashboard
/// (issue #92): with the App theme on "System", Android flips dark mode on
/// its own schedule (typically sunset/sunrise), and the dashboard follows.
/// With this on, the time schedule below drives the APP theme and the
/// mirror carries it to the dashboard, so every source stays consistent:
/// schedule -> app -> dashboard. Supersedes "Also switch the app theme",
/// which hides while this holds.
const themeMatchApp = SettingDef<bool>(
  key: 'ha.theme_match_app',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Sync Home Assistant themes with Kiosk Satellite',
  description:
      'Automatically match your Home Assistant theme to your Kiosk '
      'Satellite interface.',
  category: 'Home Assistant',
  section: 'Theme',
  subpage: 'Theme',
);

const themeAuto = SettingDef<bool>(
  key: 'ha.theme_auto',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Match theme to time of day',
  description:
      'Switch Home Assistant between light and dark on a schedule. '
      'Keeps whatever theme is selected, flipping only its light/dark variant.',
  category: 'Home Assistant',
  section: 'Theme',
  subpage: 'Theme',
);

const themeDarkAt = SettingDef<String>(
  key: 'ha.theme_dark_at',
  type: SettingType.string,
  defaultValue: '19:00',
  title: 'Dark theme at',
  description: 'Local time to switch to the dark theme.',
  category: 'Home Assistant',
  section: 'Theme',
  subpage: 'Theme',
  dependsOn: 'ha.theme_auto',
);

const themeLightAt = SettingDef<String>(
  key: 'ha.theme_light_at',
  type: SettingType.string,
  defaultValue: '07:00',
  title: 'Light theme at',
  description: 'Local time to switch back to the light theme.',
  category: 'Home Assistant',
  section: 'Theme',
  subpage: 'Theme',
  dependsOn: 'ha.theme_auto',
);

const themeAutoApp = SettingDef<bool>(
  key: 'ha.theme_auto_app',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Also switch the app theme',
  description:
      "Flip Kiosk Satellite's own theme (menu, settings) together with "
      'the scheduled Home Assistant change.',
  category: 'Home Assistant',
  section: 'Theme',
  subpage: 'Theme',
  dependsOn: 'ha.theme_auto',
);

// ── Dashboard view rotation ────────────────────────────────────────────
// Cycle through a chosen set of dashboard views forever, each on screen
// for a fixed dwell. Requested for camera-wall / energy-map style setups.
// The view list is custom UI in both settings surfaces (it needs the live
// dashboards + views from HA), so only the JSON selection is stored.

const haRotationEnabled = SettingDef<bool>(
  key: 'ha.rotation_enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable dashboard view rotation',
  description:
      'Cycle through the selected dashboard views in an endless loop, '
      'showing each one for the chosen number of seconds.',
  category: 'Home Assistant',
  section: 'Dashboard View Rotation',
  subpage: 'Dashboard View Rotation',
);

/// JSON array of navigation paths ("url_path/view-route"), in rotation
/// order.
const haRotationDashboards = SettingDef<String>(
  key: 'ha.rotation_dashboards',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Views to rotate',
  description: 'The dashboard views included in the rotation.',
  category: 'Home Assistant',
  subpage: 'Dashboard View Rotation',
  hidden: true,
);

// Hidden: hand-built list UIs in both settings surfaces own this value —
// external pages shown in their own overlay WebView during rotation, so
// the dashboard (and Voice Satellite) stays loaded underneath.
const haRotationUrls = SettingDef<String>(
  key: 'ha.rotation_urls',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Rotation external pages',
  description: 'External pages included in the dashboard view rotation.',
  category: 'Home Assistant',
  subpage: 'Dashboard View Rotation',
  hidden: true,
);

const haRotationSeconds = SettingDef<num>(
  key: 'ha.rotation_seconds',
  type: SettingType.number,
  defaultValue: 30,
  title: 'Seconds per view',
  description: 'How long each view stays on screen.',
  category: 'Home Assistant',
  section: 'Dashboard View Rotation',
  subpage: 'Dashboard View Rotation',
  dependsOn: 'ha.rotation_enabled',
);

const haRotationPauseSeconds = SettingDef<num>(
  key: 'ha.rotation_pause_seconds',
  type: SettingType.number,
  defaultValue: 30,
  title: 'Pause rotation on interaction (seconds)',
  description:
      'Touching the screen pauses rotation for this long, and each '
      'touch restarts the countdown. Voice interactions pause until '
      'they end. 0 keeps rotating through touches.',
  category: 'Home Assistant',
  section: 'Dashboard View Rotation',
  subpage: 'Dashboard View Rotation',
  dependsOn: 'ha.rotation_enabled',
);

/// Issue #189. In-page only: views of the same dashboard fade out to the
/// theme background and back in on the new view (see
/// rotation_fade_script.dart); a hop to a different dashboard, a
/// hard-loaded strategy dashboard or an external page still cuts. The key
/// keeps its original "crossfade" name from the first dissolve-based
/// implementation so existing configurations carry over.
const haRotationCrossfade = SettingDef<bool>(
  key: 'ha.rotation_crossfade',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Fade between views',
  description:
      'Fade out to the background and into the next view instead of '
      'switching instantly. Moving to a different dashboard or an '
      'external page still switches instantly.',
  category: 'Home Assistant',
  section: 'Dashboard View Rotation',
  subpage: 'Dashboard View Rotation',
  dependsOn: 'ha.rotation_enabled',
);

const haRotationFadeSeconds = SettingDef<num>(
  key: 'ha.rotation_fade_seconds',
  type: SettingType.number,
  defaultValue: 1.4,
  title: 'Fade duration (seconds)',
  description:
      'Combined fade-out and fade-in time. Loading the next view can add '
      'time, especially on its first visit.',
  category: 'Home Assistant',
  section: 'Dashboard View Rotation',
  subpage: 'Dashboard View Rotation',
  dependsOn: 'ha.rotation_crossfade',
  min: 0.2,
  max: 5,
  step: 0.1,
  unit: ' s',
  validator: _validateRotationFadeSeconds,
);

String? _validateRotationFadeSeconds(Object? value) {
  if (value is! num || !value.isFinite || value < 0.2 || value > 5) {
    return 'Choose a fade duration from 0.2 to 5 seconds.';
  }
  return null;
}

/// Return to the configured dashboard after inactivity (issue #83): the
/// Fully Kiosk "Return to Start URL" for people who wander to a lights
/// page and walk away. Runs its own idle clock independent of the
/// screensaver's and keeps counting while the screensaver is up so the
/// return happens quietly behind it once the timeout expires. Stands down
/// and is forced off while dashboard view rotation is on, since rotation
/// owns navigation on an idle kiosk.
const haReturnHomeEnabled = SettingDef<bool>(
  key: 'ha.return_home_enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Return to home dashboard view',
  description:
      'Go back to the dashboard configured above after a period of '
      'inactivity.',
  category: 'Home Assistant',
  section: 'Return to home dashboard view',
  subpage: 'Return to home dashboard view',
);

const haReturnHomeSeconds = SettingDef<num>(
  key: 'ha.return_home_seconds',
  type: SettingType.number,
  defaultValue: 120,
  min: 10,
  title: 'Return after (seconds)',
  description: 'Inactivity period before the kiosk goes back.',
  category: 'Home Assistant',
  section: 'Return to home dashboard view',
  subpage: 'Return to home dashboard view',
  dependsOn: 'ha.return_home_enabled',
);

/// Hold mode (issue #266): pin the current view until released. The toggle
/// IS the live state, not a feature gate: flipping it here, from the remote
/// admin, over ESPHome or by gesture all drive the same setting, so
/// every surface stays in step and the state survives a restart. While on,
/// the screensaver will not start, dashboard view rotation freezes in
/// place, the return-home timer stands down and the display stays awake.
/// Per device (issue #1505): it is this kiosk's live state, and a fleet
/// sync would turn a follower's hold off again within minutes.
const haHoldMode = SettingDef<bool>(
  key: 'ha.hold_mode',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Hold mode',
  description:
      'Keep the current view on screen: the screensaver, dashboard view '
      'rotation and the return to home timer are paused until turned off.',
  category: 'Home Assistant',
  section: 'Hold mode',
  subpage: 'Hold mode',
  perDevice: true,
);

/// The forgotten-hold guard: a kiosk left on hold overnight never sleeps
/// again, so an optional clock releases it. Not gated on the toggle: the
/// duration is configured ahead of time, before hold is ever engaged.
const haHoldReleaseMinutes = SettingDef<num>(
  key: 'ha.hold_release_minutes',
  type: SettingType.number,
  defaultValue: 0,
  min: 0,
  max: 360,
  step: 15,
  title: 'End hold automatically after',
  description:
      'Turns hold mode off by itself after the set time. Set to 0 to hold '
      'until turned off manually.',
  category: 'Home Assistant',
  section: 'Hold mode',
  subpage: 'Hold mode',
);

/// Where the kiosk menu's Hold Mode row had its own switch. A link to
/// Drawer menu items now (issue #1194), which decides every row.
const haHoldMenu = SettingDef<bool>(
  key: 'ha.hold_menu',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Home Assistant',
  section: 'Hold mode',
  subpage: 'Hold mode',
  linksTo: 'ui.drawer_items',
);

// Android WebViews advertise H.265 receive support in the SDP offer whether
// or not anything on the device can decode it: the stream negotiates, packets
// arrive, and not a single frame is decoded, so the tile sits black with no
// error anywhere (issue #160). Off by default, which offers H.264 only and
// lets a Go2RTC server with ffmpeg transcode an H.265 camera instead.
const cameraAllowH265 = SettingDef<bool>(
  key: 'camera.allow_h265',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Allow H.265 streams',
  description:
      'Play H.265 camera streams as they are. A device that cannot decode '
      'H.265 shows a blank image instead.',
  category: 'Cameras',
);

// Off by default: WebRTC is near realtime and stays the first choice, with
// HLS as the automatic fallback when a stream connects and decodes nothing
// (issue #160). On, the order flips for Go2RTC cameras (Go2RTC's own HLS
// stream) and Home Assistant cameras that offer both, for devices whose
// WebRTC cannot play these streams and for forcing HLS to test it. It took
// over Prefer MSE over WebRTC (camera.prefer_mse), which the settings
// migration carries into it.
const cameraPreferHls = SettingDef<bool>(
  key: 'camera.prefer_hls',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Prefer HLS over WebRTC',
  description:
      'Stream Go2RTC and Home Assistant cameras over HLS first, for devices '
      'that cannot play WebRTC. Adds a few seconds of delay.',
  category: 'Cameras',
);

// A live stream can take seconds to show its first frame, longer over
// Wi-Fi (issue #1663). A still picture from each camera's snapshot source
// fills the tile until then, and again while a dropped stream reconnects.
// On by default: the tile is otherwise black, and each camera can turn its
// own snapshot off.
const cameraSnapshotWhileConnecting = SettingDef<bool>(
  key: 'camera.snapshot_while_connecting',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show a snapshot while connecting',
  description: 'Show a still picture until the live stream starts.',
  category: 'Cameras',
);

// Sound only ever makes sense for one camera at a time: a grid playing four
// microphones at once is noise, so the grid stays video-only and this toggle
// applies where exactly one camera fills the view — a one-camera view, or a
// focused tile. Off by default; the baby-monitor case turns it on (issue
// #235).
const cameraSingleAudio = SettingDef<bool>(
  key: 'camera.single_audio',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Play sound for a single camera',
  description:
      "Play the camera's sound when only one camera is on screen. Grids "
      'with several cameras stay silent.',
  category: 'Cameras',
);

// Wide-angle cameras put the thing worth looking at in a corner of the
// frame, and a kiosk has no other way to get closer to it (issue #286).
// Same rule as the sound above: only where one camera fills the view, since
// pinching a grid tile would zoom whatever the fingers happened to land on.
// On by default; turning it off leaves the view's taps and swipes alone.
const cameraPinchZoom = SettingDef<bool>(
  key: 'camera.pinch_zoom',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Pinch to zoom a single camera',
  description:
      'Zoom into the picture with two fingers when only one camera is on '
      'screen. Drag to move around, double-tap to reset.',
  category: 'Cameras',
);

// A glance at the cameras from a clap or a corner tap should not stay up
// forever on a wall panel. Applies to the camera view overlay however it was
// opened (gesture, ESPHome, the drawer); the screensaver's camera mode is its
// own surface and never touched by this.
const cameraAutoDismissSeconds = SettingDef<num>(
  key: 'camera.auto_dismiss_seconds',
  type: SettingType.number,
  defaultValue: 0,
  min: 0,
  max: 3600,
  step: 30,
  unit: ' s',
  title: 'Auto-dismiss after',
  description:
      'Closes an opened camera view after this long. 0 keeps it open. The '
      'camera screensaver is unaffected. In the Compass layout, Return to '
      'center applies instead.',
  category: 'Cameras',
);

/// The auto-dismiss slider's stops in seconds: every 30 s up to 5 min for a
/// quick glance, then every 5 min up to an hour for a view left up on
/// purpose, like a baby monitor. The remote admin keeps the same list in
/// rows.js.
final cameraAutoDismissStops = <int>[
  for (var s = 0; s <= 300; s += 30) s,
  for (var s = 600; s <= 3600; s += 300) s,
];

// Hidden because Cameras has a purpose-built editor on the device and in the
// remote admin. Marking the versioned document secret keeps server credentials
// out of the generic settings API while still including them in full backups.
const cameraConfig = SettingDef<String>(
  key: 'camera.config',
  type: SettingType.string,
  defaultValue: '{"version":1,"servers":[],"cameras":[],"views":[]}',
  title: 'Camera configuration',
  description: 'Go2RTC servers, camera sources, and camera views.',
  category: 'Cameras',
  hidden: true,
  secret: true,
);

// ── Media Player ───────────────────────────────────────────────────────
// The Now Playing surfaces (the floating card, the full-screen view, the
// kiosk menu entries) and the players they can follow: this device as a
// synchronized Sendspin audio player (the Music Assistant native protocol,
// whose client lives in Kotlin under sendspin/), a Music Assistant player,
// a Home Assistant media player or a Sonos speaker followed directly.
// The category keeps its Sendspin id and keys from when it was only the
// local player.

/// Where the player the surfaces follow lives: this device or one of the
/// systems that can list players. The pick below is filtered to it, and
/// anything but this device takes the local Sendspin player offline.
const sendspinPlayerSource = SettingDef<String>(
  key: 'sendspin.player_source',
  type: SettingType.select,
  defaultValue: '',
  title: 'Player source',
  description:
      'What the floating player and Now Playing show and control: this '
      'device or a player elsewhere.',
  category: 'Sendspin',
  options: ['', 'ha', 'ma', 'sonos'],
  optionLabels: {
    '': 'This device',
    'ha': 'Home Assistant',
    'ma': 'Music Assistant',
    'sonos': 'Sonos',
  },
  perDevice: true,
);

/// Which player the floating card, the full-screen view and the transport
/// controls follow: empty is this device's own Sendspin player, otherwise
/// `ma:<player id>` for a Music Assistant player, `ha:<entity id>` for a
/// Home Assistant media player or `sonos:<player id>` for a Sonos speaker
/// followed directly, always of the source picked above. With this device
/// as the source, empty is its own Sendspin player, `session:*` the
/// Local Media Session (whichever other app plays on the device, through
/// its Android media session) and `airplay` the AirPlay receiver. Visible so both
/// settings surfaces place it under the source, but its row is
/// hand-built on each: a picker fed by that source's live player list,
/// never a text field. Always on the page, so a source change never
/// moves the rows around: with this device as the source it reads
/// Sendspin Player and takes no pick.
const sendspinPlayer = SettingDef<String>(
  key: 'sendspin.player',
  type: SettingType.string,
  defaultValue: '',
  title: 'Player',
  description: 'The player of that source to show and control.',
  category: 'Sendspin',
  perDevice: true,
);

/// A TV or line-in input on a followed speaker is not music the surfaces
/// can say anything about: no title, no art, nothing to skip. Off, the
/// speaker reads as idle while one plays and the screensaver keeps its
/// place. On, the card and the view name the input, for the volume. One
/// switch for every source that follows a speaker elsewhere: a Sonos by
/// its resource URI, read from the speaker or from Home Assistant's
/// media_content_id, and a Music Assistant player by its active source,
/// such as `tv`, `hdmi` or `line_in`.
const sendspinShowInputs = SettingDef<bool>(
  key: 'sendspin.show_inputs',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show TV and line-in',
  description:
      'Show activity in the media player when eARC or line-in inputs are '
      'active.',
  category: 'Sendspin',
  dependsOn: 'sendspin.player_source',
  dependsOnValue: ['ha', 'ma', 'sonos'],
);

/// The switches [sendspinShowInputs] replaced, by the source each one
/// was for: the Sonos page and the Music Assistant page had one apiece.
const sendspinRetiredInputs = {
  'sonos': 'sendspin.sonos_inputs',
  'ma': 'sendspin.ma_inputs',
};

/// What the two retired switches say [sendspinShowInputs] is on a device
/// following [source]: that source's own switch, or with a source that
/// had none, on when either was. Null when they say nothing, which
/// leaves the setting as it is.
bool? sendspinInputsFromRetired(String source, Map<String, Object?> retired) {
  final own = sendspinRetiredInputs[source];
  if (own != null) return retired[own] is bool ? retired[own] as bool : null;
  return retired.values.contains(true) ? true : null;
}

/// Whether the Now Playing volume slider, the mute button and the volume
/// buttons act on the whole group a followed Music Assistant player plays
/// in, the way this device's own player and a followed Sonos room do. A
/// speaker other speakers were joined to stays a plain player in Music
/// Assistant, so its own volume and mute reach that speaker alone.
const sendspinMaGroupVolume = SettingDef<bool>(
  key: 'sendspin.ma_group_volume',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Adjust the group volume',
  description:
      'While the followed player plays in a group, the volume slider sets '
      "the whole group's volume. Off, only that player's.",
  category: 'Sendspin',
  dependsOn: 'sendspin.player_source',
  dependsOnValue: ['ma'],
);

/// The Bluetooth input of a followed speaker (issue #1807). A phone
/// playing music over it is worth a card, so it shows by default. A
/// kiosk paired with the speaker it follows turns it off: every sound
/// the kiosk makes would otherwise start the speaker's Bluetooth input
/// and bring the player up. Off, the speaker reads as idle while its
/// Bluetooth input plays.
const sendspinShowBluetooth = SettingDef<bool>(
  key: 'sendspin.show_bluetooth',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show Bluetooth',
  description:
      'Show activity in the media player when the Bluetooth input is '
      'active.',
  category: 'Sendspin',
  dependsOn: 'sendspin.player_source',
  dependsOnValue: ['ha', 'ma', 'sonos'],
);

/// Music under a voice interaction. Past 10% the software echo canceller
/// cannot keep it out of the microphone, so the range stops there, and a
/// value from an older backup or leader is brought down to it.
const sendspinDuckPercent = SettingDef<num>(
  key: 'sendspin.duck_percent',
  type: SettingType.number,
  defaultValue: 10,
  title: 'Duck volume during voice interactions',
  description:
      'Music drops to this share of its volume during voice interactions '
      'and intercom calls, then comes back.',
  category: 'Sendspin',
  min: 0,
  max: sendspinDuckMax,
  step: 5,
  unit: '%',
  normalizer: normalizeSendspinDuck,
);

const sendspinDuckMax = 10;

Object normalizeSendspinDuck(Object value) =>
    value is num && value.isFinite ? value.clamp(0, sendspinDuckMax) : 10;

/// The followed player as ESPHome entities (issue #741): transport
/// buttons and what is playing, for whichever player the surfaces follow.
/// Not a media_player entity: ESPHome's carries no title or artist and
/// no skip, and Music Assistant already lists the Sendspin player as one.
/// Off by default, since it re-registers the device like the other
/// catalog-shaping switches.
const sendspinEsphomeEntities = SettingDef<bool>(
  key: 'sendspin.esphome_entities',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Expose ESPHome entities',
  description:
      'Play, pause, next and previous buttons for the followed player in '
      'Home Assistant, with its state, title, artist and source as '
      'sensors.',
  category: 'Sendspin',
);

/// The device's hardware volume keys steer the followed player instead
/// of the tablet's own volume (issue #544): a kiosk that only shows and
/// remotes a speaker elsewhere has nothing of its own to make louder,
/// and the buttons are the one control that needs no look at the
/// screen. With this device's Sendspin player as the pick, the keys move
/// the Music Assistant group it plays in (issue #1032), so the rooms keep
/// their balance, and keep their Android meaning while it plays alone.
/// The Local Media Session and the AirPlay receiver play out of this
/// device with no group, so the row is gone for them.
const sendspinVolumeKeys = SettingDef<String>(
  key: 'sendspin.volume_keys',
  type: SettingType.select,
  defaultValue: 'off',
  title: 'Volume buttons control the player',
  description:
      "This device's volume buttons change the followed player's volume "
      'instead of its own. While this device plays in a group they change '
      "the group's volume. Only while the Now Playing view is on screen or "
      'whenever the player is playing.',
  category: 'Sendspin',
  options: ['off', 'now_playing', 'playing'],
  optionLabels: {
    'off': 'Off',
    'now_playing': 'While Now Playing is shown',
    'playing': 'While the player is playing',
  },
  dependsOn: 'sendspin.player_source',
  dependsOnValue: ['', 'ha', 'ma', 'sonos'],
  alsoDependsOn: 'sendspin.player',
  alsoDependsOnValue: {
    'ne': ['session:*', 'airplay'],
    // Nor a player a plugin publishes.
    'neStartsWith': 'plugin:',
  },
);

/// How far one volume key press moves the followed player, in percent
/// (issue #548). Five suits most speakers, but a sensitive amplifier or
/// a bedroom at night wants finer steps, so the size is a slider down to
/// one percent. Shown only while the buttons are routed to the player.
const sendspinVolumeKeyStep = SettingDef<int>(
  key: 'sendspin.volume_key_step',
  type: SettingType.number,
  defaultValue: 5,
  title: 'Volume button step',
  description: 'How far one press of a volume button moves the player.',
  category: 'Sendspin',
  min: 1,
  max: 10,
  step: 1,
  unit: '%',
  dependsOn: 'sendspin.volume_keys',
  dependsOnValue: ['now_playing', 'playing'],
);

/// The picked player's display name: what the settings rows show and what
/// the Now Playing view's chip says. Stored beside the id so neither
/// surface needs the player's system just to say what is selected.
const sendspinPlayerName = SettingDef<String>(
  key: 'sendspin.player_name',
  type: SettingType.string,
  defaultValue: '',
  title: 'Controlled player name',
  description: 'Internal display name of the controlled player.',
  category: 'Sendspin',
  hidden: true,
  perDevice: true,
);

/// The followed player lent to a feature: who has it, the player to give
/// back and the one lent, so a restart in the middle can put the kiosk
/// back on its own player.
const sendspinHandoff = SettingDef<String>(
  key: 'sendspin.handoff',
  type: SettingType.string,
  defaultValue: '',
  title: 'Lent player',
  description: 'Internal: the followed player lent to an alarm.',
  category: 'Sendspin',
  hidden: true,
  perDevice: true,
);

/// Whether the Now Playing volume slider sets the whole group's volume
/// while the followed Sonos room plays in one, the way the Sonos app's
/// group slider does or only the room's own.
const sendspinSonosGroupVolume = SettingDef<bool>(
  key: 'sendspin.sonos_group_volume',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Adjust the group volume',
  description:
      'While the followed room plays in a group, the volume slider sets '
      "the whole group's volume. Off, only that room's.",
  category: 'Sendspin',
  subpage: 'Sonos',
  section: 'Sonos',
);

/// The Sonos speakers this device has met, as JSON: player id to host
/// and room name. Discovery only reaches the tablet's own VLAN, so a
/// speaker added by address (or found once) is remembered here and the
/// picker lists its whole household from it without a search.
const sendspinSonosHosts = SettingDef<String>(
  key: 'sendspin.sonos_hosts',
  type: SettingType.string,
  defaultValue: '{}',
  title: 'Known Sonos speakers',
  description: 'Internal: the Sonos speakers found or added by address.',
  category: 'Sendspin',
  hidden: true,
  perDevice: true,
);

/// The AirPlay 1 receiver (airplay/ in Kotlin): an iPhone, iPad or Mac
/// plays to the device as it would to any AirPlay speaker. It is one of
/// this device's players, picked under Player like the Sendspin player
/// and the Local Media Session, and runs only while it is the pick and
/// this switch is on, so the two never play over each other. Its page
/// shows only while it is the pick, the way the Sendspin player's does.
const airplayEnabled = SettingDef<bool>(
  key: 'airplay.enabled',
  dependsOn: 'sendspin.player_source',
  dependsOnValue: '',
  alsoDependsOn: 'sendspin.player',
  alsoDependsOnValue: 'airplay',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable AirPlay receiver',
  description:
      'The device shows up as an AirPlay speaker in the AirPlay menu of an '
      'iPhone, iPad or Mac.',
  category: 'Sendspin',
  subpage: 'AirPlay',
  section: 'AirPlay',
);

/// The name senders list the receiver under. Empty is the device name,
/// the way the Sendspin player is named in Music Assistant.
const airplayName = SettingDef<String>(
  key: 'airplay.name',
  type: SettingType.string,
  defaultValue: '',
  title: 'Speaker name',
  description: 'The name in the AirPlay menu. Empty uses the device name.',
  category: 'Sendspin',
  subpage: 'AirPlay',
  section: 'AirPlay',
  dependsOn: 'airplay.enabled',
  perDevice: true,
);

/// Whether the sender's volume control scales what this device plays.
/// Off, the sender's slider does nothing here and only the device's own
/// media volume counts, for a kiosk whose level is set once for the room.
const airplaySenderVolume = SettingDef<bool>(
  key: 'airplay.sender_volume',
  type: SettingType.boolean,
  defaultValue: true,
  title: "Follow the sender's volume",
  description:
      'The volume control on the iPhone, iPad or Mac changes how loud this '
      "device plays. Off, only this device's volume does.",
  category: 'Sendspin',
  subpage: 'AirPlay',
  section: 'AirPlay',
  dependsOn: 'airplay.enabled',
);

/// Moves the receiver's playout against the sender's clock, for a speaker
/// path that adds its own delay (Bluetooth) and lip sync with video on
/// the sender. Negative plays earlier, as the Sendspin offset does.
const airplaySyncOffset = SettingDef<num>(
  key: 'airplay.sync_offset_ms',
  type: SettingType.number,
  defaultValue: 0,
  min: -1000,
  max: 1000,
  step: 10,
  unit: 'ms',
  title: 'Audio sync offset (ms)',
  description:
      'Negative plays this device earlier, to line the sound up with video '
      'on the sender. Applies live.',
  category: 'Sendspin',
  subpage: 'AirPlay',
  section: 'AirPlay',
  dependsOn: 'airplay.enabled',
);

/// Whether a second sender can take the speaker from one that plays, the
/// way picking a speaker on a second phone does on most AirPlay
/// speakers. Off, the second one is turned away until the first stops.
const airplayTakeover = SettingDef<bool>(
  key: 'airplay.takeover',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Let another sender take over',
  description:
      'A second iPhone, iPad or Mac can take over while one plays. Off, it '
      'has to wait until the first one disconnects.',
  category: 'Sendspin',
  subpage: 'AirPlay',
  section: 'AirPlay',
  dependsOn: 'airplay.enabled',
);

const sendspinEnabled = SettingDef<bool>(
  key: 'sendspin.enabled',
  // Gone while another source is picked (issue #265): the local player
  // never runs in that mode, so the switch could not do anything. The
  // local-audio rows below ride this dependsOn transitively and the
  // page entry goes with them.
  dependsOn: 'sendspin.player_source',
  dependsOnValue: '',
  // Gone the same way while this device's Local Media Session or AirPlay
  // receiver is the pick: the surfaces follow that, not the Sendspin
  // player.
  alsoDependsOn: 'sendspin.player',
  alsoDependsOnValue: {
    'ne': ['session:*', 'airplay'],
    // Nor a player a plugin publishes.
    'neStartsWith': 'plugin:',
  },
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable Sendspin player',
  description:
      'Turn this device into a synchronized Sendspin player. It appears '
      'in Music Assistant under the device name, in sync with every '
      'other Sendspin speaker.',
  category: 'Sendspin',
  subpage: 'Sendspin Player',
  section: 'Sendspin Player',
);

const sendspinServer = SettingDef<String>(
  key: 'sendspin.server',
  type: SettingType.string,
  defaultValue: '',
  title: 'Server',
  description:
      'Sendspin server address, for example 192.168.1.10:8927. Leave '
      'empty to find the server on the network automatically.',
  category: 'Sendspin',
  subpage: 'Sendspin Player',
  section: 'Sendspin Player',
  dependsOn: 'sendspin.enabled',
);

const sendspinCodec = SettingDef<String>(
  key: 'sendspin.codec',
  type: SettingType.select,
  defaultValue: 'flac',
  title: 'Preferred audio codec',
  description:
      'FLAC is lossless and ideal on WiFi or ethernet. The server makes '
      'the final choice from what this device offers.',
  category: 'Sendspin',
  subpage: 'Sendspin Player',
  section: 'Sendspin Player',
  options: ['flac', 'opus', 'pcm'],
  optionLabels: {
    'flac': 'FLAC (lossless)',
    'opus': 'Opus (efficient)',
    'pcm': 'PCM (uncompressed)',
  },
  dependsOn: 'sendspin.enabled',
);

/// Per-device playback offset (issue: Bluetooth speakers). The sync engine
/// can only align what it can measure and a Bluetooth speaker's own buffer
/// sits past the DAC where Android's timestamps cannot see it — so that one
/// endpoint lags the group and the only remedy used to be delaying twenty
/// others. Negative plays this device earlier by the same amount instead.
const sendspinSyncOffset = SettingDef<num>(
  key: 'sendspin.sync_offset_ms',
  type: SettingType.number,
  defaultValue: 0,
  min: -1000,
  max: 1000,
  step: 10,
  unit: 'ms',
  title: 'Audio sync offset (ms)',
  description:
      'Negative plays this device earlier, for speakers that lag behind '
      'the group (Bluetooth). Tune by ear; applies live.',
  category: 'Sendspin',
  subpage: 'Sendspin Player',
  section: 'Sendspin Player',
  dependsOn: 'sendspin.enabled',
);

/// Whether the Now Playing volume slider sets the whole group's volume
/// while this device plays in a Music Assistant group (issue #867), the
/// way Music Assistant's own group slider does, or only this device's.
/// The group's level comes from Music Assistant's API, so the switch
/// needs that connection.
const sendspinGroupVolume = SettingDef<bool>(
  key: 'sendspin.group_volume',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Adjust the group volume',
  description:
      'While this device plays in a group, the volume slider sets the '
      "whole group's volume. Off, only this device's. Needs the Music "
      'Assistant connection.',
  category: 'Sendspin',
  subpage: 'Sendspin Player',
  section: 'Sendspin Player',
  dependsOn: 'sendspin.enabled',
);

/// Whether the Sendspin server's volume is this device's master volume
/// rather than the media fader under it (issue #1267). The hardware
/// buttons move the master, so with this on they and Music Assistant
/// share one level instead of drifting apart. Off by default because the
/// master also scales assistant sounds, alarms and the intercom.
const sendspinMasterVolume = SettingDef<bool>(
  key: 'sendspin.master_volume',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Control the device volume',
  description:
      'Music Assistant sets the volume the volume buttons change, instead '
      'of the media volume. Assistant sounds follow it too.',
  category: 'Sendspin',
  subpage: 'Sendspin Player',
  section: 'Sendspin Player',
  dependsOn: 'sendspin.enabled',
);

/// Whether unpaired Sendspin servers are refused playback on this device.
/// Off by default so Music Assistant can play to the speaker without a
/// pairing step. When turned on, only servers paired with this player's
/// SP: token are admitted. Kept per device because pairing records belong
/// to each device's own identity.
const sendspinRequirePairing = SettingDef<bool>(
  key: 'sendspin.require_pairing',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Require pairing',
  description:
      'Only paired Sendspin servers can play on this device. Pair the '
      'player in Music Assistant before turning this on.',
  category: 'Sendspin',
  subpage: 'Sendspin Player',
  section: 'Sendspin Player',
  dependsOn: 'sendspin.enabled',
  perDevice: true,
);

// ── Music Assistant (Sendspin section) ─────────────────────────────────
// The Sendspin player speaks Music Assistant's player protocol, which
// carries the track but nothing about it beyond title, artist and album.
// Anything richer (lyrics, the queue) comes from Music Assistant's own
// API, which is a separate connection with its own
// address and token.

const sendspinMaUrl = SettingDef<String>(
  key: 'sendspin.ma_url',
  type: SettingType.string,
  defaultValue: '',
  title: 'Server address',
  description:
      "The Music Assistant server's address, as its web interface shows "
      'it. Usually https and port 8095.',
  category: 'Sendspin',
  subpage: 'Music Assistant',
  section: 'Music Assistant',
  placeholder: 'https://192.168.1.10:8095',
);

const sendspinMaToken = SettingDef<String>(
  key: 'sendspin.ma_token',
  type: SettingType.password,
  defaultValue: '',
  title: 'Auth token',
  description:
      'A long-lived token from Music Assistant (Settings, then Users). '
      'Read access is enough for lyrics. The Quick Controls shortcut opens '
      'the web interface as whoever the token belongs to.',
  category: 'Sendspin',
  subpage: 'Music Assistant',
  section: 'Music Assistant',
  // As with the Home Assistant token: masks the row on a wall-mounted
  // screen and keeps the token out of a configuration export unless the
  // export was explicitly asked to carry secrets.
  secret: true,
);

/// The name the local player last registered with in Music Assistant —
/// the device name or the hardware model when none is set. Stored by
/// SendspinManager at every player start so the Music Assistant shortcut
/// can land the web interface on this device's own player without
/// re-deriving the name (issue #265).
const sendspinLocalPlayerName = SettingDef<String>(
  key: 'sendspin.local_player_name',
  type: SettingType.string,
  defaultValue: '',
  title: 'Local player name',
  description: 'Internal: the name the local player wears in Music Assistant.',
  category: 'Sendspin',
  hidden: true,
  perDevice: true,
);

/// Whether the player surface (the card, the full-screen view, the menu
/// entries) has anything to show for: the local player is enabled, or
/// another player is followed. A bookkeeping flag maintained by
/// SendspinManager, existing so the card rows can gate on "either mode"
/// — dependsOn can express a chain of ANDs but not an OR.
const sendspinPlayerActive = SettingDef<bool>(
  key: 'sendspin.player_active',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Sendspin player surface active',
  description: 'Internal: the player card has a source in either mode.',
  category: 'Sendspin',
  hidden: true,
  perDevice: true,
);

/// The followed Music Assistant player whose group this device plays in, so
/// the local player stays on under that pick (issue #1334). Kept by the
/// manager and read by the warning under the Player row on both surfaces.
const sendspinKeptFor = SettingDef<String>(
  key: 'sendspin.kept_for',
  type: SettingType.string,
  defaultValue: '',
  title: 'Sendspin player kept on for',
  description: 'Internal: the followed group this device plays in.',
  category: 'Sendspin',
  hidden: true,
  perDevice: true,
);

/// Where the kiosk menu's Music Assistant row had its own switch. A link to
/// Drawer menu items now (issue #1194), which decides every row.
const sendspinMaShortcut = SettingDef<bool>(
  key: 'sendspin.ma_shortcut',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Sendspin',
  subpage: 'Music Assistant',
  section: 'Music Assistant',
  linksTo: 'ui.drawer_items',
);

const sendspinMaOpenFullscreen = SettingDef<bool>(
  key: 'sendspin.ma_open_fullscreen',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Open directly to Now Playing',
  description:
      "Open Music Assistant's full-screen player from Quick Controls or "
      'the Open Music Assistant gesture.',
  category: 'Sendspin',
  subpage: 'Music Assistant',
  section: 'Quick Controls',
);

/// A wall tablet's way back to the dashboard when whoever queued a song
/// walked off: the dashboard is what the screen is for and a Music
/// Assistant page left open is a screen doing nothing. Zero keeps it up
/// until someone closes it, which is right for a desk.
const sendspinMaAutoClose = SettingDef<num>(
  key: 'sendspin.ma_auto_close',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Close after inactivity',
  description:
      'Return to the dashboard when nobody has touched the Music Assistant '
      'page for this long. Zero leaves it open until it is closed.',
  category: 'Sendspin',
  subpage: 'Music Assistant',
  section: 'Quick Controls',
  min: 0,
  max: 60,
  step: 5,
  unit: 's',
);

/// Music Assistant's full-screen "now playing" view puts its own
/// three-dot menu exactly where the overlay's floating close button sits,
/// so the button steals those taps (issue #264). Opt-in removal for the
/// people who use that menu: the back button, a wake word and the
/// inactivity timer still close the page.
const sendspinMaHideClose = SettingDef<bool>(
  key: 'sendspin.ma_hide_close',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Hide the close button',
  description:
      'The floating close button can sit on top of Music Assistant\'s own '
      'controls, like the Now Playing menu. Without it, dismiss with the '
      'back button or a swipe.',
  category: 'Sendspin',
  subpage: 'Music Assistant',
  section: 'Quick Controls',
);

/// Music Assistant's own zoom level (issue #907): its layout reads
/// differently from a dashboard, so the Browser zoom level does not carry
/// over. The same viewport scale, applied to the Music Assistant page only.
const sendspinMaZoom = SettingDef<num>(
  key: 'sendspin.ma_zoom',
  type: SettingType.number,
  defaultValue: 1,
  title: 'Zoom level',
  description: 'Scales the whole Music Assistant page.',
  category: 'Sendspin',
  subpage: 'Music Assistant',
  section: 'Kiosk menu',
  min: 0.5,
  max: 4,
  step: 0.05,
  unit: 'x',
);

// ── Floating Player (Sendspin section) ─────────────────────────────────
// The small now-playing card over the dashboard, whichever player it
// follows.

const sendspinShowPlayer = SettingDef<bool>(
  key: 'sendspin.show_player',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show the floating player',
  description:
      'While music plays, show a small now-playing window over the '
      'dashboard with artwork, track info and progress. Drag it anywhere; '
      'the position is remembered.',
  category: 'Sendspin',
  subpage: 'Floating Player',
  section: 'Floating Player',
  dependsOn: 'sendspin.player_active',
);

const sendspinPlayerSize = SettingDef<String>(
  key: 'sendspin.player_size',
  type: SettingType.select,
  defaultValue: 'compact',
  title: 'Player size',
  description:
      'Compact is a small, unobtrusive now-playing window. Large adds '
      'previous, play/pause and next buttons sized for touch, controlling '
      'the whole playback group.',
  category: 'Sendspin',
  subpage: 'Floating Player',
  section: 'Floating Player',
  options: ['compact', 'large'],
  optionLabels: {'compact': 'Compact', 'large': 'Large with controls'},
  dependsOn: 'sendspin.player_active',
);

const sendspinPausedHideMinutes = SettingDef<num>(
  key: 'sendspin.paused_hide_minutes',
  type: SettingType.number,
  defaultValue: 3,
  title: 'Hide the paused player after',
  description:
      'How long a paused player stays on screen. It applies to both the '
      'floating player and the Now Playing view.',
  category: 'Sendspin',
  subpage: 'Floating Player',
  section: 'Floating Player',
  min: 1,
  max: 10,
  step: 1,
  unit: 'min',
  dependsOn: 'sendspin.player_active',
);

const sendspinDismissKeepsPlaying = SettingDef<bool>(
  key: 'sendspin.dismiss_keeps_playing',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Keep playing when dismissed',
  description:
      'Flinging the floating player away hides it without stopping the '
      'music.',
  category: 'Sendspin',
  subpage: 'Floating Player',
  section: 'Floating Player',
  dependsOn: 'sendspin.player_active',
);

/// Where the kiosk menu's floating player row had its own switch. A link to
/// Drawer menu items now (issue #1194), which decides every row.
const sendspinPlayerShortcut = SettingDef<bool>(
  key: 'sendspin.player_shortcut',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Sendspin',
  subpage: 'Floating Player',
  section: 'Floating Player',
  dependsOn: 'sendspin.player_active',
  linksTo: 'ui.drawer_items',
);

// ── Now Playing (Sendspin section) ─────────────────────────────────────
// The full-screen music display. It opens from Compass, the drawer, the
// floating player and the commands with the Sendspin player on, and
// sendspin.fullscreen also lets it stand in for the screensaver. Its own
// page: the rows decide what the screen does while music plays, not how
// the player plays it.

const sendspinFullscreen = SettingDef<bool>(
  key: 'sendspin.fullscreen',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show Now Playing on the screensaver',
  description:
      'Show Now Playing on the screensaver while media plays. Shown full '
      'screen unless Show alongside screensaver is on.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'Screensaver',
  dependsOn: 'sendspin.player_active',
);

const sendspinFullscreenSplit = SettingDef<bool>(
  key: 'sendspin.fullscreen_split',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show alongside screensaver',
  description:
      'Keep the screensaver visible beside Now Playing. Portrait screens '
      'stack the screensaver above the player. Small screens keep the '
      'full-screen player.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'Screensaver',
  dependsOn: 'sendspin.player_active',
);

const sendspinFullscreenPhotoFill = SettingDef<String>(
  key: 'sendspin.fullscreen_photo_fill',
  type: SettingType.select,
  defaultValue: 'always',
  title: 'Fill the screen',
  description:
      'Override photo filling while the screensaver shares the display '
      'with Now Playing. Default uses each screensaver\'s own setting. '
      '$_fillDescription',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'Screensaver',
  options: ['default', ..._fillOptions],
  optionLabels: {'default': 'Default', ..._fillLabels},
  dependsOn: 'sendspin.fullscreen_split',
);

const sendspinFullscreenOverrideBrightness = SettingDef<bool>(
  key: 'sendspin.fullscreen_override_brightness',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Override screensaver brightness',
  description:
      'Use normal screen brightness instead of screensaver brightness '
      'while Now Playing is shown alongside a screensaver. This also '
      'overrides scheduled screensaver brightness.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'Screensaver',
  dependsOn: 'sendspin.fullscreen_split',
);

/// The cover out of the shared player (issue #1662): a narrow pane beside
/// the screensaver has more use for the track details than a small cover.
/// The blurred backdrop stays.
const sendspinFullscreenSplitHideArt = SettingDef<bool>(
  key: 'sendspin.fullscreen_split_hide_art',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Hide album art',
  description:
      'Show only the track details and controls while Now Playing is '
      'shown alongside a screensaver.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'Screensaver',
  dependsOn: 'sendspin.fullscreen_split',
);

/// The lyrics out of the shared player (issue #1662): the pane is too
/// narrow to sing along with, so its button and the lyrics go. The full
/// screen player keeps both.
const sendspinFullscreenSplitHideLyrics = SettingDef<bool>(
  key: 'sendspin.fullscreen_split_hide_lyrics',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Hide lyrics',
  description:
      'Remove the lyrics button and lyrics while Now Playing is shown '
      'alongside a screensaver.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'Screensaver',
  dependsOn: 'sendspin.fullscreen_split',
);

/// The transport on the full-screen view: the same previous, play/pause
/// and next buttons the large floating card carries, plus a progress bar
/// that seeks where the server allows it. With controls on screen a tap
/// can no longer mean "dismiss", so the view grows a close button and the
/// screensaver's touch dismissal stands down for it (the back button and
/// the motion policy are unchanged).
const sendspinFullscreenControls = SettingDef<bool>(
  key: 'sendspin.fullscreen_controls',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show media controls',
  description:
      'Previous, play/pause and next buttons and a progress bar on the '
      'Now Playing view. With controls on, a close button dismisses it '
      'instead of a tap anywhere.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  dependsOn: 'sendspin.player_active',
);

/// The volume button of the Now Playing view and the sliders in its
/// speaker group menu (issue #2275), for a screen children can reach. The
/// hardware volume keys still steer the player and the view then shows
/// the level with nothing to drag. The menu opens with the media controls
/// off too, so this does not depend on them.
const sendspinFullscreenVolume = SettingDef<bool>(
  key: 'sendspin.fullscreen_volume',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show volume control',
  description:
      'Show the volume button and the volume sliders in the speaker group '
      'menu.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  dependsOn: 'sendspin.player_active',
);

const sendspinFullscreenTextScale = SettingDef<num>(
  key: 'sendspin.fullscreen_text_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Text scale',
  description:
      'Size of the track title, artist, album, lyrics and queue text. '
      'Applies in both layouts and alongside the screensaver. Artwork '
      'adjusts to leave room for the text.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
  dependsOn: 'sendspin.player_active',
);

const sendspinFullscreenButtonScale = SettingDef<num>(
  key: 'sendspin.fullscreen_button_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Button scale',
  description:
      'Size of the playback buttons and progress bar, independent of '
      'text size. Applies in both layouts and alongside the screensaver. '
      'Controls fit the space available in the player.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
  dependsOn: 'sendspin.fullscreen_controls',
);

/// How the standalone view arranges the cover, the track details and the
/// transport. Horizontal and Centered replaced a Horizontal mode switch:
/// [SettingsManager] rewrites a stored or imported switch to the matching
/// layout. Album art only shows the cover alone and brings the details and
/// transport up over it for a few seconds after a touch, which leaves no
/// room for lyrics or the queue, so it shows the vertical layouts while
/// either is open.
const sendspinFullscreenLayout = SettingDef<String>(
  key: 'sendspin.fullscreen_layout',
  type: SettingType.select,
  defaultValue: 'vertical',
  title: 'Layout mode',
  description:
      'How Now Playing arranges artwork, track details and controls. '
      'Horizontal splits them into left and right halves. Album art only '
      'fills the screen with artwork and shows track details and controls '
      'for a few seconds after a tap, switching to Vertical while lyrics '
      'or the queue are open. Ignored while Now Playing is shown alongside '
      'a screensaver.',
  category: 'Sendspin',
  section: 'User Interface',
  subpage: 'Now Playing',
  options: ['vertical', 'horizontal', 'art_only'],
  optionLabels: {
    'vertical': 'Vertical',
    'horizontal': 'Horizontal',
    'art_only': 'Album art only',
  },
  dependsOn: 'sendspin.player_active',
);

/// The Horizontal mode switch [sendspinFullscreenLayout] replaced, as
/// the layout it stands for. Backups, fleet pushes and API calls from
/// older versions still send it.
String sendspinLayoutFromSwitch(bool horizontal) =>
    horizontal ? 'horizontal' : 'vertical';

/// Dismiss the view with a double tap anywhere on it instead of the close
/// button, which goes away (issue #409: hunting for the button on a
/// screen everyone is used to tapping). Taps on the transport, the
/// toggles and the queue rows never count, so a quick double press on
/// Next skips twice rather than closing the view.
const sendspinFullscreenDoubleTap = SettingDef<bool>(
  key: 'sendspin.fullscreen_double_tap',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Double tap to dismiss',
  description:
      'A double tap anywhere on the Now Playing view dismisses it. The '
      "close button won't be shown. Ignored while Now Playing is shown "
      'alongside a screensaver.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  dependsOn: 'sendspin.fullscreen_controls',
);

/// Keep the close button while [sendspinFullscreenDoubleTap] is on (issue
/// #1203): on a family wall tablet not everyone knows the gesture, so the
/// button stays for them and the double tap for everyone else.
const sendspinFullscreenCloseButton = SettingDef<bool>(
  key: 'sendspin.fullscreen_close_button',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Always show close button',
  description: 'Show the close button while Double tap to dismiss is on.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  dependsOn: 'sendspin.fullscreen_double_tap',
);

/// Bring the view up the moment playback starts rather than waiting for
/// the idle timeout: the display is the point of the music and someone
/// who queued a song from their phone expects the wall to show it now.
const sendspinFullscreenOnPlay = SettingDef<bool>(
  key: 'sendspin.fullscreen_on_play',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Launch Now Playing when music starts playing',
  description:
      'Open the Now Playing view as soon as playback starts instead of '
      'waiting for the screensaver timeout.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  dependsOn: 'sendspin.fullscreen',
);

const sendspinFullscreenMotion = SettingDef<bool>(
  key: 'sendspin.fullscreen_motion',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Dismiss "Now Playing" on motion',
  description:
      'Let motion dismiss Now Playing like a regular screensaver. Off, '
      'only touch dismisses it, so a walk-past does not interrupt the '
      'music display. Ignored while Now Playing is shown alongside a '
      'screensaver.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  dependsOn: 'sendspin.player_active',
);

/// Where the dashboard lands once Now Playing goes away (issue #899).
/// Default keeps Return to home dashboard view in charge, which goes home
/// as the screensaver starts. Last view goes back to the view the kiosk
/// showed when the screensaver started, Chosen view to a picked one.
const sendspinFullscreenReturn = SettingDef<String>(
  key: 'sendspin.fullscreen_return',
  type: SettingType.select,
  defaultValue: 'default',
  title: 'After dismissing',
  description:
      'The dashboard view to show after Now Playing is dismissed. Default '
      'follows Return to home dashboard view.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  options: ['default', 'last', 'custom'],
  optionLabels: {
    'default': 'Default',
    'last': 'Last view',
    'custom': 'Chosen view',
  },
  dependsOn: 'sendspin.player_active',
);

/// The view Chosen view goes to, picked from the instance's dashboards in
/// both UIs like the Home Assistant Dashboard screensaver's.
const sendspinFullscreenReturnView = SettingDef<String>(
  key: 'sendspin.fullscreen_return_view',
  type: SettingType.string,
  defaultValue: '',
  title: 'Dashboard view',
  description: 'The view to show after Now Playing is dismissed.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  dependsOn: 'sendspin.fullscreen_return',
  dependsOnValue: 'custom',
);

/// Where the kiosk menu's Now Playing row had its own switch. A link to
/// Drawer menu items now (issue #1194), which decides every row.
const sendspinFullscreenShortcut = SettingDef<bool>(
  key: 'sendspin.fullscreen_shortcut',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  dependsOn: 'sendspin.player_active',
  linksTo: 'ui.drawer_items',
);

/// The Now Playing view's player chip, the way into the speaker group
/// menu. Off, the view names no player and offers no menu.
const sendspinSpeakerPill = SettingDef<bool>(
  key: 'sendspin.speaker_pill',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show speaker selection pill',
  description:
      'Shows speaker selection for 5 seconds after screen interaction. Add or remove speakers from the current group.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  dependsOn: 'sendspin.player_active',
);

/// The speakers the pill's group menu offers (issue #974), a JSON list of
/// picker ids (`ma:<player id>`, `sonos:<room id>`). Empty offers every
/// player. Only the ids of the source the menu reads from count, and a
/// player already in the group keeps its row so it can still leave. Its
/// row is hand-built on each surface: a multiple pick over Music
/// Assistant's players and the Sonos rooms, a chip per source. A Home
/// Assistant player has no menu, so no row.
const sendspinSpeakerPillPlayers = SettingDef<String>(
  key: 'sendspin.speaker_pill_players',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Filter the speaker selection pill',
  description:
      'Only these speakers show in the pill. Speakers already in the group '
      'always show.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  dependsOn: 'sendspin.speaker_pill',
  alsoDependsOn: 'sendspin.player_source',
  alsoDependsOnValue: ['', 'ma', 'sonos'],
  perDevice: true,
  normalizer: normalizeSpeakerPillPlayers,
);

/// Pills along the bottom edge of the Now Playing view with the current
/// track's audio quality: Hi-Res or CD quality, codec, bit depth, sample
/// rate, bitrate and source. Music Assistant is the only source that
/// reports them, so the row stays empty for other players.
const sendspinAudioQuality = SettingDef<bool>(
  key: 'sendspin.audio_quality',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show audio quality',
  description:
      'Shows the format, bit depth, sample rate, bitrate and source of the '
      'current track at the bottom of Now Playing. Requires Music '
      'Assistant.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  dependsOn: 'sendspin.player_active',
);

/// Stores [sendspinSpeakerPillPlayers] as a clean list: strings only, each
/// once, so a hand-written API value that is not a list reads as empty.
Object normalizeSpeakerPillPlayers(Object value) => jsonEncode(
  decodeSpeakerPillPlayers(value is String ? value : '').toSet().toList(),
);

/// [sendspinSpeakerPillPlayers] read back: the stored ids, in order, with
/// anything that is not a string dropped. Empty for a value that does not
/// parse.
List<String> decodeSpeakerPillPlayers(String value) {
  try {
    final decoded = jsonDecode(value);
    if (decoded is! List) return const [];
    return [
      for (final id in decoded)
        if (id is String && id.isNotEmpty) id,
    ];
  } catch (_) {
    return const [];
  }
}

/// A cover on every row of the queue panel: the server's or the
/// speaker's own thumbnail, fetched as the rows come into view.
const sendspinQueueArt = SettingDef<bool>(
  key: 'sendspin.queue_art',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show album art in the queue',
  description: 'A cover on every row of the queue panel.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  dependsOn: 'sendspin.player_active',
);

const sendspinLyrics = SettingDef<bool>(
  key: 'sendspin.lyrics',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show lyrics',
  description:
      'Show the current track\'s lyrics on the Now Playing screen, in time '
      'with the music. Music Assistant supplies them when it is set up '
      '(local .lrc files included); other tracks are looked up on LRCLIB.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  // The Now Playing view's own lyrics button flips this and the choice
  // sticks, so no settings row: two places to flip one thing only invite
  // confusion. The Lyrics page's Enable lyrics is the master switch
  // above it.
  hidden: true,
);

/// The queue panel in the lyrics' slot, persisted like the lyrics are:
/// the view's queue button flips it and keeps the two exclusive. No
/// settings row, for the same reason the lyrics have none.
const sendspinFullscreenQueue = SettingDef<bool>(
  key: 'sendspin.fullscreen_queue',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show queue',
  description:
      'The queue from the playing track on, in place of the lyrics on the '
      'Now Playing view.',
  category: 'Sendspin',
  subpage: 'Now Playing',
  section: 'User Interface',
  hidden: true,
);

// ── Visualizer ─────────────────────────────────────────────────────────
// What Now Playing draws from the music. Off by default, and off it looks
// the way it always did.

const sendspinVisualizer = SettingDef<bool>(
  key: 'sendspin.visualizer',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable visualizer',
  description: 'Draws the music on Now Playing while it plays.',
  category: 'Sendspin',
  subpage: 'Visualizer',
  section: 'Visualizer',
  dependsOn: 'sendspin.player_active',
);

/// A visualizer a plugin publishes: `plugin:`, the plugin's id and the
/// visualizer's key. One that is not there is drawn as Halo.
bool isPluginVisualizer(Object? value) =>
    value is String &&
    RegExp(
      r'^plugin:[a-z][a-z0-9_-]{0,63}:[a-z][a-z0-9_]{0,39}$',
    ).hasMatch(value);

const sendspinVisualizerStyle = SettingDef<String>(
  key: 'sendspin.visualizer_style',
  type: SettingType.select,
  defaultValue: 'halo',
  title: 'Visualizer',
  description: 'Plugins can add more.',
  category: 'Sendspin',
  subpage: 'Visualizer',
  section: 'Visualizer',
  options: ['halo', 'ridge'],
  optionLabels: {'halo': 'Halo', 'ridge': 'Ridge'},
  dependsOn: 'sendspin.visualizer',
);

const sendspinVisualizerColors = SettingDef<String>(
  key: 'sendspin.visualizer_colors',
  type: SettingType.select,
  defaultValue: 'album',
  title: 'Colors',
  description: 'Taken from the album art or one color you pick.',
  category: 'Sendspin',
  subpage: 'Visualizer',
  section: 'Visualizer',
  options: ['album', 'custom'],
  optionLabels: {'album': 'Album art', 'custom': 'Custom'},
  dependsOn: 'sendspin.visualizer',
);

const sendspinVisualizerColor = SettingDef<String>(
  key: 'sendspin.visualizer_color',
  type: SettingType.string,
  // Stored as "r,g,b"; both UIs render a real color picker for it.
  defaultValue: '95,190,255',
  title: 'Color',
  description: 'The other shades follow from it.',
  category: 'Sendspin',
  subpage: 'Visualizer',
  section: 'Visualizer',
  dependsOn: 'sendspin.visualizer_colors',
  dependsOnValue: 'custom',
);

const sendspinVisualizerIntensity = SettingDef<num>(
  key: 'sendspin.visualizer_intensity',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Intensity',
  description: 'How much it moves with the music.',
  category: 'Sendspin',
  subpage: 'Visualizer',
  section: 'Visualizer',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
  dependsOn: 'sendspin.visualizer',
);

const sendspinVisualizerShowArt = SettingDef<bool>(
  key: 'sendspin.visualizer_show_art',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show album art',
  description:
      'Keeps a small cover on screen when the visualizer does not show one.',
  category: 'Sendspin',
  subpage: 'Visualizer',
  section: 'Now Playing',
  dependsOn: 'sendspin.visualizer',
);

/// Not under Enable visualizer: the button is what turns it on.
const sendspinVisualizerButton = SettingDef<bool>(
  key: 'sendspin.visualizer_button',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show visualizer button',
  description:
      'Turns the visualizer on and off from Now Playing. Hold it to pick '
      'another.',
  category: 'Sendspin',
  subpage: 'Visualizer',
  section: 'Now Playing',
  dependsOn: 'sendspin.player_active',
);

/// The followed player is another speaker, so the music reaches the kiosk
/// through the room only.
const sendspinVisualizerMicrophone = SettingDef<bool>(
  key: 'sendspin.visualizer_microphone',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Listen with the microphone',
  description:
      'Follows the music in the room when it plays on another speaker. '
      'Quiet music is boosted automatically. While this is off, Now '
      'Playing shows the album art.',
  category: 'Sendspin',
  subpage: 'Visualizer',
  section: 'Music on other speakers',
  dependsOn: 'sendspin.visualizer',
);

/// Lyrics for every source, on the Lyrics page. The master switch: off,
/// the Now Playing view has no lyrics button and fetches nothing.
const sendspinLyricsEnabled = SettingDef<bool>(
  key: 'sendspin.lyrics_enabled',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable lyrics',
  description:
      'Synchronized lyrics on the Now Playing view, for every player '
      'source.',
  category: 'Sendspin',
  subpage: 'Lyrics',
  section: 'Lyrics',
);

/// Where the words come from: LRCLIB's public database directly, or
/// Music Assistant's providers (the user's own .lrc files among them),
/// which need the connection on the Music Assistant page.
const sendspinLyricsSource = SettingDef<String>(
  key: 'sendspin.lyrics_source',
  type: SettingType.select,
  defaultValue: 'lrclib',
  title: 'Lyrics source',
  description:
      'Where the lyrics come from. Music Assistant needs the server '
      'address and token on its page.',
  category: 'Sendspin',
  subpage: 'Lyrics',
  section: 'Lyrics',
  dependsOn: 'sendspin.lyrics_enabled',
  options: ['lrclib', 'ma'],
  optionLabels: {'lrclib': 'LRCLIB', 'ma': 'Music Assistant'},
);

/// With LRCLIB as the source: a device that cannot reach it (no internet
/// access, or an outage) asks Music Assistant instead, when a connection
/// is configured.
const sendspinLyricsFallback = SettingDef<bool>(
  key: 'sendspin.lyrics_fallback_ma',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Fallback to Music Assistant',
  description:
      'If LRCLIB is unreachable, Music Assistant is asked instead. Needs '
      'the Music Assistant connection.',
  category: 'Sendspin',
  subpage: 'Lyrics',
  section: 'Lyrics',
  dependsOn: 'sendspin.lyrics_source',
  dependsOnValue: 'lrclib',
);

/// A station reports the time since it was tuned in, not where its song is
/// (discussion #2277). Off, the lyrics follow a clock that starts at each
/// title change.
const sendspinLyricsHideRadio = SettingDef<bool>(
  key: 'sendspin.lyrics_hide_radio',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Hide lyrics on radio stations',
  description:
      'Stations do not report when a song starts. When off, lyrics start '
      'at each title change and their timing is approximate.',
  category: 'Sendspin',
  subpage: 'Lyrics',
  section: 'Lyrics',
  dependsOn: 'sendspin.lyrics_enabled',
);

const sendspinLyricsOffset = SettingDef<num>(
  key: 'sendspin.lyrics_offset',
  type: SettingType.number,
  defaultValue: 0.3,
  title: 'Lyrics timing',
  description:
      'Shift the lyrics against the music. Positive shows each line '
      'earlier, negative later. Worth a nudge on tracks that read '
      'consistently off.',
  category: 'Sendspin',
  subpage: 'Lyrics',
  section: 'Lyrics',
  dependsOn: 'sendspin.lyrics_enabled',
  min: -3,
  max: 3,
  step: 0.1,
  unit: 's',
);

// ── Music Library ─────────────────────────────────────────────────────
// Browse and play music from Music Assistant, a Home Assistant speaker's
// media or a Sonos household, on the player Now Playing follows.

/// Where the kiosk menu's Music Library row had its own switch. A link to
/// Drawer menu items now (issue #1194), which decides every row.
const libraryMenu = SettingDef<bool>(
  key: 'library.menu',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'Music Library',
  linksTo: 'ui.drawer_items',
);

const libraryIdleCloseMinutes = SettingDef<String>(
  key: 'library.idle_close_minutes',
  type: SettingType.select,
  defaultValue: '2',
  title: 'Close when idle',
  description:
      'Returns to the dashboard after no touch for this long. In the '
      'Compass layout, Return to center applies instead.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'Music Library',
  options: ['0', '1', '2', '5', '10'],
  optionLabels: {
    '0': 'Never',
    '1': '1 minute',
    '2': '2 minutes',
    '5': '5 minutes',
    '10': '10 minutes',
  },
);

/// The source the library opens on: ma, ha or sonos. Empty starts with
/// the source of the player Now Playing follows, else the first one set
/// up. Switching the source in the library writes it here too.
const librarySource = SettingDef<String>(
  key: 'library.source',
  type: SettingType.select,
  defaultValue: '',
  title: 'Source',
  description:
      'Where the library lists music from. Automatic starts with the '
      'source of the speaker Now Playing follows.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'Music Library',
  options: ['', 'ma', 'ha', 'sonos'],
  optionLabels: {
    '': 'Automatic',
    'ma': 'Music Assistant',
    'ha': 'Home Assistant',
    'sonos': 'Sonos',
  },
);

/// The order a Music Assistant playlist lists and plays its tracks in
/// (issue #1887): playlist keeps the playlist's own order, newest puts
/// the last added track first. A tap on a track plays on in that order.
const libraryPlaylistOrder = SettingDef<String>(
  key: 'library.playlist_order',
  type: SettingType.select,
  defaultValue: 'playlist',
  title: 'Playlist track order',
  description:
      'Order of the tracks in Music Assistant playlists, in the list and '
      'when played.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'Music Library',
  options: ['playlist', 'newest'],
  optionLabels: {'playlist': 'Playlist order', 'newest': 'Newest first'},
);

/// The library button beside the close button on the Now Playing view.
const libraryNowPlayingButton = SettingDef<bool>(
  key: 'library.now_playing_button',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show on Now Playing',
  description: 'Add a Music Library button next to the close button.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'Music Library',
);

/// Artists in square tiles like albums and playlists, instead of round.
const librarySquareArtwork = SettingDef<bool>(
  key: 'library.square_artwork',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Square artwork',
  description: 'Show artists in square tiles, like albums and playlists.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'User Interface',
);

/// The logo of each provider on what Music Assistant lists (discussion
/// #1935): on the cover of a tile and at the end of a row, so the same
/// album found in a music folder and on a streaming service can be told
/// apart. Other sources name no providers.
const libraryProviderIcons = SettingDef<bool>(
  key: 'library.provider_icons',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Provider icons',
  description:
      'Show which provider each Music Assistant album, artist, track and '
      'playlist comes from.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'User Interface',
);

/// The size of the library's text, as a percentage of the device's own.
const libraryTextScale = SettingDef<num>(
  key: 'library.text_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Text scale',
  description: 'Size of the titles, names and labels in the library.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'User Interface',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
);

/// How large the library's tiles are: comfortable fits fewer in a row,
/// compact more.
const libraryGridDensity = SettingDef<String>(
  key: 'library.grid_density',
  type: SettingType.select,
  defaultValue: 'standard',
  title: 'Grid density',
  description: 'Size of the tiles in the library. Compact fits more in a row.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'User Interface',
  options: ['comfortable', 'standard', 'compact'],
  optionLabels: {
    'comfortable': 'Comfortable',
    'standard': 'Standard',
    'compact': 'Compact',
  },
);

/// The library's lists as rows instead of a grid of tiles (discussion
/// #1935): Artists, Albums and the rest under Library and the search
/// results of one kind. Discover's shelves and the albums on an artist's
/// page keep their tiles.
const libraryListView = SettingDef<bool>(
  key: 'library.list_view',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'List view',
  description:
      'Show the library lists and search results as rows instead of tiles.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'User Interface',
);

/// How a tablet lists the library's places (issue #1710): the sidebar,
/// or the rail a short screen uses, which leaves the tiles more room.
/// Automatic takes the rail in portrait. A short screen always has the
/// rail and a phone the tabs along the bottom.
const libraryNavigation = SettingDef<String>(
  key: 'library.navigation',
  type: SettingType.select,
  defaultValue: 'auto',
  title: 'Navigation',
  description:
      'Sidebar or rail on a tablet. Automatic uses the rail in portrait.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'User Interface',
  options: ['auto', 'sidebar', 'rail'],
  optionLabels: {'auto': 'Automatic', 'sidebar': 'Sidebar', 'rail': 'Rail'},
);

/// The source picker in the library (issue #1201). Off keeps the library
/// on [librarySource], which only Settings and the remote admin change.
const librarySourcePicker = SettingDef<bool>(
  key: 'library.source_picker',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show source selection',
  description:
      'Show the source picker in the library. Turn off to keep the library '
      'on the source set above.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'User Interface',
);

/// The speaker pill at the top of the library, the way into the Speakers
/// sheet. Off, the library names no speaker there. A play with no
/// speaker picked and the player bar's volume button on a narrow screen
/// still open the sheet.
const librarySpeakerPill = SettingDef<bool>(
  key: 'library.speaker_pill',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show speaker selection pill',
  description: 'Show the speaker picker at the top of the library.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'User Interface',
);

/// The volume in the library's player bar and the sliders in the Speakers
/// sheet (issue #2275), for a screen children can reach.
const libraryVolume = SettingDef<bool>(
  key: 'library.volume',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show volume control',
  description:
      'Show the volume in the player bar and the volume sliders in the '
      'speaker picker.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'User Interface',
);

/// The players hidden in Music Assistant, under Other speakers and Move in
/// the Speakers sheet (issue #2184). Group leaves them out either way. The
/// followed player shows on the sheet's own card, hidden or not.
const libraryHiddenSpeakers = SettingDef<bool>(
  key: 'library.hidden_speakers',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show hidden speakers',
  description: 'List the speakers that are hidden in Music Assistant.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'User Interface',
);

/// The lists and Browse folders the library leaves out, per source, as
/// JSON (library_hidden.dart). Edited in a checkbox dialog of what each
/// source lists, on the device and in the remote admin.
const libraryHidden = SettingDef<String>(
  key: 'library.hidden',
  type: SettingType.string,
  defaultValue: '{}',
  title: 'Show lists and folders',
  description: 'Choose what the library shows under Library and Browse.',
  category: 'Sendspin',
  subpage: 'Music Library',
  section: 'User Interface',
  validator: validateLibraryHidden,
  normalizer: normalizeLibraryHidden,
);

/// The order each library list was left in, as JSON: the list's key to
/// a LibrarySort name, for example {"playlists": "recentlyPlayed"}.
/// Hidden: set from the sort menu in the library, not a settings row.
const librarySort = SettingDef<String>(
  key: 'library.sort',
  type: SettingType.string,
  defaultValue: '{}',
  title: 'Library sort',
  description: 'Internal: the order each library list was left in.',
  category: 'Sendspin',
  hidden: true,
);

/// Artists lists only the artists credited on an album. Hidden: set from
/// the sort menu in the library.
const libraryAlbumArtists = SettingDef<bool>(
  key: 'library.album_artists',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Album artists only',
  description: 'Internal: Artists lists only album artists.',
  category: 'Sendspin',
  hidden: true,
);

/// Timer group position as "x,y" fractions of the free area.
/// Saved by dragging and kept local to this device.
const voiceTimerPosition = SettingDef<String>(
  key: 'voice.timer_position',
  type: SettingType.string,
  defaultValue: '0.5,0.08',
  title: 'Timer pill position',
  description: 'Saved position of the floating timer pills.',
  category: 'Voice Satellite',
  hidden: true,
  perDevice: true,
);

/// The floating player's position as "x,y" fractions of the free area.
/// Hidden: owned by the drag gesture, not a settings row.
const sendspinPlayerPos = SettingDef<String>(
  key: 'sendspin.player_pos',
  type: SettingType.string,
  defaultValue: '0.98,0.98',
  title: 'Floating player position',
  description: 'Internal position of the floating media player.',
  category: 'Sendspin',
  hidden: true,
  perDevice: true,
);

/// Stable per-install player identity, so Music Assistant sees the same
/// player across restarts. Generated on first start; never shown.
const sendspinClientId = SettingDef<String>(
  key: 'sendspin.client_id',
  type: SettingType.string,
  defaultValue: '',
  title: 'Sendspin client id',
  description: 'Internal identity for the Sendspin player.',
  category: 'Sendspin',
  hidden: true,
  perDevice: true,
);

/// Mirrored Sendspin cryptographic identity (`keypair`, `pairing_psk` and
/// paired server records) so configuration backups restore the same player
/// identity and Music Assistant pairing when `adoptIdentity` is enabled.
const sendspinIdentityState = SettingDef<String>(
  key: 'sendspin.identity_state',
  type: SettingType.string,
  defaultValue: '',
  title: 'Sendspin identity state',
  description:
      'Cryptographic identity and pairing records for the Sendspin player.',
  category: 'Sendspin',
  hidden: true,
  secret: true,
  perDevice: true,
);

// ── DLNA renderer ──────────────────────────────────────────────────────

const dlnaEnabled = SettingDef<bool>(
  key: 'dlna.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable DLNA renderer',
  description:
      'Show images and play media pushed from Home Assistant or any DLNA '
      'app. The device appears as a media player named after the device '
      'name.',
  category: 'DLNA',
);

// Discussion #153: TTS and music pushed to the renderer took over the
// screen with the player card. Images, video and streams still do; only
// media announced as audio stays off screen.
const dlnaAudioBackground = SettingDef<bool>(
  key: 'dlna.audio_background',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Keep audio in the background',
  description: 'Pushed audio plays without taking over the screen.',
  category: 'DLNA',
  dependsOn: 'dlna.enabled',
);

// Still 2325, deliberately. It collides with the secure context proxy, which
// binds the same number on loopback and wins the race on every http instance
// (issue #49) — but the renderer now steps to the next free port instead of
// failing, and moving the default would take every working install with it:
// Home Assistant stores the renderer's URL in its config entry and does not
// follow a device that reappears on another port, so the media_player would
// go unavailable until the user re-added it by hand.
//
// The proxy is the one that cannot move: its port is baked into the page's
// origin, so changing it signs the user out of Home Assistant and loses the
// dashboard's saved data.
/// Empty until the renderer starts, which writes in the port it took and
/// keeps it true from then on. A field that names the port the renderer is
/// actually on is worth more than one that names the port it asked for: it
/// is the number a manually added Home Assistant entry needs, and without it
/// the only place that number appears is the log.
const dlnaPort = SettingDef<String>(
  key: 'dlna.port',
  type: SettingType.string,
  defaultValue: '',
  title: 'Server port',
  description:
      'The port the renderer is on, filled in when it starts. Change it to '
      'move the renderer, or clear it to let it pick again.',
  category: 'DLNA',
  placeholder: 'Set when the renderer starts',
  dependsOn: 'dlna.enabled',
  validator: validatePort,
);

/// A port a server can actually bind: below 1024 needs root, which no app on
/// Android has. Empty is valid and means "pick one".
String? validatePort(Object? value) {
  final text = '${value ?? ''}'.trim();
  if (text.isEmpty) return null;
  final port = int.tryParse(text);
  if (port == null || port < 1024 || port > 65535) {
    return 'Enter a port between 1024 and 65535, or leave it empty';
  }
  return null;
}

// ── ESPHome ────────────────────────────────────────────────────────────
// The kiosk as a native ESPHome device: one master switch runs the API
// server and the kiosk's
// entity surface; the Bluetooth proxy is a subsystem on the same
// connection, in its own section below. The btproxy.* key names predate
// the page and stay for settings-export compatibility.

const esphomeEnabled = SettingDef<bool>(
  key: 'esphome.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable ESPHome',
  description:
      'Serve this kiosk to Home Assistant as an ESPHome device: its '
      'sensors and controls as native entities. Discovered automatically.',
  category: 'ESPHome',
);

/// Decoupled from the master switch, so ESPHome can run just for the
/// Bluetooth proxy. On for new installs: a kiosk added to Home Assistant
/// arrives with its controls. Installs from before keep what they had
/// (SettingsManager's migration writes off where nothing was chosen).
const esphomeEntities = SettingDef<bool>(
  key: 'esphome.entities',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Expose kiosk entities',
  description:
      'Serve the sensors and controls of this device as ESPHome entities.',
  category: 'ESPHome',
  dependsOn: 'esphome.enabled',
);

const esphomeExcludedEntities = SettingDef<String>(
  key: 'esphome.excluded_entities',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Excluded entities',
  description:
      'Pick entities to exclude from Home Assistant. All other available '
      'entities are exposed. Saving reconnects ESPHome.',
  category: 'ESPHome',
  dependsOn: 'esphome.entities',
  validator: _validateEspHomeExcludedEntities,
);

Set<String> decodeEspHomeExcludedEntities(String value) {
  try {
    final decoded = json.decode(value);
    if (decoded is List) return decoded.whereType<String>().toSet();
  } catch (_) {}
  return {};
}

String? _validateEspHomeExcludedEntities(Object? value) {
  try {
    final decoded = json.decode(value as String);
    if (decoded is List &&
        decoded.every((id) => id is String && id.trim().isNotEmpty)) {
      return null;
    }
  } catch (_) {}
  return 'Choose a list of entity IDs.';
}

/// Empty until the first start, which fills it in: a fresh install takes
/// a slug of the device name, so Home Assistant's action names read like
/// the kiosk (`esphome.kitchen_tablet_notification`), and an install that
/// has already announced itself keeps the generated
/// `kiosk-satellite-<id>` name it was discovered under. The value is
/// slugified to a DNS label before it goes on the wire (see
/// node_name.dart): it is also the mDNS instance and hostname.
const esphomeNodeName = SettingDef<String>(
  key: 'esphome.node_name',
  type: SettingType.string,
  defaultValue: '',
  title: 'Node name',
  description:
      'Names this kiosk on the network, and Home Assistant builds its '
      'action names from it. Renaming it renames those actions.',
  category: 'ESPHome',
  placeholder: 'Set on first start',
  dependsOn: 'esphome.enabled',
  perDevice: true,
);

/// Off by default because flipping it changes the identity Home Assistant
/// keys the ESPHome device entry on: existing installs have a device built
/// on the generated address, and adopting the real one creates a new entry.
/// The first successful read is stored (see adoptedWifiMac), so the identity
/// holds even if the address later becomes unreadable. Turning it off drops
/// the stored address, and turning it back on reads the hardware again.
const esphomeRealMac = SettingDef<bool>(
  key: 'esphome.real_mac',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Use real Wi-Fi MAC address',
  description:
      'Home Assistant links this kiosk with the same device your network '
      'integrations already track. Changing this creates a new ESPHome '
      'device in Home Assistant.',
  category: 'ESPHome',
  subpage: 'Advanced settings',
  dependsOn: 'esphome.enabled',
  perDevice: true,
);

/// The address typed in by hand (issue #300), for the devices where Android
/// will not reveal it: only read once the hardware read has come back
/// empty, so a working hardware read always wins (see wifiMacIdentity).
/// Hidden from the generic render: both UIs draw it under the real-MAC
/// switch's status row, and only while that row reports the hardware read
/// failed, since anywhere else it would invite overriding a good address.
const esphomeMacOverride = SettingDef<String>(
  key: 'esphome.mac_override',
  type: SettingType.string,
  defaultValue: '',
  title: 'Spoof Wi-Fi MAC address',
  description:
      'Since the MAC address cannot be resolved, you can use this field '
      'to enter your own. Changing this creates a new ESPHome device in '
      'Home Assistant.',
  category: 'ESPHome',
  subpage: 'Advanced settings',
  placeholder: 'AA:BB:CC:DD:EE:FF',
  dependsOn: 'esphome.real_mac',
  hidden: true,
  validator: validateMacAddress,
  normalizer: normalizeMacAddressSetting,
  perDevice: true,
);

/// Canonical uppercase colon form of a hardware address typed any of the
/// usual ways (colons, dashes, dots, or twelve bare hex digits), or null
/// for anything that is not a usable interface address: wrong shape, all
/// zeros, Android's 02:00:00:00:00:00 privacy stub, multicast bit set.
/// Locally-administered addresses pass on purpose, the same rule the
/// native resolver applies: a randomized per-network MAC is locally
/// administered and is precisely the address the router sees.
String? normalizeMacAddress(String raw) {
  final hex = raw.trim().toUpperCase().replaceAll(RegExp(r'[:\-.\s]'), '');
  if (!RegExp(r'^[0-9A-F]{12}$').hasMatch(hex)) return null;
  final mac = [
    for (var i = 0; i < 12; i += 2) hex.substring(i, i + 2),
  ].join(':');
  if (mac == '00:00:00:00:00:00' || mac == '02:00:00:00:00:00') return null;
  if (int.parse(mac.substring(0, 2), radix: 16) & 0x01 != 0) return null;
  return mac;
}

/// Empty clears the address; anything else must normalize.
String? validateMacAddress(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  if (normalizeMacAddress(value) == null) {
    return 'Enter a valid MAC address.';
  }
  return null;
}

/// [SettingDef.normalizer] adapter for [normalizeMacAddress]; an empty
/// value stays empty.
Object normalizeMacAddressSetting(Object value) =>
    value is String ? (normalizeMacAddress(value) ?? value.trim()) : value;

// ── Notifications ──────────────────────────────────────────────────────
// What a notification pushed from Home Assistant looks and sounds like
// (issues #320, #390). The sound rows are the device's defaults: the
// `notification` action can name a sound and a volume per call, and falls
// back to these when it does not.

/// How see-through the notification cards are (issue #390: a card over a
/// screensaver clock should not blot it out). Zero is the opaque card
/// there always was; the default lets a little of the screen through. The
/// slider fades the card's surface only - the words and the icon stay
/// solid, because a notification that cannot be read defeats itself.
const notificationsTransparency = SettingDef<num>(
  key: 'notifications.transparency',
  type: SettingType.number,
  defaultValue: 0.2,
  title: 'Transparency',
  description:
      'Lets the screen behind show through the notification cards. '
      'Text and icons stay solid.',
  category: 'ESPHome',
  section: 'Appearance',
  subpage: 'Notifications',
  min: 0,
  max: 1,
  step: 0.05,
  unit: '%',
  dependsOn: 'esphome.enabled',
);

/// Frosts what shows through a transparent card, so the message stays
/// readable over a busy photo. A slider rather than a switch: how much
/// frost a photo needs is taste, and one fixed strength read as broken on
/// some screens. Zero is no blur at all. Does nothing while the card is
/// opaque, which is why it lives beside the transparency slider rather
/// than gating on it.
const notificationsBlur = SettingDef<num>(
  key: 'notifications.blur',
  type: SettingType.number,
  defaultValue: 0.3,
  title: 'Background blur',
  description:
      'Blurs what shows through a transparent notification card. Note: '
      'Blur cannot be applied over the Home Assistant dashboard surface.',
  category: 'ESPHome',
  section: 'Appearance',
  subpage: 'Notifications',
  min: 0,
  max: 1,
  step: 0.05,
  unit: '%',
  dependsOn: 'esphome.enabled',
);

/// The name of a file in the sounds folder (see NotificationSounds), or
/// empty for the bundled chime. A name rather than a path so a backup
/// restored onto another kiosk still means the same file; both UIs draw
/// it as a dropdown over the folder's contents. A name whose file has
/// since gone plays the bundled chime, so a stale value costs nothing.
const notificationsChimeFile = SettingDef<String>(
  key: 'notifications.chime_file',
  type: SettingType.string,
  defaultValue: '',
  title: 'Notification sound',
  description:
      'Sound files are read from Android/data/me.jxl.kiosk_satellite/'
      'files/sounds on the device, also reachable from the File Manager.',
  category: 'ESPHome',
  section: 'Sound',
  subpage: 'Notifications',
  dependsOn: 'esphome.enabled',
  validator: validateNotificationSound,
);

/// What a notification sound may be: audio containers every Android the
/// app runs on (7.0 and up) decodes natively, so a pick that plays on the
/// tablet it was chosen on plays on every other kiosk it is restored to.
/// Deliberately no video containers (an .mp4 with an audio track would
/// play, and invites picking a movie) and no Opus, whose Ogg support was
/// patchy on the older releases.
const notificationSoundExtensions = [
  'mp3',
  'ogg',
  'oga',
  'wav',
  'flac',
  'm4a',
  'aac',
];

/// The extension of [path] in lower case, without the dot, or empty.
String fileExtension(String path) {
  final name = path.split('/').last;
  final dot = name.lastIndexOf('.');
  return dot <= 0 ? '' : name.substring(dot + 1).toLowerCase();
}

/// Empty clears the sound; anything else has to be a bare file name (no
/// folders: the sounds folder is the only place looked in) with one of
/// [notificationSoundExtensions]. Also what the device picker, the remote
/// upload, the action's `chime_file` and a settings import are held to,
/// so a file of the wrong kind cannot reach the chime by any door.
String? validateNotificationSound(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  final name = value.trim();
  if (name.contains('/') || name.contains('\\') || name.startsWith('.')) {
    return 'Enter a file name, not a path.';
  }
  if (notificationSoundExtensions.contains(fileExtension(name))) return null;
  return 'Pick an MP3, OGG, WAV, FLAC, M4A or AAC file.';
}

// ── Announcements (subpage under ESPHome) ──
// Home Assistant speaks on this kiosk through the `announce` ESPHome
// action: a message its text to speech turns into audio, or an audio
// URL, decoded and played here, with a chime first. No other kiosk is
// involved, unlike the intercom's Announce to all.

const announcementsEnabled = SettingDef<bool>(
  key: 'announcements.enabled',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable announcements',
  description:
      'Play the announcements Home Assistant sends with the announce action.',
  category: 'ESPHome',
  subpage: 'Announcements',
  dependsOn: 'esphome.enabled',
);

/// The Home Assistant text to speech entity the announce action speaks
/// with; empty picks the first one Home Assistant has. Picked from the
/// list, never typed.
const announcementsTtsEngine = SettingDef<String>(
  key: 'announcements.tts_engine',
  type: SettingType.string,
  defaultValue: '',
  title: 'Text to speech engine',
  description:
      'The Home Assistant text to speech entity that speaks announcements.',
  category: 'ESPHome',
  section: 'Text to Speech',
  subpage: 'Announcements',
  dependsOn: 'announcements.enabled',
  placeholder: 'First available',
);

/// The language the announcements' engine speaks, from those it lists;
/// empty leaves it to the engine. Also picks which voices the Voice row
/// offers. Only under an engine picked by name: First available has no
/// languages to list.
const announcementsTtsLanguage = SettingDef<String>(
  key: 'announcements.tts_language',
  type: SettingType.string,
  defaultValue: '',
  title: 'Language',
  description: 'The language announcements are spoken in.',
  category: 'ESPHome',
  section: 'Text to Speech',
  subpage: 'Announcements',
  dependsOn: 'announcements.tts_engine',
  dependsOnValue: {'ne': ''},
  placeholder: 'Default',
);

/// The voice the announcements' engine speaks with, from those it lists
/// for the language; empty leaves it to the engine.
const announcementsTtsVoice = SettingDef<String>(
  key: 'announcements.tts_voice',
  type: SettingType.string,
  defaultValue: '',
  title: 'Voice',
  description: 'The voice that speaks announcements.',
  category: 'ESPHome',
  section: 'Text to Speech',
  subpage: 'Announcements',
  dependsOn: 'announcements.tts_engine',
  dependsOnValue: {'ne': ''},
  placeholder: 'Default',
);

const announcementsChime = SettingDef<bool>(
  key: 'announcements.chime',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Chime first',
  description: 'Play a chime before the announcement.',
  category: 'ESPHome',
  section: 'Chime',
  subpage: 'Announcements',
  dependsOn: 'announcements.enabled',
);

/// A file in the sounds folder like the notification sound, or empty for
/// the built-in announcement chime. Plays at the notification volume.
const announcementsChimeFile = SettingDef<String>(
  key: 'announcements.chime_file',
  type: SettingType.string,
  defaultValue: '',
  title: 'Chime sound',
  description: 'Plays as loud as the announcement.',
  category: 'ESPHome',
  section: 'Chime',
  subpage: 'Announcements',
  dependsOn: 'announcements.chime',
  validator: validateNotificationSound,
);

/// Independent of the mixer's faders on purpose: a notification is not
/// assistant speech and not media, and its loudness should not move when
/// either of those sliders does. Only the device's own master volume
/// still scales it, as it scales every sound the tablet makes.
const notificationsVolume = SettingDef<num>(
  key: 'notifications.volume',
  type: SettingType.number,
  defaultValue: 0.7,
  title: 'Notification volume',
  description:
      'How loud the notification sound plays, apart from the media and '
      'assistant volumes.',
  category: 'ESPHome',
  section: 'Sound',
  subpage: 'Notifications',
  min: 0,
  max: 1,
  step: 0.05,
  unit: '%',
  dependsOn: 'esphome.enabled',
);

/// The notification sound on Android's alarm stream (issue #1929): a
/// bedside kiosk kept quiet for music at night still has to be heard when
/// the doorbell rings. The master volume is the media stream's, so on the
/// alarm stream it neither lowers the sound nor mutes it, and Notification
/// volume or the action's `volume` is the whole of its loudness. Off by
/// default: a kiosk turned down keeps its notifications turned down.
const notificationsAlarmStream = SettingDef<bool>(
  key: 'notifications.alarm_stream',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Ignore master volume',
  description:
      'Play the notification sound on the alarm stream. The master volume '
      'then has no effect on it.',
  category: 'ESPHome',
  section: 'Sound',
  subpage: 'Notifications',
  dependsOn: 'esphome.enabled',
);

// ── Location ───────────────────────────────────────────────────────────
// The device's GPS position as ESPHome sensors (issue #363: a tablet in an
// RV is the one receiver that is always on and always in the vehicle).
// Opt-in, since a GPS receiver costs battery and the position is the most
// private thing a kiosk can report. The entities exist only while the
// switch is on: flipping it re-registers the device, which is a deliberate
// setup-time choice, not something an automation drives.

/// Kept off in the setting itself where the device has no GPS receiver (at
/// boot and whenever something turns it on: the remote API, a settings
/// import), so every reader of the switch agrees, and both settings pages
/// render it disabled with the reason.
const locationEnabled = SettingDef<bool>(
  key: 'location.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Report location',
  description:
      'Read the GPS position and serve it to Home Assistant as latitude, '
      'longitude, accuracy, altitude and speed sensors. Turning this on or '
      'off re-registers the ESPHome device.',
  category: 'ESPHome',
  section: 'GPS Sensor',
  subpage: 'GPS Sensor',
  dependsOn: 'esphome.entities',
);

/// How often the receiver is asked for a fix. Sixty seconds tracks a
/// moving vehicle closely enough for zones and border crossings while
/// keeping the recorder quiet; a fix is only pushed when one arrives, so a
/// parked device with a steady position costs Home Assistant nothing.
const locationInterval = SettingDef<num>(
  key: 'location.interval',
  type: SettingType.number,
  defaultValue: 60,
  title: 'Update interval',
  description: 'Seconds between position readings.',
  category: 'ESPHome',
  section: 'GPS Sensor',
  subpage: 'GPS Sensor',
  min: 10,
  max: 600,
  step: 10,
  unit: 's',
  dependsOn: 'location.enabled',
);

const btproxyEnabled = SettingDef<bool>(
  key: 'btproxy.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable Bluetooth proxy',
  description: 'Relay nearby Bluetooth devices to Home Assistant.',
  category: 'ESPHome',
  section: 'Bluetooth Proxy',
  subpage: 'Bluetooth Proxy',
  dependsOn: 'esphome.enabled',
);

/// How much of the time the radio listens. BALANCED (about a fifth of the
/// time) is the default: on some stacks every advertisement costs real CPU
/// (Meta's Bluetooth stack logs a verbose line per packet, 500 lines a
/// second in a busy home, a third of a core in the Bluetooth process plus
/// the log daemon behind it) and a fifth of the window cut that to a
/// twentieth on a Portal with the same devices heard. LOW_LATENCY (a 100%
/// window, what the proxy did before this setting existed) hears slow
/// beacons the moment they air, LOW_POWER listens a tenth of the time.
/// Applied live;
/// the scan session restarts, the server does not.
const btproxyScanDuty = SettingDef<String>(
  key: 'btproxy.scan_duty',
  type: SettingType.select,
  defaultValue: 'balanced',
  title: 'Scan intensity',
  description:
      'How much of the time the radio listens. Lower cuts CPU; devices that '
      'advertise rarely take longer to appear.',
  category: 'ESPHome',
  section: 'Bluetooth Proxy',
  subpage: 'Bluetooth Proxy',
  options: ['low_latency', 'balanced', 'low_power'],
  optionLabels: {
    'low_latency': 'Continuous',
    'balanced': 'Balanced',
    'low_power': 'Low power',
  },
  dependsOn: 'btproxy.enabled',
);

/// Some Bluetooth stacks (a Tab S8 on Android 16) stop the proxy's scan the
/// moment the screen goes off: they count its match-everything filter as
/// "unfiltered", which Android only runs on a lit screen. On, the scan
/// sends a filter list those stacks accept instead (BleScanEngine's
/// scanFilters). It is opt-in because every advertisement is then matched
/// in software, which costs the Bluetooth process CPU for as long as the
/// screen is off. Android 13+ only, so hidden below it (BtProxyManager).
/// Applied live: the scan session restarts, the server does not.
const btproxyScreenOffScan = SettingDef<bool>(
  key: 'btproxy.screen_off_scan',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Keep scanning with the screen off',
  description:
      'Turn on if the proxy stops relaying while the screen is off. Uses '
      'more CPU.',
  category: 'ESPHome',
  section: 'Bluetooth Proxy',
  subpage: 'Bluetooth Proxy',
  dependsOn: 'btproxy.enabled',
);

/// The proxy tells Home Assistant two addresses: the ESPHome device's MAC
/// and a Bluetooth one, which names the scanner. Ours were two unrelated
/// generated values, while an ESP32's sit two apart, and Bermuda links a
/// scanner to its ESPHome device only when they are within a few of each
/// other. One unlinked scanner costs Bermuda 0.8.7 the per-proxy distance
/// sensors of every scanner (issue #1442). On, both are the device's MAC,
/// which is how Home Assistant reads a proxy that sends no Bluetooth
/// address. Opt-in because the scanner's address changes in Home
/// Assistant, and whatever is stored per scanner there (Bermuda's signal
/// offsets) has to be entered again. Read at connect, so a change
/// restarts the server.
const btproxyDeviceMac = SettingDef<bool>(
  key: 'btproxy.device_mac',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Use the device MAC address for Bluetooth',
  description:
      'Lets integrations like Bermuda link this proxy to its device. '
      'Changes the proxy\'s address in Home Assistant.',
  category: 'ESPHome',
  section: 'Bluetooth Proxy',
  subpage: 'Bluetooth Proxy',
  dependsOn: 'btproxy.enabled',
);

const btproxyConnections = SettingDef<bool>(
  key: 'btproxy.connections',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Allow device connections',
  description:
      'Home Assistant can connect to Bluetooth devices through this proxy.',
  category: 'ESPHome',
  section: 'Bluetooth Proxy',
  subpage: 'Bluetooth Proxy',
  dependsOn: 'btproxy.enabled',
);

/// Generated on first enable, then stable for the install's lifetime: Home
/// Assistant stores it in the config entry, so regenerating would take the
/// proxy offline until the user re-entered it. Deliberately NOT `secret`:
/// the whole point of this value is that the user reads it back and pastes
/// it into Home Assistant's encryption key prompt.
const btproxyKey = SettingDef<String>(
  key: 'btproxy.key',
  type: SettingType.string,
  defaultValue: '',
  title: 'Encryption key',
  description:
      'Paste this key into Home Assistant when it asks for the encryption '
      'key. Generated automatically on first start.',
  category: 'ESPHome',
  placeholder: 'Generated on first start',
  dependsOn: 'esphome.enabled',
  perDevice: true,
);

/// Off by default, and the description names the exact host: Home Assistant
/// households run local-first on purpose, and a wall tablet quietly calling
/// an internet API is precisely what they de-install apps over. The lookup
/// sends hardware address prefixes only (never full addresses), one request
/// per manufacturer prefix ever, cached forever after.
const btproxyMacLookup = SettingDef<bool>(
  key: 'btproxy.mac_lookup',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Look up device manufacturers online',
  description:
      'Names unknown nearby devices by their hardware address prefix using '
      'api.macvendors.com. Only the 3-byte manufacturer prefix is sent, '
      'once per manufacturer; nothing else leaves the device.',
  category: 'ESPHome',
  section: 'Nearby devices',
  subpage: 'Bluetooth Proxy',
  dependsOn: 'btproxy.enabled',
);

const btproxyNearbySort = SettingDef<String>(
  key: 'btproxy.nearby_sort',
  type: SettingType.select,
  defaultValue: 'last_seen',
  title: 'Sort by',
  description: 'The order of the nearby devices list below.',
  category: 'ESPHome',
  section: 'Nearby devices',
  subpage: 'Bluetooth Proxy',
  options: ['last_seen', 'name', 'mac', 'rssi'],
  optionLabels: {
    'last_seen': 'Last seen',
    'name': 'Name',
    'mac': 'MAC address',
    'rssi': 'Signal strength',
  },
  dependsOn: 'btproxy.enabled',
);

const btproxyPort = SettingDef<String>(
  key: 'btproxy.port',
  type: SettingType.string,
  defaultValue: '',
  title: 'API port',
  description:
      'The port Home Assistant connects to. Leave empty for the ESPHome '
      'standard, 6053.',
  category: 'ESPHome',
  placeholder: '6053',
  dependsOn: 'esphome.enabled',
  validator: validatePort,
);

/// Born from a kiosk across the house that kept winning an EcoFlow's
/// connection, completing auth, then losing the link to distance seconds
/// later, all while its held slot blocked the proxy that could actually
/// hold it. Refusing weak connects makes Home Assistant fail over to a
/// closer proxy immediately. Last in its group by request.
const btproxyMinConnectRssi = SettingDef<String>(
  key: 'btproxy.min_connect_rssi',
  type: SettingType.select,
  defaultValue: '',
  title: 'Minimum signal for connections',
  description:
      'Refuse device connections heard weaker than this, so a closer '
      'proxy takes them instead.',
  category: 'ESPHome',
  section: 'Bluetooth Proxy',
  subpage: 'Bluetooth Proxy',
  options: ['', '-70', '-80', '-85', '-90'],
  optionLabels: {
    '': 'No limit',
    '-70': '-70 dBm (same room)',
    '-80': '-80 dBm',
    '-85': '-85 dBm',
    '-90': '-90 dBm (edge of range)',
  },
  dependsOn: 'btproxy.connections',
);

// ── iBeacon ────────────────────────────────────────────────────────────
// Broadcasts an Apple iBeacon frame from the device's Bluetooth LE radio
// for room presence and Bluetooth proxy distance calibration (issue #2230).
// Listed under ESPHome beside Bluetooth Proxy, without gating on
// esphome.enabled so a kiosk can act as a fixed beacon even with the
// ESPHome server turned off.

const ibeaconEnabled = SettingDef<bool>(
  key: 'ibeacon.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable iBeacon',
  description:
      'Broadcast a Bluetooth LE iBeacon for room presence and Bluetooth '
      'proxy distance calibration.',
  category: 'ESPHome',
  section: 'iBeacon',
  subpage: 'iBeacon',
);

const ibeaconUuid = SettingDef<String>(
  key: 'ibeacon.uuid',
  type: SettingType.string,
  defaultValue: '',
  title: 'UUID',
  description:
      'Proximity UUID broadcast in the beacon frame. Generated automatically '
      'on first start, or enter your own. Clear the field to generate a new '
      'one.',
  category: 'ESPHome',
  section: 'iBeacon',
  subpage: 'iBeacon',
  placeholder: 'Generated on first start',
  dependsOn: 'ibeacon.enabled',
  validator: validateIBeaconUuid,
  normalizer: normalizeIBeaconUuidSetting,
  perDevice: true,
);

const ibeaconMajor = SettingDef<num>(
  key: 'ibeacon.major',
  type: SettingType.number,
  defaultValue: 1,
  title: 'Major',
  description:
      'Group identifier from 0 to 65535, often used for a floor or zone.',
  category: 'ESPHome',
  section: 'iBeacon',
  subpage: 'iBeacon',
  dependsOn: 'ibeacon.enabled',
  validator: validateIBeaconId,
  perDevice: true,
);

const ibeaconMinor = SettingDef<num>(
  key: 'ibeacon.minor',
  type: SettingType.number,
  defaultValue: 1,
  title: 'Minor',
  description:
      'Beacon identifier from 0 to 65535, often used for a room or '
      'individual kiosk.',
  category: 'ESPHome',
  section: 'iBeacon',
  subpage: 'iBeacon',
  dependsOn: 'ibeacon.enabled',
  validator: validateIBeaconId,
  perDevice: true,
);

const ibeaconInterval = SettingDef<String>(
  key: 'ibeacon.interval',
  type: SettingType.select,
  defaultValue: '250ms',
  title: 'Advertising interval',
  description:
      'How often beacon frames are sent. Faster intervals update room '
      'presence sooner.',
  category: 'ESPHome',
  section: 'iBeacon',
  subpage: 'iBeacon',
  options: ['100ms', '250ms', '1000ms'],
  optionLabels: {
    '100ms': '100 ms (fast)',
    '250ms': '250 ms (balanced)',
    '1000ms': '1000 ms (low power)',
  },
  dependsOn: 'ibeacon.enabled',
);

const ibeaconTxPower = SettingDef<String>(
  key: 'ibeacon.tx_power',
  type: SettingType.select,
  defaultValue: 'medium',
  title: 'Transmit power',
  description:
      'Radio output power. Lower levels keep the signal from reaching '
      'neighboring rooms.',
  category: 'ESPHome',
  section: 'iBeacon',
  subpage: 'iBeacon',
  options: ['high', 'medium', 'low', 'ultra_low'],
  optionLabels: {
    'high': 'High',
    'medium': 'Medium',
    'low': 'Low',
    'ultra_low': 'Ultra low',
  },
  dependsOn: 'ibeacon.enabled',
);

const ibeaconMeasuredPower = SettingDef<num>(
  key: 'ibeacon.measured_power',
  type: SettingType.number,
  defaultValue: -59,
  min: -100,
  max: 0,
  step: 1,
  unit: 'dBm',
  title: 'Measured power at 1 m',
  description:
      'Expected signal strength one meter away, sent in the beacon frame so '
      'positioning integrations can estimate distance.',
  category: 'ESPHome',
  section: 'iBeacon',
  subpage: 'iBeacon',
  dependsOn: 'ibeacon.enabled',
  perDevice: true,
);

/// Canonical lowercase hyphenated form of an iBeacon UUID typed either as
/// 8-4-4-4-12 or as 32 bare hex digits, or null when malformed.
String? normalizeIBeaconUuid(String raw) {
  final trimmed = raw.trim().toLowerCase();
  if (RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  ).hasMatch(trimmed)) {
    return trimmed;
  }
  if (RegExp(r'^[0-9a-f]{32}$').hasMatch(trimmed)) {
    return '${trimmed.substring(0, 8)}-${trimmed.substring(8, 12)}-'
        '${trimmed.substring(12, 16)}-${trimmed.substring(16, 20)}-'
        '${trimmed.substring(20, 32)}';
  }
  return null;
}

/// Empty clears the UUID so a fresh one is generated on the next active run.
String? validateIBeaconUuid(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  if (normalizeIBeaconUuid(value) == null) {
    return 'Enter a valid 32-character hexadecimal UUID.';
  }
  return null;
}

Object normalizeIBeaconUuidSetting(Object value) =>
    value is String ? (normalizeIBeaconUuid(value) ?? value.trim()) : value;

String? validateIBeaconId(Object? value) {
  final num? parsed = value is num
      ? value
      : value is String
      ? num.tryParse(value.trim())
      : null;
  if (parsed == null ||
      !parsed.isFinite ||
      parsed != parsed.roundToDouble() ||
      parsed < 0 ||
      parsed > 65535) {
    return 'Enter a whole number between 0 and 65535.';
  }
  return null;
}

// ── Kiosk Satellite Service ────────────────────────────────────────────

// The one input the keep-alive service takes from the user. The service
// itself is not optional (ServiceManager, KioskSatelliteService.kt): it is
// what keeps the Home Assistant and ESPHome sessions alive with the
// screen off on every install. The wake lock is a setting because it costs
// battery on an unplugged tablet, the one place a kiosk pays for it.
const serviceCpuAwake = SettingDef<bool>(
  key: 'service.cpu_awake',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Keep the CPU awake while the screen is off',
  description:
      'Holds a wake lock through dark spells so connections and timers '
      'keep running on time. Costs battery on an unplugged tablet.',
  category: 'Device',
  section: 'Options',
  subpage: 'Kiosk Satellite Service',
);

// ── Remote management ──────────────────────────────────────────────────

const remoteEnabled = SettingDef<bool>(
  key: 'remote.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Remote management',
  description: 'Run the embedded admin web server.',
  category: 'Device',
  section: 'Remote Administration',
  subpage: 'Remote Administration',
  perDevice: true,
);

const remoteTls = SettingDef<bool>(
  key: 'remote.tls',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Use HTTPS',
  description:
      'Encrypt the remote admin, API and WebSocket. Your browser may ask you to accept the device certificate.',
  category: 'Device',
  section: 'Remote Administration',
  subpage: 'Remote Administration',
  perDevice: true,
);

const remotePort = SettingDef<num>(
  key: 'remote.port',
  type: SettingType.number,
  defaultValue: 2324,
  title: 'Server port',
  description: 'Port for the remote admin interface.',
  category: 'Device',
  section: 'Remote Administration',
  subpage: 'Remote Administration',
  perDevice: true,
);

const remotePassword = SettingDef<String>(
  key: 'remote.password',
  type: SettingType.password,
  defaultValue: '',
  title: 'Admin password',
  description: 'Required to log in to the remote interface.',
  category: 'Device',
  section: 'Remote Administration',
  subpage: 'Remote Administration',
  secret: true,
  perDevice: true,
);

const remoteFleetDiscovery = SettingDef<bool>(
  key: 'remote.fleet_discovery',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Find other kiosks',
  description:
      'Announce this device on the network and list the other kiosks in '
      'the remote admin, to switch between them.',
  category: 'Device',
  section: 'Remote Administration',
  subpage: 'Remote Administration',
  dependsOn: 'remote.enabled',
  perDevice: true,
);

/// For a kiosk whose admin sits behind a reverse proxy with its own name
/// and certificate. Only the switcher's link uses it: fleet calls, the
/// intercom and discovery keep to the IP address, which a proxy name may
/// not lead back to.
const remoteAdminUrl = SettingDef<String>(
  key: 'remote.admin_url',
  type: SettingType.string,
  defaultValue: '',
  title: 'Admin URL',
  description:
      'Address other kiosks open in Switch kiosk to reach this one, such as '
      'a reverse proxy name. Leave blank to use its network address.',
  placeholder: 'https://kiosk.example.com',
  category: 'Device',
  section: 'Remote Administration',
  subpage: 'Remote Administration',
  dependsOn: 'remote.fleet_discovery',
  validator: validateAdminUrl,
  normalizer: normalizeAdminUrlSetting,
  perDevice: true,
);

const remotePreferVpn = SettingDef<bool>(
  key: 'remote.prefer_vpn',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Prefer VPN address',
  description:
      'Advertise the active VPN tunnel address as the primary IPv4 '
      'address for Remote Administration, Fleet Management and Home '
      'Assistant.',
  category: 'Device',
  section: 'Remote Administration',
  subpage: 'Remote Administration',
  dependsOn: 'remote.enabled',
  perDevice: true,
);

// ── Battery Saver Mode (issue #1941) ───────────────────────────────────
// Optional power-saving controls for battery-powered kiosks and remotes. All
// settings stay perDevice so Fleet sync never applies battery trade-offs to
// wall-mounted kiosks or clears them from a handheld.

const batterySaverEnabled = SettingDef<bool>(
  key: 'battery_saver.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable Battery Saver Mode',
  description: 'Apply the battery saving options selected below.',
  category: 'Device',
  section: 'Battery Saver Mode',
  subpage: 'Battery Saver Mode',
  perDevice: true,
);

const batterySaverMenu = SettingDef<bool>(
  key: 'battery_saver.menu',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Device',
  section: 'Battery Saver Mode',
  subpage: 'Battery Saver Mode',
  linksTo: 'ui.drawer_items',
);

const batterySaverDisableWhenPlugged = SettingDef<bool>(
  key: 'battery_saver.disable_when_plugged',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Disable when plugged in',
  description:
      'Turn off Battery Saver Mode while connected to external power at or '
      'above the battery level below.',
  category: 'Device',
  section: 'Battery Saver Mode',
  subpage: 'Battery Saver Mode',
  dependsOn: 'battery_saver.enabled',
  perDevice: true,
);

const batterySaverPluggedMinLevel = SettingDef<num>(
  key: 'battery_saver.plugged_min_level',
  type: SettingType.number,
  defaultValue: 80,
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  title: 'Minimum battery level',
  description:
      'Battery percentage required while plugged in before Battery Saver Mode '
      'turns off.',
  category: 'Device',
  section: 'Battery Saver Mode',
  subpage: 'Battery Saver Mode',
  dependsOn: 'battery_saver.disable_when_plugged',
  perDevice: true,
);

const batterySaverMulticastLock = SettingDef<bool>(
  key: 'battery_saver.multicast_lock',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Multicast lock',
  description:
      'Release Wi-Fi multicast locks and pause mDNS broadcasts while the '
      'screen is off. Stops fleet advertising, .local address resolution and '
      'automatic discovery for ESPHome, AirPlay, Sendspin and ONVIF on most '
      'Android devices.',
  category: 'Device',
  section: 'Settings',
  subpage: 'Battery Saver Mode',
  perDevice: true,
);

const batterySaverWifiLock = SettingDef<bool>(
  key: 'battery_saver.wifi_lock',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Wi-Fi lock',
  description:
      'Release the high-performance Wi-Fi lock. Depending on the '
      'manufacturer, Wi-Fi may enter power saving or lose connection while '
      'the screen is off, interrupting Home Assistant, ESPHome and Remote '
      'Administration.',
  category: 'Device',
  section: 'Settings',
  subpage: 'Battery Saver Mode',
  perDevice: true,
);

const batterySaverCpuLock = SettingDef<bool>(
  key: 'battery_saver.cpu_lock',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'CPU wake lock',
  description:
      'Release the partial CPU wake lock while the screen is off so the '
      'processor can enter deep sleep. Keepalive timers pause during sleep '
      'on many devices, which can drop the ESPHome or Home Assistant '
      'connection until wake.',
  category: 'Device',
  section: 'Settings',
  subpage: 'Battery Saver Mode',
  perDevice: true,
);

const batterySaverAudioLock = SettingDef<bool>(
  key: 'battery_saver.audio_lock',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Audio lock',
  description:
      'Close the microphone while the screen is off or another app is in '
      'front, releasing the Android AudioIn wake lock. Stops background '
      'microphone listening for Voice Satellite, clap gestures and adaptive '
      'volume.',
  category: 'Device',
  section: 'Settings',
  subpage: 'Battery Saver Mode',
  perDevice: true,
);

const batterySaverBluetoothScan = SettingDef<bool>(
  key: 'battery_saver.bluetooth_scan',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Bluetooth scanning',
  description:
      'Pause Bluetooth proxy scanning while the screen is off. Nearby '
      'Bluetooth devices stop updating through this kiosk until the screen '
      'turns on.',
  category: 'Device',
  section: 'Settings',
  subpage: 'Battery Saver Mode',
  perDevice: true,
);

const batterySaverBluetoothBeacon = SettingDef<bool>(
  key: 'battery_saver.bluetooth_beacon',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Bluetooth beacon',
  description:
      'Pause iBeacon broadcasting while the screen is off. Nearby proxies '
      'and phones stop hearing this beacon until the screen turns on.',
  category: 'Device',
  section: 'Settings',
  subpage: 'Battery Saver Mode',
  perDevice: true,
);

const batterySaverLocation = SettingDef<bool>(
  key: 'battery_saver.location',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'GPS location',
  description:
      'Pause GPS location updates while the screen is off. Home Assistant '
      'keeps the last reported coordinates until the screen wakes.',
  category: 'Device',
  section: 'Settings',
  subpage: 'Battery Saver Mode',
  perDevice: true,
);

const batterySaverWebview = SettingDef<bool>(
  key: 'battery_saver.webview',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Dashboard WebView',
  description:
      'Pause dashboard rendering and JavaScript timers while the screen is '
      'off. Web dashboards and the Voice Satellite integration pause until '
      'the screen wakes.',
  category: 'Device',
  section: 'Settings',
  subpage: 'Battery Saver Mode',
  perDevice: true,
);

const batterySaverCamera = SettingDef<bool>(
  key: 'battery_saver.camera',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Camera detection',
  description:
      'Pause camera capture while the screen is off. Motion detection, face '
      'detection and hand gestures stop in the dark and cannot wake the '
      'screen.',
  category: 'Device',
  section: 'Settings',
  subpage: 'Battery Saver Mode',
  perDevice: true,
);

const batterySaverEsphome = SettingDef<bool>(
  key: 'battery_saver.esphome',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'ESPHome connection',
  description:
      'Stop the ESPHome server while the screen is off so Home Assistant '
      'pings cannot wake the radio. There is no ESPHome connection to Home '
      'Assistant until the screen wakes.',
  category: 'Device',
  section: 'Settings',
  subpage: 'Battery Saver Mode',
  perDevice: true,
);

// ── Updates ────────────────────────────────────────────────────────────
// Where releases come from. GitHub is the default and the only source
// until now; a custom repository is a folder on the user's own web server
// holding a copy of GitHub's releases.json and the APKs it names, for
// kiosks on a network without internet access (docs/updates.md). Not
// perDevice: a fleet points every kiosk at the same folder.

const updateSource = SettingDef<String>(
  key: 'update.source',
  type: SettingType.select,
  defaultValue: 'github',
  options: ['github', 'custom'],
  optionLabels: {'github': 'GitHub Repository', 'custom': 'Custom Repository'},
  title: 'Update source',
  description: 'Where the app looks for new releases.',
  category: 'Device',
  section: 'Kiosk Satellite Updates',
  subpage: 'Updates',
);

const updateSourceUrl = SettingDef<String>(
  key: 'update.source_url',
  type: SettingType.string,
  defaultValue: '',
  title: 'Repository URL',
  description:
      'A folder on a web server the kiosk can reach, holding releases.json '
      'and the release APKs.',
  placeholder: 'http://nas.local/kiosk-satellite',
  category: 'Device',
  section: 'Kiosk Satellite Updates',
  subpage: 'Updates',
  dependsOn: 'update.source',
  dependsOnValue: 'custom',
  validator: validateUpdateSourceUrl,
  normalizer: normalizeUpdateSourceUrlSetting,
);

// How often the app asks the source for a newer release (issue #1967).
// The values are hours, see updateCheckIntervalOf. 12 is what the app did
// before the setting existed. Not perDevice: a fleet checks on one
// schedule.

const updateCheckInterval = SettingDef<String>(
  key: 'update.check_interval',
  type: SettingType.select,
  defaultValue: '12',
  options: ['12', '24', '72', '168'],
  optionLabels: {
    '12': 'Every 12 hours',
    '24': 'Every 24 hours',
    '72': 'Every 3 days',
    '168': 'Once a week',
  },
  title: 'Check for updates',
  description: 'How often the app looks for a new release.',
  category: 'Device',
  section: 'Kiosk Satellite Updates',
  subpage: 'Updates',
);

/// The wait between two release checks for a stored [updateCheckInterval]
/// value. An unknown value checks every 12 hours.
Duration updateCheckIntervalOf(String value) {
  final hours = int.tryParse(value);
  return Duration(
    hours: hours != null && updateCheckInterval.options!.contains(value)
        ? hours
        : 12,
  );
}

// On by default, as before the setting existed. With it off the app only
// checks on the schedule above, which carries on across restarts.

const updateCheckOnStart = SettingDef<bool>(
  key: 'update.check_on_start',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Check on app start',
  description: 'Look for a new release each time the app starts.',
  category: 'Device',
  section: 'Kiosk Satellite Updates',
  subpage: 'Updates',
);

// ── Android System Updates (issue #1292) ───────────────────────────────
// Android's own updates, the ones the device maker ships, not Kiosk
// Satellite's or the Echo image's. Android asks to restart for them in the
// notification shade. The lock task kiosk mode starts as device owner
// (KioskLock.setPinned, LOCK_TASK_FEATURE_NONE) hides the shade, so a
// downloaded update could wait forever. The policy hands the restart back
// to Android: DevicePolicyManager.setSystemUpdatePolicy, which only the
// device owner may call. AndroidUpdatePolicyManager applies it and hides
// these rows anywhere else, the Echo images included. Not perDevice: a
// fleet installs in one window.

const androidUpdatePolicy = SettingDef<String>(
  key: 'android_update.policy',
  type: SettingType.select,
  defaultValue: 'ask',
  options: ['ask', 'automatic', 'windowed'],
  optionLabels: {
    'ask': 'Ask on the device',
    'automatic': 'Right away',
    'windowed': 'In a time window',
  },
  title: 'Install Android updates',
  description:
      'Updates to Android itself from the device maker, such as Google or '
      'Samsung. Kiosk mode hides the prompt to restart and install them.',
  category: 'Device',
  section: 'Android System Updates',
  subpage: 'Updates',
);

const androidUpdateWindowStart = SettingDef<String>(
  key: 'android_update.window_start',
  type: SettingType.string,
  defaultValue: '03:00',
  title: 'Install from',
  description:
      'Local time the daily window for installing and restarting opens.',
  category: 'Device',
  section: 'Android System Updates',
  subpage: 'Updates',
  dependsOn: 'android_update.policy',
  dependsOnValue: 'windowed',
);

const androidUpdateWindowEnd = SettingDef<String>(
  key: 'android_update.window_end',
  type: SettingType.string,
  defaultValue: '05:00',
  title: 'Install until',
  description:
      'Local time the window closes. A window past midnight ends the next day.',
  category: 'Device',
  section: 'Android System Updates',
  subpage: 'Updates',
  dependsOn: 'android_update.policy',
  dependsOnValue: 'windowed',
);

const shizukuInstallUpdates = SettingDef<bool>(
  key: 'shizuku.install_updates',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Install updates through Shizuku',
  description:
      'Install Kiosk Satellite updates without on-device confirmation. Shizuku must be running and authorized.',
  category: 'Device',
  section: 'Shizuku',
  subpage: 'Shizuku',
  perDevice: true,
);

// ── Kiosk Satellite Analytics ──────────────────────────────────────────
// Three switches, on by default, each naming what leaves the device when it
// is on. The page's intro and docs/analytics.md say where it goes and what
// is never sent. Not perDevice: a fleet decides once.

const analyticsBasic = SettingDef<bool>(
  key: 'analytics.basic',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Basic analytics',
  description:
      'Information about your device, such as model, Android version, app '
      'version, screen size and language.',
  category: 'Device',
  section: 'Kiosk Satellite Analytics',
  subpage: 'Kiosk Satellite Analytics',
);

const analyticsUsage = SettingDef<bool>(
  key: 'analytics.usage',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Usage',
  description: 'Details of what you use with Kiosk Satellite.',
  category: 'Device',
  section: 'Kiosk Satellite Analytics',
  subpage: 'Kiosk Satellite Analytics',
);

const analyticsDiagnostics = SettingDef<bool>(
  key: 'analytics.diagnostics',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Diagnostics',
  description: 'Share crash reports when unexpected errors occur.',
  category: 'Device',
  section: 'Kiosk Satellite Analytics',
  subpage: 'Kiosk Satellite Analytics',
);

// ── Fleet Management ───────────────────────────────────────────────────

// Kiosks on the same network talk to each other over the remote admin
// port: a call rings on the kiosk picked from the kiosk menu, or one kiosk
// talks to every other at once. The shared key is the trust between them.

const intercomEnabled = SettingDef<bool>(
  key: 'intercom.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable intercom',
  description: 'Call the other kiosks on this network and take their calls.',
  category: 'Intercom',
);

const intercomTls = SettingDef<bool>(
  key: 'intercom.tls',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Encrypt communications',
  description:
      'Use TLS to encrypt intercom calls between kiosks. All kiosks in the call need this enabled.',
  category: 'Intercom',
  section: 'TLS',
  dependsOn: 'intercom.enabled',
  perDevice: true,
);

/// The shared secret every kiosk on the intercom holds: made on the first
/// enable, copied or pasted between kiosks, synced by Fleet Management as
/// a credential. A call from a kiosk with a different key is refused.
const intercomKey = SettingDef<String>(
  key: 'intercom.key',
  type: SettingType.string,
  defaultValue: '',
  title: 'Intercom key',
  description:
      'Kiosks with the same key can call each other. Fleet Management can '
      'sync it.',
  category: 'Intercom',
  dependsOn: 'intercom.enabled',
  placeholder: 'Made when the intercom is enabled',
);

/// Where the kiosk menu's Intercom row had its own switch. A link to
/// Drawer menu items now (issue #1194), which decides every row.
const intercomMenu = SettingDef<bool>(
  key: 'intercom.menu',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Intercom',
  dependsOn: 'intercom.enabled',
  linksTo: 'ui.drawer_items',
);

const intercomAnswerMode = SettingDef<String>(
  key: 'intercom.answer_mode',
  type: SettingType.select,
  defaultValue: 'ring',
  title: 'Answer mode',
  description:
      'Ring asks on the screen. Answer automatically opens the call after '
      'a chime.',
  category: 'Intercom',
  section: 'Answer',
  options: ['ring', 'auto', 'dnd'],
  optionLabels: {
    'ring': 'Ring',
    'auto': 'Answer automatically',
    'dnd': 'Do not disturb',
  },
  dependsOn: 'intercom.enabled',
);

/// The kiosks whose calls open on their own while [intercomAnswerMode] is
/// Ring (issue #2139): a JSON list of `{id, name}`, the ids the discovery
/// knows them by. Apart from [intercomAlwaysRingFor], so switching the
/// answer mode never turns the callers that have to ring into the ones that
/// are answered with nobody at the kiosk.
const intercomAutoAnswerFor = SettingDef<String>(
  key: 'intercom.auto_answer_for',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Answer automatically for',
  description: 'Calls from these kiosks open after a chime.',
  category: 'Intercom',
  section: 'Answer',
  dependsOn: 'intercom.answer_mode',
  dependsOnValue: 'ring',
);

/// The callers that still ring while [intercomAnswerMode] is Answer
/// automatically (issue #2139), the shape of [intercomAutoAnswerFor]. The id
/// [intercomNotKiosks] stands for every caller that is not a kiosk.
const intercomAlwaysRingFor = SettingDef<String>(
  key: 'intercom.always_ring_for',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Always ring for',
  description: 'These callers ring instead of being answered automatically.',
  category: 'Intercom',
  section: 'Answer',
  dependsOn: 'intercom.answer_mode',
  dependsOnValue: 'auto',
);

/// The pick in [intercomAlwaysRingFor] for the callers that are not kiosks,
/// such as a door phone a plugin puts through. Those are on no list to pick
/// from, and one plugin places all its calls under one id. Not the shape of
/// a kiosk's id, which is 16 hex digits.
const intercomNotKiosks = 'not_kiosks';

/// Opt in to the one case where the camera goes on with nobody tapping: a
/// call that opens on its own, from a caller with their camera on. Each
/// kiosk decides for its own room, so it never travels with a fleet.
const intercomAutoAnswerCamera = SettingDef<bool>(
  key: 'intercom.auto_answer_camera',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Answer with camera on',
  description: 'Video calls answered automatically open with the camera on.',
  category: 'Intercom',
  section: 'Answer',
  perDevice: true,
  dependsOn: 'intercom.answer_mode',
  dependsOnValue: 'auto',
  orDependsOn: 'intercom.auto_answer_for',
  orDependsOnValue: {
    'ne': ['', '[]'],
  },
  alsoDependsOn: 'intercom.video',
);

const intercomRingSeconds = SettingDef<String>(
  key: 'intercom.ring_seconds',
  type: SettingType.select,
  defaultValue: '30',
  title: 'Ring for',
  description: 'How long a call rings before it counts as missed.',
  category: 'Intercom',
  section: 'Answer',
  options: ['15', '30', '45', '60'],
  optionLabels: {
    '15': '15 seconds',
    '30': '30 seconds',
    '45': '45 seconds',
    '60': '60 seconds',
  },
  dependsOn: 'intercom.enabled',
);

/// A file in the sounds folder like the notification sound, or empty for
/// the bundled chime. Plays at [intercomRingVolume].
const intercomRingSound = SettingDef<String>(
  key: 'intercom.ring_sound',
  type: SettingType.string,
  defaultValue: '',
  title: 'Ring sound',
  description: 'Plays at the ring volume.',
  category: 'Intercom',
  section: 'Answer',
  dependsOn: 'intercom.enabled',
  validator: validateNotificationSound,
);

/// How loud a call rings here, the built-in ring or [intercomRingSound],
/// on the same scale as the notification volume the ring used to follow.
/// An install from before it starts on its notification volume.
const intercomRingVolume = SettingDef<num>(
  key: 'intercom.ring_volume',
  type: SettingType.number,
  defaultValue: 0.7,
  title: 'Ring volume',
  description: 'How loud a call rings, apart from the media volume.',
  category: 'Intercom',
  section: 'Answer',
  min: 0,
  max: 1,
  step: 0.05,
  unit: '%',
  dependsOn: 'intercom.enabled',
);

/// Off, the kiosk refuses Announce to all from the other kiosks.
const intercomAcceptAnnouncements = SettingDef<bool>(
  key: 'intercom.accept_announcements',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Accept announcements',
  description: 'Play Announce to all from the other kiosks.',
  category: 'Intercom',
  section: 'Answer',
  dependsOn: 'intercom.enabled',
);

const intercomTalkMode = SettingDef<String>(
  key: 'intercom.talk_mode',
  type: SettingType.select,
  defaultValue: 'ptt',
  title: 'Talk mode',
  description:
      'Push to talk sends while the button is held. Hands free keeps the '
      'microphone open for the whole call.',
  category: 'Intercom',
  section: 'Talk',
  options: ['ptt', 'handsfree'],
  optionLabels: {'ptt': 'Push to talk', 'handsfree': 'Hands free'},
  dependsOn: 'intercom.enabled',
);

/// Whether calls on this kiosk carry video. Sending also needs Enable
/// camera, and the camera only goes on with a tap at the kiosk or through
/// [intercomAutoAnswerCamera].
const intercomVideo = SettingDef<bool>(
  key: 'intercom.video',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Video calls',
  description: 'Send and show video in calls.',
  category: 'Intercom',
  section: 'Video',
  dependsOn: 'intercom.enabled',
);

const intercomVideoQuality = SettingDef<String>(
  key: 'intercom.video_quality',
  type: SettingType.select,
  defaultValue: 'medium',
  title: 'Video quality',
  description: 'Higher quality uses more CPU.',
  category: 'Intercom',
  section: 'Video',
  options: ['low', 'medium', 'high'],
  optionLabels: {'low': 'Low', 'medium': 'Medium', 'high': 'High'},
  dependsOn: 'intercom.video',
);

/// Minutes a live call or announcement may run before this kiosk hangs
/// up, 0 for no limit. Each side counts on its own, so the shorter limit
/// ends the call for both.
const intercomMaxCallMinutes = SettingDef<String>(
  key: 'intercom.max_call_minutes',
  type: SettingType.select,
  defaultValue: '0',
  title: 'Maximum call duration',
  description: 'Calls end on their own after this long.',
  category: 'Intercom',
  section: 'Talk',
  options: ['0', '1', '2', '5', '10', '15', '20', '30', '45', '60'],
  optionLabels: {
    '0': 'Unlimited',
    '1': '1 minute',
    '2': '2 minutes',
    '5': '5 minutes',
    '10': '10 minutes',
    '15': '15 minutes',
    '20': '20 minutes',
    '30': '30 minutes',
    '45': '45 minutes',
    '60': '60 minutes',
  },
  dependsOn: 'intercom.enabled',
);

/// A hardware button that ends the call, the Android key codes in
/// [intercomHangupKeyCodes]. Taken from its usual job only while a call
/// is placed or live.
const intercomHangupKey = SettingDef<String>(
  key: 'intercom.hangup_key',
  type: SettingType.select,
  defaultValue: 'off',
  title: 'Hang up call when pressing this button',
  description: 'During a call the button ends it instead of its usual action.',
  category: 'Intercom',
  section: 'Talk',
  options: ['off', 'volume_up', 'volume_down', 'volume_mute', 'help'],
  optionLabels: {
    'off': 'Disabled',
    'volume_up': 'Volume up',
    'volume_down': 'Volume down',
    'volume_mute': 'Mute',
    'help': 'Help',
  },
  dependsOn: 'intercom.enabled',
  perDevice: true,
);

/// What [intercomHangupKey] does while a call rings here: answer it,
/// decline it or leave the button its usual job until the call is live.
const intercomHangupKeyRinging = SettingDef<String>(
  key: 'intercom.hangup_key_ringing',
  type: SettingType.select,
  defaultValue: 'ignore',
  title: 'Hang up button while ringing',
  description: 'What the button does when a call rings here.',
  category: 'Intercom',
  section: 'Talk',
  options: ['answer', 'decline', 'ignore'],
  optionLabels: {'answer': 'Accept', 'decline': 'Decline', 'ignore': 'Ignore'},
  dependsOn: 'intercom.hangup_key',
  dependsOnValue: {'ne': 'off'},
  perDevice: true,
);

/// A word that ends the call (issue #1976): the stop word, the wake word
/// or either. Off by default, since the call pauses detection for a
/// reason: the talk of a call sets both words off. Each room decides for
/// itself, so it starts out of a fleet profile ([fleetDefaultExcluded]).
const intercomHangupVoice = SettingDef<String>(
  key: 'intercom.hangup_voice',
  type: SettingType.select,
  defaultValue: 'off',
  title: 'Hang up call by saying',
  description:
      'The stop word and the wake word will most likely trigger during a '
      'regular conversation and end the call. Only enable if truly needed.',
  category: 'Intercom',
  section: 'Talk',
  options: ['off', 'stop_word', 'wake_word', 'both'],
  optionLabels: {
    'off': 'Disabled',
    'stop_word': 'Stop word',
    'wake_word': 'Wake word',
    'both': 'Stop word or wake word',
  },
  dependsOn: 'intercom.enabled',
);

/// Buttons this kiosk puts on the screen of the kiosk it calls (issue
/// #1504), such as Open gate on a kiosk by the gate. A JSON list of
/// `{label, icon, action}`, the action a gesture action object. A tap on
/// the other kiosk comes back here and runs the action on this kiosk. Kept
/// on the kiosk it belongs to: an Open gate pushed to every kiosk in a
/// fleet would show on every call.
const intercomCallButtons = SettingDef<String>(
  key: 'intercom.call_buttons',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Call buttons',
  description:
      'Buttons on the screen of the kiosk you call. A tap runs the action '
      'on this kiosk.',
  category: 'Intercom',
  section: 'Call buttons',
  dependsOn: 'intercom.enabled',
  perDevice: true,
);

/// Android KeyEvent codes for [intercomHangupKey]'s options.
const intercomHangupKeyCodes = {
  'volume_up': 24,
  'volume_down': 25,
  'volume_mute': 164,
  'help': 259,
};

/// Beside the media and assistant faders: the intercom's own share of the
/// master volume, the third voice the kiosk plays. 60 on the squared taper
/// is 9 dB under the master: clearly heard, and every dB off the far voice
/// is a dB less echo for the canceller and less of the distortion it cannot
/// remove, which at 100 left a Galaxy Tab S8 half duplex.
const intercomVolume = SettingDef<num>(
  key: 'intercom.volume',
  type: SettingType.number,
  defaultValue: 60,
  title: 'Intercom volume',
  description:
      "The other kiosk's voice and announcements play at this share of "
      'the master volume.',
  category: 'Screen & Audio',
  section: 'Audio Volume',
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
  dependsOn: 'intercom.enabled',
);

// ── Alarms ─────────────────────────────────────────────────────────────
// The kiosk's own alarms: they live here and ring without Home Assistant.
// The list and the ringing state are hand-edited on both surfaces (the
// full screen alarm list on the device, the Alarms page on the remote);
// the defaults below render from these definitions.

/// Every alarm, a JSON array of
/// `{id, time: "HH:mm", days: [0..6, 0 = Sunday], date: "yyyy-MM-dd"?,
/// label, tone, sunrise, on}`. `days` empty rings once, on `date`.
const alarmsList = SettingDef<String>(
  key: 'alarms.list',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Alarms',
  description: 'Every alarm set on this kiosk.',
  category: 'Alarms',
  hidden: true,
  // A bedroom's wake up alarm is not the kitchen's: the defaults travel
  // with the Alarms category, the alarms themselves never do.
  perDevice: true,
  validator: validateAlarmsList,
);

/// What the alarm manager keeps across a restart: the occurrence each
/// alarm last rang for, and a ring or a snooze in progress.
const alarmsRuntime = SettingDef<String>(
  key: 'alarms.runtime',
  type: SettingType.string,
  defaultValue: '{}',
  title: 'Alarm state',
  description: 'Rings and snoozes in progress.',
  category: 'Alarms',
  hidden: true,
  perDevice: true,
);

/// Where the kiosk menu's Alarms row had its own switch. A link to
/// Drawer menu items now (issue #1194), which decides every row.
const alarmsMenu = SettingDef<bool>(
  key: 'alarms.menu',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Alarms',
  linksTo: 'ui.drawer_items',
);

/// Alarm times in 24 hours or with AM/PM, on the alarm screens, the
/// ringing screen, the next alarm widget and the spoken phrase. Seeded once
/// from Android's clock (see SettingsManager.init).
const alarmsClock24h = SettingDef<bool>(
  key: 'alarms.clock_24h',
  type: SettingType.boolean,
  defaultValue: false,
  title: '24-hour clock',
  description: 'Show a 24-hour time instead of AM/PM.',
  category: 'Alarms',
);

/// The alarm stream is set to this share of its range while an alarm
/// rings, apart from the media and assistant volumes.
const alarmsVolume = SettingDef<num>(
  key: 'alarms.volume',
  type: SettingType.number,
  defaultValue: 0.7,
  title: 'Alarm volume',
  description: 'How loud alarms ring, apart from the media volume.',
  category: 'Alarms',
  section: 'Defaults',
  min: 0.05,
  max: 1,
  step: 0.05,
  unit: '%',
);

/// Alarms start quiet and grow to the alarm volume over
/// [alarmsEaseInSeconds]. Each alarm follows this unless it was switched
/// on or off by itself.
const alarmsEaseIn = SettingDef<bool>(
  key: 'alarms.ease_in',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Ease in the volume',
  description: 'Start quiet and grow to the alarm volume.',
  category: 'Alarms',
  section: 'Defaults',
);

const alarmsEaseInSeconds = SettingDef<num>(
  key: 'alarms.ease_in_seconds',
  type: SettingType.number,
  defaultValue: 30,
  title: 'Ease in over',
  description: 'How long an alarm takes to reach its full volume.',
  category: 'Alarms',
  section: 'Defaults',
  min: 5,
  max: 120,
  step: 5,
  unit: 's',
  dependsOn: 'alarms.ease_in',
);

/// A file in the sounds folder, or empty for the built-in alarm. An alarm
/// set to Default rings this.
const alarmsTone = SettingDef<String>(
  key: 'alarms.tone',
  type: SettingType.string,
  defaultValue: '',
  title: 'Alarm tone',
  description: 'Plays at the alarm volume.',
  category: 'Alarms',
  section: 'Defaults',
  validator: validateNotificationSound,
);

/// The music an alarm rings with unless it has its own or None: a music
/// picker pick as JSON, empty for none.
const alarmsMusic = SettingDef<String>(
  key: 'alarms.music',
  type: SettingType.string,
  defaultValue: '',
  title: 'Alarm music',
  description:
      'Rings instead of the tone. The tone rings if the music cannot play.',
  category: 'Alarms',
  section: 'Defaults',
  validator: _validateMusicPick,
);

/// Alarms that ring with music leave it playing on its speaker when
/// stopped instead of stopping it. Each alarm follows this unless it was
/// switched on or off by itself (issue #2016).
const alarmsKeepMusic = SettingDef<bool>(
  key: 'alarms.keep_music',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Keep music playing after Stop',
  description:
      "Leave the alarm's music playing when you stop it. Snooze and "
      'Silence after still stop it.',
  category: 'Alarms',
  section: 'Defaults',
);

String? _validateMusicPick(Object? value) {
  final raw = '${value ?? ''}'.trim();
  if (raw.isEmpty) return null;
  try {
    return MusicPick.fromJson(jsonDecode(raw)) == null
        ? 'not a music pick'
        : null;
  } on FormatException {
    return 'not a music pick';
  }
}

const alarmsSnoozeMinutes = SettingDef<num>(
  key: 'alarms.snooze_minutes',
  type: SettingType.number,
  defaultValue: 10,
  title: 'Snooze length',
  description: 'How long Snooze holds an alarm off.',
  category: 'Alarms',
  section: 'Defaults',
  min: 1,
  max: 60,
  step: 1,
  unit: 'min',
);

/// The minutes in a snooze length stored before the slider, when it was
/// a pick like '10' (issue #1585). Null for anything that is not 1 to 60.
int? snoozeMinutesFrom(String pick) {
  final minutes = int.tryParse(pick.trim());
  return minutes != null && minutes >= 1 && minutes <= 60 ? minutes : null;
}

/// What the stop word does to a ringing alarm (issue #2084). Not gated on
/// Stop word interruption: in companion mode the stop word comes from the
/// integration and that switch says nothing about it.
const alarmsStopWord = SettingDef<String>(
  key: 'alarms.stop_word',
  type: SettingType.select,
  defaultValue: 'stop',
  title: 'Stop word action',
  description:
      'What the stop word does to a ringing alarm. Needs Stop word '
      'interruption on.',
  category: 'Alarms',
  section: 'Defaults',
  options: ['stop', 'snooze', 'ignore'],
  optionLabels: {
    'stop': 'Stop the alarm',
    'snooze': 'Snooze the alarm',
    'ignore': 'Ignore',
  },
);

const alarmsSilenceAfterMinutes = SettingDef<String>(
  key: 'alarms.silence_after_minutes',
  type: SettingType.select,
  defaultValue: '10',
  title: 'Silence after',
  description: 'An alarm nobody stops goes quiet after this long.',
  category: 'Alarms',
  section: 'Defaults',
  options: ['5', '10', '15', '20', '30'],
  optionLabels: {
    '5': '5 minutes',
    '10': '10 minutes',
    '15': '15 minutes',
    '20': '20 minutes',
    '30': '30 minutes',
  },
);

/// New alarms start with Sunrise on: the Set button on the device, the
/// remote admin's Set an alarm and alarms set by voice (issue #1902). An
/// alarm keeps its own Sunrise switch after that, so turning this off never
/// changes the alarms already set.
const alarmsSunriseOnNew = SettingDef<bool>(
  key: 'alarms.sunrise_on_new',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Sunrise on new alarms',
  description:
      'Turns on Sunrise for every new alarm, including alarms set by voice.',
  category: 'Alarms',
  section: 'Defaults',
);

const alarmsSunriseMinutes = SettingDef<String>(
  key: 'alarms.sunrise_minutes',
  type: SettingType.select,
  defaultValue: '30',
  title: 'Sunrise length',
  description: 'How long the screen takes to brighten before a sunrise alarm.',
  category: 'Alarms',
  section: 'Defaults',
  options: ['1', '5', '10', '15', '20', '25', '30'],
  optionLabels: {
    '1': '1 minute',
    '5': '5 minutes',
    '10': '10 minutes',
    '15': '15 minutes',
    '20': '20 minutes',
    '25': '25 minutes',
    '30': '30 minutes',
  },
);

/// How long before an alarm the Clock and Weather Mood screensavers show a
/// Skip button for its next ring (issue #1479). 0 is Off.
const alarmsSkipMinutes = SettingDef<String>(
  key: 'alarms.skip_minutes',
  type: SettingType.select,
  defaultValue: '10',
  title: 'Skip button',
  description:
      'How long before an alarm the Clock and Weather Mood screensavers '
      'show a button to skip it.',
  category: 'Alarms',
  section: 'Defaults',
  options: ['0', '5', '10', '15', '30', '60'],
  optionLabels: {
    '0': 'Off',
    '5': '5 minutes',
    '10': '10 minutes',
    '15': '15 minutes',
    '30': '30 minutes',
    '60': '60 minutes',
  },
);

/// The Home Assistant text to speech entity an alarm speaks its phrase
/// with; empty picks the first one Home Assistant has. Picked from the
/// list, never typed, like the Announcements engine.
const alarmsTtsEngine = SettingDef<String>(
  key: 'alarms.tts_engine',
  type: SettingType.string,
  defaultValue: '',
  title: 'Text to speech engine',
  description: 'The Home Assistant text to speech entity that speaks alarms.',
  category: 'Alarms',
  section: 'Text to Speech',
  placeholder: 'First available',
);

/// The language alarms are spoken in, the Announcements language's twin.
const alarmsTtsLanguage = SettingDef<String>(
  key: 'alarms.tts_language',
  type: SettingType.string,
  defaultValue: '',
  title: 'Language',
  description: 'The language alarms are spoken in.',
  category: 'Alarms',
  section: 'Text to Speech',
  dependsOn: 'alarms.tts_engine',
  dependsOnValue: {'ne': ''},
  placeholder: 'Default',
);

/// The voice alarms are spoken with, the Announcements voice's twin.
const alarmsTtsVoice = SettingDef<String>(
  key: 'alarms.tts_voice',
  type: SettingType.string,
  defaultValue: '',
  title: 'Voice',
  description: 'The voice that speaks alarms.',
  category: 'Alarms',
  section: 'Text to Speech',
  dependsOn: 'alarms.tts_engine',
  dependsOnValue: {'ne': ''},
  placeholder: 'Default',
);

/// What an alarm set to speak says between its rings, unless it has a
/// phrase of its own. {label}, {time} and {day} are filled in.
const alarmsPhrase = SettingDef<String>(
  key: 'alarms.phrase',
  type: SettingType.string,
  defaultValue: "It's {time}. {label}",
  title: 'Phrase',
  description:
      'Available variables: {label}, {name}, {time}, {hour}, {minute}, {date}, '
      '{day}, {dayofmonth}, {month}, {year}',
  category: 'Alarms',
  section: 'Defaults',
);

/// The list must decode to alarms, or it is refused rather than stored:
/// a bad write over the API would otherwise silently drop every alarm.
String? validateAlarmsList(Object? value) {
  if (value is! String) return 'Alarms must be a JSON array.';
  try {
    final raw = jsonDecode(value);
    if (raw is! List) return 'Alarms must be a JSON array.';
    for (final item in raw) {
      if (item is! Map) return 'Each alarm must be an object.';
      final time = '${item['time'] ?? ''}';
      if (!RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(time)) {
        return 'Each alarm needs a time as HH:mm.';
      }
    }
    return null;
  } catch (_) {
    return 'Alarms must be a JSON array.';
  }
}

// ── Calendar ───────────────────────────────────────────────────────────
// Home Assistant's calendars on the kiosk, read only. The calendars and
// their colors are hand-edited on both surfaces (the Calendars card in
// Settings > Calendar, the Calendar page on the remote); the rest renders
// from these definitions.

/// The calendars shown, a JSON array of
/// `{entity, name, color: "r,g,b", person, on}` in the order the chips and
/// the Day view's lanes take. A household shares its calendars, so they
/// travel with the Calendar fleet category.
const calendarCalendars = SettingDef<String>(
  key: 'calendar.calendars',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Calendars',
  description: 'The Home Assistant calendars this kiosk shows.',
  category: 'Calendar',
  hidden: true,
  validator: validateCalendarList,
);

/// The calendars hidden with their chips on this kiosk, a JSON array of
/// entity ids. The kitchen can hide the work calendars the hall shows.
const calendarHidden = SettingDef<String>(
  key: 'calendar.hidden',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Hidden calendars',
  description: 'The calendars hidden with their chips on this kiosk.',
  category: 'Calendar',
  hidden: true,
  perDevice: true,
);

const calendarDefaultView = SettingDef<String>(
  key: 'calendar.default_view',
  type: SettingType.select,
  defaultValue: 'week',
  title: 'Default view',
  description: 'The view Calendar opens on.',
  category: 'Calendar',
  section: 'Display',
  options: ['day', 'week', 'month', 'schedule'],
  optionLabels: {
    'day': 'Day',
    'week': 'Week',
    'month': 'Month',
    'schedule': 'Schedule',
  },
);

/// The first day of the week and month views. The language default is the
/// one the app's language uses.
const calendarWeekStart = SettingDef<String>(
  key: 'calendar.week_start',
  type: SettingType.select,
  defaultValue: 'locale',
  title: 'Week starts on',
  description: 'Follows the app language unless set.',
  category: 'Calendar',
  section: 'Display',
  options: ['locale', 'sunday', 'monday', 'saturday'],
  optionLabels: {
    'locale': 'Language default',
    'sunday': 'Sunday',
    'monday': 'Monday',
    'saturday': 'Saturday',
  },
);

/// Calendar times in 24 hours or with AM/PM, the calendar's own choice
/// rather than Android's clock. Seeded once from Android's clock (see
/// SettingsManager.init) so an update keeps what the calendar showed.
/// Covers the Up next widget too.
const calendarClock24h = SettingDef<bool>(
  key: 'calendar.clock_24h',
  type: SettingType.boolean,
  defaultValue: false,
  title: '24-hour clock',
  description: 'Show a 24-hour time instead of AM/PM.',
  category: 'Calendar',
  section: 'Display',
);

/// The weather entity whose daily forecast goes on each day's header.
/// Picked from the list, never typed.
const calendarWeatherEntity = SettingDef<String>(
  key: 'calendar.weather_entity',
  type: SettingType.string,
  defaultValue: '',
  title: 'Weather',
  description: 'Adds the forecast to each day.',
  category: 'Calendar',
  section: 'Display',
);

/// Home Assistant's to-do lists in the Calendar view: a panel beside the
/// calendar on a wide screen, behind a To-do button on a short or a narrow
/// one. Off leaves the calendar as it was.
const calendarShowTodo = SettingDef<bool>(
  key: 'calendar.show_todo',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show to-do lists',
  description: 'Adds the to-do lists to the calendar.',
  category: 'Calendar',
  section: 'To-do',
);

/// The to-do lists the Calendar view keeps to, a JSON array of entity ids.
/// Empty is every list this kiosk shows. Picked from the lists on both
/// surfaces, never typed.
const calendarTodoLists = SettingDef<String>(
  key: 'calendar.todo_lists',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Lists',
  description: 'The to-do lists the calendar shows.',
  category: 'Calendar',
  section: 'To-do',
  dependsOn: 'calendar.show_todo',
  validator: validateCalendarTodoLists,
);

/// The lists beside a wide calendar are open, as the To-do button in its
/// header left them on this kiosk. A small calendar opens them over itself
/// and never keeps them open.
const calendarTodoOpen = SettingDef<bool>(
  key: 'calendar.todo_open',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'To-do lists open',
  description: 'The to-do lists are open beside the calendar on this kiosk.',
  category: 'Calendar',
  hidden: true,
  perDevice: true,
);

/// The Week view's side panel is open, as its button left it on this kiosk.
const calendarWeekPanelOpen = SettingDef<bool>(
  key: 'calendar.week_panel_open',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Week side panel open',
  description:
      'The side panel is open beside the Week view\'s hours on this kiosk.',
  category: 'Calendar',
  hidden: true,
  perDevice: true,
);

/// New event, the empty-hour slot in Day and Week and Edit on an event. Off keeps
/// the calendar read only on the touch screen.
const calendarAllowEdit = SettingDef<bool>(
  key: 'calendar.allow_edit',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Allow adding and editing events',
  description: 'Adds New event and Edit to the calendar.',
  category: 'Calendar',
  section: 'Editing',
);

/// Delete on an event, apart from [calendarAllowEdit] so a shared kiosk
/// can take new events without losing any.
const calendarAllowDelete = SettingDef<bool>(
  key: 'calendar.allow_delete',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Allow deleting events',
  description: 'Adds Delete to each event.',
  category: 'Calendar',
  section: 'Editing',
);

/// Calendar > Ground Control Vision Match: the calendars of the people
/// Face Recognition names at the kiosk stand out. Their chips get a ring,
/// their lanes come first in Day, Up next is the person at the kiosk's and
/// New event starts on their calendar. Nothing is hidden or saved.
const calendarFaceFocus = SettingDef<bool>(
  key: 'calendar.face_focus',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Focus on who is at the kiosk',
  description:
      'Rings the chip of the person at the kiosk, puts their lane first in '
      'Day and picks their calendar for new events.',
  category: 'Calendar',
  section: 'Ground Control Vision Match',
  // The gate lives on Ground Control's Vision Match page, so it is the
  // second gate, as for Finger gestures for.
  alsoDependsOn: 'vision_match.face_recognition',
  groundControl: 'vision',
);

/// Where the kiosk menu's Calendar row had its own switch. A link to
/// Drawer menu items now (issue #1194), which decides every row.
const calendarMenu = SettingDef<bool>(
  key: 'calendar.menu',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Calendar',
  section: 'Kiosk',
  linksTo: 'ui.drawer_items',
);

const calendarIdleCloseMinutes = SettingDef<String>(
  key: 'calendar.idle_close_minutes',
  type: SettingType.select,
  defaultValue: '2',
  title: 'Close when idle',
  description:
      'Returns to the dashboard after no touch for this long. In the '
      'Compass layout, Return to center applies instead.',
  category: 'Calendar',
  section: 'Kiosk',
  options: ['0', '1', '2', '5', '10'],
  optionLabels: {
    '0': 'Never',
    '1': '1 minute',
    '2': '2 minutes',
    '5': '5 minutes',
    '10': '10 minutes',
  },
);

// ── To-do ───────────────────────────────────────────────────────────────
// Home Assistant's to-do lists as a full screen view and a dashboard card.
// The lists are hand-edited on both surfaces (the Lists card in Settings >
// To-do, the To-do page on the remote); the rest renders from these
// definitions.

/// What Settings changed about the to-do lists, a JSON array of
/// `{entity, name, color: "r,g,b", icon, person, on}` in the order the
/// rail and the chips take. Every to-do list in Home Assistant shows
/// without being added, so a list missing here comes after these, on. A
/// household shares its lists, so they travel with the To-do fleet
/// category.
const todoLists = SettingDef<String>(
  key: 'todo.lists',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Lists',
  description: 'The Home Assistant to-do lists as this kiosk shows them.',
  category: 'To-do',
  hidden: true,
  validator: validateTodoSources,
);

/// The lists hidden on this kiosk, a JSON array of entity ids. The kitchen
/// can hide a list the hall shows.
const todoHidden = SettingDef<String>(
  key: 'todo.hidden',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Hidden lists',
  description: 'The to-do lists hidden on this kiosk.',
  category: 'To-do',
  hidden: true,
  perDevice: true,
);

const todoSort = SettingDef<String>(
  key: 'todo.sort',
  type: SettingType.select,
  defaultValue: 'manual',
  title: 'Sort by',
  description: 'The order of the open items.',
  category: 'To-do',
  hidden: true,
  perDevice: true,
  options: ['manual', 'due', 'name'],
  optionLabels: {'manual': 'My order', 'due': 'Due date', 'name': 'Name'},
);

/// The Completed section under a list's open items, set from the view's
/// menu.
const todoShowCompleted = SettingDef<bool>(
  key: 'todo.show_completed',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show completed',
  description: 'Shows the completed items under the open ones.',
  category: 'To-do',
  hidden: true,
  perDevice: true,
);

/// The list the view had open last, for [todoOpenOn] `last`.
const todoLastList = SettingDef<String>(
  key: 'todo.last_list',
  type: SettingType.string,
  defaultValue: '',
  title: 'Last list',
  description: 'The list the To-do view had open last.',
  category: 'To-do',
  hidden: true,
  perDevice: true,
);

const todoOpenOn = SettingDef<String>(
  key: 'todo.open_on',
  type: SettingType.select,
  defaultValue: 'today',
  title: 'Open on',
  description: 'The list the view starts with.',
  category: 'To-do',
  section: 'Display',
  options: ['today', 'first', 'last'],
  optionLabels: {
    'today': 'Today',
    'first': 'The first list',
    'last': 'The list open last',
  },
);

/// The Add again row: the items completed before, offered while adding.
const todoAddAgain = SettingDef<bool>(
  key: 'todo.add_again',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Add again',
  description: 'Offers items completed before while adding.',
  category: 'To-do',
  section: 'Display',
);

/// The add field and the item editor. Off leaves checking items off.
const todoAllowEdit = SettingDef<bool>(
  key: 'todo.allow_edit',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Allow adding and editing items',
  description: 'Adds the add field and the item editor.',
  category: 'To-do',
  section: 'Editing',
);

/// Delete on an item and Clear completed, apart from [todoAllowEdit] so a
/// shared kiosk can take new items without losing any.
const todoAllowDelete = SettingDef<bool>(
  key: 'todo.allow_delete',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Allow deleting items',
  description: 'Adds Delete and Clear completed.',
  category: 'To-do',
  section: 'Editing',
);

/// To-do > Ground Control Vision Match: the view opens on the list of the
/// person Face Recognition names at the kiosk.
const todoFaceFocus = SettingDef<bool>(
  key: 'todo.face_focus',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Focus on who is at the kiosk',
  description: 'Opens on the list of the person recognized at the kiosk.',
  category: 'To-do',
  section: 'Ground Control Vision Match',
  alsoDependsOn: 'vision_match.face_recognition',
  groundControl: 'vision',
);

/// A link to Drawer menu items, which decides every row of the kiosk menu.
const todoMenu = SettingDef<bool>(
  key: 'todo.menu',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show in Quick Controls',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'To-do',
  section: 'Kiosk',
  linksTo: 'ui.drawer_items',
);

const todoIdleCloseMinutes = SettingDef<String>(
  key: 'todo.idle_close_minutes',
  type: SettingType.select,
  defaultValue: '2',
  title: 'Close when idle',
  description:
      'Returns to the dashboard after no touch for this long. In the '
      'Compass layout, Return to center applies instead.',
  category: 'To-do',
  section: 'Kiosk',
  options: ['0', '1', '2', '5', '10'],
  optionLabels: {
    '0': 'Never',
    '1': '1 minute',
    '2': '2 minutes',
    '5': '5 minutes',
    '10': '10 minutes',
  },
);

/// The to-do lists of the Calendar view must be a JSON array of to-do
/// entity ids.
String? validateCalendarTodoLists(Object? value) {
  const message = 'Lists must be a JSON array of to-do entities.';
  if (value is! String) return message;
  try {
    final raw = jsonDecode(value);
    if (raw is! List) return message;
    for (final item in raw) {
      if (item is! String || !item.startsWith('todo.')) return message;
    }
    return null;
  } catch (_) {
    return message;
  }
}

/// The calendars must decode, or the list is refused rather than stored:
/// a bad write over the API would otherwise drop every calendar.
String? validateCalendarList(Object? value) {
  if (value is! String) return 'Calendars must be a JSON array.';
  try {
    final raw = jsonDecode(value);
    if (raw is! List) return 'Calendars must be a JSON array.';
    for (final item in raw) {
      if (item is! Map) return 'Each calendar must be an object.';
      if (!'${item['entity'] ?? ''}'.startsWith('calendar.')) {
        return 'Each calendar needs a calendar entity.';
      }
    }
    return null;
  } catch (_) {
    return 'Calendars must be a JSON array.';
  }
}

// ── Users & Roles ──────────────────────────────────────────────────────

const usersDirectory = SettingDef<String>(
  key: 'users.directory',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Users directory',
  description: 'Configured household users in display order.',
  category: 'Users & Roles',
  hidden: true,
  validator: validateUsersJson,
);

const usersGuest = SettingDef<String>(
  key: 'users.guest',
  type: SettingType.string,
  defaultValue: '{}',
  title: 'Guest profile',
  description: 'Optional dashboard and Music Assistant account for Guest.',
  category: 'Users & Roles',
  hidden: true,
  validator: validateGuestUserJson,
);

const usersRoles = SettingDef<String>(
  key: 'users.roles',
  type: SettingType.string,
  defaultValue: '',
  title: 'Roles',
  description: 'Configured roles and their permissions.',
  category: 'Users & Roles',
  hidden: true,
  validator: validateRolesJson,
);

const usersPins = SettingDef<String>(
  key: 'users.pins',
  type: SettingType.password,
  defaultValue: '{}',
  title: 'User PINs',
  description: 'Personal PINs keyed by user ID.',
  category: 'Users & Roles',
  secret: true,
  hidden: true,
  validator: validateUserSecretsJson,
);

const usersHaTokens = SettingDef<String>(
  key: 'users.ha_tokens',
  type: SettingType.password,
  defaultValue: '{}',
  title: 'User Home Assistant tokens',
  description: 'Personal Home Assistant access tokens keyed by user ID.',
  category: 'Users & Roles',
  secret: true,
  hidden: true,
  validator: validateUserSecretsJson,
);

const usersMaTokens = SettingDef<String>(
  key: 'users.ma_tokens',
  type: SettingType.password,
  defaultValue: '{}',
  title: 'User Music Assistant tokens',
  description: 'Personal Music Assistant access tokens keyed by user ID.',
  category: 'Users & Roles',
  secret: true,
  hidden: true,
  validator: validateUserSecretsJson,
);

const usersDefaultProfile = SettingDef<String>(
  key: 'users.default_profile',
  type: SettingType.string,
  defaultValue: 'guest',
  title: 'Default user on this kiosk',
  description: 'The user active at startup and after an idle timeout.',
  category: 'Users & Roles',
  perDevice: true,
  hidden: true,
);

const usersAllowedProfiles = SettingDef<String>(
  key: 'users.allowed_profiles',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Allowed users on this kiosk',
  description: 'Users shown in the profile switcher on this kiosk.',
  category: 'Users & Roles',
  perDevice: true,
  hidden: true,
  validator: validateAllowedProfilesJson,
);

const usersShowInDrawer = SettingDef<bool>(
  key: 'users.show_in_drawer',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Allow manual profile switching',
  description:
      'Show the profile switcher in Quick Controls and view headers on '
      'this kiosk for roles with Switch profiles enabled.',
  category: 'Users & Roles',
  section: 'Profile Switching on This Kiosk',
);

const usersIdleRevertMinutes = SettingDef<String>(
  key: 'users.idle_revert_minutes',
  type: SettingType.select,
  defaultValue: '2',
  title: 'Switch back to default user',
  description:
      'Switch back to this kiosk\'s default user after the screen goes '
      'untouched for the selected time.',
  category: 'Users & Roles',
  section: 'Profile Switching on This Kiosk',
  options: ['0', '1', '2', '5', '10', '30'],
  optionLabels: {
    '0': 'Never',
    '1': '1 minute',
    '2': '2 minutes',
    '5': '5 minutes',
    '10': '10 minutes',
    '30': '30 minutes',
  },
);

const usersVisionSwitch = SettingDef<String>(
  key: 'users.vision_switch',
  type: SettingType.select,
  defaultValue: 'off',
  title: 'Switch profile with Vision Match',
  description:
      'Switch to a user\'s profile when their face is recognized at this '
      'kiosk.',
  category: 'Users & Roles',
  section: 'Profile Switching on This Kiosk',
  options: ['off', 'auto', 'ask'],
  optionLabels: {
    'off': 'Disabled',
    'auto': 'Switch automatically',
    'ask': 'Ask on recognition card',
  },
  alsoDependsOn: 'vision_match.face_recognition',
  groundControl: 'vision',
);

const usersVisionSwitchPin = SettingDef<bool>(
  key: 'users.vision_switch_pin',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Switch to PIN-protected profiles',
  description:
      'Allow face recognition to activate profiles that require a PIN when '
      'switching by touch.',
  category: 'Users & Roles',
  section: 'Profile Switching on This Kiosk',
  dependsOn: 'users.vision_switch',
  dependsOnValue: 'auto',
  alsoDependsOn: 'vision_match.face_recognition',
  groundControl: 'vision',
);

const usersVoiceSwitch = SettingDef<String>(
  key: 'users.voice_switch',
  type: SettingType.select,
  defaultValue: 'off',
  title: 'Switch profile with Voice Match',
  description:
      'Switch to a user\'s profile when their voice is recognized on this '
      'kiosk.',
  category: 'Users & Roles',
  section: 'Profile Switching on This Kiosk',
  options: ['off', 'auto'],
  optionLabels: {
    'off': 'Disabled',
    'auto': 'Switch automatically',
  },
  alsoDependsOn: 'voice_match.enabled',
  groundControl: 'voice',
);

const usersVoiceSwitchPin = SettingDef<bool>(
  key: 'users.voice_switch_pin',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Unlock PIN profiles by voice',
  description:
      'Allow voice recognition to activate profiles that require a PIN when '
      'switching by touch.',
  category: 'Users & Roles',
  section: 'Profile Switching on This Kiosk',
  dependsOn: 'users.voice_switch',
  dependsOnValue: 'auto',
  alsoDependsOn: 'voice_match.enabled',
  groundControl: 'voice',
);

/// The categories a fleet leader can push, in the sidebar's order: the
/// definitions category, the name both UIs show for it and what stays per
/// kiosk inside it (the [SettingDef.perDevice] keys it holds, in words).
/// The Web Content grants ride with Web Browsing, the one category without
/// a page of its own.
const fleetSyncCategories = <(String, String, String)>[
  // The theme, background and touch feedback. The dashboards themselves
  // travel with the profile's Include native dashboards switch.
  ('Native Dashboards', 'Native Dashboards', ''),
  ('Navigation', 'Navigation', ''),
  // Enable Ground Control, its address and its feature pages, Voice Match
  // and Vision Match.
  ('Ground Control', 'Ground Control', ''),
  (
    'Users & Roles',
    'Users & Roles',
    'the default user and allowed users on a kiosk',
  ),
  ('Home Assistant', 'Home Assistant', ''),
  ('Voice Satellite', 'Voice Satellite', ''),
  (
    'Screen & Audio',
    'Screen & Audio',
    'microphone and speaker devices, mic gain',
  ),
  ('Browser', 'Web Browsing', ''),
  // motion.camera is per device too, but hidden and legacy (the camera
  // pick lives on the Camera page now), so nothing visible here stays.
  ('Screensaver', 'Screensaver', ''),
  ('Camera', 'Camera', 'the device camera'),
  ('Sendspin', 'Media Player', 'the followed player, the Sendspin player id'),
  ('Cameras', 'Camera Streams', ''),
  ('DLNA', 'DLNA Renderer', ''),
  ('ESPHome', 'ESPHome', 'node name, MAC, encryption key'),
  ('Kiosk', 'Kiosk Mode', 'the PIN is also synced'),
  ('Lockdown', 'Lockdown Mode', ''),
  ('Home', 'Home Launcher', ''),
  ('Launcher', 'App Launcher', ''),
  ('Gestures', 'Gestures', ''),
  ('Intercom', 'Intercom', 'the key, unless synced as a credential'),
  ('Alarms', 'Alarms', 'the alarms themselves'),
  ('Calendar', 'Calendar', 'the calendars hidden with their chips'),
  ('To-do', 'To-do', 'the lists hidden on a kiosk'),
  ('Timers', 'Timers', 'the kiosks picked in Share with, the timer sound'),
  (
    'Device',
    'Device',
    'name, remote administration, renderer workarounds, scale',
  ),
];

/// The category a setting syncs under: its own, except the Web Content
/// grants, which have no page and go with Web Browsing.
String fleetCategoryOf(SettingDef<Object> def) =>
    def.category == 'Web Content' ? 'Browser' : def.category;

/// The credentials a follower keeps unless the leader was told to include
/// each one: what a kiosk running as another user keeps its own, picked
/// one by one so a kiosk can keep its Home Assistant user and still share
/// the Music Assistant and Immich ones. The other secrets (the kiosk PIN,
/// the camera streams configuration) sync with their category; the admin
/// password and the ESPHome key never do.
const fleetCredentials = <(String, String)>[
  ('ha.token', 'Home Assistant token'),
  (fleetHaClientCert, 'mTLS client certificate'),
  ('sendspin.ma_token', 'Music Assistant token'),
  ('users.ha_tokens', 'User Home Assistant tokens'),
  ('users.ma_tokens', 'User Music Assistant tokens'),
  ('screensaver.immich_api_key', 'Immich API key'),
  ('intercom.key', 'Intercom key'),
  ('voice.realtime_openai_api_key', 'OpenAI API key'),
  ('voice.realtime_xai_api_key', 'xAI API key'),
  ('voice.realtime_gemini_api_key', 'Gemini API key'),
  ('voice.realtime_vercel_api_key', 'Vercel AI Gateway API key'),
  ('voice.realtime_mcp_token', 'MCP server token'),
  (fleetPluginSecrets, 'Plugin secrets'),
];

/// Not a setting: the Home Assistant mTLS client certificate stored in native
/// Keystore-encrypted storage. Off by default so per-device certificates stay
/// local unless the profile opts in to sharing one fleet certificate.
const fleetHaClientCert = 'ha.client_cert';

/// Not a setting: the secret fields of the plugins a profile syncs. Off,
/// a follower keeps its own values for them.
const fleetPluginSecrets = 'plugins.secrets';

const fleetCredentialKeys = {
  'ha.token',
  fleetHaClientCert,
  'sendspin.ma_token',
  'users.ha_tokens',
  'users.ma_tokens',
  'screensaver.immich_api_key',
  'intercom.key',
  'voice.realtime_openai_api_key',
  'voice.realtime_xai_api_key',
  'voice.realtime_gemini_api_key',
  'voice.realtime_vercel_api_key',
  'voice.realtime_mcp_token',
  fleetPluginSecrets,
};

/// Credentials that traveled with a category before they had a switch of
/// their own. A profile saved by a version that did not offer them keeps
/// them on where it synced that category, so an upgrade takes nothing
/// away from a fleet. New profiles leave them off: the realtime keys are
/// billed per use.
const fleetFormerCategoryCredentials = {
  'voice.realtime_openai_api_key': 'Voice Satellite',
  'voice.realtime_xai_api_key': 'Voice Satellite',
  'voice.realtime_mcp_token': 'Voice Satellite',
};

/// The dashboard: synced only when the leader was told to include it.
const fleetDashboardKeys = {'browser.start_url', 'nav.compass_layout'};

/// The credentials a new follower gets unless the leader says otherwise:
/// the Music Assistant and Immich ones, which a household shares, not the
/// Home Assistant token, which names a user.
const fleetDefaultCredentials = {
  'sendspin.ma_token',
  'screensaver.immich_api_key',
  // The intercom is one household: a fleet shares one key.
  'intercom.key',
};

/// What [fleetDefaultCredentials] used to be, oldest first, for a profile
/// saved before profiles recorded their default: one still holding exactly
/// one of these (besides the realtime keys an upgrade added) never had its
/// credentials touched and gains the ones that joined the default since.
const fleetFormerDefaultCredentials = <Set<String>>[
  // Before the intercom (2026.9.50).
  {'sendspin.ma_token', 'screensaver.immich_api_key'},
];

/// Excluded from every new profile: what scales the UI, drives the
/// backlight or sets a volume, files and picks that only resolve on the
/// device that made them, and the tuning of its camera. A profile can bring
/// any of them back and exclude any other setting, unlike the
/// [SettingDef.perDevice] keys, which never travel and are nobody's to
/// change.
const fleetDefaultExcluded = {
  'browser.zoom',
  'screensaver.website_zoom',
  'screensaver.clock_scale',
  'screensaver.widget_scale',
  'screensaver.immich_metadata_scale',
  'screensaver.glance_scale',
  'face.preview_scale',
  'sendspin.player_size',
  'screen.default_brightness',
  'screen.adaptive_min_brightness',
  'screen.adaptive_max_brightness',
  'screen.adaptive_dark_lux',
  'screen.adaptive_bright_lux',
  // The room's own sensor, or the lack of one.
  'screen.adaptive_use_entity',
  'screen.adaptive_light_entity',
  'screensaver.brightness_level',
  'screensaver.dim_level',
  // Volumes: every speaker is its own.
  'audio.media_volume',
  'audio.assistant_volume',
  'notifications.volume',
  'ha.tap_sound_volume',
  'voice_chimes.wake_volume',
  'voice_chimes.done_volume',
  'voice_chimes.error_volume',
  'voice_chimes.alert_volume',
  'voice_chimes.announce_volume',
  // Adaptive volume: which volumes follow the room is the room's to say,
  // and the curve's noise levels are what this device's microphone reads
  // there. The main switch travels, like adaptive brightness's.
  'audio.adaptive_volume_assistant',
  'audio.adaptive_volume_media',
  'audio.adaptive_volume_intercom',
  'audio.adaptive_volume_curve',
  // Files and picks that only resolve on the device that made them.
  'screensaver.gallery_items',
  'screensaver.local_folder',
  'screensaver.clock_background',
  'notifications.chime_file',
  'launcher.apps',
  'launcher.display',
  // Camera and sensor tuning, for the camera and the room it faces.
  'motion.sensitivity',
  'motion.fps',
  'face.sensitivity',
  'camera.snapshot_resolution',
  // The room's own motion sensor, like adaptive brightness's light sensor.
  'motion.use_entity',
  'motion.entity',
  // The notch handling: a panel thing, but harmless to bring back.
  'browser.cutout_mode',
  // Which way the panel is mounted.
  'screen.orientation',
  // The intercom volumes: every speaker is its own, like the other volumes.
  'intercom.volume',
  'intercom.ring_volume',
  // The answer mode carries Do not disturb, which each room sets for itself.
  'intercom.answer_mode',
  // Who each answer mode makes an exception for goes with the mode.
  'intercom.auto_answer_for',
  'intercom.always_ring_for',
  // A word that ends the call is for the room that needs it.
  'intercom.hangup_voice',
  // Voice Satellite's mute is the room's, and every room plays its sounds
  // on its own speaker.
  'voice.mute',
  'voice.tts_output',
  // The speaker's announcement volume, like the speaker it is for.
  'voice.tts_output_volume',
  // The native dashboards' sizing is this screen's, as Scale UI is.
  'dashboards.ui_scale',
  'dashboards.text_scale',
  // The render scale answers this panel's resolution and its GPU.
  'browser.render_scale',
};

/// What [fleetDefaultExcluded] used to be, oldest first: a profile still on
/// exactly one of these lists never had its exclusions touched and moves
/// to the current default at load.
const fleetFormerDefaultExcluded = <Set<String>>[
  // Before the screen orientation joined (2026.9.49).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'browser.cutout_mode',
  },
  // Before the Immich metadata text scaling joined (2026.9.49).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'browser.cutout_mode',
    'screen.orientation',
  },
  // Before the intercom volume joined (2026.9.50).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'browser.cutout_mode',
    'screen.orientation',
  },
  // Before the intercom answer mode joined (2026.9.80).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
  },
  // Before Voice Satellite's mute and speaker joined (2026.9.87).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
    'intercom.answer_mode',
  },
  // Before adaptive brightness's light source joined (issue #911).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
    'intercom.answer_mode',
    'voice.mute',
    'voice.tts_output',
  },
  // Before the external motion sensor joined (issue #973).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screen.adaptive_use_entity',
    'screen.adaptive_light_entity',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
    'intercom.answer_mode',
    'voice.mute',
    'voice.tts_output',
  },
  // Before the per-chime volumes joined (issue #998).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screen.adaptive_use_entity',
    'screen.adaptive_light_entity',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'motion.use_entity',
    'motion.entity',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
    'intercom.answer_mode',
    'voice.mute',
    'voice.tts_output',
  },
  // Before the intercom's ring volume joined.
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screen.adaptive_use_entity',
    'screen.adaptive_light_entity',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'voice_chimes.wake_volume',
    'voice_chimes.done_volume',
    'voice_chimes.error_volume',
    'voice_chimes.alert_volume',
    'voice_chimes.announce_volume',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'motion.use_entity',
    'motion.entity',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
    'intercom.answer_mode',
    'voice.mute',
    'voice.tts_output',
  },
  // Before adaptive volume joined (issue #1450).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screen.adaptive_use_entity',
    'screen.adaptive_light_entity',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'voice_chimes.wake_volume',
    'voice_chimes.done_volume',
    'voice_chimes.error_volume',
    'voice_chimes.alert_volume',
    'voice_chimes.announce_volume',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'motion.use_entity',
    'motion.entity',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
    'intercom.ring_volume',
    'intercom.answer_mode',
    'voice.mute',
    'voice.tts_output',
  },
  // Before the native dashboards' sizing joined.
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screen.adaptive_use_entity',
    'screen.adaptive_light_entity',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'voice_chimes.wake_volume',
    'voice_chimes.done_volume',
    'voice_chimes.error_volume',
    'voice_chimes.alert_volume',
    'voice_chimes.announce_volume',
    'audio.adaptive_volume_assistant',
    'audio.adaptive_volume_media',
    'audio.adaptive_volume_intercom',
    'audio.adaptive_volume_curve',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'motion.use_entity',
    'motion.entity',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
    'intercom.ring_volume',
    'intercom.answer_mode',
    'voice.mute',
    'voice.tts_output',
  },
  // Before the render scale joined (issue #1846).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screen.adaptive_use_entity',
    'screen.adaptive_light_entity',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'voice_chimes.wake_volume',
    'voice_chimes.done_volume',
    'voice_chimes.error_volume',
    'voice_chimes.alert_volume',
    'voice_chimes.announce_volume',
    'audio.adaptive_volume_assistant',
    'audio.adaptive_volume_media',
    'audio.adaptive_volume_intercom',
    'audio.adaptive_volume_curve',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'motion.use_entity',
    'motion.entity',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
    'intercom.ring_volume',
    'intercom.answer_mode',
    'voice.mute',
    'voice.tts_output',
    'dashboards.ui_scale',
    'dashboards.text_scale',
  },
  // Before the announcement volume joined (issue #1882).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screen.adaptive_use_entity',
    'screen.adaptive_light_entity',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'voice_chimes.wake_volume',
    'voice_chimes.done_volume',
    'voice_chimes.error_volume',
    'voice_chimes.alert_volume',
    'voice_chimes.announce_volume',
    'audio.adaptive_volume_assistant',
    'audio.adaptive_volume_media',
    'audio.adaptive_volume_intercom',
    'audio.adaptive_volume_curve',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'motion.use_entity',
    'motion.entity',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
    'intercom.ring_volume',
    'intercom.answer_mode',
    'voice.mute',
    'voice.tts_output',
    'dashboards.ui_scale',
    'dashboards.text_scale',
    'browser.render_scale',
  },
  // Before the App Launcher's display joined (issue #1942).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screen.adaptive_use_entity',
    'screen.adaptive_light_entity',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'voice_chimes.wake_volume',
    'voice_chimes.done_volume',
    'voice_chimes.error_volume',
    'voice_chimes.alert_volume',
    'voice_chimes.announce_volume',
    'audio.adaptive_volume_assistant',
    'audio.adaptive_volume_media',
    'audio.adaptive_volume_intercom',
    'audio.adaptive_volume_curve',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'motion.use_entity',
    'motion.entity',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
    'intercom.ring_volume',
    'intercom.answer_mode',
    'voice.mute',
    'voice.tts_output',
    'voice.tts_output_volume',
    'dashboards.ui_scale',
    'dashboards.text_scale',
    'browser.render_scale',
  },
  // Before the word that hangs up an intercom call joined (issue #1976).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screen.adaptive_use_entity',
    'screen.adaptive_light_entity',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'voice_chimes.wake_volume',
    'voice_chimes.done_volume',
    'voice_chimes.error_volume',
    'voice_chimes.alert_volume',
    'voice_chimes.announce_volume',
    'audio.adaptive_volume_assistant',
    'audio.adaptive_volume_media',
    'audio.adaptive_volume_intercom',
    'audio.adaptive_volume_curve',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'launcher.display',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'motion.use_entity',
    'motion.entity',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
    'intercom.ring_volume',
    'intercom.answer_mode',
    'voice.mute',
    'voice.tts_output',
    'voice.tts_output_volume',
    'dashboards.ui_scale',
    'dashboards.text_scale',
    'browser.render_scale',
  },
  // Before the callers the answer mode treats apart joined (issue #2139).
  {
    'browser.zoom',
    'screensaver.website_zoom',
    'screensaver.clock_scale',
    'screensaver.widget_scale',
    'screensaver.immich_metadata_scale',
    'screensaver.glance_scale',
    'face.preview_scale',
    'sendspin.player_size',
    'screen.default_brightness',
    'screen.adaptive_min_brightness',
    'screen.adaptive_max_brightness',
    'screen.adaptive_dark_lux',
    'screen.adaptive_bright_lux',
    'screen.adaptive_use_entity',
    'screen.adaptive_light_entity',
    'screensaver.brightness_level',
    'screensaver.dim_level',
    'audio.media_volume',
    'audio.assistant_volume',
    'notifications.volume',
    'ha.tap_sound_volume',
    'voice_chimes.wake_volume',
    'voice_chimes.done_volume',
    'voice_chimes.error_volume',
    'voice_chimes.alert_volume',
    'voice_chimes.announce_volume',
    'audio.adaptive_volume_assistant',
    'audio.adaptive_volume_media',
    'audio.adaptive_volume_intercom',
    'audio.adaptive_volume_curve',
    'screensaver.gallery_items',
    'screensaver.local_folder',
    'screensaver.clock_background',
    'notifications.chime_file',
    'launcher.apps',
    'launcher.display',
    'motion.sensitivity',
    'motion.fps',
    'face.sensitivity',
    'camera.snapshot_resolution',
    'motion.use_entity',
    'motion.entity',
    'browser.cutout_mode',
    'screen.orientation',
    'intercom.volume',
    'intercom.ring_volume',
    'intercom.answer_mode',
    'intercom.hangup_voice',
    'voice.mute',
    'voice.tts_output',
    'voice.tts_output_volume',
    'dashboards.ui_scale',
    'dashboards.text_scale',
    'browser.render_scale',
  },
];

/// Hidden settings that travel in a fleet exactly when another one does:
/// the adaptive brightness curve's middle points are shares of the span
/// between its ends and mean nothing apart from them, so they go where
/// Minimum brightness goes and never need a row of their own in a
/// profile's exclusions.
const fleetFollowsKey = {
  'screen.adaptive_point2_position': 'screen.adaptive_min_brightness',
  'screen.adaptive_point2_level': 'screen.adaptive_min_brightness',
  'screen.adaptive_point3_position': 'screen.adaptive_min_brightness',
  'screen.adaptive_point3_level': 'screen.adaptive_min_brightness',
  'screen.adaptive_inverted': 'screen.adaptive_min_brightness',
  // Each app's display goes where the display of them all goes.
  'launcher.app_displays': 'launcher.display',
};

/// What a new follower gets unless the leader says otherwise.
const fleetDefaultCategories = {
  'Native Dashboards',
  'Ground Control',
  'Home Assistant',
  'Voice Satellite',
  'Browser',
  'Screensaver',
  'Sendspin',
  'Cameras',
  'Kiosk',
  'Lockdown',
  'Gestures',
};

// One kiosk leads, the others follow: the leader pushes the categories a
// follower was given to it, once the follower accepted the invitation on
// its own screen. Everything under `fleet.` describes this device's place
// in a fleet and never travels itself.

/// The id the other kiosks know this one by: in its announcement, on the
/// tokens its followers minted and on the leader a follower trusts.
/// Written once from the Android ID, which a factory reset or a new ROM
/// changes, so a backup restored with Replace brings the old id back and
/// the followers keep trusting the restored leader.
const fleetId = SettingDef<String>(
  key: 'fleet.id',
  type: SettingType.string,
  defaultValue: '',
  title: 'Fleet id',
  description: 'Internal: the id the other kiosks know this one by.',
  category: 'Fleet',
  hidden: true,
  perDevice: true,
);

const fleetLeader = SettingDef<bool>(
  key: 'fleet.leader',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Lead this fleet',
  description:
      "Sync this kiosk's settings to its followers. Requires all kiosks to "
      'run the same version.',
  category: 'Fleet',
  perDevice: true,
);

/// The leader's profiles, JSON list of `{id, name, categories,
/// credentials, dashboard, excluded}`. The built-in Default (id `default`)
/// is always one of them; a follower names the one it gets.
const fleetProfiles = SettingDef<String>(
  key: 'fleet.profiles',
  type: SettingType.string,
  defaultValue: '',
  title: 'Fleet profiles',
  description: 'Internal: the lists a follower can be given.',
  category: 'Fleet',
  hidden: true,
  perDevice: true,
);

/// The followers this leader has, JSON list of `{id, name, address, port,
/// token, invite, sync, addedAt, lastSyncAt}`: `invite` is the nonce of an
/// unanswered invitation, `token` the fleet token an accepted one minted,
/// `sync` null for the fleet default or the kiosk's own list.
const fleetFollowers = SettingDef<String>(
  key: 'fleet.followers',
  type: SettingType.string,
  defaultValue: '',
  title: 'Followers',
  description: 'Internal: the kiosks this one leads.',
  category: 'Fleet',
  hidden: true,
  perDevice: true,
  // Carries fleet tokens: kept out of the log lines and exports.
  secret: true,
);

const fleetAutoUpdate = SettingDef<bool>(
  key: 'fleet.auto_update',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Keep followers on this version',
  description:
      'Automatically update all followers to the Kiosk Satellite version '
      'running on the leader.',
  category: 'Fleet',
  section: 'Updates',
  dependsOn: 'fleet.leader',
  perDevice: true,
);

/// The invitation waiting on this kiosk, JSON `{invite, leader: {id, name,
/// version, address, port}, at, status, token}`: pending until answered on
/// the device, then accepted (with the token the leader collects once) or
/// declined until the leader has read the answer.
const fleetInvite = SettingDef<String>(
  key: 'fleet.invite',
  type: SettingType.string,
  defaultValue: '',
  title: 'Fleet invitation',
  description: 'Internal: the invitation waiting for an answer.',
  category: 'Fleet',
  hidden: true,
  perDevice: true,
  // Carries fleet tokens: kept out of the log lines and exports.
  secret: true,
);

/// The leader this kiosk follows, JSON `{id, name, address, port, version}`;
/// empty when it follows nobody. The one thing a fleet token is checked
/// against: a token names its leader and is honored only while this is
/// that leader.
const fleetLeaderInfo = SettingDef<String>(
  key: 'fleet.leader_info',
  type: SettingType.string,
  defaultValue: '',
  title: 'Leader',
  description: 'Internal: the kiosk this one follows.',
  category: 'Fleet',
  hidden: true,
  perDevice: true,
);

/// The member directory last received from this kiosk's leader.
const fleetRoster = SettingDef<String>(
  key: 'fleet.roster',
  type: SettingType.string,
  defaultValue: '',
  title: 'Fleet roster',
  description: 'Internal: known fleet members and their admin addresses.',
  category: 'Fleet',
  hidden: true,
  perDevice: true,
);

/// The leader revision this kiosk last applied in full or empty while
/// dirty (a synced setting changed here since), which the leader answers
/// with a fresh push.
const fleetAppliedRevision = SettingDef<String>(
  key: 'fleet.applied_revision',
  type: SettingType.string,
  defaultValue: '',
  title: 'Applied revision',
  description: 'Internal: the leader revision applied last.',
  category: 'Fleet',
  hidden: true,
  perDevice: true,
);

/// The keys the leader last pushed, JSON list. What the Managed banner on a
/// category page reads and what a local change is checked against to mark
/// this kiosk dirty.
const fleetSyncedKeys = SettingDef<String>(
  key: 'fleet.synced_keys',
  type: SettingType.string,
  defaultValue: '',
  title: 'Synced keys',
  description: 'Internal: the settings the leader pushes here.',
  category: 'Fleet',
  hidden: true,
  perDevice: true,
);

/// The plugins the leader syncs here, by id: what was applied (`fp`),
/// whether their secrets came along and whether the fleet installed them,
/// so only those are removed when the leader stops sending them.
const fleetSyncedPlugins = SettingDef<String>(
  key: 'fleet.synced_plugins',
  type: SettingType.string,
  defaultValue: '',
  title: 'Synced plugins',
  description: 'Internal: the plugins the leader syncs here.',
  category: 'Fleet',
  hidden: true,
  perDevice: true,
);

/// The plugins the leader sent that did not install or apply here, by id,
/// with the package hash and why. The leader reads them from the status.
const fleetPluginErrors = SettingDef<String>(
  key: 'fleet.plugin_errors',
  type: SettingType.string,
  defaultValue: '',
  title: 'Plugin errors',
  description: 'Internal: the synced plugins that failed here.',
  category: 'Fleet',
  hidden: true,
  perDevice: true,
);

/// When the leader last pushed here, milliseconds since the epoch, for the
/// Leader card.
const fleetLastSyncAt = SettingDef<num>(
  key: 'fleet.last_sync_at',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Last sync',
  description: 'Internal: when the leader last pushed.',
  category: 'Fleet',
  hidden: true,
  perDevice: true,
);

// ── Device ─────────────────────────────────────────────────────────────

const deviceName = SettingDef<String>(
  key: 'device.name',
  type: SettingType.string,
  defaultValue: '',
  title: 'Device name',
  description:
      'Friendly name shown in remote management and used as the device '
      'name published to Home Assistant.',
  category: 'Device',
  perDevice: true,
);

/// The name this kiosk answers to on the local network, as
/// `<hostname>.local` (issue #470): the remote admin at
/// `http://<hostname>.local:2324` instead of an IP address to remember.
/// Seeded from the device name the way the ESPHome node name is, under
/// the same `ks-` prefix, so a kiosk left at its defaults is one name
/// everywhere (`ks-kitchen.local`) and the field holds a value to copy
/// rather than a hint (the fleet manager fills it as soon as the device
/// has a name, and again whenever it is cleared). A typed value is
/// slugified to a DNS label on write. Renaming the device leaves it
/// alone. Announced and answered over mDNS by the fleet discovery while
/// the remote admin serves, with or without Find other kiosks on. Per
/// device: two kiosks answering to one name is a clash.
const deviceHostname = SettingDef<String>(
  key: 'device.hostname',
  type: SettingType.string,
  defaultValue: '',
  title: 'mDNS name',
  description:
      'Reach the remote admin using this name and the configured port on the '
      'local network. Clear it to take the device name again.',
  category: 'Device',
  placeholder: 'Set from the device name',
  normalizer: normalizeHostnameSetting,
  perDevice: true,
);

/// A typed hostname as the DNS label that goes on the wire, so what the
/// row shows is what resolves.
Object normalizeHostnameSetting(Object value) =>
    value is String ? esphomeNodeSlug(value) : value;

/// The hostname this kiosk announces: the typed one, else the device
/// name under the `ks-` prefix, else nothing (no announcement).
String effectiveHostname(String typed, String deviceName) {
  final chosen = esphomeNodeSlug(typed);
  if (chosen.isNotEmpty) return chosen;
  return esphomeNodeFromDeviceName(deviceName);
}

/// The id for this kiosk in Ground Control: its fleet id (seeded from the
/// Android ID so a rename keeps the same entry and two devices of the same
/// model stay separate), else the hostname when no fleet id is set.
String groundControlDeviceId(String typed, String deviceName, String fleetId) {
  final id = esphomeNodeSlug(fleetId);
  if (id.isNotEmpty) return id;
  return effectiveHostname(typed, deviceName);
}

/// The name-based Ground Control ids an earlier version used for this kiosk,
/// sent in hello so Ground Control moves an existing entry to the fleet id
/// without asking for approval again.
List<String> groundControlLegacyDeviceIds(
  String typed,
  String deviceName,
  String fleetId,
) {
  final current = groundControlDeviceId(typed, deviceName, fleetId);
  if (current.isEmpty) return const [];
  final out = <String>[];
  final named = effectiveHostname(typed, deviceName);
  if (named.isNotEmpty && named != current) out.add(named);
  final fromName = esphomeNodeFromDeviceName(deviceName);
  if (fromName.isNotEmpty && fromName != current && !out.contains(fromName)) {
    out.add(fromName);
  }
  final compact = esphomeNodeSlug(fleetId).replaceAll('-', '');
  if (compact.isNotEmpty) {
    final short =
        'kiosk-satellite-${compact.length > 6 ? compact.substring(compact.length - 6) : compact}';
    if (short != current && !out.contains(short)) out.add(short);
  }
  return out;
}

const uiLanguage = SettingDef<String>(
  key: 'ui.language',
  type: SettingType.select,
  defaultValue: 'en',
  title: 'Language',
  description:
      'Language for Kiosk Satellite and remote administration. '
      'Home Assistant keeps its own language.',
  category: 'Device',
  section: 'User Interface',
  options: messageLanguageOptions,
  optionLabels: messageLanguageLabels,
  perDevice: true,
);

const uiTheme = SettingDef<String>(
  key: 'ui.theme',
  type: SettingType.select,
  defaultValue: 'light',
  title: 'App theme',
  description:
      "Light or dark for the app's own screens: menu, settings, "
      'dialogs. System follows the Android setting.',
  category: 'Device',
  section: 'User Interface',
  options: ['dark', 'light', 'system'],
  optionLabels: {'dark': 'Dark', 'light': 'Light', 'system': 'System'},
);

// The Impeller escape hatch (issue #127): some old GPU drivers (Adreno 330
// era) crash in the raster thread the moment Impeller draws, and Flutter
// does not fall back to Skia on its own. Read natively BEFORE the engine
// exists (RendererGuard.kt), which is also why a restart is needed — and
// why the crash net over there can flip this on by itself after two boots
// that died before their first frame.
const disableImpeller = SettingDef<bool>(
  key: 'render.disable_impeller',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Legacy renderer',
  description:
      'Use the older Skia renderer, for old GPUs that crash at startup. '
      'Turns itself on after two such crashes; takes effect on the next '
      'app start.',
  category: 'Device',
  perDevice: true,
);

// The second half of the same escape hatch (issues #302 and #2212). Hybrid
// composition draws WebViews into the Android view hierarchy and hands Flutter
// its own frames back through an ImageReader. On Android 9 and older that
// reader asks for RGBA_8888 with no usage flags and locks each plane on the
// CPU, so a driver that answers in BGRA (the Mali T628 in the 2014 Galaxy Note
// 10.1) or refuses to lock the GPU buffer for CPU read (the Spreadtrum SC8830
// in the Galaxy Tab 3 Lite) takes the process down the instant a WebView
// appears. On means WebViews are drawn into a texture instead, which costs a
// copy per frame, so this stays off everywhere the native path works. Read
// natively as well (WebViewCompositingGuard.kt), which turns it on by itself
// where the GPU fails the probe.
const legacyWebView = SettingDef<bool>(
  key: 'render.legacy_webview',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Legacy WebView renderer',
  description:
      'Draw the dashboard into a texture, for old GPUs that crash when it '
      'appears. Turns itself on where the device needs it; takes effect on '
      'the next app start.',
  category: 'Device',
  perDevice: true,
);

// Issue #1294. A native plugin overlay is normally drawn into a texture,
// and on Android 10 and up Flutter fills that texture from an ImageReader
// it drains on the main thread. The main thread is also the one that draws
// the plugin's view, so on a slow GPU (the PowerVR GE8300 in the Lenovo
// Smart Clock 2) an animation can queue frames faster than they drain. The
// view then waits for a free buffer that only the waiting thread can free,
// and the app freezes into an ANR. On means overlays are placed in the
// Android view tree with hybrid composition instead, the way the dashboard
// already is, so no ImageReader stands between the plugin and the screen.
// Off everywhere by default and hidden while it is being tried on the
// affected devices.
const hybridPluginOverlays = SettingDef<bool>(
  key: 'render.hybrid_plugin_overlays',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Draw plugin overlays natively',
  description:
      'Places native plugin overlays in the Android view tree instead of '
      'drawing them into a texture, for GPUs that freeze while an overlay '
      'animates.',
  category: 'Device',
  perDevice: true,
  hidden: true,
);

// Applied by UiScaler above the Navigator, so every route and overlay
// scales; the WebViews opt back out (UiScaleExempt), since web pages have
// their own zoom settings and are the reason a high density device needs
// this at all: the dashboard is sized right while the chrome reads tiny.
const uiScale = SettingDef<num>(
  key: 'ui.scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Scale UI',
  description:
      "Size of the app's own screens: menu, settings, dialogs. "
      'For high density displays. Web content keeps its size.',
  category: 'Device',
  section: 'User Interface',
  min: 50,
  max: 150,
  step: 5,
  unit: '%',
  perDevice: true,
);

// The app's own toasts outside Settings, by where they come from
// (showToast's source). The value is a JSON list of the [toastSources]
// turned off rather than the ones shown, so a source added later shows
// until someone turns it off. A toast in Settings answers what was just
// tapped there and always shows.
const uiToastsHidden = SettingDef<String>(
  key: 'ui.toasts_hidden',
  type: SettingType.string,
  defaultValue: '[]',
  title: 'Show system toast notifications',
  description:
      'Choose the pop-up messages shown over the dashboard. Messages in '
      'Settings always show.',
  category: 'Device',
  section: 'User Interface',
  validator: _validateToastsHidden,
  normalizer: _normalizeToastsHidden,
);

// Which rows the drawer menu shows and in what order (issue #1194),
// picked from every row the menu can show. The menu is the app's own, kiosk
// mode or not: the locked kiosk's quick menu draws the same list minus what
// Allowed Actions keeps out. See managers/kiosk/drawer_items.dart for the
// stored shape. Empty is the defaults.
const uiDrawerItems = SettingDef<String>(
  key: 'ui.drawer_items',
  type: SettingType.string,
  defaultValue: '',
  title: 'Quick Controls items',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Device',
  section: 'User Interface',
);

/// The views around the center (see managers/navigation/compass_layout.dart
/// for the stored shape). Edited in the layout editor on both surfaces,
/// never typed. Empty is Home Assistant with Quick Controls on its left.
const navCompassLayout = SettingDef<String>(
  key: 'nav.compass_layout',
  type: SettingType.string,
  defaultValue: '',
  title: 'Compass layout',
  description:
      'Up to two views on each side. Add several Home Assistant dashboard '
      'views and one of each other kind.',
  category: 'Navigation',
  section: 'Compass layout',
  validator: validateCompassLayout,
  normalizer: normalizeCompassLayout,
);

const navCompassTrigger = SettingDef<String>(
  key: 'nav.compass_trigger',
  type: SettingType.select,
  defaultValue: 'edges',
  options: ['edges', 'anywhere', 'two_finger'],
  optionLabels: {
    'edges': 'Screen edges',
    'anywhere': 'Anywhere on screen',
    'two_finger': 'Two-finger swipe only',
  },
  title: 'Swipe trigger',
  description:
      'Start one-finger swipes at the screen edges, allow one-finger swipes '
      'anywhere on screen or require a two-finger swipe.',
  category: 'Navigation',
  section: 'Compass options',
);

const navCompassEdgeWidth = SettingDef<num>(
  key: 'nav.compass_edge_width',
  type: SettingType.number,
  defaultValue: 96,
  min: 16,
  max: 176,
  step: 4,
  unit: 'px',
  title: 'Edge swipe width',
  description:
      'How far from each screen edge a one-finger swipe can start. Increase '
      'this if a recessed wall frame covers the edges.',
  category: 'Navigation',
  section: 'Compass options',
  dependsOn: 'nav.compass_trigger',
  dependsOnValue: 'edges',
);

const navCompassTwoFinger = SettingDef<bool>(
  key: 'nav.compass_two_finger',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable two-finger swipe',
  description:
      'Swipe with two fingers anywhere on screen to move between views.',
  category: 'Navigation',
  section: 'Compass options',
  dependsOn: 'nav.compass_trigger',
  dependsOnValue: ['edges', 'anywhere'],
);

/// When this is off, a swipe past the last view of a side springs back.
const navCompassLoop = SettingDef<bool>(
  key: 'nav.compass_loop',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Loop views',
  description:
      'Swipe past the last view on one side to go to the last view on the '
      'opposite side. Needs views on both sides.',
  category: 'Navigation',
  section: 'Compass options',
);

const navCompassAnimation = SettingDef<String>(
  key: 'nav.compass_animation',
  type: SettingType.select,
  defaultValue: 'zoom',
  options: ['zoom', 'slide'],
  optionLabels: {'zoom': 'Zoom', 'slide': 'Slide'},
  title: 'Swipe animation',
  description: 'Zoom out to show the views around, or slide straight across.',
  category: 'Navigation',
  section: 'Compass options',
);

const navCompassPosition = SettingDef<bool>(
  key: 'nav.compass_position',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show position while swiping',
  description: 'A small map of where you are.',
  category: 'Navigation',
  section: 'Compass options',
);

/// Back to the center view after this long without a touch. 0 stays put.
const navCompassReturnMinutes = SettingDef<num>(
  key: 'nav.compass_return_minutes',
  type: SettingType.number,
  defaultValue: 5,
  min: 0,
  max: 30,
  step: 1,
  unit: 'min',
  title: 'Return to center',
  description:
      'Go back to the center view after no touch for this long. Set to 0 '
      'to stay on the view.',
  category: 'Navigation',
  section: 'Compass options',
);

const navCompassMenuItems = SettingDef<String>(
  key: 'nav.compass_menu_items',
  type: SettingType.string,
  defaultValue: '',
  title: 'Quick Controls items',
  description: 'Choose the items shown in Quick Controls and their order.',
  category: 'Navigation',
  section: 'Compass options',
  linksTo: 'ui.drawer_items',
);

/// Every source Show system toast notifications can turn off, in the
/// order both pickers list them.
const toastSources = [
  'back',
  'gestures',
  'hold_mode',
  'links',
  'downloads',
  'network',
  'updates',
  'voice',
  'timers',
  'alarms',
  'music_library',
  'intercom',
  'app_launcher',
  'plugins',
];

/// The sources turned off, unknown ones and a malformed value dropped.
Set<String> decodeToastsHidden(String value) {
  try {
    final decoded = json.decode(value);
    if (decoded is List) {
      return decoded.whereType<String>().where(toastSources.contains).toSet();
    }
  } catch (_) {}
  return {};
}

/// [sources] as stored: known ones only, in [toastSources] order.
String encodeToastsHidden(Iterable<String> sources) => jsonEncode([
  for (final source in toastSources)
    if (sources.contains(source)) source,
]);

String? _validateToastsHidden(Object? value) {
  try {
    final decoded = json.decode(value as String);
    if (decoded is List &&
        decoded.every(
          (source) => source is String && toastSources.contains(source),
        )) {
      return null;
    }
  } catch (_) {}
  return 'Choose from ${toastSources.join(', ')}.';
}

Object _normalizeToastsHidden(Object value) =>
    value is String ? encodeToastsHidden(decodeToastsHidden(value)) : value;

/// All settings, in display order.

// ── LED Control ────────────────────────────────────────────────────────
// The device's status lights (LedManager), such as an Echo Dot's light ring.
// One group per feature, each with its own switch and brightness. The
// colors default to the ones an Echo device uses. Hidden on devices without
// lights the app can drive.

const ledEnabled = SettingDef<bool>(
  key: 'led.enabled',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable LED Control',
  description: 'Let Kiosk Satellite control the lights.',
  category: 'LED Control',
);

// Every group's own brightness is a percentage of this one, so the whole
// ring dims at once, such as at night from Home Assistant (issue #1688).
const ledBrightness = SettingDef<num>(
  key: 'led.brightness',
  type: SettingType.number,
  defaultValue: 100,
  min: 5,
  max: 100,
  step: 1,
  unit: '%',
  title: 'Brightness',
  description:
      'How bright the lights shine overall. The brightness of each group '
      'below is a percentage of this.',
  category: 'LED Control',
  dependsOn: 'led.enabled',
);

const ledAnimations = SettingDef<bool>(
  key: 'led.animations',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Animate effects',
  description:
      'Move the arcs and fade the pulses. Turn off to make every effect '
      'static instead.',
  category: 'LED Control',
  section: 'Effects',
  dependsOn: 'led.enabled',
);

const ledIdleEnabled = SettingDef<bool>(
  key: 'led.idle.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Light up when idle',
  description: 'Stay lit while nothing else is showing.',
  category: 'LED Control',
  section: 'Idle',
  dependsOn: 'led.enabled',
);

const ledIdleBrightness = SettingDef<num>(
  key: 'led.idle.brightness',
  type: SettingType.number,
  defaultValue: 10,
  min: 5,
  max: 100,
  step: 1,
  unit: '%',
  title: 'Brightness',
  description: 'How bright the lights shine for this.',
  category: 'LED Control',
  section: 'Idle',
  dependsOn: 'led.idle.enabled',
);

const ledIdleLightColor = SettingDef<String>(
  key: 'led.idle.light_color',
  type: SettingType.string,
  // Stored as "r,g,b"; both UIs render a color picker for it.
  defaultValue: '255,255,255',
  title: 'Color',
  description: 'The color of the lights for this.',
  category: 'LED Control',
  section: 'Idle',
  dependsOn: 'led.idle.enabled',
);

const ledIdleStyle = SettingDef<String>(
  key: 'led.idle.style',
  type: SettingType.select,
  defaultValue: 'solid',
  title: 'Effect',
  description: 'How the lights show while idle.',
  category: 'LED Control',
  section: 'Idle',
  // The looks in LedScene's ledIdleLooks, in the same order.
  options: [
    'solid',
    'breathe',
    'pulse',
    'heartbeat',
    'wave',
    'shimmer',
    'sparkle',
    'flicker',
    'comet',
    'marquee',
    'sweep',
    'fan',
    'fill',
    'twin_orbit',
    'pendulum',
    'rainbow',
    'color_cycle',
    'rainbow_comet',
    'rainbow_sparkle',
    'candlelight',
    'campfire',
    'lava',
    'northern_lights',
    'sunset',
    'ocean',
    'frost',
    'forest',
    'candy_cane',
    'holiday',
    'neon',
  ],
  optionLabels: {
    'solid': 'Solid',
    'breathe': 'Breathing',
    'pulse': 'Pulse',
    'heartbeat': 'Heartbeat',
    'wave': 'Wave',
    'shimmer': 'Shimmer',
    'sparkle': 'Sparkle',
    'flicker': 'Flicker',
    'comet': 'Comet',
    'marquee': 'Marquee',
    'sweep': 'Sweep',
    'fan': 'Fan',
    'fill': 'Fill',
    'twin_orbit': 'Twin orbit',
    'pendulum': 'Pendulum',
    'rainbow': 'Rainbow',
    'color_cycle': 'Color cycle',
    'rainbow_comet': 'Rainbow comet',
    'rainbow_sparkle': 'Rainbow sparkle',
    'candlelight': 'Candlelight',
    'campfire': 'Campfire',
    'lava': 'Lava',
    'northern_lights': 'Northern lights',
    'sunset': 'Sunset',
    'ocean': 'Ocean',
    'frost': 'Frost',
    'forest': 'Forest',
    'candy_cane': 'Candy cane',
    'holiday': 'Holiday',
    'neon': 'Neon',
  },
  dependsOn: 'led.idle.enabled',
);

const ledVoiceEnabled = SettingDef<bool>(
  key: 'led.voice.enabled',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show voice activity',
  description: 'Light up while Voice Satellite listens, thinks and answers.',
  category: 'LED Control',
  section: 'Voice Satellite',
  dependsOn: 'led.enabled',
);

const ledVoiceBrightness = SettingDef<num>(
  key: 'led.voice.brightness',
  type: SettingType.number,
  defaultValue: 100,
  min: 5,
  max: 100,
  step: 1,
  unit: '%',
  title: 'Brightness',
  description: 'How bright the lights shine for this.',
  category: 'LED Control',
  section: 'Voice Satellite',
  dependsOn: 'led.voice.enabled',
);

const ledVoiceLightColor = SettingDef<String>(
  key: 'led.voice.light_color',
  type: SettingType.string,
  // Stored as "r,g,b"; both UIs render a color picker for it.
  defaultValue: '0,0,255',
  title: 'Color',
  description:
      'Under an arc that turns while listening, alternating while thinking and fading while answering.',
  category: 'LED Control',
  section: 'Voice Satellite',
  dependsOn: 'led.voice.enabled',
);

const ledVoiceAccentColor = SettingDef<String>(
  key: 'led.voice.accent_color',
  type: SettingType.string,
  // Stored as "r,g,b"; both UIs render a color picker for it.
  defaultValue: '0,200,255',
  title: 'Accent color',
  description: 'The arc that moves around the lights.',
  category: 'LED Control',
  section: 'Voice Satellite',
  dependsOn: 'led.voice.enabled',
);

const ledVoiceMuted = SettingDef<bool>(
  key: 'led.voice.muted',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show when muted',
  description: 'Stay lit while Voice Satellite is muted.',
  category: 'LED Control',
  section: 'Voice Satellite',
  dependsOn: 'led.voice.enabled',
);

const ledVoiceMutedColor = SettingDef<String>(
  key: 'led.voice.muted_color',
  type: SettingType.string,
  defaultValue: '255,0,0',
  title: 'Muted color',
  description: 'The color of the lights while muted.',
  category: 'LED Control',
  section: 'Voice Satellite',
  dependsOn: 'led.voice.muted',
  alsoDependsOn: 'led.voice.enabled',
);

const ledTimersEnabled = SettingDef<bool>(
  key: 'led.timers.enabled',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show timers',
  description: 'Pulse while a timer rings.',
  category: 'LED Control',
  section: 'Timers',
  dependsOn: 'led.enabled',
  alsoDependsOn: 'timers.enabled',
);

const ledTimersBrightness = SettingDef<num>(
  key: 'led.timers.brightness',
  type: SettingType.number,
  defaultValue: 100,
  min: 5,
  max: 100,
  step: 1,
  unit: '%',
  title: 'Brightness',
  description: 'How bright the lights shine for this.',
  category: 'LED Control',
  section: 'Timers',
  dependsOn: 'led.timers.enabled',
);

const ledTimersLightColor = SettingDef<String>(
  key: 'led.timers.light_color',
  type: SettingType.string,
  // Stored as "r,g,b"; both UIs render a color picker for it.
  defaultValue: '0,200,255',
  title: 'Color',
  description: 'The color of the lights for this.',
  category: 'LED Control',
  section: 'Timers',
  dependsOn: 'led.timers.enabled',
);

const ledTimersCountdown = SettingDef<bool>(
  key: 'led.timers.countdown',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show the countdown',
  description: 'The lights go out one by one as the next timer runs down.',
  category: 'LED Control',
  section: 'Timers',
  dependsOn: 'led.timers.enabled',
);

const ledAlarmsEnabled = SettingDef<bool>(
  key: 'led.alarms.enabled',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show alarms',
  description: 'Pulse while an alarm rings.',
  category: 'LED Control',
  section: 'Alarms',
  dependsOn: 'led.enabled',
);

const ledAlarmsBrightness = SettingDef<num>(
  key: 'led.alarms.brightness',
  type: SettingType.number,
  defaultValue: 100,
  min: 5,
  max: 100,
  step: 1,
  unit: '%',
  title: 'Brightness',
  description: 'How bright the lights shine for this.',
  category: 'LED Control',
  section: 'Alarms',
  dependsOn: 'led.alarms.enabled',
);

const ledAlarmsLightColor = SettingDef<String>(
  key: 'led.alarms.light_color',
  type: SettingType.string,
  // Stored as "r,g,b"; both UIs render a color picker for it.
  defaultValue: '0,200,255',
  title: 'Color',
  description: 'The color of the lights for this.',
  category: 'LED Control',
  section: 'Alarms',
  dependsOn: 'led.alarms.enabled',
);

const ledIntercomEnabled = SettingDef<bool>(
  key: 'led.intercom.enabled',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show intercom calls',
  description: 'Pulse while a call rings and turn while it is live.',
  category: 'LED Control',
  section: 'Intercom',
  dependsOn: 'led.enabled',
);

const ledIntercomBrightness = SettingDef<num>(
  key: 'led.intercom.brightness',
  type: SettingType.number,
  defaultValue: 100,
  min: 5,
  max: 100,
  step: 1,
  unit: '%',
  title: 'Brightness',
  description: 'How bright the lights shine for this.',
  category: 'LED Control',
  section: 'Intercom',
  dependsOn: 'led.intercom.enabled',
);

const ledIntercomLightColor = SettingDef<String>(
  key: 'led.intercom.light_color',
  type: SettingType.string,
  // Stored as "r,g,b"; both UIs render a color picker for it.
  defaultValue: '0,255,0',
  title: 'Color',
  description: 'The color of the lights for this.',
  category: 'LED Control',
  section: 'Intercom',
  dependsOn: 'led.intercom.enabled',
);

const ledNotificationsEnabled = SettingDef<bool>(
  key: 'led.notifications.enabled',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Show notifications',
  description: 'Pulse slowly while a notification is waiting.',
  category: 'LED Control',
  section: 'Notifications',
  dependsOn: 'led.enabled',
);

const ledNotificationsBrightness = SettingDef<num>(
  key: 'led.notifications.brightness',
  type: SettingType.number,
  defaultValue: 100,
  min: 5,
  max: 100,
  step: 1,
  unit: '%',
  title: 'Brightness',
  description: 'How bright the lights shine for this.',
  category: 'LED Control',
  section: 'Notifications',
  dependsOn: 'led.notifications.enabled',
);

const ledNotificationsLightColor = SettingDef<String>(
  key: 'led.notifications.light_color',
  type: SettingType.string,
  // Stored as "r,g,b"; both UIs render a color picker for it.
  defaultValue: '255,170,0',
  title: 'Color',
  description: 'The color of the lights for this.',
  category: 'LED Control',
  section: 'Notifications',
  dependsOn: 'led.notifications.enabled',
);

const ledMediaEnabled = SettingDef<bool>(
  key: 'led.media.enabled',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Show music',
  description: 'Light up while music plays on this device.',
  category: 'LED Control',
  section: 'Media Player',
  dependsOn: 'led.enabled',
);

const ledMediaBrightness = SettingDef<num>(
  key: 'led.media.brightness',
  type: SettingType.number,
  defaultValue: 30,
  min: 5,
  max: 100,
  step: 1,
  unit: '%',
  title: 'Brightness',
  description: 'How bright the lights shine for this.',
  category: 'LED Control',
  section: 'Media Player',
  dependsOn: 'led.media.enabled',
);

const ledMediaLightColor = SettingDef<String>(
  key: 'led.media.light_color',
  type: SettingType.string,
  // Stored as "r,g,b"; both UIs render a color picker for it.
  defaultValue: '255,255,255',
  title: 'Color',
  description: 'The color of the lights for this.',
  category: 'LED Control',
  section: 'Media Player',
  dependsOn: 'led.media.enabled',
);

const ledMediaStyle = SettingDef<String>(
  key: 'led.media.style',
  type: SettingType.select,
  defaultValue: 'breathe',
  title: 'Effect',
  description: 'How the lights show music.',
  category: 'LED Control',
  section: 'Media Player',
  options: ['solid', 'breathe'],
  optionLabels: {'solid': 'Solid', 'breathe': 'Breathing'},
  dependsOn: 'led.media.enabled',
);

/// Every LED Control setting, hidden together where there are no lights.
const ledSettings = <SettingDef<Object>>[
  ledEnabled,
  ledBrightness,
  ledAnimations,
  ledIdleEnabled,
  ledIdleBrightness,
  ledIdleLightColor,
  ledIdleStyle,
  ledVoiceEnabled,
  ledVoiceBrightness,
  ledVoiceLightColor,
  ledVoiceAccentColor,
  ledVoiceMuted,
  ledVoiceMutedColor,
  ledTimersEnabled,
  ledTimersBrightness,
  ledTimersLightColor,
  ledTimersCountdown,
  ledAlarmsEnabled,
  ledAlarmsBrightness,
  ledAlarmsLightColor,
  ledIntercomEnabled,
  ledIntercomBrightness,
  ledIntercomLightColor,
  ledNotificationsEnabled,
  ledNotificationsBrightness,
  ledNotificationsLightColor,
  ledMediaEnabled,
  ledMediaBrightness,
  ledMediaLightColor,
  ledMediaStyle,
];

/// Settings > Native Dashboards > User Interface > Skin: how native
/// dashboards look and sound. Default is the Kiosk Satellite look. Glass
/// gives the cards the look of the Weather Mood screensaver's glass chips
/// over a gradient of its own. Notebook draws them by hand in ink on a
/// ruled page, in a handwriting face. Wood cuts them from a sheet of wood
/// and lays them on a wooden page. Linen is warm paper tones with white
/// cards, soft shadows and quiet colors. Skins plugins bring join the list
/// later. The key keeps its first name, theme.
const nativeDashboardsTheme = SettingDef<String>(
  key: 'dashboards.theme',
  type: SettingType.select,
  defaultValue: 'default',
  title: 'Skin',
  description: 'How native dashboards look and sound.',
  category: 'Native Dashboards',
  section: 'Skin',
  subpage: 'User Interface',
  options: ['default', 'glass', 'notebook', 'wood', 'linen'],
  optionLabels: {
    'default': 'Default',
    'glass': 'Glass',
    'notebook': 'Notebook',
    'wood': 'Wood',
    'linen': 'Linen',
  },
);

/// What lies behind the cards: the skin's own background, or one the
/// person picks that overrides it, a solid color, a gradient, a photo from
/// the gallery or an image from the web.
const nativeDashboardsBackground = SettingDef<String>(
  key: 'dashboards.background',
  type: SettingType.select,
  defaultValue: 'theme',
  title: 'Background',
  description:
      "What lies behind the cards: the skin's own, a color, a gradient or an "
      'image.',
  category: 'Native Dashboards',
  section: 'Skin',
  subpage: 'User Interface',
  options: ['theme', 'color', 'gradient', 'image', 'image_url'],
  optionLabels: {
    'theme': 'Skin',
    'color': 'Color',
    'gradient': 'Gradient',
    'image': 'Image',
    'image_url': 'Image URL',
  },
);

/// A plugin's native dashboard skin as the Skin setting stores it:
/// `plugin:`, the plugin's id, `/` and the skin's key. While that plugin is
/// on, the dashboards wear it, and without it the Default skin.
bool isPluginDashboardSkin(Object? value) =>
    value is String &&
    RegExp(
      r'^plugin:[a-z][a-z0-9_-]{0,63}/[a-z][a-z0-9-]{0,39}$',
    ).hasMatch(value);

/// Stored as "r,g,b" like every color setting, so both UIs draw their
/// color picker for it.
const nativeDashboardsBackgroundColor = SettingDef<String>(
  key: 'dashboards.background_color',
  type: SettingType.string,
  defaultValue: '30,58,138',
  title: 'Background color',
  description: 'The color behind the cards.',
  category: 'Native Dashboards',
  section: 'Skin',
  subpage: 'User Interface',
  dependsOn: 'dashboards.background',
  dependsOnValue: 'color',
);

/// The name of one of the app's gradients, which has a look for the light
/// theme and one for the dark theme, or a gradient as CSS writes it. Both
/// UIs draw a grid of them for it.
const nativeDashboardsBackgroundGradient = SettingDef<String>(
  key: 'dashboards.background_gradient',
  type: SettingType.string,
  defaultValue: defaultGradient,
  title: 'Gradient',
  description: 'The gradient behind the cards.',
  category: 'Native Dashboards',
  section: 'Skin',
  subpage: 'User Interface',
  dependsOn: 'dashboards.background',
  dependsOnValue: 'gradient',
  validator: validateGradient,
);

/// A gradient's name or a CSS gradient the app draws.
String? validateGradient(Object? value) => value is String && isGradient(value)
    ? null
    : 'Not a linear-gradient or radial-gradient.';

/// A photo picked from the gallery, never typed: the path of the app's
/// copy of it in app documents (dashboard_bg), since the picker's own copy
/// may be purged. The remote admin uploads one from the computer instead
/// (dashboardBackgroundUpload). An image that cannot be read shows the
/// skin's own background.
const nativeDashboardsBackgroundImage = SettingDef<String>(
  key: 'dashboards.background_image',
  type: SettingType.string,
  defaultValue: '',
  title: 'Background image',
  description: "A photo from the device's gallery.",
  category: 'Native Dashboards',
  section: 'Skin',
  subpage: 'User Interface',
  dependsOn: 'dashboards.background',
  dependsOnValue: 'image',
  validator: validateClockBackground,
);

/// An image the device fetches from the web.
const nativeDashboardsBackgroundUrl = SettingDef<String>(
  key: 'dashboards.background_url',
  type: SettingType.string,
  defaultValue: '',
  title: 'Image URL',
  description: 'The address of an image the device fetches.',
  category: 'Native Dashboards',
  section: 'Skin',
  subpage: 'User Interface',
  dependsOn: 'dashboards.background',
  dependsOnValue: 'image_url',
  validator: validateImageUrl,
);

/// How often an Image URL background is fetched again on its own: a photo
/// service such as Picsum keeps the same address for a new picture each
/// time, so nothing else would ever load another. Writing the address
/// fetches at once whatever this says. Whole minutes typed in, as the
/// clock screensaver's Refresh URL background.
const nativeDashboardsBackgroundRefresh = SettingDef<num>(
  key: 'dashboards.background_refresh',
  type: SettingType.number,
  defaultValue: 0,
  title: 'Refresh image',
  description:
      'Minutes between fetches of the image. 0 fetches it only when the '
      'address is saved.',
  category: 'Native Dashboards',
  section: 'Skin',
  subpage: 'User Interface',
  dependsOn: 'dashboards.background',
  dependsOnValue: 'image_url',
  validator: validateClockBackgroundRefresh,
);

/// An http or https address with a host, or nothing.
String? validateImageUrl(Object? value) {
  final text = '${value ?? ''}'.trim();
  if (text.isEmpty) return null;
  final uri = Uri.tryParse(text);
  if (!isClockBackgroundUrl(text) || uri == null || uri.host.isEmpty) {
    return 'Enter a full image URL';
  }
  return null;
}

/// Native dashboards at a size of their own: [nativeDashboardsUiScale]
/// lays them out as on a screen that much smaller and draws them that much
/// larger, cards, icons and room alike, and [nativeDashboardsTextScale]
/// sizes only their text, the cards sized to their content growing with
/// it. Both are this screen's, so the fleet leaves them out by default.
const nativeDashboardsUiScale = SettingDef<num>(
  key: 'dashboards.ui_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'UI scale',
  description: 'Size of everything on native dashboards.',
  category: 'Native Dashboards',
  section: 'Sizing',
  subpage: 'User Interface',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
);

const nativeDashboardsTextScale = SettingDef<num>(
  key: 'dashboards.text_scale',
  type: SettingType.number,
  defaultValue: 100,
  title: 'Text scale',
  description: 'Size of the text on native dashboards.',
  category: 'Native Dashboards',
  section: 'Sizing',
  subpage: 'User Interface',
  min: 50,
  max: 200,
  step: 5,
  unit: '%',
);

/// Settings > Native Dashboards > User Interface > Dashboard carousel: a
/// swipe on a native dashboard slides it to the next or previous of its
/// views, in Classic and in Compass alike. Under Compass a swipe past the
/// first or the last view moves on to the Compass view that way. Off by
/// default: the views change by the Navigation card and by links, as
/// before.
const nativeDashboardsCarousel = SettingDef<bool>(
  key: 'dashboards.carousel',
  type: SettingType.boolean,
  defaultValue: false,
  title: 'Enable dashboard carousel',
  description:
      'Swipe on a native dashboard to move between its views. Swipes on '
      'sliders, dials, maps and scrolling cards are left alone.',
  category: 'Native Dashboards',
  section: 'Dashboard carousel',
  subpage: 'User Interface',
);

/// The way the views lie: side by side or one under the other.
const nativeDashboardsCarouselDirection = SettingDef<String>(
  key: 'dashboards.carousel_direction',
  type: SettingType.select,
  defaultValue: 'horizontal',
  title: 'Swipe direction',
  description: 'Swipe left and right or up and down to change views.',
  category: 'Native Dashboards',
  section: 'Dashboard carousel',
  subpage: 'User Interface',
  options: ['horizontal', 'vertical'],
  optionLabels: {'horizontal': 'Horizontal', 'vertical': 'Vertical'},
  dependsOn: 'dashboards.carousel',
);

/// Settings > Native Dashboards > User Interface > Haptics: the feedback
/// a press, a hold or a drag on a native dashboard gives. A buzz from the vibration motor and the
/// skin's tap sound, both on by default, as on the Home Assistant
/// dashboard. The sound itself comes from the dashboard's theme: the
/// Default theme plays the At a Glance row's tock, and a theme from a
/// plugin can bring its own.
const nativeDashboardsHaptics = SettingDef<bool>(
  key: 'dashboards.haptics',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Enable haptics',
  description:
      'Vibrate when buttons, sliders and dials on native dashboards are '
      'used. Requires a vibration motor.',
  category: 'Native Dashboards',
  section: 'Haptics',
  subpage: 'User Interface',
);

/// The buzz's strength. A drag's steps sit one level softer, as on the
/// Home Assistant dashboard.
const nativeDashboardsHapticsStrength = SettingDef<String>(
  key: 'dashboards.haptics_strength',
  type: SettingType.select,
  defaultValue: 'medium',
  title: 'Vibration strength',
  description: 'How strong the vibration feels.',
  category: 'Native Dashboards',
  section: 'Haptics',
  subpage: 'User Interface',
  options: ['light', 'medium', 'strong'],
  optionLabels: {'light': 'Light', 'medium': 'Medium', 'strong': 'Strong'},
  dependsOn: 'dashboards.haptics',
);

const nativeDashboardsTapSound = SettingDef<bool>(
  key: 'dashboards.tap_sound',
  type: SettingType.boolean,
  defaultValue: true,
  title: 'Play tap sounds',
  description:
      "Play the skin's tap sound when buttons, sliders and dials on "
      'native dashboards are used.',
  category: 'Native Dashboards',
  section: 'Haptics',
  subpage: 'User Interface',
);

/// The tock plays on the media stream, as on the At a Glance row, so the
/// volume is a share of the media volume. A drag's steps play quieter.
const nativeDashboardsTapSoundVolume = SettingDef<num>(
  key: 'dashboards.tap_sound_volume',
  type: SettingType.number,
  defaultValue: 50,
  min: 5,
  max: 100,
  step: 5,
  unit: '%',
  title: 'Tap sound volume',
  description: 'How loud the tap sound plays, as a share of the media volume.',
  category: 'Native Dashboards',
  section: 'Haptics',
  subpage: 'User Interface',
  dependsOn: 'dashboards.tap_sound',
);

const List<SettingDef<Object>> allSettings = [
  nativeDashboardsTheme,
  nativeDashboardsBackground,
  nativeDashboardsBackgroundColor,
  nativeDashboardsBackgroundGradient,
  nativeDashboardsBackgroundImage,
  nativeDashboardsBackgroundUrl,
  nativeDashboardsBackgroundRefresh,
  nativeDashboardsUiScale,
  nativeDashboardsTextScale,
  nativeDashboardsCarousel,
  nativeDashboardsCarouselDirection,
  nativeDashboardsHaptics,
  nativeDashboardsHapticsStrength,
  nativeDashboardsTapSound,
  nativeDashboardsTapSoundVolume,
  navCompassLayout,
  navCompassTrigger,
  navCompassEdgeWidth,
  navCompassTwoFinger,
  navCompassLoop,
  navCompassAnimation,
  navCompassPosition,
  navCompassReturnMinutes,
  navCompassMenuItems,
  startUrl,
  secureProxy,
  autoReloadOnError,
  browserRenderScale,
  browserZoom,
  pinchToZoom,
  disableScrolling,
  disableCache,
  browserInjectJs,
  browserInjectJsExternal,
  allowMixedContent,
  ignoreSslErrors,
  browserUserAgent,
  browserUrlFilter,
  browserUrlFilterNotice,
  webMicrophone,
  webCamera,
  webGeolocation,
  webAutoplay,
  webPopups,
  kioskEnabled,
  kioskStartOnBoot,
  kioskExitGesture,
  kioskPin,
  kioskDisableStatusBar,
  kioskDisableVolume,
  kioskDisablePower,
  kioskDisableHome,
  kioskDisableContextMenus,
  kioskAllowDrawer,
  kioskFaceSkipPin,
  gestureMappings,
  clapStrictness,
  handGestureHoldSeconds,
  ...ledSettings,
  lockdownEnabled,
  lockdownMenu,
  lockdownAutoUnlockMinutes,
  lockdownBlackout,
  lockdownAllowScreensaver,
  lockdownAllowGlance,
  lockdownAllowVoice,
  lockdownExitGesture,
  lockdownFaceDisable,
  lockdownFaceRelock,
  homeLauncherEnabled,
  homeKeepPinning,
  launcherEnabled,
  launcherApps,
  launcherReturnButton,
  launcherAutoReturn,
  launcherAutoReturnSeconds,
  launcherAutoReturnMedia,
  launcherDisplay,
  launcherAppDisplays,
  launcherMenu,
  // The Screen & Audio page: screen first, then the volume mixer, then the
  // hand-built device pickers, then capture tuning. Both UIs render this
  // category in this order.
  keepScreenOn,
  setBrightnessOnLaunch,
  defaultBrightness,
  browserCutoutMode,
  screenOrientation,
  screenHideStatusBar,
  screenHideNavigationBar,
  screenShowOnLockScreen,
  // After the whole Screen group: the remote places a page's entry row
  // where its first definition sits, and the device puts the entry card
  // under the Screen card.
  adaptiveBrightness,
  adaptiveUseEntity,
  adaptiveLightEntity,
  adaptiveResponseDelay,
  adaptiveMinBrightness,
  adaptiveMaxBrightness,
  adaptiveDarkLux,
  adaptiveBrightLux,
  adaptivePoint2Position,
  adaptivePoint2Level,
  adaptivePoint3Position,
  adaptivePoint3Level,
  adaptiveInverted,
  mediaVolume,
  intercomVolume,
  assistantVolume,
  // After the mixer: the page's entry row sits under the Audio Volume
  // card on both UIs.
  adaptiveVolume,
  adaptiveVolumeAssistant,
  adaptiveVolumeMedia,
  adaptiveVolumeIntercom,
  adaptiveVolumeCurve,
  audioMicDevice,
  audioSpeakerDevice,
  micCaptureMode,
  micSoftwareEchoCancellation,
  micEchoCancellationMethod,
  micNoiseSuppression,
  micGainDb,
  micCaptureFormat,
  // Hand-built row: renders after the gain in both UIs, and only when the
  // selected microphone reports more than one channel.
  micChannel,
  // A page of its own, its entry row under the Microphone settings one.
  equalizerEnabled,
  ...equalizerBands,
  equalizerPreamp,
  screensaverEnabled,
  screensaverTimeoutSeconds,
  // The separate brightness applies to every content mode, so it lives with
  // the general controls rather than a per-mode panel.
  screensaverBrightnessEnabled,
  screensaverBrightnessLevel,
  screensaverNotificationBrightness,
  screensaverTouchBrightnessSeconds,
  screensaverScreenOffMinutes,
  screensaverScreenOffBlack,
  screensaverScreenOffWakeToScreensaver,
  // Pixel shift sits with the general controls: it applies to every mode.
  screensaverPixelShift,
  screensaverMenu,
  screensaverFollowAnimationScale,
  // The legacy small clock rows, hidden since the Widgets group took over;
  // registered so old backups still import (then migrate on startup).
  screensaverMiniClock,
  screensaverMiniClockPosition,
  screensaverMiniClockColor,
  screensaverMiniClock24h,
  screensaverMiniClockDate,
  screensaverFade,
  screensaverMode,
  screensaverWeatherEntity,
  screensaverWeatherLightning,
  screensaverWeatherBlur,
  screensaverWeatherAlarmTakeover,
  screensaverWeatherClock,
  screensaverWeatherClockVertical,
  screensaverWeatherClockFont,
  screensaverWeatherClockFontWeight,
  screensaverWeatherClock24h,
  screensaverWeatherClockAmPm,
  screensaverWeatherClockSeconds,
  screensaverWeatherClockDate,
  screensaverWeatherClockScale,
  screensaverWeatherClockColor,
  screensaverWeatherClockShadow,
  screensaverWeatherBar,
  screensaverWeatherBarScale,
  screensaverWeatherBarColor,
  screensaverWeatherBarOpacity,
  screensaverWeatherBarShadow,
  screensaverWeatherBarTitles,
  screensaverWeatherBarLocation,
  screensaverWeatherBarFeelsLike,
  screensaverWeatherBarForecast,
  screensaverWeatherBarHighLow,
  screensaverWeatherBarHumidity,
  screensaverWeatherBarWind,
  screensaverWeatherBarVisibility,
  screensaverWeatherPreview,
  screensaverWeatherPreviewCondition,
  screensaverWeatherPreviewPeriod,
  screensaverCelestialLocation,
  screensaverCelestialEntity,
  screensaverCelestialCoordinates,
  screensaverCelestialTerrain,
  screensaverCelestialFollowDevice,
  screensaverCelestialDaytime,
  screensaverCelestialMilkyWay,
  screensaverCelestialPlanets,
  screensaverCelestialDeepSky,
  screensaverCelestialLightPollution,
  screensaverCelestialTwinkle,
  screensaverCelestialLargeMoon,
  screensaverCelestialLines,
  screensaverCelestialConstellationNames,
  screensaverCelestialNames,
  screensaverCelestialCompass,
  screensaverCelestialLabelScale,
  screensaverCelestialControlCoordinates,
  screensaverCelestialControlAzimuth,
  screensaverCelestialControlAltitude,
  screensaverCelestialControlFov,
  screensaverCelestialControlTime,
  screensaverCelestialControlTimelapse,
  screensaverCelestialControlPointAtSky,
  screensaverCelestialControlMoonPhase,
  screensaverCelestialControlScale,
  screensaverCelestialView,
  screensaverCelestialLastGps,
  // One titled panel per mode, in the dropdown's order; only the panel of
  // the selected mode is visible (each setting depends on the mode).
  screensaverDimLevel,
  screenAmbientDisplay,
  screensaverSavedBrightness,
  screensaverBlackHideExtras,
  screensaverClockStyle,
  screensaverClockVertical,
  screensaverClockFont,
  screensaverClockFontWeight,
  screensaverClock24h,
  screensaverClockAmPm,
  screensaverClockSeconds,
  screensaverFlipSeconds,
  screensaverClockDate,
  screensaverClockScale,
  screensaverClockBackground,
  screensaverClockBackgroundRefresh,
  screensaverClockColor,
  screensaverClockBgColor,
  screensaverFlipDigitColor,
  screensaverFlipBgColor,
  screensaverFlipBackdropColor,
  screensaverRollerDigitColor,
  screensaverRollerBgColor,
  screensaverHandNumbers,
  screensaverHandSeconds,
  screensaverHandColor,
  screensaverHandBgColor,
  screensaverClockAlarmTakeover,
  screensaverClockNight,
  screensaverClockNightLux,
  screensaverClockNightColor,
  screensaverClockNightBgColor,
  screensaverClockNightHideBackground,
  screensaverClockNightHideWidgets,
  screensaverClockNightCardColor,
  screensaverClockNightTurnOffMinutes,
  screensaverClockNightTurnOffBlack,
  screensaverMediaId,
  screensaverMediaIsFolder,
  screensaverMediaInterval,
  screensaverMediaVideoLength,
  screensaverMediaShuffle,
  screensaverMediaRecursive,
  screensaverMediaTransition,
  screensaverMediaFill,
  screensaverMediaEdgeTaps,
  screensaverMediaMetadata,
  screensaverMediaMetadataDate,
  screensaverMediaMetadataCamera,
  screensaverMediaMetadataPosition,
  screensaverMediaMetadataTextShadow,
  screensaverMediaMetadataScale,
  screensaverMediaVignetteStrength,
  screensaverLocalFolder,
  screensaverLocalInterval,
  screensaverLocalVideoLength,
  screensaverLocalShuffle,
  screensaverLocalRecursive,
  screensaverLocalTransition,
  screensaverLocalFill,
  screensaverLocalEdgeTaps,
  screensaverLocalMetadata,
  screensaverLocalMetadataDate,
  screensaverLocalMetadataCamera,
  screensaverLocalMetadataPosition,
  screensaverLocalMetadataTextShadow,
  screensaverLocalMetadataScale,
  screensaverLocalVignetteStrength,
  screensaverGalleryItems,
  screensaverGalleryInterval,
  screensaverGalleryVideoLength,
  screensaverGalleryShuffle,
  screensaverGalleryTransition,
  screensaverGalleryFill,
  screensaverGalleryEdgeTaps,
  screensaverUrlImage,
  screensaverUrlInterval,
  screensaverUrlTransition,
  screensaverUrlFill,
  screensaverUrlEdgeTaps,
  screensaverUrlMetadata,
  screensaverUrlMetadataDate,
  screensaverUrlMetadataCamera,
  screensaverUrlMetadataPosition,
  screensaverUrlMetadataTextShadow,
  screensaverUrlMetadataScale,
  screensaverUrlVignetteStrength,
  screensaverImmichUrl,
  screensaverImmichApiKey,
  screensaverImmichValidated,
  screensaverImmichAlbum,
  screensaverImmichSharedAlbums,
  screensaverImmichPhotosOnly,
  screensaverImmichAlbumName,
  screensaverImmichCache,
  screensaverImmichCacheMax,
  screensaverImmichInterval,
  screensaverImmichVideoLength,
  screensaverImmichShuffle,
  screensaverImmichTransition,
  screensaverImmichFill,
  screensaverImmichCropFaces,
  screensaverImmichCropVideos,
  screensaverImmichPairPortrait,
  screensaverImmichPairLandscape,
  screensaverImmichEdgeTaps,
  screensaverImmichDoubleTap,
  screensaverImmichProgressBar,
  screensaverImmichProgressBarPosition,
  screensaverImmichProgressBarColor,
  screensaverImmichProgressBarTransparency,
  screensaverImmichMetadata,
  screensaverImmichMetadataAlbum,
  screensaverImmichMetadataDate,
  screensaverImmichMetadataCamera,
  screensaverImmichMetadataLocation,
  screensaverImmichMetadataDescription,
  screensaverImmichMetadataPosition,
  screensaverImmichMetadataTextShadow,
  screensaverImmichMetadataScale,
  screensaverImmichVignetteStrength,
  screensaverImmichPeople,
  screensaverImmichExcludePeople,
  screensaverImmichTags,
  screensaverImmichExcludeTags,
  screensaverImmichFavoritesOnly,
  screensaverImmichTakenWithin,
  screensaverImmichTakenFrom,
  screensaverImmichTakenTo,
  screensaverWebsiteUrl,
  screensaverWebsiteZoom,
  screensaverWebsiteDoubleTap,
  screensaverCameraViews,
  screensaverCameraViewSeconds,
  screensaverCameraMute,
  screensaverCameraView,
  screensaverCameraViewName,
  screensaverDashboardView,
  screensaverDashboardDoubleTap,
  screensaverDashboardKiosk,
  screensaverDashboardHideHeader,
  screensaverDashboardHideSidebar,
  screensaverNativeDashboard,
  screensaverNativeDashboardDoubleTap,
  screensaverCalendarView,
  // The Widgets group: corner overlays riding over the mode panels above,
  // so it sits between them and the other overlay group, At a Glance.
  screensaverWidgetsEnabled,
  screensaverWidgets,
  screensaverWidgetScale,
  screensaverWidgetFont,
  screensaverWidgetFontWeight,
  screensaverWidgetTextShadow,
  screensaverVignetteStrength,
  // The behavior rows first, then the Appearance group under its own
  // heading at the end of the subpage.
  screensaverGlanceEnabled,
  screensaverGlanceNowPlaying,
  screensaverGlanceHaptics,
  screensaverGlanceTapSound,
  screensaverGlanceTapSoundVolume,
  screensaverGlanceEntities,
  screensaverGlanceScale,
  screensaverGlanceFont,
  screensaverGlanceFontWeight,
  screensaverGlanceHideNames,
  screensaverGlanceBwIcons,
  screensaverGlanceTextOnly,
  screensaverDismissOnMotion,
  screensaverDismissOnMotionScreenOffOnly,
  screensaverPostponeOnMotion,
  motionCamera,
  motionUseEntity,
  motionEntity,
  screensaverDismissOnFace,
  screensaverDismissOnFaceScreenOffOnly,
  screensaverPostponeOnFace,
  screensaverFaceWho,
  screensaverFaceLock,
  screensaverFaceDarkLooks,
  screensaverFaceLight,
  screensaverFaceLightSource,
  screensaverFaceLightBrightness,
  screensaverFaceLightFade,
  faceSensitivity,
  facePreview,
  facePreviewSeconds,
  facePreviewScale,
  facePreviewPosition,
  screensaverDismissOnProximity,
  screensaverDismissOnProximityScreenOffOnly,
  screensaverPostponeOnProximity,
  // The Person Detection page (Meta Portal only) sits under Proximity.
  screensaverDismissOnPerson,
  screensaverDismissOnPersonScreenOffOnly,
  screensaverPostponeOnPerson,
  cameraEnabled,
  cameraDevice,
  cameraRotation,
  cameraScanScreenLight,
  cameraSnapshotResolution,
  cameraDisableDetectionSnapshots,
  cameraSnapshots,
  cameraSnapshotInterval,
  motionSensor,
  motionSensorOffDelay,
  motionFps,
  motionSensitivity,
  motionStartDelay,
  // The Person Sensor page (Meta Portal only) sits under Motion Sensor.
  personSensorEnabled,
  cameraRtspEnabled,
  cameraStreamingProtocol,
  cameraRtspPort,
  cameraOnvifPort,
  cameraRtspResolution,
  cameraRtspAnalysis,
  cameraRtspFps,
  cameraRtspBitrate,
  cameraRtspAudio,
  cameraRtspAuth,
  cameraRtspUsername,
  cameraRtspPassword,
  cameraOnvifEvents,
  cameraOnvifEventsSource,
  cameraOnvifEventsEntity,
  cameraRtspDateTime,
  cameraRtspDateTimeBackground,
  cameraRtspDateTime24h,
  cameraRtspTls,
  cameraFlashlight,
  screensaverScheduleEnabled,
  screensaverSchedule,
  wakeWordEnabled,
  wakeWordBackground,
  wakeWordReturnToBackground,
  wakeWordDiagnostics,
  voiceEnabled,
  voiceMute,
  voiceSeamlessWake,
  voiceFollowupDelayMs,
  voiceFollowupChime,
  voiceTtsOutput,
  voiceTtsOutputMode,
  voiceTtsOutputVolume,
  voiceWakeWordEngine,
  voiceAmazonLocale,
  voiceWakeWords,
  voiceHaPipeline,
  voiceHaPipeline2,
  voiceHaVadSensitivity,
  voiceHaWakeWord,
  voiceHaWakeWord2,
  voicePendingSelects,
  voiceEngine1,
  voiceEngine2,
  voiceRealtimeOpenAiApiKey,
  voiceRealtimeOpenAiModel,
  voiceRealtimeOpenAiVoice,
  voiceRealtimeOpenAiEndpoint,
  voiceRealtimeOpenAiReasoning,
  voiceRealtimeOpenAiSemanticVad,
  voiceRealtimeOpenAiValidated,
  voiceRealtimeXaiApiKey,
  voiceRealtimeXaiModel,
  voiceRealtimeXaiVoice,
  voiceRealtimeXaiEndpoint,
  voiceRealtimeXaiSearch,
  voiceRealtimeXaiXSearch,
  voiceRealtimeXaiValidated,
  voiceRealtimeGeminiApiKey,
  voiceRealtimeGeminiModel,
  voiceRealtimeGeminiVoice,
  voiceRealtimeGeminiEndpoint,
  voiceRealtimeGeminiReasoning,
  voiceRealtimeGeminiSearch,
  voiceRealtimeGeminiProactive,
  voiceRealtimeGeminiValidated,
  voiceRealtimeVercelApiKey,
  voiceRealtimeVercelModel,
  voiceRealtimeVercelVoice,
  voiceRealtimeVercelEndpoint,
  voiceRealtimeVercelReasoning,
  voiceRealtimeVercelValidated,
  voiceRealtimeInstructions,
  voiceRealtimeIdleSeconds,
  voiceRealtimeSpeed,
  voiceRealtimeHistoryHours,
  voiceRealtimeTalkOver,
  voiceRealtimeTalkOverSensitivity,
  voiceRealtimeTools,
  voiceRealtimeMcpUrl,
  voiceRealtimeMcpToken,
  voiceRealtimeCamera,
  groundControlEnabled,
  groundControlAddress,
  voiceMatchEnabled,
  voiceMatchPolicy,
  voiceMatchRejected,
  voiceMatchSpeakerSensor,
  voiceMatchShowSpeaker,
  voiceMatchAllowEnroll,
  voiceMatchEndOnOtherVoice,
  voiceMatchWakeWordAligner,
  voiceMatchIsolation,
  visionMatchEnabled,
  visionMatchFaceDetection,
  visionMatchPresenceSensors,
  visionMatchFaceRecognition,
  visionMatchFaceConfirmsVoice,
  visionMatchShowArrivals,
  visionMatchShowActions,
  visionMatchCardPosition,
  visionMatchHandGestures,
  // Used in other settings stays the last group on the page.
  visionMatchLinkUsersSwitch,
  visionMatchLinkFaceWho,
  visionMatchLinkScreensaverLock,
  visionMatchLinkFaceDarkLooks,
  visionMatchLinkFaceLight,
  visionMatchLinkKioskPin,
  visionMatchLinkLockdownDisable,
  visionMatchLinkLockdownRelock,
  visionMatchLinkCalendarFocus,
  visionMatchLinkTodoFocus,
  groundControlFleetEnabled,
  groundControlFleetSync,
  groundControlFleetBackups,
  groundControlLastBackupAt,
  voiceWakeWordSensitivity,
  voiceWakeWordFineTune,
  voiceNoiseGate,
  voiceStopWord,
  voiceStopWordFineTune,
  voiceWakeArbitration,
  voiceWakeArbitrationWindowMs,
  voiceWakeArbitrationOffsetDb,
  voiceSkin,
  voiceSkin2,
  voiceTheme,
  voiceOverlayMode,
  voiceDockPosition,
  voiceBackgroundOpacity,
  voiceTextScale,
  voiceReactiveBar,
  voiceShowSpeakerName,
  voiceShowSpeakerPicture,
  voiceShowCommand,
  voiceShowAnswer,
  voiceShowTools,
  voiceHideSentimentTags,
  voiceAnswerLinger,
  voiceResultsLinger,
  voiceAnnouncementLinger,
  voiceCompanionMode,
  voiceCompanionOf,
  voiceCompanionInvite,
  voiceCompanionScreens,
  // The Timers page, top to bottom: the untitled card with the switch,
  // the view's scale, the menu link and Show timers as, the timers
  // themselves (placed by the page), then the pages one after another:
  // the one of the choice picked in Show timers as (Full screen view or
  // Pills, none with Audio only), Shared timers and When a timer ends.
  timersEnabled,
  timersViewScale,
  timersMenu,
  timersDisplay,
  timersShowOnStart,
  timersShowBeforeEnd,
  timersPauseScreensaver,
  voiceTimerNameInPill,
  voiceTimerPillScale,
  voiceTimerAlertPill,
  voiceTimerNameOnAlert,
  voiceTimersShare,
  voiceTimersShareWith,
  voiceTimersReceive,
  voiceChimeTimer,
  voiceChimeTimerVolume,
  timersAlarmStream,
  voiceMuteTimers,
  timersSilenceAfter,
  timersDismissAfter,
  voiceTimerSpeak,
  voiceTimerPhrase,
  voiceTimerNamedPhrase,
  timersTtsEngine,
  timersTtsLanguage,
  timersTtsVoice,
  haUrl,
  haToken,
  haMtlsEnabled,
  haMtlsUseForHa,
  haMtlsHosts,
  haAutoLogin,
  haCustomPages,
  haCustomPagesSocket,
  haKioskMode,
  haKioskHideHeader,
  haKioskHideSidebar,
  haKioskMenu,
  haDashboardCarousel,
  haCarouselOverCards,
  haHaptics,
  haHapticsStrength,
  haTapSound,
  haTapSoundVolume,
  haTheme,
  themeMatchApp,
  themeAuto,
  themeDarkAt,
  themeLightAt,
  themeAutoApp,
  haRotationEnabled,
  haRotationDashboards,
  haRotationUrls,
  haRotationSeconds,
  haRotationPauseSeconds,
  haRotationCrossfade,
  haRotationFadeSeconds,
  haReturnHomeEnabled,
  haReturnHomeSeconds,
  haHoldMode,
  haHoldReleaseMinutes,
  haHoldMenu,
  disableSuspend,
  freezeOnScreensaver,
  pauseDashboardCameras,
  wsFilter,
  cameraAllowH265,
  cameraPreferHls,
  cameraSnapshotWhileConnecting,
  cameraSingleAudio,
  cameraPinchZoom,
  cameraAutoDismissSeconds,
  cameraConfig,
  // Music Assistant leads the page it names: the server is what the kiosk
  // browses, asks for lyrics and hands people through the menu, and the
  // Sendspin player below is one of the things it drives.
  sendspinPlayerSource,
  sendspinPlayer,
  sendspinDuckPercent,
  sendspinEsphomeEntities,
  sendspinMaGroupVolume,
  sendspinVolumeKeys,
  sendspinVolumeKeyStep,
  sendspinShowInputs,
  sendspinShowBluetooth,
  sendspinPlayerName,
  sendspinHandoff,
  sendspinEnabled,
  sendspinServer,
  sendspinCodec,
  sendspinSyncOffset,
  sendspinGroupVolume,
  sendspinMasterVolume,
  sendspinRequirePairing,
  // The AirPlay page takes the Sendspin Player page's place when picked.
  airplayEnabled,
  airplayName,
  airplaySenderVolume,
  airplaySyncOffset,
  airplayTakeover,
  sendspinMaUrl,
  sendspinMaToken,
  sendspinMaShortcut,
  sendspinMaOpenFullscreen,
  sendspinMaAutoClose,
  sendspinMaHideClose,
  sendspinMaZoom,
  sendspinSonosGroupVolume,
  librarySource,
  libraryPlaylistOrder,
  libraryNowPlayingButton,
  libraryIdleCloseMinutes,
  libraryMenu,
  libraryTextScale,
  librarySquareArtwork,
  libraryProviderIcons,
  libraryGridDensity,
  libraryListView,
  libraryNavigation,
  librarySourcePicker,
  librarySpeakerPill,
  libraryVolume,
  libraryHiddenSpeakers,
  libraryHidden,
  librarySort,
  libraryAlbumArtists,
  sendspinSonosHosts,
  sendspinShowPlayer,
  sendspinPlayerSize,
  sendspinPausedHideMinutes,
  sendspinDismissKeepsPlaying,
  sendspinPlayerShortcut,
  sendspinFullscreenOnPlay,
  sendspinFullscreenControls,
  sendspinFullscreenVolume,
  sendspinFullscreenTextScale,
  sendspinFullscreenButtonScale,
  sendspinFullscreenLayout,
  sendspinFullscreenDoubleTap,
  sendspinFullscreenCloseButton,
  sendspinFullscreenMotion,
  sendspinFullscreenReturn,
  sendspinFullscreenReturnView,
  sendspinFullscreenShortcut,
  sendspinSpeakerPill,
  sendspinSpeakerPillPlayers,
  sendspinAudioQuality,
  sendspinQueueArt,
  sendspinLyrics,
  sendspinFullscreenQueue,
  sendspinFullscreen,
  sendspinFullscreenSplit,
  sendspinFullscreenPhotoFill,
  sendspinFullscreenOverrideBrightness,
  sendspinFullscreenSplitHideArt,
  sendspinFullscreenSplitHideLyrics,
  sendspinVisualizer,
  sendspinVisualizerStyle,
  sendspinVisualizerColors,
  sendspinVisualizerColor,
  sendspinVisualizerIntensity,
  sendspinVisualizerShowArt,
  sendspinVisualizerButton,
  sendspinVisualizerMicrophone,
  sendspinLyricsEnabled,
  sendspinLyricsSource,
  sendspinLyricsFallback,
  sendspinLyricsHideRadio,
  sendspinLyricsOffset,
  sendspinPlayerPos,
  voiceTimerPosition,
  sendspinClientId,
  sendspinIdentityState,
  sendspinPlayerActive,
  sendspinKeptFor,
  sendspinLocalPlayerName,
  dlnaEnabled,
  dlnaAudioBackground,
  dlnaPort,
  esphomeEnabled,
  esphomeEntities,
  esphomeExcludedEntities,
  btproxyKey,
  btproxyPort,
  esphomeNodeName,
  // The Notifications page sits above the Bluetooth Proxy one.
  notificationsTransparency,
  notificationsBlur,
  voiceWakeSound,
  voiceChimeWake,
  voiceChimeWakeVolume,
  voiceChimeDone,
  voiceChimeDoneVolume,
  voiceChimeError,
  voiceChimeErrorVolume,
  voiceChimeAnnounce,
  voiceChimeAnnounceVolume,
  notificationsChimeFile,
  notificationsVolume,
  notificationsAlarmStream,
  announcementsEnabled,
  announcementsTtsEngine,
  announcementsTtsLanguage,
  announcementsTtsVoice,
  announcementsChime,
  announcementsChimeFile,
  btproxyEnabled,
  btproxyScanDuty,
  btproxyScreenOffScan,
  btproxyDeviceMac,
  btproxyConnections,
  btproxyMinConnectRssi,
  btproxyMacLookup,
  btproxyNearbySort,
  ibeaconEnabled,
  ibeaconUuid,
  ibeaconMajor,
  ibeaconMinor,
  ibeaconInterval,
  ibeaconTxPower,
  ibeaconMeasuredPower,
  // The GPS Sensor page sits under the Bluetooth Proxy and iBeacon ones.
  locationEnabled,
  locationInterval,
  // The Advanced settings page closes the ESPHome page.
  esphomeRealMac,
  esphomeMacOverride,
  deviceName,
  deviceHostname,
  disableImpeller,
  legacyWebView,
  hybridPluginOverlays,
  // The User Interface group: consecutive, or the heading would repeat.
  uiLanguage,
  uiTheme,
  uiScale,
  uiToastsHidden,
  uiDrawerItems,
  // The two pages, service first, close the Device page.
  serviceCpuAwake,
  remoteEnabled,
  remotePort,
  remoteTls,
  remotePassword,
  remoteFleetDiscovery,
  remoteAdminUrl,
  remotePreferVpn,
  batterySaverEnabled,
  batterySaverMenu,
  batterySaverDisableWhenPlugged,
  batterySaverPluggedMinLevel,
  batterySaverMulticastLock,
  batterySaverWifiLock,
  batterySaverCpuLock,
  batterySaverAudioLock,
  batterySaverBluetoothScan,
  batterySaverBluetoothBeacon,
  batterySaverLocation,
  batterySaverWebview,
  batterySaverCamera,
  batterySaverEsphome,
  updateSource,
  updateSourceUrl,
  updateCheckInterval,
  updateCheckOnStart,
  androidUpdatePolicy,
  androidUpdateWindowStart,
  androidUpdateWindowEnd,
  shizukuInstallUpdates,
  // The Kiosk Satellite Analytics page is the last group on the Device
  // page, after Permissions Manager (settings_screen places its entry).
  analyticsBasic,
  analyticsUsage,
  analyticsDiagnostics,
  fleetId,
  fleetLeader,
  fleetAutoUpdate,
  fleetProfiles,
  fleetFollowers,
  fleetInvite,
  fleetLeaderInfo,
  fleetRoster,
  fleetAppliedRevision,
  fleetSyncedKeys,
  fleetSyncedPlugins,
  fleetPluginErrors,
  fleetLastSyncAt,
  intercomEnabled,
  intercomKey,
  intercomMenu,
  intercomAnswerMode,
  intercomAutoAnswerFor,
  intercomAlwaysRingFor,
  intercomAutoAnswerCamera,
  intercomRingSeconds,
  intercomRingSound,
  intercomRingVolume,
  intercomAcceptAnnouncements,
  intercomTalkMode,
  intercomMaxCallMinutes,
  intercomHangupKey,
  intercomHangupKeyRinging,
  intercomHangupVoice,
  intercomCallButtons,
  intercomVideo,
  intercomVideoQuality,
  intercomTls,
  alarmsList,
  alarmsRuntime,
  alarmsMenu,
  alarmsClock24h,
  alarmsVolume,
  alarmsEaseIn,
  alarmsEaseInSeconds,
  alarmsTone,
  alarmsMusic,
  alarmsKeepMusic,
  alarmsSnoozeMinutes,
  alarmsStopWord,
  alarmsSilenceAfterMinutes,
  alarmsSunriseOnNew,
  alarmsSunriseMinutes,
  alarmsSkipMinutes,
  alarmsPhrase,
  alarmsTtsEngine,
  alarmsTtsLanguage,
  alarmsTtsVoice,
  calendarCalendars,
  calendarHidden,
  calendarDefaultView,
  calendarWeekStart,
  calendarClock24h,
  calendarWeatherEntity,
  calendarShowTodo,
  calendarTodoLists,
  calendarTodoOpen,
  calendarWeekPanelOpen,
  calendarAllowEdit,
  calendarAllowDelete,
  calendarFaceFocus,
  calendarIdleCloseMinutes,
  calendarMenu,
  todoLists,
  todoHidden,
  todoSort,
  todoShowCompleted,
  todoLastList,
  todoOpenOn,
  todoAddAgain,
  todoAllowEdit,
  todoAllowDelete,
  todoFaceFocus,
  todoIdleCloseMinutes,
  todoMenu,
  usersDirectory,
  usersGuest,
  usersRoles,
  usersPins,
  usersHaTokens,
  usersMaTokens,
  usersDefaultProfile,
  usersAllowedProfiles,
  usersShowInDrawer,
  usersIdleRevertMinutes,
  usersVisionSwitch,
  usersVisionSwitchPin,
  usersVoiceSwitch,
  usersVoiceSwitchPin,
];
