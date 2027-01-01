import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FramePhase, PlatformDispatcher, Size;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../fleet/fleet_dashboards.dart';
import '../home_assistant/forecast.dart';
import '../kiosk/kiosk_link.dart';
import '../camera/kiosk_cameras.dart';
import 'dashboard_builder.dart';
import 'dashboard_alarms.dart';
import 'dashboard_calendar.dart';
import 'dashboard_todo.dart';
import 'dashboard_users.dart';
import 'dashboard_conditions.dart';
import 'dashboard_editing.dart';
import 'dashboard_energy.dart';
import 'dashboard_history.dart';
import 'dashboard_media.dart';
import 'dashboard_timers.dart';
import 'dashboard_kiosks.dart';
import 'dashboard_model.dart';
import 'dashboard_socket.dart';
import 'entity_store.dart';
import 'plugin_cards.dart';

/// Whether the screensaver's view [view] covers a native dashboard, which
/// then stops drawing and animating until it ends. Dim only lowers the
/// backlight and Home Assistant Dashboard mode shows the page itself, so the
/// dashboard stays visible under both.
bool screensaverHidesDashboard(String? view) =>
    view != null && view != 'dim' && view != 'dashboard';

/// What a touch on a native dashboard gave: a press or a hold that ran
/// something, or a drag crossing a step.
enum TouchFeedback { tap, tick }

/// A room a vacuum can clean: a Home Assistant area, with its icon when
/// it has one.
typedef VacuumRoom = ({String id, String name, String? icon});

/// Native Dashboards: Home Assistant dashboards Kiosk Satellite draws itself,
/// with no WebView. This manager keeps the stored dashboards, the one that is
/// open, the entity states its cards read and the Home Assistant connection
/// that feeds them.
///
/// A dashboard opens over the kiosk with `ks://dashboard/<path>/<view>` or
/// the `openNativeDashboard` command.
class NativeDashboardManager extends Manager implements FleetDashboardHost {
  NativeDashboardManager(
    super.bus,
    super.commands,
    super.log, {
    required String Function() baseUrl,
    required String Function() token,
    required String Function() language,
    Future<Directory> Function()? directory,
    DashboardHaSocket? socket,
    this._idleReturnUnit = const Duration(seconds: 1),
  }) : _directory = directory ?? _defaultDirectory,
       _baseUrl = baseUrl,
       _token = token,
       _language = language {
    this.socket =
        socket ??
        DashboardHaSocket(
          baseUrl: baseUrl,
          token: token,
          log: log,
          language: language,
          onEntities: _onEntities,
          onTranslations: _onWords,
          onPrecisions: _onPrecisions,
          onNames: _onNames,
        );
    dashboards.addListener(_countPluginCards);
  }

  /// Tells plugins where their cards are and what they are set to: the
  /// cards each dashboard holds.
  void _countPluginCards() {
    final placed = <String, List<Map<String, Object?>>>{};
    for (final d in dashboards.value.values) {
      PluginCardPresence.collect(d.raw, placed);
    }
    pluginCardPresence.setCards(placed);
  }

  static Future<Directory> _defaultDirectory() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/dashboards');

  final Future<Directory> Function() _directory;
  final String Function() _baseUrl;
  final String Function() _token;
  final String Function() _language;
  late final DashboardHaSocket socket;

  /// Home Assistant's words as it sent them now. The same words as the
  /// ones kept from the last run change nothing, so no card draws again.
  void _onWords(Map<String, String> fresh) {
    final language = _language();
    if (_wordsLanguage == language && mapEquals(fresh, words.value)) return;
    _wordsLanguage = language;
    words.value = fresh;
    unawaited(_writeWords());
  }

  void _onPrecisions(Map<String, int> fresh) {
    if (mapEquals(fresh, precisions.value)) return;
    precisions.value = fresh;
    unawaited(_writeWords());
  }

  /// Takes the entities' own names as the socket read them from Home
  /// Assistant's entity registry, null for an entity with none.
  @visibleForTesting
  void applyNames(Map<String, String?> names) => _onNames(names);

  void _onNames(Map<String, String?> fresh) {
    final before = entities.names;
    entities.applyNames(fresh);
    if (!mapEquals(before, entities.names)) unawaited(_writeWords());
  }

  /// The language [words] are in.
  String? _wordsLanguage;

  /// Home Assistant's words, display precisions and entity names as last
  /// fetched, kept in `ha_words.json` so the first frame after a restart
  /// is drawn with them. Without them a state reads "on" and a card shows
  /// its entity's `friendly_name` until Home Assistant answers. Every card
  /// is then built again for the words and once more for the precisions.
  Future<void> _readWords() async {
    final file = File('${_dir!.path}/ha_words.json');
    if (!await file.exists()) return;
    final raw = jsonDecode(await file.readAsString());
    if (raw is! Map) return;
    final kept = raw['words'];
    if (raw['language'] == _language() && kept is Map) {
      _wordsLanguage = _language();
      words.value = {
        for (final MapEntry(:key, :value) in kept.entries)
          if (key is String && value is String) key: value,
      };
    }
    final digits = raw['precisions'];
    if (digits is Map) {
      precisions.value = {
        for (final MapEntry(:key, :value) in digits.entries)
          if (key is String && value is int) key: value,
      };
    }
    final named = raw['names'];
    if (named is Map) {
      // Only the entities a stored dashboard still shows: a name kept for
      // a card removed since would otherwise be written for good.
      final shown = _storedEntityIds;
      entities.applyNames({
        for (final MapEntry(:key, :value) in named.entries)
          if (key is String && value is String && shown.contains(key))
            key: value,
      });
    }
    log.debug(
      name,
      'Kept from the last run: ${words.value.length} Home Assistant words, '
      '${precisions.value.length} display precisions and '
      '${entities.names.length} entity names',
    );
  }

  /// One write at a time: the words and the precisions arrive together
  /// and two writes would trip over the same temporary file.
  bool _wordsWriting = false;
  bool _wordsUnwritten = false;

  Future<void> _writeWords() async {
    final dir = _dir;
    if (dir == null) return;
    _wordsUnwritten = true;
    if (_wordsWriting) return;
    _wordsWriting = true;
    try {
      while (_wordsUnwritten) {
        _wordsUnwritten = false;
        final file = File('${dir.path}/ha_words.json');
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(
          jsonEncode({
            'language': _wordsLanguage,
            'words': words.value,
            'precisions': precisions.value,
            'names': entities.names,
          }),
        );
        await temp.rename(file.path);
      }
    } catch (e) {
      log.warn(name, 'Could not save Home Assistant\'s words: $e');
    } finally {
      _wordsWriting = false;
    }
  }

  /// Where a picture [src] is and what to send with it: a full URL as it
  /// is, a path such as `/local/plan.png` or an entity's
  /// `entity_picture` on Home Assistant, with its token. Null when there
  /// is nothing to load.
  ({Uri uri, Map<String, String> headers})? haImage(String? src) {
    final raw = src?.trim() ?? '';
    if (raw.isEmpty) return null;
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return (uri: Uri.parse(raw), headers: const {});
    }
    final base = _baseUrl().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) return null;
    final token = _token();
    return (
      uri: Uri.parse('$base${raw.startsWith('/') ? '' : '/'}$raw'),
      headers: {if (token.isNotEmpty) 'Authorization': 'Bearer $token'},
    );
  }

  @override
  String get name => 'dashboards';

  /// Settings > Native Dashboards' UI scale and Text scale, as fractions:
  /// everything on the dashboards, and their text alone. Set by the
  /// container.
  final uiScale = ValueNotifier<double>(1);
  final textScale = ValueNotifier<double>(1);

  /// The UI scale and the Text scale [view] is drawn at: its own
  /// ([DashboardView.uiScale] and [DashboardView.textScale]), else the
  /// one of Settings.
  double uiScaleOf(DashboardView? view) => view?.uiScale ?? uiScale.value;
  double textScaleOf(DashboardView? view) => view?.textScale ?? textScale.value;

  /// The view of [dashboard] that [path] holds, from the working copy
  /// while that dashboard is in edit mode, so a scale changed there shows
  /// at once. Null with no dashboard.
  DashboardView? shownView(
    NativeDashboard? dashboard,
    ValueListenable<String?>? path,
  ) {
    if (dashboard == null) return null;
    final edited = editor.value?.dashboard;
    final d = edited != null && edited.id == dashboard.id ? edited : dashboard;
    return d.view(path?.value);
  }

  /// The view on screen: the Native Dashboard screensaver's while it is
  /// up, else the one of the dashboard opened over the kiosk, else the
  /// start dashboard's. A popup, a more info dialog and a question take
  /// its scales. While a popup of another dashboard is open
  /// ([openPopupLink]), the view that holds that popup.
  DashboardView? get viewOnScreen {
    if (screensaver.value case final d?) {
      return shownView(d, screensaverViewPath);
    }
    final on = _onScreen;
    if (_popupHost case final host?
        when host.dashboard.id != on?.dashboard.id) {
      return host.view;
    }
    return on == null ? null : shownView(on.dashboard, on.path);
  }

  /// The dashboard on screen: the Native Dashboard screensaver's while it
  /// is up, else the one an open popup was named with ([openPopupLink]),
  /// else the one opened over the kiosk, else the start dashboard.
  NativeDashboard? get dashboardOnScreen => screensaver.value ?? popupDashboard;

  /// Moves when the scales of a view on screen may have: one of the two
  /// settings, the dashboard or the view on screen, or an edit.
  late final Listenable scaleChanges = Listenable.merge([
    uiScale,
    textScale,
    current,
    viewPath,
    home,
    homeViewPath,
    editor,
    screensaver,
    screensaverViewPath,
    popup,
    _edits,
  ]);

  /// Moved by every change of the dashboard in edit mode.
  final _edits = _Moves();

  /// The kiosk's screen in logical pixels, which a dashboard made here
  /// records as `created_size` for the editor to open at. Set by the
  /// kiosk screen.
  Size? screenSize;

  /// The path of the dashboard Compass holds as its view in hand, or null
  /// when the view in hand is not a native dashboard. That dashboard drops
  /// its close button, as a swipe leaves it. Another one opened over it,
  /// from the remote admin or a link, keeps its close button.
  final compassPath = ValueNotifier<String?>(null);

  /// The explicit view path Compass configured for the native dashboard slot
  /// in hand, or null when the slot opens on the dashboard's start view.
  final compassViewPath = ValueNotifier<String?>(null);

  /// Paths of the native dashboards the active Compass layout holds, with
  /// the center dashboard first when the center is one. Empty in Classic.
  final compassKeptPaths = ValueNotifier<List<String>>(const []);

  /// Every stored dashboard, by id.
  final dashboards = ValueNotifier<Map<String, NativeDashboard>>(const {});

  /// The dashboard on screen, or null when none is open.
  final current = ValueNotifier<NativeDashboard?>(null);

  /// The path of the view on screen.
  final viewPath = ValueNotifier<String?>(null);

  /// The start dashboard: a native dashboard the start URL links to, drawn
  /// in the page's place so no WebView is made for it. Null when the start
  /// URL is a web page or names no stored dashboard.
  final home = ValueNotifier<NativeDashboard?>(null);

  /// The path of the start dashboard's view on screen.
  final homeViewPath = ValueNotifier<String?>(null);

  /// The start URL as last set, a `ks://dashboard` link or anything else.
  String _homeLink = '';

  /// Whether the start URL is a `ks://dashboard` link, found or not.
  bool get homeLinked =>
      kioskLinkAction(_homeLink)?['type'] == 'native_dashboard';

  /// Whether the start dashboard is drawn in the page's place, under
  /// everything. Only in Classic with no dashboard page in use: Compass
  /// opens it as a native dashboard view, like any other, and a page in
  /// use (view rotation, the Home Assistant Dashboard screensaver or
  /// Voice Satellite in the dashboard) takes that place. Set by the app.
  bool Function() homeInPlace = () => true;

  /// Whether the dashboard page, the WebView with Home Assistant's
  /// dashboard, is in use. Set by the app.
  bool Function() pageInUse = () => false;

  /// Tells the remote admin the Home Assistant status moved, as when the
  /// dashboard page comes or goes.
  void statusMoved() => _statusMoved();

  /// Whether the start URL names a dashboard that is not stored, where
  /// the start dashboard would be drawn.
  bool get homeMissing => homeLinked && homeInPlace() && home.value == null;

  /// Reads [homeInPlace] again, after what it depends on changed.
  void placeHome() => _resolveHome();

  /// Moves the start URL off a native dashboard that is gone. Set by the
  /// app, which puts it on Home Assistant's default dashboard.
  Future<void> Function() onHomeGone = () async {};

  /// The start URL links to a dashboard that is not stored, as after it
  /// was deleted: the start URL moves to Home Assistant's default
  /// dashboard, which the kiosk then shows in place of a blank screen.
  Future<void> _dropMissingHome() async {
    final link = kioskLinkAction(_homeLink);
    if (link?['type'] != 'native_dashboard') return;
    final path = '${link!['path']}';
    if (byPath(path) != null) return;
    log.info(name, 'the start dashboard $path is gone: back to Home Assistant');
    await onHomeGone();
  }

  /// Takes the dashboards that are not stored out of what still holds
  /// them. Set by the app, which drops them from the Compass layout.
  Future<void> Function() onDashboardsGone = () async {};

  /// What links to a dashboard that is not stored lets go of it: the start
  /// URL first, as the Compass layout puts the start dashboard in the
  /// center a dashboard left.
  Future<void> _dropMissing() async {
    await _dropMissingHome();
    await onDashboardsGone();
  }

  final entities = EntityStore();

  /// Home Assistant's words in the app's language: its `entity_component`
  /// state and attribute names and its `services` names.
  final words = ValueNotifier<Map<String, String>>(const {});

  /// Each entity's display precision from Home Assistant, the number of
  /// decimals its state shows with.
  final precisions = ValueNotifier<Map<String, int>>(const {});

  /// The skin native dashboards wear, from Settings > Native Dashboards >
  /// User Interface > Skin. Set by the container. A dashboard with a skin
  /// of its own wears that one ([skinOf]).
  final themeId = ValueNotifier<String>('default');

  /// The skin [dashboard] is drawn in: its own ([NativeDashboard.skin]),
  /// else the one of Settings. From the working copy while that dashboard
  /// is in edit mode, so a skin picked there shows at once.
  String skinOf(NativeDashboard? dashboard) {
    if (dashboard == null) return themeId.value;
    final edited = editor.value?.dashboard;
    final d = edited != null && edited.id == dashboard.id ? edited : dashboard;
    return d.skin ?? themeId.value;
  }

  /// The skin of the dashboard on screen ([dashboardOnScreen]). A popup, a
  /// more info dialog and a question are drawn in it.
  String get skinOnScreen => skinOf(dashboardOnScreen);

  /// A Home Assistant camera's HLS playlist URL, signed by Home Assistant,
  /// and its still picture's request with the token it carries. Set by the
  /// container, for the Camera card.
  Future<String?> Function(String entityId)? cameraStream;
  ({Uri uri, String token})? Function(String entityId)? cameraSnapshot;

  /// The kiosk's own cameras, which a Camera card plays natively. Set by
  /// the container.
  KioskCameras? cameras;

  /// Opens the camera view with one camera alone, a kiosk camera by its id
  /// or a Home Assistant camera entity, for a Camera card's full screen
  /// button. Set by the container.
  Future<CommandResult> Function({
    String? cameraId,
    String? entityId,
    String? name,
  })?
  showCamera;

  /// The Ground Control people at the kiosk now, by id, for visibility
  /// conditions. Set by the container from Face Recognition's arrivals.
  final peopleAtKiosk = ValueNotifier<Set<String>>(const {});

  /// What the kiosk is doing, of [kioskStateKinds] but Home Assistant's
  /// reach, which the dashboard's own socket tells. Set by the container.
  final kioskStates = ValueNotifier<Set<String>>(const {});

  /// This kiosk's fleet id, for `this_kiosk` and the entities picked per
  /// kiosk. Set by the container.
  String get kioskId => _kioskId;
  set kioskId(String id) {
    if (id == _kioskId) return;
    _kioskId = id;
    dashboardKioskId = id;
    _readForKiosk();
  }

  String _kioskId = '';

  /// The kiosk a dashboard in edit mode is drawn for: the one Preview as
  /// is set to, else this one.
  String get shownKiosk =>
      (editor.value == null ? null : preview.value?.kiosk) ?? kioskId;

  /// Reads the dashboards again once the kiosk's fleet id changed, so
  /// their cards show the entities picked for it.
  void _readForKiosk() {
    if (dashboards.value.isEmpty) return;
    dashboards.value = Map.unmodifiable({
      for (final MapEntry(key: id, value: d) in dashboards.value.entries)
        id: NativeDashboard.fromJson(d.toJson()),
    });
    _resolveHome();
    if (current.value case final d?) current.value = dashboards.value[d.id];
    if (screensaver.value case final d?) {
      screensaver.value = dashboards.value[d.id];
    }
  }

  /// The people Ground Control knows and the kiosks of the fleet, this one
  /// included, for the editor's visibility conditions. Set by the
  /// container.
  List<({String id, String name})> Function() people = () => const [];
  List<({String id, String name})> Function() userList = () => const [];
  List<({String id, String name})> Function() roleList = () => const [];
  List<({String id, String name})> Function() kiosks = () => const [];

  /// Where each kiosk of the fleet answers, this one included, to find its
  /// device in Home Assistant ([ownEntities]). Set by the container.
  List<({String id, String name, List<String> addresses, int port})> Function()
  kioskHosts = () => const [];

  /// Bumped each minute while a dashboard reads the clock, for `time`.
  final _minute = ValueNotifier<int>(0);
  Timer? _minuteTimer;

  /// While editing, what Preview as puts in place of the kiosk's own
  /// inputs. Cleared when editing ends.
  final preview = ValueNotifier<VisibilityPreview?>(null);

  /// What the conditions of a dashboard drawn [width] wide read now, or
  /// in edit mode what Preview as asks for.
  VisibilityInputs visibilityInputs(double width) {
    final own = _ownInputs(width);
    final p = preview.value;
    return editor.value != null && p != null ? p.apply(own) : own;
  }

  VisibilityInputs _ownInputs(double width) => VisibilityInputs(
    state: (id) => entities[id],
    width: width,
    now: DateTime.now(),
    peopleAtKiosk: peopleAtKiosk.value,
    activeUserId: users?.activeUser.id ?? 'guest',
    activeRoleId: users?.activeRole.id ?? 'guest',
    kioskId: kioskId,
    kioskStates: {
      ...kioskStates.value,
      if (!socket.connected.value) 'ha_unreachable',
    },
  );

  /// What changes the visibility of [dashboard]'s parts on [view]: the
  /// entities its conditions read and the kiosk inputs they use, nothing
  /// when it has no conditions.
  Listenable visibilityChanges(NativeDashboard dashboard, DashboardView view) {
    return conditionChanges([
      for (final v in dashboard.views) v.raw['visibility'],
      ...view.visibilityLists,
      ...dashboard.dockVisibilityLists,
    ]);
  }

  /// What changes whether the visibility condition [lists] are met: the
  /// entities they read and the kiosk inputs they use, nothing when they
  /// have no conditions. [subject] is the entity a condition that names
  /// none is about.
  Listenable conditionChanges(Iterable<Object?> conditions, {String? subject}) {
    final lists = conditions.toList();
    final types = {for (final l in lists) ...conditionTypes(l)};
    if (types.isEmpty) return _never;
    final ids = {
      for (final l in lists) ...conditionEntities(l, subject: subject),
    };
    if (types.contains('time')) {
      _minuteTimer ??= Timer.periodic(
        const Duration(seconds: 30),
        (_) => _minute.value = DateTime.now().minute,
      );
    }
    return Listenable.merge([
      preview,
      for (final id in ids) entities.watch(id),
      if (types.contains('person_at_kiosk')) peopleAtKiosk,
      if ((types.contains('active_user') || types.contains('active_role')) &&
          users != null)
        users!.changes,
      if (types.contains('kiosk_state')) ...[kioskStates, socket.connected],
      if (types.contains('time')) _minute,
    ]);
  }

  /// What changes the colors [card]'s color rules give. Where they color
  /// the card's rows, each row follows its own entity.
  Listenable colorRuleChanges(DashboardCard card) => conditionChanges([
    for (final rule in card.colorRules) rule['conditions'],
  ], subject: card.rulesColorRows ? null : card.entity);

  static final _never = ValueNotifier<int>(0);

  /// What lies behind the cards when the person overrides the theme's own
  /// background: `color` with "r,g,b", or `image` with a path or URL. Null
  /// keeps the theme's. Set by the container.
  final background = ValueNotifier<({String kind, String value})?>(null);

  /// Counts up each time an Image URL background is to be fetched again,
  /// on its Refresh image interval or when its address is written. Set by
  /// the container.
  final backgroundFetch = ValueNotifier<int>(0);

  Timer? _backgroundTimer;
  int _backgroundMinutes = 0;

  /// Whether [backgroundFetch] has already stepped once since a dashboard was
  /// last seen. One unseen step preloads the next picture behind a covering
  /// screensaver and further ticks wait until someone sees it.
  bool _backgroundUnseen = false;
  bool Function() _backgroundSeen = () => false;

  /// Fetches an Image URL background again every [minutes], 0 for never.
  /// While hidden, at most one fetch runs so the next picture is already
  /// decoded behind a screensaver when the screen wakes without polling
  /// while nobody looks.
  void refreshBackgroundEvery(int minutes, {required bool Function() seen}) {
    _backgroundTimer?.cancel();
    _backgroundTimer = null;
    _backgroundMinutes = minutes;
    _backgroundUnseen = false;
    _backgroundSeen = seen;
    _startBackgroundTimer();
  }

  void _startBackgroundTimer() {
    _backgroundTimer?.cancel();
    _backgroundTimer = null;
    if (_backgroundMinutes <= 0) return;
    _backgroundTimer = Timer.periodic(
      Duration(minutes: _backgroundMinutes),
      (_) => _refreshBackground(),
    );
  }

  /// Something may now show the background, such as a screensaver ending over
  /// a dashboard. Starts the interval fresh once a preloaded picture comes on
  /// screen so it does not swap right after wake.
  void backgroundShown() {
    if (!_backgroundUnseen || !_backgroundSeen()) return;
    _backgroundUnseen = false;
    _startBackgroundTimer();
  }

  void _refreshBackground() {
    if (_backgroundSeen()) {
      _backgroundUnseen = false;
      backgroundFetch.value++;
      return;
    }
    if (_backgroundUnseen) return;
    _backgroundUnseen = true;
    backgroundFetch.value++;
  }

  /// The working copy of the dashboard on screen while it is in edit mode,
  /// or null when none is being edited.
  final editor = ValueNotifier<DashboardEditor?>(null);

  /// Opens the dashboard at [path] in edit mode, on [view] or its first.
  /// The start dashboard goes into edit mode where it is, so it is never
  /// drawn twice.
  bool edit(String path, {String? view}) {
    final d = byPath(path);
    if (d == null) return false;
    closeMoreInfo();
    editor.value?.removeListener(_follow);
    _editBase = dashboardRev(d);
    editor.value = DashboardEditor(d.toJson())..addListener(_follow);
    onActivity?.call('native_dashboard_edits_kiosk');
    open(path, view: view);
    return true;
  }

  /// Whether the dashboard in edit mode is the start dashboard, edited
  /// where it is rather than over the kiosk.
  bool get editingHome => editor.value != null && current.value == null;

  /// Leaves edit mode, saving the working copy when it changed. The
  /// dashboard stays open. When the save fails, as when the fleet leader
  /// cannot be reached, edit mode stays with the edits and the error is
  /// thrown for the editor to show.
  Future<void> finishEditing() async {
    final e = editor.value;
    if (e == null) return;
    // The preview goes at once, saved or not.
    preview.value = null;
    if (e.changed) {
      // Changed elsewhere meanwhile, on the remote admin or another kiosk
      // of the fleet: saving would undo that.
      final held = dashboards.value[e.dashboard.id];
      if (held != null && dashboardRev(held) != _editBase) {
        throw const DashboardFleetException(
          'changed',
          'the dashboard changed elsewhere while it was edited',
        );
      }
      final saved = await put(e.doc, base: _editBase);
      if (current.value?.id == saved.id) current.value = saved;
      if (home.value?.id == saved.id) home.value = saved;
    }
    _leaveEditing(e);
  }

  /// Leaves edit mode without saving.
  void discardEditing() {
    final e = editor.value;
    if (e != null) _leaveEditing(e);
  }

  /// The revision the dashboard in edit mode was opened at.
  String? _editBase;

  void _leaveEditing(DashboardEditor e) {
    e.removeListener(_follow);
    if (editor.value == e) editor.value = null;
    preview.value = null;
    _follow();
  }

  /// The entity whose more info dialog is up, or null.
  final moreInfo = ValueNotifier<String?>(null);

  /// Whether the more info dialog shows the entity's history in place of
  /// its controls.
  final moreInfoHistory = ValueNotifier<bool>(false);

  /// The native dashboard the Native Dashboard screensaver shows and the
  /// path of its view, set by the screensaver while it is up. Its states
  /// stay live meanwhile.
  final screensaver = ValueNotifier<NativeDashboard?>(null);
  final screensaverViewPath = ValueNotifier<String?>(null);

  /// The popup open over the dashboard, or null: a Popup card's cards in a
  /// sheet, opened by a `navigate` action to `#` and its name.
  final popup = ValueNotifier<DashboardCard?>(null);

  /// The Popup card [hash] names on the dashboard on screen, the start
  /// one when none is opened: on the view on screen first, then on the
  /// others. Null when there is none.
  DashboardCard? findPopup(String hash) {
    final want = hash.startsWith('#') ? hash.substring(1) : hash;
    if (want.isEmpty) return null;
    // A card of a popup named with its dashboard goes to that dashboard's.
    final host = _popupHost;
    final d = host?.dashboard ?? _onScreen?.dashboard;
    if (d == null) return null;
    final on = _onScreen;
    final shown = on != null && on.dashboard.id == d.id
        ? d.view(on.path.value)
        : host!.view;
    return _popupIn(d, want, shown)?.card;
  }

  /// The Popup card [want] names on [d] and the view that holds it:
  /// [first] is looked at before the others.
  static ({DashboardCard card, DashboardView view})? _popupIn(
    NativeDashboard d,
    String want, [
    DashboardView? first,
  ]) {
    for (final v in [?first, ...d.views.where((v) => v != first)]) {
      for (final section in [?v.header, ...v.sections, ?v.footer]) {
        for (final c in section.cards) {
          if (c.isPopup && c.popupHash == want) return (card: c, view: v);
        }
      }
    }
    return null;
  }

  /// Opens the popup [hash] names. False when the dashboard has none, or
  /// while it is being edited.
  bool openPopup(String hash) {
    if (editor.value != null) return false;
    final p = findPopup(hash);
    if (p == null) return false;
    popup.value = p;
    onActivity?.call('native_dashboard_popup');
    return true;
  }

  /// The dashboard and the view the open popup was named with, for one
  /// that [openPopupLink] opened. Null for a popup of the dashboard on
  /// screen.
  ({NativeDashboard dashboard, DashboardView view})? _popupHost;

  /// Whether the open popup belongs to the view under it and closes with
  /// it: one a tap opened, from whichever dashboard. One that Home
  /// Assistant or the remote API opened belongs to none.
  bool _popupOfView = true;

  /// The dashboard the open popup takes its skin, its look and its links
  /// from: the one it was named with, else the one on screen.
  NativeDashboard? get popupDashboard =>
      _popupHost?.dashboard ?? _onScreen?.dashboard;

  /// The view path the open popup's cards see.
  ValueListenable<String?> get popupViewPath {
    final host = _popupHost;
    final on = _onScreen;
    if (host != null && host.dashboard.id != on?.dashboard.id) {
      return ValueNotifier(host.view.path);
    }
    return on?.path ?? homeViewPath;
  }

  /// Moves each time [openPopupLink] asks for a popup, so one that is
  /// already open starts its auto close over.
  final popupAsked = ValueNotifier<int>(0);

  /// Opens the popup [link] names, a dashboard's path and the popup's own
  /// link such as `home#entrance`, over whatever is on screen: the
  /// dashboard on screen stays as it is, and so does the popup when the
  /// view under it changes, unless a tap on that view opened it
  /// ([tapped]). Answers why it did not open, or null.
  String? openPopupLink(String link, {bool tapped = false}) {
    final cut = link.indexOf('#');
    final path = cut < 0 ? '' : link.substring(0, cut).trim().toLowerCase();
    final want = cut < 0 ? '' : link.substring(cut + 1).trim();
    if (path.isEmpty || want.isEmpty) {
      return 'popup must be a dashboard and a popup, such as home#entrance';
    }
    if (editor.value case final e?) {
      return 'kiosk_editing: ${e.dashboard.title}';
    }
    final d = byPath(path);
    if (d == null) return 'no dashboard $path';
    final on = _onScreen;
    final found = _popupIn(
      d,
      want,
      on != null && on.dashboard.id == d.id ? d.view(on.path.value) : null,
    );
    if (found == null) return 'no popup #$want on $path';
    // A dialog would cover it, unless it was opened from this very popup.
    if (popup.value?.id != found.card.id || popupDashboard?.id != d.id) {
      closeMoreInfo();
      answerConfirmation(false);
    }
    _popupHost = (dashboard: d, view: found.view);
    _popupOfView = tapped;
    popup.value = found.card;
    popupAsked.value++;
    onActivity?.call('native_dashboard_popup');
    return null;
  }

  void closePopup() => popup.value = null;

  /// Closes the popup that belongs to the view on screen, as that view
  /// goes. One that belongs to none stays.
  void _closeViewPopup() {
    if (_popupOfView) closePopup();
  }

  /// The kiosk's own pages, which show under a popup: one opened from a
  /// popup that belongs to no view would stay hidden behind it.
  static const _pagesUnderPopup = {
    'alarm_next',
    'alarms',
    'app_launcher',
    'calendar',
    'intercom_open',
    'music_library',
    'native_dashboard',
    'navigate',
    'plugin_view',
    'timers',
    'todo',
  };

  /// Opens the popup the plugin of the card with settings [config] brings
  /// for it: its popup template in a sheet, drawn with the card's own
  /// settings and as tall as what it draws. False when the card's plugin
  /// brings none, while a dashboard is being edited and for the card drawn
  /// in that popup, which has none of its own. The popup's template reads
  /// the values of [let] by name.
  bool openCardPopup(Map<String, Object?> config, {Map? let}) {
    if (editor.value != null) return false;
    final type = '${config['type'] ?? ''}';
    final own = dashboardPluginCards[type]?.popup;
    if (own == null || config[pluginPopupKey] == true) return false;
    // What belongs to the card's place on its view stays there.
    final inner = {...config}
      ..remove('id')
      ..remove('visibility')
      ..remove('tap_action')
      ..remove('hold_action')
      ..remove('double_tap_action');
    popup.value = DashboardCard.fromJson({
      'type': 'popup',
      'name': own.name,
      'icon': ?own.icon,
      'cards': [
        {
          ...inner,
          pluginPopupKey: true,
          if (let != null && let.isNotEmpty)
            pluginPopupLetKey: let.cast<String, Object?>(),
          'grid_options': {'columns': 12, 'rows': 'auto'},
        },
      ],
    }, 'popup:$type');
    onActivity?.call('native_dashboard_popup');
    return true;
  }

  /// The question an action asks before it runs, or null: what
  /// [NativeConfirmLayer] shows over the dashboard, its popup and its more
  /// info dialog.
  final confirmation = ValueNotifier<ActionConfirmation?>(null);
  Timer? _confirmationTimer;

  /// How long a question waits for its answer. One left on the wall goes
  /// away, so nobody who walks up later answers it.
  static const confirmationTimeout = Duration(seconds: 60);

  /// Whether [action] asks before it runs: its `confirmation`, Home
  /// Assistant's own key, is `true` or `{text: …}` for a question of its
  /// own.
  static bool _asks(Map<String, Object?> action) {
    final ask = action['confirmation'];
    return ask != null && ask != false;
  }

  /// What the person answers to [action]'s `confirmation`. A question
  /// still up when another is asked counts as refused. False in edit
  /// mode, where no dialog shows.
  Future<bool> _confirmed(Map<String, Object?> action) {
    final ask = action['confirmation'];
    if (editor.value != null) return Future.value(false);
    answerConfirmation(false);
    final text = ask is Map ? '${ask['text'] ?? ''}'.trim() : '';
    final question = ActionConfirmation._(text.isEmpty ? null : text);
    confirmation.value = question;
    _confirmationTimer = Timer(
      confirmationTimeout,
      () => answerConfirmation(false, question),
    );
    return question._answer.future;
  }

  /// Asks [text] in the dialog a `confirmation` shows, for a built-in card
  /// that asks before it acts. True on Confirm. False in edit mode, where
  /// no dialog shows.
  Future<bool> ask(String text) => _confirmed({
    'confirmation': {'text': text},
  });

  /// Asks for the code an alarm or a lock wants before it arms, disarms,
  /// locks or unlocks, in the dialog a `confirmation` shows: a keypad for
  /// a code of [digits], else a text field. [title] names what the code
  /// is for. The code typed, or null when the dialog was left. A question
  /// still up counts as refused. Null in edit mode, where no dialog shows.
  Future<String?> askCode({String? title, bool digits = true}) async {
    if (editor.value != null) return null;
    answerConfirmation(false);
    final question = ActionConfirmation._(
      title,
      code: digits ? 'number' : 'text',
    );
    confirmation.value = question;
    _confirmationTimer = Timer(
      confirmationTimeout,
      () => answerConfirmation(false, question),
    );
    return await question._answer.future ? question._code ?? '' : null;
  }

  /// Asks for what an action's `input` describes before the action runs,
  /// in the dialog a `confirmation` shows: a text field, a calendar, a
  /// time or both. [input] is the action's `input` with its expressions
  /// worked out. The answer holds the text typed or the date or time
  /// picked, which is null for a date that was cleared. Null when the
  /// dialog was left, for an `input` of no known `type` and in edit mode,
  /// where no dialog shows. A question still up counts as refused.
  Future<InputAnswer?> askInput(Map<String, Object?> input) async {
    final spec = ActionInput.of(input);
    return spec == null ? null : _askFor(spec, '${input['title'] ?? ''}');
  }

  /// Asks for what [spec] describes under [heading]. The rest is as in
  /// [askInput].
  Future<InputAnswer?> _askFor(ActionInput spec, String heading) async {
    if (editor.value != null) return null;
    answerConfirmation(false);
    final title = heading.trim();
    final question = ActionConfirmation._(
      title.isEmpty ? null : title,
      input: spec,
    );
    confirmation.value = question;
    _confirmationTimer = Timer(
      confirmationTimeout,
      () => answerConfirmation(false, question),
    );
    return await question._answer.future ? InputAnswer(question._code) : null;
  }

  /// Asks for a new value of the text or the number [entityId] and sets it
  /// in Home Assistant, false when the dialog was left or the call did not
  /// reach it. [title] names the entity, null for its own name. More info
  /// opens in its place for an entity that takes no value now, such as one
  /// that is unavailable.
  Future<bool> editValue(String entityId, {String? title}) async {
    final s = entities[entityId];
    final spec = s == null ? null : ActionInput.forEntity(s);
    if (s == null || spec == null) {
      showMoreInfo(entityId);
      return true;
    }
    final short =
        (_popupHost?.dashboard ?? _onScreen?.dashboard)?.shortNames ?? false;
    final answer = await _askFor(
      spec,
      title ?? (short ? s.shortName : s.friendlyName),
    );
    final value = answer?.value;
    if (value == null) return false;
    final ok = await socket.callService(
      s.domain,
      'set_value',
      data: {'value': spec.number == null ? value : num.parse(value)},
      target: {'entity_id': entityId},
    );
    _reached(ok);
    return ok;
  }

  /// Someone is typing into [question] or picking in it: its minute starts
  /// again and the kiosk counts it as a touch, since keys typed on the
  /// keyboard are no touches of the screen and the screensaver would
  /// otherwise start over a text half typed.
  void confirmationTouched(ActionConfirmation question) {
    if (confirmation.value != question) return;
    _confirmationTimer?.cancel();
    _confirmationTimer = Timer(
      confirmationTimeout,
      () => answerConfirmation(false, question),
    );
    bus.publish(const ActivityDetected(source: 'touch'));
  }

  /// Answers the question on screen, or [question] alone when given, and
  /// takes it down. The action runs when [yes]. [code] is what was typed
  /// into a question that asks for a code, or typed or picked in one that
  /// asks for an `input`.
  void answerConfirmation(
    bool yes, [
    ActionConfirmation? question,
    String? code,
  ]) {
    final asked = confirmation.value;
    if (asked == null || (question != null && question != asked)) return;
    _confirmationTimer?.cancel();
    _confirmationTimer = null;
    confirmation.value = null;
    asked._code = code;
    asked._answer.complete(yes);
  }

  /// Area names by id, and each entity's area, as Home Assistant's
  /// registries gave them this session.
  Map<String, String>? _areas;
  Map<String, String?>? _deviceAreas;
  final _entityAreas = <String, String?>{};

  /// Runs a `ks://` link's action the way a dashboard link does: set by
  /// the container to GesturesManager.runGestureAction.
  Future<CommandResult> Function(Map<String, Object?> action)? runKioskAction;

  /// Whether the active user's role may open the native dashboard at a
  /// path from a card. Set by the container; null allows them all.
  bool Function(String path)? allowsDashboard;

  /// Whether a card may take the active user to the dashboard at [path].
  /// The dashboard on screen is always allowed. A refusal is said on
  /// screen.
  bool _mayOpen(String path) {
    if (path == _onScreen?.dashboard.path ||
        (allowsDashboard?.call(path) ?? true)) {
      return true;
    }
    _linkFailed(path, 'Not allowed for the active role');
    return false;
  }

  /// Says on screen why a card's link to [target], a dashboard or a popup
  /// of one, did not open.
  void _linkFailed(String target, String error) {
    log.warn(name, 'Link to $target did not open: $error');
    bus.publish(
      GestureActionCompleted(
        action: {'type': 'native_dashboard', 'path': target},
        ok: false,
        error: error,
      ),
    );
  }

  /// The kiosk's player, for the Mini media player card. Set by the
  /// container.
  DashboardMedia? media;

  /// The kiosk's timers, for the Timers card. Set by the container.
  DashboardTimers? timers;

  /// The kiosk's alarms, for the Time Alarm card. Set by the container.
  DashboardAlarms? alarms;

  /// The kiosk's calendars, for the Calendar card. Set by the container.
  DashboardCalendar? calendar;

  /// Home Assistant's to-do lists, for the To-do card. Set by the
  /// container.
  DashboardTodo? todo;

  /// The kiosk's users and active profile, for the Profile switcher card.
  DashboardUsers? users;

  /// Plays the feedback for a touch with the theme's [sound]: set by the
  /// container to follow Settings > Native Dashboards.
  void Function(TouchFeedback kind, String sound)? onFeedback;

  void feedback(TouchFeedback kind, {String sound = 'tock'}) =>
      onFeedback?.call(kind, sound);

  /// When the open command ran, for the first-frame and first-state timings.
  Stopwatch? openedAt;
  bool _firstStateLogged = false;

  Directory? _dir;
  Map<String, Object?> _stateCache = {};
  Timer? _cacheWrite;

  @override
  Future<void> init() async {
    _registerCommands();
    try {
      _dir = await _directory();
      await _dir!.create(recursive: true);
      await _load();
      await _loadFleet();
      await _dropRetiredFields();
      // Before the start dashboard resolves: the states kept from the last
      // run help pick the view it opens on.
      try {
        final cache = File('${_dir!.path}/state_cache.json');
        if (await cache.exists()) {
          final raw = jsonDecode(await cache.readAsString());
          if (raw is Map) _stateCache = raw.cast<String, Object?>();
        }
      } catch (e) {
        log.warn(name, 'Could not read the kept states: $e');
      }
      _resolveHome();
      // For a reader that listed them before they were read.
      bus.publish(const NativeDashboardsChanged());
      // A fleet that shares dashboards may still bring it.
      if (_fleetToken == null) await _dropMissing();
    } catch (e) {
      log.warn(name, 'Could not read the stored dashboards: $e');
    }
    try {
      await _readWords();
    } catch (e) {
      log.warn(name, 'Could not read Home Assistant\'s kept words: $e');
    }
    // A remote editor open on a dashboard follows changes made elsewhere.
    _changes.addListener(() {
      bus.publish(
        RemoteStatusChanged('dashboards', {
          'revs': {
            for (final d in dashboards.value.values) d.id: dashboardRev(d),
          },
        }),
      );
      bus.publish(const NativeDashboardsChanged());
    });
    // The Dashboard view select follows the native view on screen.
    for (final n in [current, viewPath, home, homeViewPath]) {
      n.addListener(_tellShown);
    }
    current.addListener(_follow);
    viewPath.addListener(_follow);
    home.addListener(_follow);
    screensaver.addListener(_follow);
    screensaverViewPath.addListener(_follow);
    // The Overview's Home Assistant chip says how the start dashboard
    // connects when it is a native one.
    home.addListener(_statusMoved);
    current.addListener(_statusMoved);
    // A background refresh missed while no dashboard showed.
    for (final n in [home, current, screensaver]) {
      n.addListener(backgroundShown);
    }
    socket.connected.addListener(_statusMoved);
    socket.failure.addListener(_statusMoved);
    socket.connected.addListener(_reachMoved);
    // Each time the pill comes up counts as one outage seen on a dashboard.
    haUnreachable.addListener(() {
      if (haUnreachable.value) onActivity?.call('native_dashboard_unreachable');
    });
    // Back on a network: Home Assistant is tried at once, not after the
    // wait that grew while it was gone.
    _network = bus.on<NetworkStateChanged>().listen((e) {
      networkUp.value = e.up;
      if (e.up) socket.retryNow();
    });
    _activeUserSub = bus.on<ActiveUserChanged>().listen(
      (_) => _syncVisibleViewsForUser(),
    );
    _usersDirSub = bus.on<UsersDirectoryChanged>().listen(
      (_) => _syncVisibleViewsForUser(),
    );
    homeViewPath.addListener(_follow);
    moreInfo.addListener(_follow);
    popup.addListener(_follow);
    // A popup belongs to the view it opened over.
    viewPath.addListener(_closeViewPopup);
    homeViewPath.addListener(_closeViewPopup);
    editor.addListener(() {
      if (editor.value != null) closePopup();
    });
    // Preview as another kiosk shows the entities picked for it too.
    preview.addListener(() => editor.value?.kiosk = preview.value?.kiosk);
    // A question goes with what it was asked over: the view, a popup that
    // closed and a dashboard that went into edit mode.
    void refuse() => answerConfirmation(false);
    viewPath.addListener(refuse);
    homeViewPath.addListener(refuse);
    editor.addListener(refuse);
    popup.addListener(() {
      if (popup.value != null) return;
      _popupHost = null;
      _popupOfView = true;
      refuse();
    });
    _followIdleReturn();
    _followOptionList();
    _follow();
  }

  Future<void> _load() async {
    final found = <String, NativeDashboard>{};
    await for (final entry in _dir!.list()) {
      if (entry is! File || !entry.path.endsWith('.dashboard.json')) continue;
      try {
        final raw = jsonDecode(await entry.readAsString());
        final d = NativeDashboard.fromJson(
          (raw as Map).cast<String, Object?>(),
        );
        found[d.id] = d;
      } catch (e) {
        log.warn(name, 'Skipped ${entry.uri.pathSegments.last}: $e');
      }
    }
    dashboards.value = Map.unmodifiable(found);
  }

  /// Saves once, without them, the dashboards whose cards still carry the
  /// per-kiosk values of the retired "Each kiosk picks" (`per_kiosk` and
  /// `kiosk_values`): nothing reads them, and they went to every kiosk of
  /// a fleet. A follower leaves its copies to the leader, whose cleaned
  /// copy reaches it with the next push.
  Future<void> _dropRetiredFields() async {
    for (final d in dashboards.value.values.toList()) {
      if (fromFleet(d.id)) continue;
      final doc = withoutRetiredFields(d.toJson());
      if (doc == null) continue;
      try {
        await _store(NativeDashboard.fromJson(doc));
        log.info(name, 'Dropped the retired per-kiosk values of ${d.path}');
      } catch (e) {
        log.warn(name, 'Could not drop the per-kiosk values of ${d.path}: $e');
      }
    }
  }

  NativeDashboard? byPath(String path) {
    for (final d in dashboards.value.values) {
      if (d.path == path) return d;
    }
    return null;
  }

  /// Takes the start URL: a `ks://dashboard` link makes that dashboard the
  /// start dashboard. The first call times the start dashboard's first
  /// frame from here.
  void setHomeLink(String url) {
    if (url == _homeLink) return;
    final first = _homeLink.isEmpty;
    _homeLink = url;
    if (first && homeLinked) {
      openedAt = Stopwatch()..start();
      _firstStateLogged = false;
    }
    _resolveHome();
  }

  void _resolveHome() {
    final link = kioskLinkAction(_homeLink);
    if (link?['type'] != 'native_dashboard' || !homeInPlace()) {
      home.value = null;
      return;
    }
    final d = byPath('${link!['path']}');
    if (d != null) {
      final explicitView = link['view'] as String?;
      if (explicitView != null && explicitView.isNotEmpty) {
        _show(d, explicitView, homeViewPath);
      } else {
        // The same start dashboard stays on the view it is on.
        final keep = home.value?.id == d.id ? homeViewPath.value : null;
        if (keep == null || !d.views.any((v) => v.path == keep)) {
          _show(d, keep, homeViewPath);
        }
      }
    }
    home.value = d;
  }

  void _syncVisibleViewsForUser() {
    if (editor.value != null) return;
    final inputs = _ownInputs(_screenWidth);
    void check(NativeDashboard? d, ValueNotifier<String?> path) {
      if (d == null) return;
      final shown = d.view(path.value);
      if (!visibilityMet(shown.raw['visibility'], inputs)) {
        final fallback = startView(d).path;
        if (path.value != fallback) path.value = fallback;
      }
    }

    check(home.value, homeViewPath);
    check(current.value, viewPath);
  }

  /// The view [d] opens on when nothing names one: its first view whose
  /// conditions are met, as they read now. Its first view when its
  /// conditions hide every view.
  DashboardView startView(NativeDashboard d) {
    final inputs = _ownInputs(_screenWidth);
    for (final view in d.views) {
      if (visibilityMet(view.raw['visibility'], inputs)) return view;
    }
    return d.views.first;
  }

  // ── The dashboard carousel ──────────────────────────────────────────
  // Settings > Native Dashboards > User Interface > Dashboard carousel: a
  // swipe slides the dashboard on screen to the next or previous of its
  // views. The dashboard's screen reads the drag and slides its views
  // (NativeDashboardScreen).

  /// Whether a swipe moves between a dashboard's views. The views lie one
  /// under the other with [carouselVertical] and side by side otherwise.
  /// Set by the container.
  final carousel = ValueNotifier<bool>(false);
  final carouselVertical = ValueNotifier<bool>(false);

  /// The views of [d] a swipe moves between, in the dashboard's order:
  /// those whose conditions are met as they read now. The view at the
  /// path [shown], the one it is on, counts met or not, so it has its
  /// place.
  List<DashboardView> carouselViews(NativeDashboard d, {String? shown}) {
    final inputs = _ownInputs(_screenWidth);
    return [
      for (final view in d.views)
        if (view.path == shown || visibilityMet(view.raw['visibility'], inputs))
          view,
    ];
  }

  /// The view a swipe [forward] (to the next view) or back leads [d] to
  /// from its view at [shown]. Null at its first and last view.
  DashboardView? carouselNeighbor(
    NativeDashboard d,
    String? shown, {
    required bool forward,
  }) {
    final at = d.view(shown).path;
    final views = carouselViews(d, shown: at);
    final i = views.indexWhere((v) => v.path == at) + (forward ? 1 : -1);
    return i < 0 || i >= views.length ? null : views[i];
  }

  /// The dashboard a swipe would move and the path of its view: the one
  /// opened over the kiosk, else the start dashboard. Null with the
  /// carousel off, with none on screen and while one is edited, as edit
  /// mode keeps its drags.
  ({NativeDashboard dashboard, String view})? get carouselShown {
    if (!carousel.value || editor.value != null) return null;
    final on = _onScreen;
    if (on == null) return null;
    return (
      dashboard: on.dashboard,
      view: on.dashboard.view(on.path.value).path,
    );
  }

  /// Puts the dashboard on screen on its view [view], as a swipe lands on
  /// it. False when [path] is not the dashboard on screen or has no such
  /// view.
  bool carouselShow(String path, String view) {
    final on = _onScreen;
    if (on == null || on.dashboard.path != path) return false;
    if (!on.dashboard.views.any((v) => v.path == view)) return false;
    _show(on.dashboard, view, on.path);
    return true;
  }

  /// The screen's width in logical pixels, for a `screen` condition read
  /// before a dashboard is drawn.
  double get _screenWidth {
    if (screenSize case final size?) return size.width;
    final view = PlatformDispatcher.instance.views.firstOrNull;
    if (view == null) return 0;
    return view.physicalSize.width / view.devicePixelRatio / uiScale.value;
  }

  /// The places still on the view their dashboard opened on by itself
  /// while Home Assistant has yet to send the states its views' conditions
  /// read: the start dashboard's view path or the opened dashboard's, with
  /// the dashboard and the view picked.
  final _startPicks = <ValueNotifier<String?>, ({String id, String view})>{};

  /// The entities the socket was last asked to watch.
  Set<String> _watching = const {};

  /// Puts [path] on [d]'s view [named]. With no name, or a name none of
  /// its views has, the dashboard opens on [startView].
  void _show(NativeDashboard d, String? named, ValueNotifier<String?> path) {
    _startPicks.remove(path);
    if (d.views.any((v) => v.path == named)) {
      path.value = named;
      return;
    }
    // A state kept from the last run is better than none for the first
    // frame.
    final ids = d.viewVisibilityEntityIds;
    entities.seed({
      for (final id in ids)
        if (_stateCache[id] != null) id: _stateCache[id],
    });
    final view = startView(d).path;
    // States no one watched since the dashboard last closed may be old:
    // Home Assistant's answer settles the pick.
    final live =
        socket.connected.value &&
        _watching.containsAll(ids) &&
        ids.every((id) => entities[id]?.confirmed ?? false);
    if (ids.isNotEmpty && !live) _startPicks[path] = (id: d.id, view: view);
    path.value = view;
  }

  /// Picks the start view again for each dashboard that opened before Home
  /// Assistant sent the states its views' conditions read. A pick is final
  /// once [answered] says Home Assistant sent the states asked for, or
  /// someone went to another view.
  void _settleStartPicks({required bool answered}) {
    for (final MapEntry(key: path, value: pick)
        in _startPicks.entries.toList()) {
      final shown = identical(path, homeViewPath) ? home.value : current.value;
      final d = dashboards.value[pick.id];
      if (d == null ||
          shown?.id != pick.id ||
          path.value != pick.view ||
          editor.value != null) {
        _startPicks.remove(path);
        continue;
      }
      final view = startView(d).path;
      if (answered) {
        _startPicks.remove(path);
      } else {
        _startPicks[path] = (id: pick.id, view: view);
      }
      path.value = view;
    }
  }

  /// The explicit view path `open()` was asked for when [current] took this
  /// dashboard, so `idle_return` set to the default view knows where an
  /// overlay dashboard opened.
  String? _openedView;

  /// Shows [path] over the kiosk, on [view] or the view it starts on
  /// ([startView]). The start
  /// dashboard is already on screen under everything: it moves to [view]
  /// and any dashboard over it closes, rather than a second copy opening.
  bool open(String path, {String? view}) {
    final d = byPath(path);
    if (d == null) return false;
    // Opened to look at, not as the editor opens it.
    if (editor.value == null) onActivity?.call('native_dashboard_opens');
    if (home.value?.id == d.id) {
      if (current.value != null) {
        current.value = null;
        _openedView = null;
        openedAt = null;
      }
      if (view != null) _show(d, view, homeViewPath);
      return true;
    }
    if (current.value?.id != d.id) {
      _openedView = view;
    }
    if (!_keptViews.containsKey(d.id)) {
      openedAt = Stopwatch()..start();
      _firstStateLogged = false;
    } else {
      openedAt = null;
    }
    _show(d, view, viewPath);
    current.value = d;
    return true;
  }

  void close() {
    // Closing in edit mode keeps the edits, as Done would. Edits that
    // cannot be saved go with the dashboard.
    final e = editor.value;
    if (e != null) {
      unawaited(
        finishEditing().catchError((Object error) {
          log.warn(name, 'Closed without saving the edits: $error');
          _leaveEditing(e);
        }),
      );
    }
    current.value = null;
    _openedView = null;
    closeMoreInfo();
    _closeViewPopup();
    answerConfirmation(false);
    openedAt = null;
  }

  // ── Back to a view when no one uses the dashboard ───────────────────
  // A dashboard's own `idle_return` names one of its views and a time.
  // The clock runs for the dashboard on screen, the one opened over the
  // kiosk or else the start dashboard, and starts again with every touch
  // and every change of view. It waits while the dashboard is edited,
  // during a voice turn, under a camera view and while the view is held.
  // It keeps counting while the screensaver is up and moves the dashboard
  // behind it once the timeout expires, so the view is ready on wake.

  /// One "second" of the clock, which a test can shorten, as the Hold
  /// mode's release clock lets it.
  final Duration _idleReturnUnit;

  Timer? _idleReturnTimer;
  Timer? _idleReturnVoiceCeiling;
  bool _idleReturnScreensaver = false;
  bool _idleReturnNowPlaying = false;
  bool _idleReturnHeldForNowPlaying = false;
  bool _idleReturnMovedUnderSaver = false;
  bool _idleReturnCloseOverlaysOnWake = false;
  String? _idleReturnStartView;
  bool _idleReturnApplying = false;
  bool _idleReturnVoice = false;
  bool _idleReturnCamera = false;
  final _idleReturnSubs = <StreamSubscription<Object?>>[];

  /// Whether the view on screen is pinned, as Hold mode pins it. Set by
  /// the container, which calls [idleReturnMoved] when that changes.
  bool Function() viewHeld = () => false;

  /// Whether a screensaver that ends on Now Playing leaves the dashboard
  /// on the view it had when the screensaver started, as Now Playing's
  /// After dismissing asks with Last view. Set by the container.
  bool Function() keepsViewUnderNowPlaying = () => false;

  /// Starts the clock again after what holds it changed.
  void idleReturnMoved() => _armIdleReturn();

  /// The dashboard on screen and the path of its view: the one opened
  /// over the kiosk, else the start dashboard.
  ({NativeDashboard dashboard, ValueNotifier<String?> path})? get _onScreen {
    if (current.value case final d?) return (dashboard: d, path: viewPath);
    if (home.value case final d?) return (dashboard: d, path: homeViewPath);
    return null;
  }

  void _followIdleReturn() {
    void onShownChanged() {
      if (!_idleReturnApplying) _idleReturnMovedUnderSaver = false;
      _armIdleReturn();
    }

    for (final n in <Listenable>[
      current,
      viewPath,
      home,
      homeViewPath,
      compassPath,
      compassViewPath,
      editor,
    ]) {
      n.addListener(onShownChanged);
    }
    _idleReturnSubs.addAll([
      bus.on<ActivityDetected>().listen((_) {
        _idleReturnHeldForNowPlaying = false;
        _armIdleReturn();
      }),
      bus.on<ScreensaverStateChanged>().listen((e) {
        _idleReturnScreensaver = e.active;
        if (e.active) {
          _idleReturnNowPlaying = e.nowPlaying;
          _idleReturnHeldForNowPlaying = false;
          _idleReturnMovedUnderSaver = false;
          _idleReturnCloseOverlaysOnWake = false;
          _idleReturnStartView = _onScreen?.path.value;
          return;
        }
        final held = _idleReturnHeldForNowPlaying;
        final movedUnderSaver = _idleReturnMovedUnderSaver;
        final startView = _idleReturnStartView;
        final closeOverlays = _idleReturnCloseOverlaysOnWake;
        _idleReturnNowPlaying = false;
        _idleReturnHeldForNowPlaying = false;
        _idleReturnMovedUnderSaver = false;
        _idleReturnCloseOverlaysOnWake = false;
        _idleReturnStartView = null;
        if (closeOverlays) {
          closeMoreInfo();
          _closeViewPopup();
          answerConfirmation(false);
        }
        if (e.nowPlaying && keepsViewUnderNowPlaying()) {
          final shown = _onScreen;
          if (movedUnderSaver && shown != null && startView != null) {
            _show(shown.dashboard, startView, shown.path);
          } else if (held) {
            _armIdleReturn();
          }
          return;
        }
        if (held) _returnWhenIdle();
      }),
      bus.on<FullscreenViewChanged>().listen((e) {
        if (_idleReturnScreensaver && e.view == 'nowPlaying' && e.shown) {
          _idleReturnNowPlaying = true;
        }
      }),
      // Music is no turn: it plays behind whatever is on screen.
      bus.on<VoiceInteractionChanged>().listen((e) {
        if (e.reason == 'media') return;
        _idleReturnVoice = e.active;
        _idleReturnVoiceCeiling?.cancel();
        // An end that never comes, as after a crash mid turn, holds the
        // clock no longer than this.
        if (e.active) {
          _idleReturnVoiceCeiling = Timer(const Duration(minutes: 3), () {
            _idleReturnVoice = false;
            _armIdleReturn();
          });
        }
        _armIdleReturn();
      }),
      bus.on<CameraViewStateChanged>().listen((e) {
        _idleReturnCamera = e.active;
        _armIdleReturn();
      }),
    ]);
    _armIdleReturn();
  }

  bool get _idleReturnHeld =>
      editor.value != null ||
      _idleReturnVoice ||
      _idleReturnCamera ||
      viewHeld();

  void _armIdleReturn() {
    _idleReturnTimer?.cancel();
    _idleReturnTimer = null;
    if (_idleReturnHeld) {
      _idleReturnHeldForNowPlaying = false;
      return;
    }
    final back = _onScreen?.dashboard.idleReturn;
    if (back == null) {
      _idleReturnHeldForNowPlaying = false;
      return;
    }
    _idleReturnTimer = Timer(_idleReturnUnit * back.seconds, () {
      _idleReturnTimer = null;
      if (_idleReturnScreensaver &&
          _idleReturnNowPlaying &&
          keepsViewUnderNowPlaying()) {
        _idleReturnHeldForNowPlaying = true;
        return;
      }
      _returnWhenIdle();
    });
  }

  /// The view this kiosk opened [d] on, for an `idle_return` set to the
  /// default view: the active Compass slot's view when [d] is that slot, else
  /// the start link's view for the start dashboard, else the view an overlay
  /// dashboard opened on, falling back to [startView].
  String _defaultIdleView(NativeDashboard d, {required bool isHome}) {
    if (!isHome && compassPath.value == d.path) {
      final slotView = compassViewPath.value;
      if (slotView != null && d.views.any((v) => v.path == slotView)) {
        return slotView;
      }
      return startView(d).path;
    }
    if (isHome) {
      final link = kioskLinkAction(_homeLink);
      final homeView =
          link?['type'] == 'native_dashboard' && '${link!['path']}' == d.path
          ? link['view'] as String?
          : null;
      if (homeView != null && d.views.any((v) => v.path == homeView)) {
        return homeView;
      }
      return startView(d).path;
    }
    final opened = _openedView;
    if (opened != null && d.views.any((v) => v.path == opened)) {
      return opened;
    }
    return startView(d).path;
  }

  /// Takes the dashboard on screen to the view its `idle_return` names (or
  /// the view this kiosk opened it on) and closes what was left open over it.
  void _returnWhenIdle() {
    final shown = _onScreen;
    final back = shown?.dashboard.idleReturn;
    if (shown == null || back == null || _idleReturnHeld) return;
    if (screensaver.value == null) {
      closeMoreInfo();
      _closeViewPopup();
      answerConfirmation(false);
    } else {
      _idleReturnCloseOverlaysOnWake = true;
    }
    final target =
        back.view ??
        _defaultIdleView(
          shown.dashboard,
          isHome: identical(shown.path, homeViewPath),
        );
    if (shown.path.value == target) return;
    if (_idleReturnScreensaver) _idleReturnMovedUnderSaver = true;
    log.info(
      name,
      'idle: ${shown.dashboard.path} goes back to its view $target',
    );
    _idleReturnApplying = true;
    try {
      _show(shown.dashboard, target, shown.path);
    } finally {
      _idleReturnApplying = false;
    }
  }

  // ── The list of options on screen ───────────────────────────────────
  // A select's options, or a thermostat's modes, open in a list over the
  // dashboard. The list is its own page over the whole kiosk, so nothing
  // that closes the dashboard closes it. The manager takes it off the
  // screen when what it was opened over changes or is covered.

  VoidCallback? _closeOptionList;
  final _optionListSubs = <StreamSubscription<Object?>>[];

  /// Whether a list of options is on screen.
  @visibleForTesting
  bool get optionListOpen => _closeOptionList != null;

  /// Keeps [close], which takes the list of options just opened off the
  /// screen, to call when the dashboard under it goes. A list still open
  /// closes first: one shows at a time.
  void optionListOpened(VoidCallback close) {
    closeOptionList();
    _closeOptionList = close;
  }

  /// Forgets [close] once its list is off the screen.
  void optionListClosed(VoidCallback close) {
    if (identical(_closeOptionList, close)) _closeOptionList = null;
  }

  /// Takes the list of options on screen off it, picking none.
  void closeOptionList() {
    final close = _closeOptionList;
    _closeOptionList = null;
    close?.call();
  }

  void _followOptionList() {
    // The dashboard or its view changes, an edit starts or ends, or a
    // dialog or a popup opens, changes or closes.
    for (final n in <Listenable>[
      current,
      viewPath,
      home,
      homeViewPath,
      compassPath,
      editor,
      moreInfo,
      popup,
      screensaver,
      screensaverViewPath,
    ]) {
      n.addListener(closeOptionList);
    }
    // Something of the kiosk covers the dashboard.
    _optionListSubs.addAll([
      bus.on<ScreensaverStateChanged>().listen((e) {
        if (e.active) closeOptionList();
      }),
      bus.on<FullscreenViewChanged>().listen((e) {
        if (e.shown) closeOptionList();
      }),
      bus.on<VoiceInteractionChanged>().listen((e) {
        if (e.active && e.reason != 'media') closeOptionList();
      }),
      bus.on<CameraViewStateChanged>().listen((e) {
        if (e.active) closeOptionList();
      }),
    ]);
  }

  /// Opens the more info dialog of [entityId] over the dashboard.
  /// [opens] is how a cover opens, from the card that opened the dialog
  /// (its `opens`), for the dialog to draw it so.
  /// [transition] is that card's `transition`, the seconds a light takes
  /// to change, which the dialog's controls keep.
  /// [history] opens it on the entity's history.
  void showMoreInfo(
    String entityId, {
    String? opens,
    num? transition,
    bool history = false,
  }) {
    _moreInfoGroups.clear();
    _historyFirst = history;
    moreInfoHistory.value = history;
    moreInfoOpens = opens;
    moreInfoTransition = transition;
    moreInfo.value = entityId;
  }

  /// Whether the more info on screen opened on its history, which Back then
  /// closes rather than go to controls nobody opened.
  bool _historyFirst = false;

  /// Shows the history of the entity in the more info dialog, or its
  /// controls again.
  void toggleMoreInfoHistory() {
    if (moreInfo.value == null) return;
    _historyFirst = false;
    moreInfoHistory.value = !moreInfoHistory.value;
  }

  /// Goes back from the history in the more info dialog to the controls it
  /// was opened from. False when it was not opened from them.
  bool moreInfoHistoryBack() {
    if (moreInfo.value == null || !moreInfoHistory.value || _historyFirst) {
      return false;
    }
    moreInfoHistory.value = false;
    return true;
  }

  /// The seconds a light takes to change from the more info dialog, from
  /// the card that opened it, or null for [lightTransitionDefault]. A
  /// group's members keep it in their own dialogs.
  num? moreInfoTransition;

  /// How the cover in the more info dialog opens, from the card that opened
  /// it, or null for the dialog's own default. A group's members keep it in
  /// their own dialogs, and the group has it on the way back.
  String? moreInfoOpens;

  /// The groups whose more info led to the one on screen, the last one
  /// first to go back to.
  final _moreInfoGroups = <String>[];

  /// Whether the more info on screen was opened from a group's, which
  /// [moreInfoBack] returns to.
  bool get moreInfoFromGroup => _moreInfoGroups.isNotEmpty;

  /// Opens the more info of [entityId], a member of the group whose more
  /// info is on screen, in its place.
  void showMoreInfoMember(String entityId) {
    final group = moreInfo.value;
    if (group == null || group == entityId) return;
    _moreInfoGroups.add(group);
    moreInfoHistory.value = false;
    moreInfo.value = entityId;
  }

  /// Goes back from a member's more info to its group's. False when the
  /// dialog on screen was not opened from a group.
  bool moreInfoBack() {
    if (_moreInfoGroups.isEmpty || moreInfo.value == null) return false;
    moreInfoHistory.value = false;
    moreInfo.value = _moreInfoGroups.removeLast();
    return true;
  }

  void closeMoreInfo() {
    _moreInfoGroups.clear();
    moreInfo.value = null;
    moreInfoHistory.value = false;
  }

  /// Saves [doc], replacing the dashboard with the same id. Refuses a path
  /// another dashboard has. While the fleet shares dashboards with this
  /// kiosk the leader takes the change first, and the dashboard is kept as
  /// the leader stored it: a [DashboardFleetException] when it could not.
  /// [base] is the revision the change was made on, when it is older than
  /// the stored one.
  Future<NativeDashboard> put(Map<String, Object?> doc, {String? base}) async {
    // However the views changed, in an editor, from a file or over the
    // API: a dashboard that went back to a view it no longer has stops
    // going back, and its document says so.
    // The same for a document typed as code, read from an old file or put
    // back from a backup: what a later version retired is dropped, so it
    // is saved as this version writes it.
    final d = NativeDashboard.fromJson(upToDateDashboard(doc));
    final token = _fleetToken;
    final transport = fleetTransport;
    if (token != null && transport != null) {
      final old = dashboards.value[d.id];
      final (doc: saved, :at) = await transport.save(
        token,
        d.toJson(),
        base ?? (old == null ? null : dashboardRev(old)),
      );
      return _oneAtATime(() => _keepSaved(saved, at));
    }
    final clash = byPath(d.path);
    if (clash != null && clash.id != d.id) {
      throw FormatException('another dashboard has the path ${d.path}');
    }
    return _store(d);
  }

  /// Every dashboard as its document, entity IDs included, for a
  /// configuration backup.
  List<Map<String, Object?>> backup() => [
    for (final d in dashboards.value.values) d.toJson(),
  ];

  /// Puts the dashboards of a configuration backup: each replaces the one
  /// with its id, on the fleet leader first while the fleet shares
  /// dashboards, as any other change does. One that does not read, or
  /// whose path another dashboard holds, is left out and named in
  /// `skipped`.
  Future<({int restored, List<String> skipped})> restore(
    List<Object?> docs,
  ) async {
    var restored = 0;
    final skipped = <String>[];
    for (final doc in docs) {
      if (doc is! Map) continue;
      final map = doc.cast<String, Object?>();
      try {
        await put(map);
        restored++;
      } catch (e) {
        final what = '${map['title'] ?? map['path'] ?? map['id'] ?? '?'}';
        skipped.add(what);
        log.warn(name, 'Could not import the dashboard $what: $e');
      }
    }
    return (restored: restored, skipped: skipped);
  }

  /// Writes [d] here, whatever the fleet holds.
  Future<NativeDashboard> _store(NativeDashboard d) async {
    final file = File('${_dir!.path}/${_fileName(d.id)}');
    // A file of its own for each write, so two at once never share one.
    final temp = File('${file.path}.${_writes++}.tmp');
    await temp.writeAsString(jsonEncode(d.toJson()));
    await temp.rename(file.path);
    dashboards.value = Map.unmodifiable({...dashboards.value, d.id: d});
    _resolveHome();
    if (current.value?.id == d.id) {
      current.value = d;
      if (!d.views.any((v) => v.path == viewPath.value)) {
        _show(d, null, viewPath);
      }
    }
    _changes.value++;
    return d;
  }

  /// Deletes a dashboard, on the leader first while the fleet shares
  /// dashboards with this kiosk.
  Future<bool> delete(String id) async {
    final d = dashboards.value[id];
    if (d == null) return false;
    final token = _fleetToken;
    final transport = fleetTransport;
    if (token != null && transport != null && _fleetIds.contains(id)) {
      final at = await transport.delete(token, id, dashboardRev(d));
      return _oneAtATime(() async {
        if (at != null) _changedAt[id] = at;
        await _markFleet({..._fleetIds}..remove(id));
        final removed = await _remove(id);
        await _dropMissing();
        return removed;
      });
    }
    final removed = await _remove(id);
    await _dropMissing();
    return removed;
  }

  Future<bool> _remove(String id) async {
    if (!dashboards.value.containsKey(id)) return false;
    final file = File('${_dir!.path}/${_fileName(id)}');
    if (await file.exists()) await file.delete();
    dashboards.value = Map.unmodifiable({...dashboards.value}..remove(id));
    if (current.value?.id == id) close();
    _resolveHome();
    _changes.value++;
    return true;
  }

  // ── Fleet ─────────────────────────────────────────────────────────

  /// How this kiosk reaches its fleet leader's dashboard endpoints. Set by
  /// the container.
  DashboardFleetTransport? fleetTransport;

  final _changes = ValueNotifier<int>(0);

  /// The ids of the dashboards the fleet shares, and the token for the
  /// leader that keeps them: null while the fleet shares none with this
  /// kiosk. Kept in `fleet.json` beside the dashboards.
  Set<String> _fleetIds = const {};
  String? _fleetToken;

  /// Whether [id] came from the fleet, for the list to say so.
  bool fromFleet(String id) => _fleetToken != null && _fleetIds.contains(id);

  /// The leader's name while the fleet shares dashboards with this kiosk.
  String? get fleetLeader =>
      _fleetToken == null ? null : fleetTransport?.leaderName;

  @override
  String? get fleetToken => _fleetToken;

  @override
  Listenable get fleetChanges => _changes;

  @override
  List<Map<String, Object?>> fleetDocuments() =>
      [for (final d in dashboards.value.values) d.toJson()]
        ..sort((a, b) => '${a['id']}'.compareTo('${b['id']}'));

  int _writes = 0;

  // Told apart from the counts of the leader's last run, which start over.
  final _run =
      '${DateTime.now().microsecondsSinceEpoch}-'
      '${math.Random().nextInt(1 << 32)}';

  @override
  FleetMark get fleetMark => FleetMark(_run, _changes.value);

  /// The follower: when the leader took this kiosk's last change of each
  /// dashboard, and what the last push held. A push older than a change
  /// made here would undo it, and an answer older than the last push would
  /// undo what another kiosk changed.
  final _changedAt = <String, FleetMark>{};
  FleetMark? _pushedAt;

  /// The follower: keeps [doc] as the leader stored it at [at], unless a
  /// newer push came before the answer.
  Future<NativeDashboard> _keepSaved(
    Map<String, Object?> doc,
    FleetMark? at,
  ) async {
    final d = NativeDashboard.fromJson(doc);
    final pushed = _pushedAt;
    if (at != null && pushed != null && at.isBefore(pushed)) {
      return dashboards.value[d.id] ?? d;
    }
    if (at != null) _changedAt[d.id] = at;
    final kept = await _store(d);
    await _markFleet({..._fleetIds, kept.id});
    return kept;
  }

  /// The members' changes, one at a time: each checks its revision against
  /// what the one before it stored, so of two at once the second is told
  /// the dashboard changed. A follower's pushes and the leader's answers to
  /// its changes take turns the same way, so neither writes over the other
  /// halfway.
  Future<void> _memberTurn = Future.value();

  Future<T> _oneAtATime<T>(Future<T> Function() change) {
    final turn = _memberTurn.then((_) => change());
    _memberTurn = turn.then((_) {}, onError: (_) {});
    return turn;
  }

  @override
  Future<({Map<String, Object?> doc, FleetMark? at})> memberSave(
    Map<String, Object?> doc,
    String? base,
  ) => _oneAtATime(() => _memberSave(doc, base));

  Future<({Map<String, Object?> doc, FleetMark? at})> _memberSave(
    Map<String, Object?> doc,
    String? base,
  ) async {
    NativeDashboard d;
    try {
      d = NativeDashboard.fromJson(doc);
    } catch (e) {
      throw DashboardFleetException('invalid', 'not a dashboard: $e');
    }
    // A change names the revision it was made on: one deleted or changed
    // meanwhile is refused. A new dashboard names none.
    var old = dashboards.value[d.id];
    if (base != null && (old == null || dashboardRev(old) != base)) {
      throw const DashboardFleetException(
        'changed',
        'the dashboard changed on another kiosk',
      );
    }
    if (base == null) old = null;
    final clash = byPath(d.path);
    if (old != null && clash != null && clash.id != d.id) {
      throw DashboardFleetException(
        'invalid',
        'another dashboard has the path ${d.path}',
      );
    }
    // A new dashboard, or a kiosk's own joining the fleet, whose id or path
    // another one has here takes free ones: a dashboard's id is its first
    // path, so two kiosks may each have made a "home".
    if (old == null && (clash != null || dashboards.value.containsKey(d.id))) {
      d = _moved(d, const {});
    }
    final stored = await _store(d);
    return (doc: stored.toJson(), at: fleetMark);
  }

  @override
  Future<FleetMark?> memberDelete(String id, String? base) =>
      _oneAtATime(() => _memberDelete(id, base));

  Future<FleetMark?> _memberDelete(String id, String? base) async {
    final old = dashboards.value[id];
    if (old == null) return fleetMark;
    if (dashboardRev(old) != base) {
      throw const DashboardFleetException(
        'changed',
        'the dashboard changed on another kiosk',
      );
    }
    await _remove(id);
    final at = fleetMark;
    await _dropMissing();
    return at;
  }

  @override
  Future<({List<Map<String, Object?>> own, bool behind})> applyFleet(
    List<Map<String, Object?>> docs,
    String token, {
    FleetMark? at,
  }) => _oneAtATime(() => _applyFleet(docs, token, at));

  Future<({List<Map<String, Object?>> own, bool behind})> _applyFleet(
    List<Map<String, Object?>> docs,
    String token,
    FleetMark? at,
  ) async {
    _pushedAt = at;
    // What this push knows less about than this kiosk: it changed or
    // deleted them after the push was put together.
    _changedAt.removeWhere((_, m) => at == null || !at.isBefore(m));
    final newer = _changedAt.keys.toSet();
    final incoming = <String, NativeDashboard>{};
    for (final raw in docs) {
      try {
        final d = NativeDashboard.fromJson(raw);
        incoming[d.id] = d;
      } catch (e) {
        log.warn(name, 'Skipped a dashboard from the fleet: $e');
      }
    }
    incoming.removeWhere((id, _) => newer.contains(id));
    // What the fleet shared before and the leader no longer holds.
    for (final id in _fleetIds) {
      if (newer.contains(id)) continue;
      if (!incoming.containsKey(id)) await _remove(id);
    }
    // A dashboard of this kiosk's own whose id or path the fleet uses moves
    // to free ones: a dashboard's id is its first path, so two kiosks may
    // each have made a "home".
    final taken = {
      for (final d in incoming.values) ...{d.id, d.path},
    };
    for (final own in dashboards.value.values.toList()) {
      if (_fleetIds.contains(own.id)) continue;
      if (!taken.contains(own.id) && !taken.contains(own.path)) continue;
      // The fleet's own dashboard as this kiosk kept it, as after its
      // profile stopped sharing them and shares them again: the same one.
      final same = incoming[own.id];
      if (same != null && dashboardRev(same) == dashboardRev(own)) continue;
      final moved = _moved(own, taken);
      await _remove(own.id);
      await _store(moved);
    }
    for (final d in incoming.values) {
      final held = dashboards.value[d.id];
      if (held == null || dashboardRev(held) != dashboardRev(d)) {
        await _store(d);
      }
    }
    final shared = {
      ...incoming.keys,
      ...newer.where(dashboards.value.containsKey),
    };
    await _markFleet(shared, token: token);
    await _dropMissing();
    return (
      own: [
        for (final d in dashboards.value.values)
          if (!shared.contains(d.id)) d.toJson(),
      ],
      behind: newer.isNotEmpty,
    );
  }

  @override
  Future<void> joinedFleet(
    Map<String, Object?> doc,
    String ownId, {
    FleetMark? at,
  }) => _oneAtATime(() async {
    // The leader may have given it a new id.
    if (doc['id'] != ownId) await _remove(ownId);
    await _keepSaved(doc, at);
  });

  /// [d] under an id and path of its own, free here and in [taken].
  NativeDashboard _moved(NativeDashboard d, Set<String> taken) {
    final slug = uniqueDashboardPath(d.path, {
      ..._paths,
      ...dashboards.value.keys,
      ...taken,
    });
    return NativeDashboard.fromJson({...d.toJson(), 'id': slug, 'path': slug});
  }

  @override
  Future<void> releaseFleet() async {
    if (_fleetToken == null && _fleetIds.isEmpty) return;
    _fleetToken = null;
    _changedAt.clear();
    _pushedAt = null;
    await _markFleet(const {});
    log.info(name, 'The fleet no longer shares dashboards, they stay here');
  }

  @override
  Future<void> adoptMasterDashboards(List<Map<String, Object?>> docs) =>
      _oneAtATime(() async {
        await releaseFleet();
        final incoming = <String, NativeDashboard>{};
        for (final raw in docs) {
          try {
            final d = NativeDashboard.fromJson(raw);
            incoming[d.id] = d;
          } catch (e) {
            log.warn(name, 'Skipped a dashboard from Ground Control: $e');
          }
        }
        for (final id in dashboards.value.keys.toList()) {
          if (!incoming.containsKey(id)) await _remove(id);
        }
        for (final d in incoming.values) {
          final held = dashboards.value[d.id];
          if (held == null || dashboardRev(held) != dashboardRev(d)) {
            await _store(d);
          }
        }
        await _dropMissing();
      });

  /// Null when this kiosk can change [id] now. While the fleet shares
  /// dashboards that is only while the leader answers.
  Future<DashboardFleetException?> whyReadOnly() async {
    final token = _fleetToken;
    final transport = fleetTransport;
    if (token == null || transport == null) return null;
    if (await transport.reachable(token)) return null;
    return DashboardFleetException(
      'unreachable',
      '${transport.leaderName} cannot be reached',
      leader: transport.leaderName,
    );
  }

  Future<void> _markFleet(Set<String> ids, {String? token}) async {
    _fleetIds = Set.unmodifiable(ids);
    if (token != null) _fleetToken = token;
    final file = File('${_dir!.path}/fleet.json');
    if (_fleetToken == null && _fleetIds.isEmpty) {
      if (await file.exists()) await file.delete();
    } else {
      await file.writeAsString(
        jsonEncode({'ids': _fleetIds.toList(), 'token': _fleetToken}),
      );
    }
    _changes.value++;
  }

  Future<void> _loadFleet() async {
    final file = File('${_dir!.path}/fleet.json');
    if (!await file.exists()) return;
    final raw = jsonDecode(await file.readAsString());
    if (raw is! Map) return;
    final ids = raw['ids'];
    _fleetIds = {
      if (ids is List)
        for (final id in ids) '$id',
    };
    final token = raw['token'];
    _fleetToken = token is String && token.isNotEmpty ? token : null;
  }

  static String _fileName(String id) =>
      '${id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.dashboard.json';

  /// The entities on screen, the start dashboard's and any dashboard
  /// opened over it, painted from the cache first, then subscribed live.
  Set<String> get _visibleIds => {
    if (current.value case final d?) ...[
      ...d.view(viewPath.value).entityIds,
      ...d.dockEntityIds,
      ...d.viewVisibilityEntityIds,
      for (final p in _keptViews[d.id] ?? const <String>{})
        ...d.view(p).entityIds,
    ],
    if (home.value case final d?) ...[
      ...d.view(homeViewPath.value).entityIds,
      ...d.dockEntityIds,
      ...d.viewVisibilityEntityIds,
      for (final p in _keptViews[d.id] ?? const <String>{})
        ...d.view(p).entityIds,
    ],
    // Dashboards kept warm offstage for Compass stay subscribed so a swipe
    // back shows current states without re-subscribing or rewriting cache.
    for (final MapEntry(key: id, value: paths) in _keptViews.entries)
      if (id != current.value?.id &&
          id != home.value?.id &&
          dashboards.value[id] != null) ...[
        ...dashboards.value[id]!.dockEntityIds,
        ...dashboards.value[id]!.viewVisibilityEntityIds,
        for (final p in paths) ...dashboards.value[id]!.view(p).entityIds,
      ],
    // The dashboard the screensaver shows, while it shows.
    if (screensaver.value case final d?) ...[
      ...d.view(screensaverViewPath.value).entityIds,
      ...d.dockEntityIds,
    ],
    // The more info dialog's entity, which need not be on the view.
    ?moreInfo.value,
    // The open popup's cards, from whichever view holds it.
    ...?popup.value?.entityIds,
    ..._previewIds,
    // Entities a template card reads besides its own.
    for (final held in _heldIds.values) ...held,
    // Cards added in edit mode, live before they are saved.
    if (editor.value case final e?)
      ...e.dashboard
          .view((editingHome ? homeViewPath : viewPath).value)
          .entityIds,
    if (editor.value case final e?) ...e.dashboard.dockEntityIds,
  };

  /// The views a dashboard keeps built besides the one on screen, by its
  /// id, so a switch to one of them shows it at once with live states.
  final _keptViews = <String, Set<String>>{};

  /// How many views a dashboard keeps built, the one on screen included:
  /// set by the container from the device's memory ([viewsToKeepFor]).
  int viewsToKeep = 2;

  /// The device's memory in GiB as Android reports it, null until known.
  /// Set by the container.
  double? memoryGiB;

  /// A device with about 1 GB of memory, such as the Echo Show 5, or whose
  /// memory is not known: its editor jumps where others animate, and its
  /// remote preview pictures stay small.
  bool get smallDevice => (memoryGiB ?? 0) < 1.5;

  /// How many views to keep built on a device with [totalBytes] of RAM:
  /// 3 on a 1 GB device such as the Echo Show 5 (its third view cost
  /// about 16 MB with 300 MB still free), 4 on 2 GB, 6 on 3 GB and 8 from 4 GB up. Android
  /// reports a little under the size on the box, so the steps fall between
  /// sizes. 2 when the memory is not known.
  static int viewsToKeepFor(Object? totalBytes) {
    if (totalBytes is! num || totalBytes <= 0) return 2;
    final gib = totalBytes / (1024 * 1024 * 1024);
    if (gib < 1.5) return 3;
    if (gib < 2.5) return 4;
    if (gib < 3.5) return 6;
    return 8;
  }

  /// Keeps the views at [paths] of the dashboard [id] subscribed, as its
  /// screen keeps them built.
  void keepViews(String id, Set<String> paths) {
    if (setEquals(_keptViews[id], paths)) return;
    _keptViews[id] = Set.unmodifiable(paths);
    _follow();
  }

  /// The entities of the view the remote admin's editor draws offscreen,
  /// subscribed while it does, since that dashboard need not be on screen.
  Set<String> _previewIds = const {};

  /// Subscribes the entities [ids] the remote editor's picture shows, or
  /// none for an empty set.
  void previewEntities(Set<String> ids) {
    if (setEquals(_previewIds, ids)) return;
    _previewIds = Set.unmodifiable(ids);
    _follow();
  }

  /// The entities each template card reads besides its own, by the card.
  final _heldIds = <Object, Set<String>>{};

  /// Keeps the entities [ids] subscribed for [owner], a template card that
  /// reads them, until [releaseEntities].
  void holdEntities(Object owner, Set<String> ids) {
    final held = _heldIds[owner];
    if (ids.isEmpty ? held == null : setEquals(held, ids)) return;
    final before = _heldIds.values.expand((s) => s).toSet();
    if (ids.isEmpty) {
      _heldIds.remove(owner);
    } else {
      _heldIds[owner] = Set.unmodifiable(ids);
    }
    final after = _heldIds.values.expand((s) => s).toSet();
    if (setEquals(before, after) || _holdPending) return;
    // Once for all the cards of a frame, and outside it, since a card lets
    // go as it is disposed.
    _holdPending = true;
    scheduleMicrotask(() {
      _holdPending = false;
      _follow();
    });
  }

  bool _holdPending = false;

  /// Lets go of what [owner] held with [holdEntities].
  void releaseEntities(Object owner) => holdEntities(owner, const {});

  /// Stops keeping the views of the dashboard [id].
  void forgetViews(String id) {
    if (_keptViews.remove(id) != null) _follow();
  }

  /// The `ks://dashboard/<path>/<view>` link of the native view on screen:
  /// a dashboard opened over the kiosk, else the start dashboard. Null
  /// when neither shows.
  String? get shownLink {
    final (d, view) = current.value != null
        ? (current.value, viewPath.value)
        : (home.value, homeViewPath.value);
    if (d == null || view == null) return null;
    return 'ks://dashboard/${d.path}/$view';
  }

  /// True while a standalone declarative plugin view is open on screen so
  /// the Home Assistant socket stays open for entity updates and actions.
  final pluginViewOpen = ValueNotifier<bool>(false);

  void setPluginViewOpen(bool open) {
    if (pluginViewOpen.value == open) return;
    pluginViewOpen.value = open;
    _follow();
    _reachMoved();
  }

  String? _toldShown;

  void _tellShown() {
    final link = shownLink;
    if (link == _toldShown) return;
    _toldShown = link;
    bus.publish(NativeDashboardShown(link: link));
  }

  void _follow() {
    // An edit can change a view's own scales.
    _edits.moved();
    _dropOldForecasts();
    _dropOldTemplates();
    final ids = _visibleIds;
    entities.seed({
      for (final id in ids)
        if (_stateCache[id] != null) id: _stateCache[id],
    });
    _watching = ids;
    // A dashboard on screen keeps the connection open even when none of
    // its cards shows an entity, so a button that calls a service works
    // and the Overview sees it connected.
    socket.watch(
      ids,
      keepOpen:
          current.value != null ||
          home.value != null ||
          _keptViews.isNotEmpty ||
          editor.value != null ||
          screensaver.value != null ||
          pluginViewOpen.value,
    );
    // A dashboard that opens with no connection, as on a kiosk that starts
    // offline, counts toward the pill too, not only a connection that drops.
    _reachMoved();
  }

  /// Takes a `subscribe_entities` message as the socket hands it over.
  @visibleForTesting
  void applyEntities(Map event) => _onEntities(event);

  void _onEntities(Map event) {
    entities.applyCompressed(event);
    if (_startPicks.isNotEmpty) {
      _settleStartPicks(answered: event['a'] is Map);
    }
    final opened = openedAt;
    if (!_firstStateLogged && opened != null && event['a'] is Map) {
      _firstStateLogged = true;
      log.info(
        name,
        'Live states for ${(current.value ?? home.value)?.title} arrived ${opened.elapsedMilliseconds} ms after it opened',
      );
    }
    // The cache only paints the first frame after a restart. States that
    // are new to it are saved soon. Changes to states it has can wait: a
    // power meter reports every few seconds, which is not worth a write
    // to the kiosk's flash each time.
    final soon = event['a'] is Map;
    if (soon && !_cacheWriteSoon) {
      _cacheWrite?.cancel();
      _cacheWrite = null;
    }
    if (_cacheWrite == null) {
      _cacheWriteSoon = soon;
      _cacheWrite = Timer(
        soon ? const Duration(seconds: 5) : const Duration(minutes: 2),
        _writeCache,
      );
    }
  }

  /// Every entity a stored dashboard shows: on its views, in its docks
  /// and in what decides which views show.
  Set<String> get _storedEntityIds => {
    for (final d in dashboards.value.values) ...[
      ...d.dockEntityIds,
      ...d.viewVisibilityEntityIds,
      for (final v in d.views) ...v.entityIds,
    ],
  };

  /// Whether the pending cache write is the one due in a few seconds.
  bool _cacheWriteSoon = false;

  /// The cache as last written, so the same states are not written again.
  String? _cacheWritten;

  /// Writes the state cache now rather than when it is next due.
  @visibleForTesting
  Future<void> saveStateCache() => _writeCache();

  Future<void> _writeCache() async {
    _cacheWrite?.cancel();
    _cacheWrite = null;
    final dir = _dir;
    final ids = _visibleIds;
    if (dir == null) return;
    if (ids.isNotEmpty) {
      _stateCache = {..._stateCache, ...entities.snapshot(ids)};
    }
    // Only what a stored dashboard still shows stays. Entities of cards
    // and dashboards removed since would otherwise be kept and written
    // for good.
    final shown = {...ids, ..._storedEntityIds};
    _stateCache.removeWhere(
      (key, _) => !key.startsWith('template:') && !shown.contains(key),
    );
    // Every template typed in the editor leaves a result: past 100, only
    // the ones watched now stay.
    final cached = [
      for (final k in _stateCache.keys)
        if (k.startsWith('template:')) k,
    ];
    if (cached.length > 100) {
      _stateCache = {
        for (final e in _stateCache.entries)
          if (!e.key.startsWith('template:') ||
              _templates.containsKey(e.key.substring(9)))
            e.key: e.value,
      };
    }
    try {
      final encoded = jsonEncode(_stateCache);
      if (encoded == _cacheWritten) return;
      final file = File('${dir.path}/state_cache.json');
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(encoded);
      await temp.rename(file.path);
      _cacheWritten = encoded;
    } catch (e) {
      log.warn(name, 'Could not save the dashboard state cache: $e');
    }
  }

  final _history =
      <String, ({DateTime at, Future<Map<String, List<HistoryPoint>>> data})>{};

  /// The readings of [ids] over the last [span], from Home Assistant's
  /// history, oldest first, numbers only. Kept two minutes, so cards
  /// drawing the same entities share one fetch. Empty for an entity with no
  /// readings, and for all of them while there is no connection.
  Future<Map<String, List<HistoryPoint>>> history(
    List<String> ids,
    Duration span,
  ) {
    final key = '${[...ids]..sort()}|${span.inMinutes}';
    final kept = _history[key];
    if (kept != null &&
        DateTime.now().difference(kept.at) < const Duration(minutes: 2)) {
      return kept.data;
    }
    final data = _fetchHistory(ids, span);
    _history[key] = (at: DateTime.now(), data: data);
    unawaited(
      data.then((v) {
        if (v.isNotEmpty) _historyDone[key] = (at: DateTime.now(), data: v);
      }),
    );
    return data;
  }

  /// Every entity Home Assistant has, for Start from template, leaving out
  /// the hidden ones, each with the name of its area (its own, or its
  /// device's) and its category: `diagnostic` or `config` for those Home
  /// Assistant files under diagnostics or settings. Null when Home
  /// Assistant cannot be reached.
  Future<
    List<
      ({
        String id,
        String state,
        Map<String, Object?> attributes,
        String? area,
        String? category,
        DateTime? changed,
      })
    >?
  >
  templateEntities() async {
    if (!await socket.open()) {
      socket.close();
      return null;
    }
    try {
      final states = await socket.call({'type': 'get_states'});
      final list = states?['result'];
      if (list is! List) return null;
      final registry = await socket.call({
        'type': 'config/entity_registry/list_for_display',
      });
      final left = <String>{
        if (registry?['result'] case {'entities': final List rows})
          for (final r in rows)
            if (r is Map && r['ei'] is String && r['hb'] == true)
              r['ei'] as String,
      };
      final categoryOf = <String, String>{
        if (registry?['result'] case {'entities': final List rows})
          for (final r in rows)
            if (r is Map && r['ei'] is String && r['ec'] != null)
              r['ei'] as String: r['ec'] == 1 ? 'diagnostic' : 'config',
      };
      // Areas by entity: the entity's own, else its device's.
      final areas = await socket.call({'type': 'config/area_registry/list'});
      final areaName = <String, String>{
        if (areas?['result'] case final List rows)
          for (final a in rows)
            if (a is Map && a['area_id'] is String && a['name'] is String)
              a['area_id'] as String: a['name'] as String,
      };
      final devices = await socket.call({
        'type': 'config/device_registry/list',
      });
      final deviceArea = <String, String>{
        if (devices?['result'] case final List rows)
          for (final d in rows)
            if (d is Map && d['id'] is String && d['area_id'] is String)
              d['id'] as String: d['area_id'] as String,
      };
      final areaOf = <String, String>{
        if (registry?['result'] case {'entities': final List rows})
          for (final r in rows)
            if (r is Map && r['ei'] is String)
              r['ei'] as String: ?areaName[r['ai'] ?? deviceArea[r['di']]],
      };
      return [
        for (final e in list)
          if (e is Map &&
              e['entity_id'] is String &&
              !left.contains(e['entity_id']))
            (
              id: e['entity_id'] as String,
              state: '${e['state'] ?? ''}',
              attributes: e['attributes'] is Map
                  ? (e['attributes'] as Map).cast<String, Object?>()
                  : const <String, Object?>{},
              area: areaOf[e['entity_id']],
              category: categoryOf[e['entity_id']],
              changed: DateTime.tryParse('${e['last_changed'] ?? ''}'),
            ),
      ];
    } finally {
      socket.close();
    }
  }

  /// The entity of each kiosk that is to it what [entityId] is to its own,
  /// by fleet id: every kiosk's Battery for one kiosk's Battery. Empty for
  /// an entity that belongs to no kiosk of the fleet, or when Home
  /// Assistant cannot be reached.
  Future<Map<String, String>> ownEntities(String entityId) async {
    if (!await socket.open()) {
      socket.close();
      return const {};
    }
    try {
      final (devices, entities) = await (
        socket.call({'type': 'config/device_registry/list'}),
        socket.call({'type': 'config/entity_registry/list'}),
      ).wait;
      return kioskOwnEntities(
        entityId,
        devices: devices?['result'],
        entities: entities?['result'],
        kiosks: kioskHosts(),
      );
    } catch (e) {
      log.warn(name, 'Could not read the entities of the kiosks: $e');
      return const {};
    } finally {
      socket.close();
    }
  }

  Set<String>? _entityIds;
  DateTime? _entityIdsAt;
  Future<Set<String>?>? _entityIdsAsked;

  /// Every entity ID Home Assistant has, for the code editor to say which
  /// typed one it does not know. Asked at most every two minutes while it
  /// is wanted. Null when Home Assistant has never answered.
  Future<Set<String>?> entityIds() {
    final at = _entityIdsAt;
    if (_entityIds != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 2)) {
      return Future.value(_entityIds);
    }
    return _entityIdsAsked ??= _askEntityIds().whenComplete(
      () => _entityIdsAsked = null,
    );
  }

  Future<Set<String>?> _askEntityIds() async {
    try {
      if (!await socket.open()) return _entityIds;
      final states = await socket.call({'type': 'get_states'});
      if (states?['result'] case final List list) {
        _entityIds = {
          for (final e in list)
            if (e is Map && e['entity_id'] is String) e['entity_id'] as String,
        };
        _entityIdsAt = DateTime.now();
      }
    } catch (_) {
      // The last answer stands.
    } finally {
      socket.close();
    }
    return _entityIds;
  }

  /// A path for a new dashboard called [title], free among the stored ones.
  String newPath(String title) => _newPath(title);

  /// What [history] last brought for [ids] over [span], while it is under
  /// two minutes old, so a card drawn again draws its lines at once.
  Map<String, List<HistoryPoint>>? historyNow(List<String> ids, Duration span) {
    final kept = _historyDone['${[...ids]..sort()}|${span.inMinutes}'];
    if (kept == null ||
        DateTime.now().difference(kept.at) >= const Duration(minutes: 2)) {
      return null;
    }
    return kept.data;
  }

  final _historyDone =
      <String, ({DateTime at, Map<String, List<HistoryPoint>> data})>{};

  final _stateHistory =
      <
        String,
        ({DateTime at, Future<List<({DateTime at, String state})>> data})
      >{};

  /// The states [id] was in over the last [span], from Home Assistant's
  /// history, oldest first, each with when it began: what a Mini graph
  /// shades its graph by. Kept two minutes, as [history] is, and empty
  /// while there is no connection.
  Future<List<({DateTime at, String state})>> stateHistory(
    String id,
    Duration span,
  ) {
    final key = '$id|${span.inMinutes}';
    final kept = _stateHistory[key];
    if (kept != null &&
        DateTime.now().difference(kept.at) < const Duration(minutes: 2)) {
      return kept.data;
    }
    final data = _fetchStateHistory(id, span, key);
    _stateHistory[key] = (at: DateTime.now(), data: data);
    return data;
  }

  Future<List<({DateTime at, String state})>> _fetchStateHistory(
    String id,
    Duration span,
    String key,
  ) async {
    final end = DateTime.now().toUtc();
    final reply = await socket.call({
      'type': 'history/history_during_period',
      'start_time': end.subtract(span).toIso8601String(),
      'end_time': end.toIso8601String(),
      'entity_ids': [id],
      'minimal_response': true,
      'no_attributes': true,
      'significant_changes_only': false,
    }, timeout: const Duration(seconds: 20));
    final result = reply?['result'];
    if (result is! Map) {
      // Not kept, so the next ask fetches again.
      unawaited(_stateHistory.remove(key)?.data);
      return const [];
    }
    return [
      for (final row in (result[id] as List?) ?? const [])
        if (row case {'s': final Object s, 'lu': final num at})
          (
            at: DateTime.fromMillisecondsSinceEpoch((at * 1000).round()),
            state: '$s',
          ),
    ];
  }

  /// The history of [id] over [range] for its more info, asked the way
  /// Home Assistant's own more info asks: a sensor it keeps statistics of
  /// by those, in rows of five minutes over a day and of an hour over more,
  /// and anything else by its states. Null while Home Assistant does not
  /// answer.
  Future<HistoryAnswer?> entityHistory(String id, HistoryRange range) async {
    final s = entities[id];
    final kind = historyKindOf(id, s);
    final now = DateTime.now();
    final start = range.start(now).toUtc().toIso8601String();
    final end = now.toUtc().toIso8601String();
    var longTerm = false;
    if (historyKeepsStatistics(s)) {
      final (about, stats) = await (
        socket.call({
          'type': 'recorder/get_statistics_metadata',
          'statistic_ids': [id],
        }, timeout: const Duration(seconds: 20)),
        socket.call({
          'type': 'recorder/statistics_during_period',
          'start_time': start,
          'end_time': end,
          'statistic_ids': [id],
          'period': range == HistoryRange.day ? '5minute' : 'hour',
          'types': kind == HistoryKind.meter
              ? ['state', 'mean']
              : ['mean', 'min', 'max'],
        }, timeout: const Duration(seconds: 30)),
      ).wait;
      if (about == null || stats == null) return null;
      longTerm = switch (about['result']) {
        final List list => list.isNotEmpty,
        _ => false,
      };
      final rows = HistoryAnswer.statsOf(switch (stats['result']) {
        final Map result => result[id],
        _ => null,
      });
      if (rows.isNotEmpty) {
        return HistoryAnswer(stats: rows, longTerm: longTerm);
      }
    }
    // The states a month back are gone.
    if (range == HistoryRange.month) return HistoryAnswer(longTerm: longTerm);
    // What a thermostat measured and an event's type are attributes.
    final whole = kind == HistoryKind.climate || id.startsWith('event.');
    final reply = await socket.call({
      'type': 'history/history_during_period',
      'start_time': start,
      'end_time': end,
      'entity_ids': [id],
      'minimal_response': !whole,
      'no_attributes': !whole,
      'significant_changes_only': false,
    }, timeout: const Duration(seconds: 30));
    final result = reply?['result'];
    if (result is! Map) return null;
    return HistoryAnswer(
      rows: HistoryAnswer.rowsOf(result[id]),
      longTerm: longTerm,
    );
  }

  Future<Map<String, List<HistoryPoint>>> _fetchHistory(
    List<String> ids,
    Duration span,
  ) async {
    final end = DateTime.now().toUtc();
    final reply = await socket.call({
      'type': 'history/history_during_period',
      'start_time': end.subtract(span).toIso8601String(),
      'end_time': end.toIso8601String(),
      'entity_ids': ids,
      'minimal_response': true,
      'no_attributes': true,
      'significant_changes_only': false,
    }, timeout: const Duration(seconds: 20));
    final result = reply?['result'];
    if (result is! Map) {
      // Not kept, so the next ask fetches again.
      _history.clear();
      return const {};
    }
    return {
      for (final id in ids)
        id: [
          for (final row in (result[id] as List?) ?? const [])
            if (row case {'s': final Object s, 'lu': final num at})
              if (double.tryParse('$s') case final value?)
                (
                  at: DateTime.fromMillisecondsSinceEpoch((at * 1000).round()),
                  value: value,
                ),
        ],
    };
  }

  /// What [statistic] last brought for [entity]'s [type] over [period],
  /// while it is under five minutes old, so a card drawn again shows its
  /// number at once. Null when there is none to show yet.
  ({double? value})? statisticNow(
    String entity,
    String type,
    Map<String, Object?> period,
  ) {
    final kept = _statistics[_statisticKey(entity, type, period)];
    if (kept == null ||
        DateTime.now().difference(kept.at) >= const Duration(minutes: 5)) {
      return null;
    }
    return (value: kept.value);
  }

  static String _statisticKey(
    String entity,
    String type,
    Map<String, Object?> period,
  ) => '$entity|$type|${jsonEncode(period)}';

  final _statistics = <String, ({DateTime at, double? value})>{};

  /// [entity]'s [type] (`mean`, `min`, `max` or `change`) over [period],
  /// from Home Assistant's long term statistics, as its statistic card
  /// asks for it: [period] holds a `calendar` period, such as
  /// `{calendar: {period: day, offset: -1}}` for yesterday, a
  /// `fixed_period` or a `rolling_window`. The value is null when Home
  /// Assistant has no such statistic for the entity. The answer itself is
  /// null while Home Assistant does not answer.
  Future<({double? value})?> statistic(
    String entity,
    String type,
    Map<String, Object?> period,
  ) async {
    final reply = await socket.call({
      'type': 'recorder/statistic_during_period',
      'statistic_id': entity,
      'types': [type],
      for (final key in const ['calendar', 'fixed_period', 'rolling_window'])
        if (period[key] is Map) key: period[key],
    }, timeout: const Duration(seconds: 20));
    final result = reply?['result'];
    if (reply?['success'] == false || result is! Map) return null;
    final value = switch (result[type]) {
      final num n when n.isFinite => n.toDouble(),
      _ => null,
    };
    // A few cards at most ask, and each key is asked again every five
    // minutes: old answers are let go so the list stays small.
    final now = DateTime.now();
    _statistics.removeWhere(
      (_, kept) => now.difference(kept.at) > const Duration(minutes: 30),
    );
    _statistics[_statisticKey(entity, type, period)] = (at: now, value: value);
    return (value: value);
  }

  final _energyPeriods = <String, ({DateTime at, EnergyPeriod data})>{};

  /// What [energyPeriod] last brought for [config]'s Energy flow card,
  /// while it is under five minutes old, so a card drawn again shows its
  /// numbers at once. Null when there is none to show yet.
  EnergyPeriod? energyPeriodNow(Map<String, Object?> config) {
    final kept = _energyPeriods[energyPeriodQuestion(config)];
    if (kept == null ||
        DateTime.now().difference(kept.at) >= const Duration(minutes: 5)) {
      return null;
    }
    return kept.data;
  }

  /// Home Assistant's Energy settings, as `energy/get_prefs` gives them.
  /// Empty when none were ever saved, and null while Home Assistant does
  /// not answer.
  Future<Map<Object?, Object?>?> energyPrefs() async {
    final reply = await socket.call({'type': 'energy/get_prefs'});
    if (reply == null) return null;
    // Home Assistant answers with an error until its Energy settings
    // were saved once.
    return switch (reply['result']) {
      final Map result when reply['success'] != false => result,
      _ => const <Object?, Object?>{},
    };
  }

  /// What the meters of [config]'s Energy flow card did over its period,
  /// from Home Assistant's long term statistics, asked the way Home
  /// Assistant's energy cards ask: the change of every meter in rows of
  /// an hour, a day or a month, with energy in kWh, and the fossil part
  /// of what the grid gave. The meters are the card's own, or those of
  /// Home Assistant's Energy settings. Null for a card with no period
  /// and while Home Assistant does not answer.
  Future<EnergyPeriod?> energyPeriod(Map<String, Object?> config) async {
    final period = energyPeriodOf(config);
    if (period == null) return null;
    Map<Object?, Object?>? prefs;
    if (energySourceOf(config) == 'energy') {
      prefs = await energyPrefs();
      if (prefs == null) return null;
    }
    final meters = energyMetersOf(config, prefs: prefs);
    final now = DateTime.now();
    final range = energyPeriodRange(period, now);
    final ids = meters.ids.toList();
    var data = EnergyPeriod(meters: meters);
    if (range != null && ids.isNotEmpty) {
      final start = range.start.toUtc().toIso8601String();
      final end = range.end.toUtc().toIso8601String();
      final bucket = energyBucketOf(range.start, range.end);
      final (stats, about, fossil) = await (
        socket.call({
          'type': 'recorder/statistics_during_period',
          'start_time': start,
          'end_time': end,
          'statistic_ids': ids,
          'period': bucket,
          'units': {'energy': 'kWh'},
          'types': ['change'],
        }, timeout: const Duration(seconds: 30)),
        socket.call({
          'type': 'recorder/get_statistics_metadata',
          'statistic_ids': ids,
        }, timeout: const Duration(seconds: 20)),
        meters.fossil == null || meters.fromGrid.isEmpty
            ? Future<Map?>.value()
            : socket.call({
                'type': 'energy/fossil_energy_consumption',
                'start_time': start,
                'end_time': end,
                'energy_statistic_ids': meters.fromGrid,
                'co2_statistic_id': meters.fossil,
                'period': bucket,
              }, timeout: const Duration(seconds: 30)),
      ).wait;
      final result = stats?['result'];
      if (stats?['success'] == false || result is! Map) return null;
      data = EnergyPeriod(
        meters: meters,
        rows: {
          for (final id in ids)
            if (result[id] case final List rows)
              id: {
                for (final row in rows)
                  if (row case {
                    'start': final num at,
                    'change': final num change,
                  } when change.isFinite)
                    at.round(): change.toDouble(),
              },
        },
        energy: {
          if (about?['result'] case final List list)
            for (final one in list)
              if (one case {
                'statistic_id': final String id,
                'unit_class': 'energy',
              })
                id,
        },
        units: {
          if (about?['result'] case final List list)
            for (final one in list)
              if (one case {
                'statistic_id': final String id,
              } when one['unit_class'] != 'energy')
                if (one['display_unit_of_measurement'] ??
                        one['statistics_unit_of_measurement']
                    case final String unit when unit.isNotEmpty)
                  id: unit,
        },
        fossil: switch (fossil?['result']) {
          final Map parts when fossil?['success'] != false =>
            parts.values.whereType<num>().fold<double>(0, (a, b) => a + b),
          _ => null,
        },
        current: !now.isBefore(range.start) && now.isBefore(range.end),
      );
    }
    // A few cards at most ask, and each is asked again every five
    // minutes: old answers are let go so the list stays small.
    _energyPeriods.removeWhere(
      (_, kept) => now.difference(kept.at) > const Duration(minutes: 30),
    );
    _energyPeriods[energyPeriodQuestion(config)] = (at: now, data: data);
    return data;
  }

  /// Where each of [ids] was over the last [span], oldest first, from
  /// Home Assistant's history of their `latitude` and `longitude`, for a
  /// Map card's trails. Points in a row at the same spot are one. Empty
  /// when Home Assistant does not answer.
  Future<Map<String, List<({double lat, double lon})>>> locationHistory(
    List<String> ids,
    Duration span,
  ) async {
    if (ids.isEmpty) return const {};
    final end = DateTime.now().toUtc();
    final reply = await socket.call({
      'type': 'history/history_during_period',
      'start_time': end.subtract(span).toIso8601String(),
      'end_time': end.toIso8601String(),
      'entity_ids': ids,
      // The positions are attributes, so the rows carry them.
      'minimal_response': false,
      'no_attributes': false,
      'significant_changes_only': false,
    }, timeout: const Duration(seconds: 20));
    final result = reply?['result'];
    if (result is! Map) return const {};
    num? number(Object? v) => v is num ? v : num.tryParse('${v ?? ''}');
    return {
      for (final id in ids)
        id: () {
          final points = <({double lat, double lon})>[];
          for (final row in (result[id] as List?) ?? const []) {
            if (row is! Map || row['a'] is! Map) continue;
            final a = row['a'] as Map;
            final lat = number(a['latitude']), lon = number(a['longitude']);
            if (lat == null || lon == null) continue;
            final p = (lat: lat.toDouble(), lon: lon.toDouble());
            if (points.isEmpty || points.last != p) points.add(p);
          }
          return points;
        }(),
    };
  }

  final _forecasts =
      <String, ({ValueNotifier<List<Map>?> value, int handle, int refs})>{};

  /// The `twice_daily` subscription of each forecast whose entity has no
  /// daily one, or the `hourly` one where it has neither, by entity.
  final _forecastHalves = <String, int>{};

  /// The weather entities whose forecast Home Assistant refused for now,
  /// as one that is not loaded yet, and which are asked for again.
  final _forecastWaiting = <String>{};

  /// When each forecast no card watches any more was let go. It is kept
  /// two minutes, so a card drawn again shows its days at once, and
  /// dropped by [_dropOldForecasts].
  final _forecastLetGo = <String, DateTime>{};

  /// The Home Assistant templates cards watch, by [templateKey]: the last
  /// result, the subscription and how many cards watch it.
  final _templates =
      <
        String,
        ({ValueNotifier<TemplateResult?> value, int handle, int refs})
      >{};

  /// When each template no card watches any more was let go. Kept two
  /// minutes, as a forecast is.
  final _templateLetGo = <String, DateTime>{};

  /// What Home Assistant is asked for each watched template, by
  /// [templateKey], to ask it again in [refreshTemplate].
  final _templateAsks =
      <
        String,
        ({
          Map<String, Object?> message,
          void Function(Map event) onEvent,
          void Function(String error, [String? code]) onError,
        })
      >{};

  /// The watched templates that read the time, by [templateKey], as Home
  /// Assistant says with each result. It renders those once a minute on
  /// its own.
  final _clockTemplates = <String>{};

  /// The key a template is watched and cached by: the template and the
  /// variables it renders with.
  static String templateKey(String template, Map<String, Object?> variables) =>
      sha1
          .convert(utf8.encode(jsonEncode([template, variables])))
          .toString()
          .substring(0, 16);

  /// [template] rendered by Home Assistant with [variables], as its
  /// `render_template` sends it, kept current while watched: Home
  /// Assistant renders it again when an entity it reads changes, or each
  /// minute for one that reads the time. The last result shows at once
  /// from the state cache while the first one is on its way. Each watch
  /// is ended with [releaseTemplate] and the same key.
  ValueListenable<TemplateResult?> watchTemplate(
    String template,
    Map<String, Object?> variables,
  ) {
    final key = templateKey(template, variables);
    _templateLetGo.remove(key);
    final kept = _templates[key];
    if (kept != null) {
      _templates[key] = (
        value: kept.value,
        handle: kept.handle,
        refs: kept.refs + 1,
      );
      return kept.value;
    }
    final cached = _stateCache['template:$key'];
    final value = ValueNotifier<TemplateResult?>(
      cached is String ? TemplateResult(cached) : null,
    );
    void set(TemplateResult r) {
      if (value.value == r) return;
      value.value = r;
      // Saved with the next write of the entities' states.
      if (r.error == null) {
        _stateCache['template:$key'] = r.text;
      }
    }

    final message = <String, Object?>{
      'type': 'render_template',
      'template': template,
      'variables': variables,
      'strict': false,
      'report_errors': true,
    };
    void onEvent(Map event) {
      if (event.containsKey('result')) {
        final listeners = event['listeners'];
        if (listeners is Map && listeners['time'] == true) {
          _clockTemplates.add(key);
        } else {
          _clockTemplates.remove(key);
        }
        set(TemplateResult(templateText(event['result'])));
      } else if (event['error'] != null &&
          '${event['level'] ?? 'ERROR'}' == 'ERROR') {
        set(
          TemplateResult(value.value?.text ?? '', error: '${event['error']}'),
        );
      }
    }

    void onError(String error, [String? _]) =>
        set(TemplateResult(value.value?.text ?? '', error: error));
    final handle = socket.subscribe(message, onEvent, onError: onError);
    _templates[key] = (value: value, handle: handle, refs: 1);
    _templateAsks[key] = (message: message, onEvent: onEvent, onError: onError);
    return value;
  }

  /// Has Home Assistant render the watched template keyed [key] again
  /// now, for a card with a refresh interval of its own. Only a template
  /// that reads the time is asked again: any other one changes with the
  /// entities it reads, which Home Assistant already sends at once. Home
  /// Assistant has no call that renders a watched template again, so the
  /// template is subscribed to anew and the subscription before it
  /// closed.
  void refreshTemplate(String key) {
    final kept = _templates[key];
    final ask = _templateAsks[key];
    if (kept == null || ask == null || kept.refs == 0) return;
    if (!_clockTemplates.contains(key) || !socket.connected.value) return;
    // The new one first: closing the only subscription would let the
    // connection go.
    final handle = socket.subscribe(
      ask.message,
      ask.onEvent,
      onError: ask.onError,
    );
    socket.unsubscribe(kept.handle);
    _templates[key] = (value: kept.value, handle: handle, refs: kept.refs);
  }

  /// Ends one watch of the template [watchTemplate] keyed [key].
  void releaseTemplate(String key) {
    final kept = _templates[key];
    if (kept == null) return;
    if (kept.refs > 1) {
      _templates[key] = (
        value: kept.value,
        handle: kept.handle,
        refs: kept.refs - 1,
      );
      return;
    }
    // The last watch: kept two minutes, swept with the forecasts.
    _templates[key] = (value: kept.value, handle: kept.handle, refs: 0);
    _templateLetGo[key] = DateTime.now();
  }

  void _dropOldTemplates() {
    final now = DateTime.now();
    for (final MapEntry(key: key, value: at) in [..._templateLetGo.entries]) {
      if (now.difference(at) < const Duration(minutes: 2)) continue;
      _templateLetGo.remove(key);
      final kept = _templates.remove(key);
      _templateAsks.remove(key);
      _clockTemplates.remove(key);
      if (kept == null) continue;
      socket.unsubscribe(kept.handle);
      kept.value.dispose();
    }
  }

  void _dropOldForecasts() {
    final now = DateTime.now();
    for (final MapEntry(key: entity, value: at) in [
      ..._forecastLetGo.entries,
    ]) {
      if (now.difference(at) < const Duration(minutes: 2)) continue;
      _forecastLetGo.remove(entity);
      _forecastWaiting.remove(entity);
      final kept = _forecasts.remove(entity);
      if (kept == null) continue;
      socket.unsubscribe(kept.handle);
      final halves = _forecastHalves.remove(entity);
      if (halves != null) socket.unsubscribe(halves);
      kept.value.dispose();
    }
  }

  /// The daily forecast of weather entity [entity], as Home Assistant's
  /// `weather/subscribe_forecast` sends it, kept current while watched.
  /// Each watch is ended with [releaseForecast].
  ///
  /// An entity with no daily forecast, as the National Weather Service's,
  /// gives its `twice_daily` one as days through [foldTwiceDaily] (issue
  /// #1823), and one with neither, as OpenWeatherMap's free forecast, its
  /// `hourly` one through [foldHourly]. Home Assistant refuses the daily
  /// subscription for it, and the refusal opens the next. The daily one
  /// stays asked for on every reconnect.
  ///
  /// Any other refusal is for now, as for an entity that is not loaded yet
  /// after Home Assistant restarted: the same forecast is asked for again
  /// until the entity is there (issue #2271).
  ValueListenable<List<Map>?> watchForecast(String entity) {
    _forecastLetGo.remove(entity);
    final kept = _forecasts[entity];
    if (kept != null) {
      _forecasts[entity] = (
        value: kept.value,
        handle: kept.handle,
        refs: kept.refs + 1,
      );
      return kept.value;
    }
    final value = ValueNotifier<List<Map>?>(null);
    late final int handle;
    handle = socket.subscribe(
      {
        'type': 'weather/subscribe_forecast',
        'entity_id': entity,
        'forecast_type': 'daily',
      },
      (event) {
        final list = event['forecast'];
        if (list is! List) return;
        _forecastWaiting.remove(entity);
        final halves = _forecastHalves.remove(entity);
        if (halves != null) socket.unsubscribe(halves);
        value.value = [
          for (final f in list)
            if (f is Map) f,
        ];
      },
      onError: (error, [code]) {
        if (_forecasts[entity]?.value != value) return;
        if (code != forecastNotSupported) {
          _askForecastAgain(entity, handle, error);
          return;
        }
        _forecastHalves[entity] ??= _watchFolded(entity, value, 'twice_daily');
      },
    );
    _forecasts[entity] = (value: value, handle: handle, refs: 1);
    return value;
  }

  /// Asks for [entity]'s refused forecast subscription [handle] again after
  /// a wait, and says so in the log once until the forecast arrives.
  void _askForecastAgain(String entity, int handle, String error) {
    if (_forecastWaiting.add(entity)) {
      log.warn(
        name,
        'Home Assistant gave no forecast for $entity yet, asking again '
        'until it does: $error',
      );
    }
    socket.askAgain(handle);
  }

  /// Opens [entity]'s forecast of [type], `twice_daily` or `hourly`, whose
  /// days go to [value]. A refused twice daily one opens the hourly one in
  /// its place. A refused hourly one ends with nothing open, so the next
  /// reconnect starts over from the daily forecast. One refused for now is
  /// asked for again, as the daily one is.
  int _watchFolded(
    String entity,
    ValueNotifier<List<Map>?> value,
    String type,
  ) {
    late final int handle;
    handle = socket.subscribe(
      {
        'type': 'weather/subscribe_forecast',
        'entity_id': entity,
        'forecast_type': type,
      },
      (event) {
        final days = forecastDays(type, event['forecast']);
        if (days is! List<Map>) return;
        _forecastWaiting.remove(entity);
        value.value = days;
      },
      onError: (error, [code]) {
        if (_forecastHalves[entity] != handle) return;
        if (code != forecastNotSupported) {
          _askForecastAgain(entity, handle, error);
          return;
        }
        socket.unsubscribe(handle);
        if (type == 'twice_daily' && _forecasts[entity]?.value == value) {
          _forecastHalves[entity] = _watchFolded(entity, value, 'hourly');
        } else {
          _forecastHalves.remove(entity);
        }
      },
    );
    return handle;
  }

  void releaseForecast(String entity) {
    final kept = _forecasts[entity];
    if (kept == null) return;
    if (kept.refs > 1) {
      _forecasts[entity] = (
        value: kept.value,
        handle: kept.handle,
        refs: kept.refs - 1,
      );
      return;
    }
    // The last watch: kept two minutes before it is dropped.
    _forecasts[entity] = (value: kept.value, handle: kept.handle, refs: 0);
    _forecastLetGo[entity] = DateTime.now();
  }

  /// Home Assistant's name for an entity attribute in the app's language,
  /// such as "Current position", or [fallback].
  String attributeName(String domain, String attribute, String fallback) =>
      words
          .value['component.$domain.entity_component._.state_attributes.$attribute.name'] ??
      fallback;

  /// Home Assistant's word for an attribute's value in the app's language,
  /// such as "Heating" for a thermostat's `hvac_action`, or [value] itself
  /// tidied up.
  String attributeWord(String domain, String attribute, String value) =>
      words
          .value['component.$domain.entity_component._.state_attributes.$attribute.state.$value'] ??
      (value.isEmpty
          ? value
          : value[0].toUpperCase() + value.substring(1).replaceAll('_', ' '));

  /// Home Assistant's name for a service ("Turn off") or one of its fields
  /// ("Color temperature") in the app's language, or [fallback].
  String serviceName(
    String domain,
    String service,
    String fallback, {
    String? field,
  }) =>
      words.value[field == null
          ? 'component.$domain.services.$service.name'
          : 'component.$domain.services.$service.fields.$field.name'] ??
      fallback;

  /// The entity registry entry of [entityId] as Home Assistant holds it
  /// now, with its options: a light's favorite colors are among them. Null
  /// for an entity the registry does not hold or when it cannot be read.
  /// Callers that ask at the same moment share one request.
  Future<Map<String, Object?>?> registryEntry(String entityId) =>
      _entryRequests[entityId] ??= () async {
        try {
          final entry = await socket.call({
            'type': 'config/entity_registry/get',
            'entity_id': entityId,
          });
          final e = entry?['success'] == true ? entry!['result'] : null;
          return e is Map ? e.cast<String, Object?>() : null;
        } finally {
          unawaited(_entryRequests.remove(entityId));
        }
      }();

  final _entryRequests = <String, Future<Map<String, Object?>?>>{};

  /// The rooms the vacuum [entityId] can be sent to clean with
  /// `vacuum.clean_area`: the areas mapped to its segments in its settings
  /// in Home Assistant (the entity's `options.vacuum.area_mapping`), in the
  /// order Home Assistant lists its areas. None for a vacuum with no area
  /// mapped, and null when Home Assistant cannot be asked.
  Future<List<VacuumRoom>?> vacuumRooms(String entityId) async {
    final entry = await registryEntry(entityId);
    if (entry == null) return null;
    final mapped = switch (entry['options']) {
      {'vacuum': {'area_mapping': final Map mapping}} => mapping,
      _ => const <Object?, Object?>{},
    };
    if (mapped.isEmpty) return const [];
    final list = await socket.call({'type': 'config/area_registry/list'});
    final areas = list?['success'] == false ? null : list?['result'];
    if (areas is! List) return null;
    return [
      for (final a in areas)
        if (a is Map && mapped.containsKey(a['area_id']))
          (
            id: '${a['area_id']}',
            name: '${a['name'] ?? a['area_id']}',
            icon: a['icon'] is String ? a['icon'] as String : null,
          ),
    ];
  }

  /// Which of [entityIds] are hidden in Home Assistant, by the person or
  /// by an integration, as a group's members are when it hides them. None
  /// when the registry cannot be read.
  Future<Set<String>> hiddenEntities(List<String> entityIds) async {
    if (entityIds.isEmpty) return const {};
    final entries = await socket.call({
      'type': 'config/entity_registry/get_entries',
      'entity_ids': entityIds,
    });
    final r = entries?['success'] == true ? entries!['result'] : null;
    return {
      if (r is Map)
        for (final e in r.entries)
          if (e.value case {'hidden_by': final String _}) '${e.key}',
    };
  }

  /// The name of the area [entityId] is in, its own or its device's, from
  /// Home Assistant's registries. Null when it has none or they cannot be
  /// read. The registries are read once a session.
  Future<String?> areaName(String entityId) async {
    if (!_entityAreas.containsKey(entityId)) {
      final e = await registryEntry(entityId);
      if (e == null) return null;
      String? area = e['area_id'] as String?;
      final device = e['device_id'] as String?;
      if (area == null && device != null) {
        if (_deviceAreas == null) {
          final list = await socket.call({
            'type': 'config/device_registry/list',
          });
          final r = list?['result'];
          if (r is! List) return null;
          _deviceAreas = {
            for (final d in r)
              if (d is Map && d['id'] is String)
                d['id'] as String: d['area_id'] as String?,
          };
        }
        area = _deviceAreas![device];
      }
      _entityAreas[entityId] = area;
    }
    final area = _entityAreas[entityId];
    if (area == null) return null;
    if (_areas == null) {
      final list = await socket.call({'type': 'config/area_registry/list'});
      final r = list?['result'];
      if (r is! List) return null;
      _areas = {
        for (final a in r)
          if (a is Map && a['area_id'] is String)
            a['area_id'] as String: '${a['name'] ?? a['area_id']}',
      };
    }
    return _areas![area];
  }

  /// A short fingerprint of [d]'s document, which a remote edit names so
  /// a stale one is refused rather than merged.
  static String dashboardRev(NativeDashboard d) => sha1
      .convert(utf8.encode(jsonEncode(d.toJson())))
      .toString()
      .substring(0, 12);

  /// The paths the stored dashboards hold.
  Set<String> get _paths => {for (final d in dashboards.value.values) d.path};

  /// A new dashboard path from [title], free among the stored ones.
  String _newPath(String title) {
    final slug = dashboardSlug(title);
    return uniqueDashboardPath(slug.isEmpty ? 'dashboard' : slug, _paths);
  }

  /// The states [entityId] can have, each with its word in the app's
  /// language, for a visibility condition to pick from: its `options` (a
  /// select, an enum sensor), else the states Home Assistant names for its
  /// domain and device class, with the state it has now, unavailable and
  /// unknown. Empty for an entity whose states are free, such as a
  /// temperature. The editors also take a state typed by hand.
  List<(String, String)> knownStates(String entityId) {
    final dot = entityId.indexOf('.');
    if (dot <= 0) return const [];
    final domain = entityId.substring(0, dot);
    final e = entities[entityId];
    final deviceClass = e?.deviceClass;
    final found = <String>[];
    final options = e?.attributes['options'];
    if (options is List && options.isNotEmpty) {
      found.addAll([for (final o in options) '$o']);
    } else {
      final pattern = RegExp(
        '^component\\.${RegExp.escape(domain)}\\.entity_component\\.'
        '([a-z0-9_]+)\\.state\\.([a-z0-9_]+)\$',
      );
      for (final key in words.value.keys) {
        final m = pattern.firstMatch(key);
        if (m == null) continue;
        if (m.group(1) != '_' && m.group(1) != deviceClass) continue;
        if (!found.contains(m.group(2))) found.add(m.group(2)!);
      }
    }
    if (found.isEmpty) return const [];
    // The state it has now, which the list may not name: a template
    // sensor's own word, say.
    final now = e?.state;
    if (now != null && now.isNotEmpty && !found.contains(now)) found.add(now);
    for (final s in const ['unavailable', 'unknown']) {
      if (!found.contains(s)) found.add(s);
    }
    return [
      for (final s in found)
        (s, stateWord(domain, s, deviceClass: deviceClass)),
    ];
  }

  /// A Home Assistant state word in the app's language: "On", "Closed".
  String stateWord(String domain, String state, {String? deviceClass}) {
    final w = words.value;
    if (deviceClass != null) {
      final byClass =
          w['component.$domain.entity_component.$deviceClass.state.$state'];
      if (byClass != null) return byClass;
    }
    return w['component.$domain.entity_component._.state.$state'] ??
        (state.isEmpty
            ? state
            : state[0].toUpperCase() + state.substring(1).replaceAll('_', ' '));
  }

  /// The service a toggle calls on a vacuum in state [s]: `start`, or for
  /// one that cleans `return_to_base`, or `stop` when it supports no
  /// return (Home Assistant's RETURN_HOME bit, 16).
  static String _vacuumToggle(EntityState? s) {
    if (s?.state != 'cleaning' && s?.state != 'on') return 'start';
    final features = s?.attributes['supported_features'];
    return features is num && features.toInt() & 16 == 0
        ? 'stop'
        : 'return_to_base';
  }

  /// Runs a card action: Home Assistant's `tap_action` shapes, `ks://`
  /// links for navigate and url, and `kiosk-action`, which runs the
  /// Kiosk Satellite action in `kiosk_action` as a gesture does.
  /// Runs a card's [action], answering false when it was a call that did
  /// not reach Home Assistant, so a control can put back what it showed.
  /// An action with `confirmation` asks first and runs on Confirm. A
  /// question refused answers false too.
  ///
  /// [transition] is the `transition` of the card the action comes from,
  /// in seconds. A light it toggles or calls takes that long to change,
  /// or [lightTransitionDefault] with none, and the more info it opens
  /// keeps it for its own controls ([withLightTransition]).
  Future<bool> runAction(
    Map<String, Object?> action, {
    String? entity,
    num? transition,
  }) async {
    // An action that asks nothing starts at once, as it always did.
    if (_asks(action) && !await _confirmed(action)) return false;
    switch (action['action']) {
      case 'toggle':
        if (entity == null) return true;
        final domain = entity.split('.').first;
        final (d, s) = switch (domain) {
          'script' => ('script', 'turn_on'),
          'scene' => ('scene', 'turn_on'),
          'button' || 'input_button' => (domain, 'press'),
          'lock' =>
            entities[entity]?.state == 'locked'
                ? ('lock', 'unlock')
                : ('lock', 'lock'),
          // A vacuum has no toggle in Home Assistant: it starts, and one
          // that cleans goes back to its dock, or stops where it has none.
          'vacuum' => ('vacuum', _vacuumToggle(entities[entity])),
          // A light's own toggle, which takes the seconds it fades over.
          'light' => ('light', 'toggle'),
          _ => ('homeassistant', 'toggle'),
        };
        final ok = await socket.callService(
          d,
          s,
          data: d == 'light'
              ? withLightTransition(const {}, transition)
              : const {},
          target: {'entity_id': entity},
        );
        _reached(ok);
        return ok;
      case 'perform-action' || 'call-service':
        final name = '${action['perform_action'] ?? action['service'] ?? ''}';
        final dot = name.indexOf('.');
        if (dot <= 0) return true;
        final target = action['target'];
        final domain = name.substring(0, dot);
        final service = name.substring(dot + 1);
        final data = action['data'] is Map
            ? (action['data'] as Map).cast<String, Object?>()
            : const <String, Object?>{};
        final ok = await socket.callService(
          domain,
          service,
          data: domain == 'light' && lightTransitionServices.contains(service)
              ? withLightTransition(data, transition)
              : data,
          target: target is Map && target.isNotEmpty
              ? target.cast<String, Object?>()
              : null,
        );
        _reached(ok);
        return ok;
      // A Kiosk Satellite action, as a gesture runs it.
      case 'kiosk-action':
        final kiosk = action['kiosk_action'];
        if (kiosk is Map && kiosk['type'] != null) {
          await _runKioskLink(kiosk.cast<String, Object?>());
        }
      // The kiosk's own player, as the Mini media player card steers it.
      case 'player':
        await _player(action);
      // What a tap on a text or a number does unless the card says
      // otherwise (see [defaultTapKind]).
      case 'edit-value':
        if (entity == null) return true;
        return editValue(entity, title: textOf(action['title']));
      // `history` is more info on the entity's history.
      case 'more-info' || 'history':
        final id = textOf(action['entity']) ?? entity;
        if (id != null) {
          showMoreInfo(
            id,
            opens: textOf(action['cover_opens']),
            transition: transition,
            history: action['action'] == 'history',
          );
        }
      // A plugin card's own popup: `card` is the card's settings, which
      // the card's template or its default tap put there. `let` is what
      // the template gives the popup.
      case 'popup':
        if (action['card'] case final Map card) {
          openCardPopup(
            card.cast<String, Object?>(),
            let: action['let'] is Map ? action['let'] as Map : null,
          );
        }
      case 'navigate':
        final path = '${action['navigation_path'] ?? ''}';
        // `#` and a name opens that Popup card.
        if (path.startsWith('#')) {
          openPopup(path);
          return true;
        }
        // A dashboard's link with `#` and a name opens that dashboard's
        // popup over this one.
        if (popupLinkTarget(path) case final target?) {
          final host = target.split('#').first.trim().toLowerCase();
          if (!_mayOpen(host)) return true;
          final wrong = openPopupLink(target, tapped: true);
          if (wrong != null) _linkFailed(target, wrong);
          return true;
        }
        final link = kioskLinkAction(path);
        if (link != null && link['type'] == 'native_dashboard') {
          if (!_mayOpen('${link['path']}')) return true;
          if (_popupHost != null) closePopup();
          open('${link['path']}', view: link['view'] as String?);
        } else if (link != null && link['type'] == 'plugin_action') {
          await _runPluginLink(link);
        } else if (link != null) {
          await _runKioskLink(link);
        } else if (path.isNotEmpty) {
          // A bare view path of the dashboard on screen, or of the one an
          // open popup was named with.
          if (_popupHost case final host?) {
            if (!_mayOpen(host.dashboard.path)) return true;
            closePopup();
            if (host.dashboard.id != _onScreen?.dashboard.id) {
              open(host.dashboard.path, view: path);
              return true;
            }
          }
          if (current.value case final d?) {
            _show(d, path, viewPath);
          } else if (home.value case final d?) {
            _show(d, path, homeViewPath);
          }
        }
      default:
        return true;
    }
    return true;
  }

  /// Runs a Kiosk Satellite action from a card. A video call goes to its
  /// command here because the gesture path refuses it (issue #1926). A
  /// card action always comes from a tap at the kiosk, which is what
  /// turning the camera on needs, as with a dashboard link (issue #1350).
  Future<CommandResult?> _runKioskLink(Map<String, Object?> action) async {
    if (_popupHost != null && _pagesUnderPopup.contains(action['type'])) {
      closePopup();
    }
    if (action['type'] == 'intercom_video_call') {
      return commands.execute('intercomVideoCall', {
        'id': action['kioskId'] ?? '',
      });
    }
    return runKioskAction?.call(action);
  }

  /// Runs the plugin command a `ks://plugin/` link names, as a link on a
  /// dashboard page runs it: with the link's parts after the command as
  /// its `args`, which the gesture path leaves out, and with a toast only
  /// when it failed. What the plugin then shows is the sign that it ran.
  Future<void> _runPluginLink(Map<String, Object?> link) async {
    final result = await commands.execute('runPluginCommand', {
      'id': link['pluginId'],
      'command': link['command'],
      if (link['args'] != null) 'args': link['args'],
    });
    if (!result.ok) {
      bus.publish(
        GestureActionCompleted(action: link, ok: false, error: result.error),
      );
    }
  }

  /// Steers the kiosk's player by the action's `command`: `play`,
  /// `pause`, `play_pause`, `next`, `previous`, `mute` (mute or unmute),
  /// `volume` to the action's `volume` from 0 to 1, `now_playing` to
  /// open the full screen Now Playing view, or `play_item` to play the
  /// queue's item `id`.
  Future<void> _player(Map<String, Object?> action) async {
    final player = media;
    if (player == null) return;
    switch (action['command']) {
      case final String c
          when const {'play', 'pause', 'next', 'previous'}.contains(c):
        await player.control(c);
      case 'play_pause':
        final playing = player.nowPlaying.value?['playing'] == true;
        await player.control(playing ? 'pause' : 'play');
      case 'mute':
        await player.toggleMute();
      case 'volume':
        final v = action['volume'];
        final level = v is num ? v : num.tryParse('$v');
        if (level == null || !player.volumeAvailable) return;
        await player.setVolume((level.clamp(0, 1) * 100).round());
      case 'now_playing':
        await player.showNowPlaying();
      case 'play_item':
        final id = '${action['id'] ?? ''}';
        if (id.isNotEmpty) await player.playQueueItem(id);
    }
  }

  /// Counts what native dashboards are used for, by name, for Usage
  /// analytics. The container points it at the usage counters.
  void Function(String name)? onActivity;

  /// When the remote admin's editor last changed each dashboard, by id.
  final _remoteEdits = <String, DateTime>{};

  /// A change from the remote admin's editor to the dashboard [id]: an
  /// edit session begins when it had none for 30 minutes.
  void noteRemoteEdit(String id) {
    final now = DateTime.now();
    final last = _remoteEdits[id];
    _remoteEdits[id] = now;
    if (last == null || now.difference(last) > const Duration(minutes: 30)) {
      onActivity?.call('native_dashboard_edits_remote');
    }
  }

  /// What Usage analytics reports of the stored dashboards: how many,
  /// their parts and the kinds of card on them. Never a name, a path or
  /// an entity.
  Map<String, Object?> usage() {
    final all = dashboards.value.values.toList();
    var views = 0, cards = 0, docks = 0, conditions = 0;
    final types = <String>{};
    bool conditioned(Object? v) => v is List && v.isNotEmpty;
    for (final d in all) {
      views += d.views.length;
      docks += d.docks.length;
      for (final v in d.views) {
        for (final section in [?v.header, ...v.sections, ?v.footer]) {
          for (final c in section.cards) {
            cards++;
            types.add(c.type);
          }
        }
        conditions += v.visibilityLists.where(conditioned).length;
      }
      for (final dock in d.docks) {
        for (final c in dock.cards) {
          cards++;
          types.add(c.type);
        }
      }
      conditions += d.dockVisibilityLists.where(conditioned).length;
    }
    return {
      'dashboards': all.length,
      'views': views,
      'cards': cards,
      'docks': docks,
      'visibility': conditions,
      // At most the 50 a list may hold, each short enough to send.
      'card_types': (types.where((t) => t.length <= 64).toList()..sort())
          .take(50)
          .toList(),
      'shared': fleetLeader != null,
    };
  }

  /// Whether the dashboard on screen has lost Home Assistant: for 5
  /// seconds, or at once when a tap could not reach it. A pill over the
  /// dashboard says so, as Home Assistant's own dashboards do, so stale
  /// states and dead taps have a reason.
  final haUnreachable = ValueNotifier<bool>(false);

  /// Whether the device has a network. The kiosk's own pill reports an
  /// outage of the network, so the dashboard's stays away then.
  final networkUp = ValueNotifier<bool>(true);
  Timer? _unreachableGrace;
  StreamSubscription<NetworkStateChanged>? _network;
  StreamSubscription<ActiveUserChanged>? _activeUserSub;
  StreamSubscription<UsersDirectoryChanged>? _usersDirSub;

  void _reachMoved() {
    final onScreen =
        current.value != null ||
        home.value != null ||
        editor.value != null ||
        screensaver.value != null ||
        pluginViewOpen.value;
    // Connected, or with nothing on screen that wants a connection.
    if (!onScreen || socket.connected.value || !socket.running) {
      _unreachableGrace?.cancel();
      _unreachableGrace = null;
      haUnreachable.value = false;
      return;
    }
    if (haUnreachable.value || _unreachableGrace != null) return;
    _unreachableGrace = Timer(const Duration(seconds: 5), () {
      _unreachableGrace = null;
      haUnreachable.value = socket.running && !socket.connected.value;
    });
  }

  /// A tap's call went unanswered: with no connection, say so now.
  void _reached(bool ok) {
    if (ok || socket.connected.value) return;
    _unreachableGrace?.cancel();
    _unreachableGrace = null;
    haUnreachable.value = true;
  }

  // Frame timings while dashboardFrames collects them.
  List<FrameTiming>? _frames;
  void _onFrames(List<FrameTiming> timings) => _frames?.addAll(timings);

  void _registerCommands() {
    commands
      ..register(
        Command(
          name: 'nativeMoreInfo',
          description:
              "Show an entity's more info dialog over the native dashboard "
              'on screen, or close it.',
          params: const {
            'entity_id': 'the entity, or empty to close it',
            'history': 'true to open it on the history of the entity',
          },
          handler: (p) async {
            final id = '${p['entity_id'] ?? ''}'.trim();
            if (id.isEmpty) {
              closeMoreInfo();
              return const CommandResult.ok();
            }
            if (!RegExp(r'^[a-z0-9_]+\.[a-z0-9_]+$').hasMatch(id)) {
              return const CommandResult.fail('not an entity id');
            }
            if (current.value == null && home.value == null) {
              return const CommandResult.fail(
                'no native dashboard is on screen',
              );
            }
            showMoreInfo(id, history: '${p['history']}' == 'true');
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'openNativeDashboard',
          description: 'Show a native dashboard over the kiosk.',
          params: const {
            'path': 'the dashboard path',
            'view': 'optional: the view path',
          },
          handler: (p) async {
            // The kiosk's own editor stays over everything until Done or
            // Discard, so a dashboard opened under it would not be seen.
            if (editor.value case final e?) {
              return CommandResult.fail('kiosk_editing: ${e.dashboard.title}');
            }
            final ok = open('${p['path'] ?? ''}', view: p['view'] as String?);
            return ok
                ? const CommandResult.ok()
                : const CommandResult.fail('no such dashboard');
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardFrames',
          description:
              'Collect the app\'s frame timings (start), or stop and report '
              'them: frames, average and slowest build and raster times in '
              'ms, and frames past 16.7 ms. For performance passes.',
          params: const {
            'action': 'start or stop',
            'detail': 'optional: true to list each frame',
          },
          handler: (p) async {
            if (p['action'] == 'start') {
              _frames = [];
              SchedulerBinding.instance.removeTimingsCallback(_onFrames);
              SchedulerBinding.instance.addTimingsCallback(_onFrames);
              return const CommandResult.ok();
            }
            SchedulerBinding.instance.removeTimingsCallback(_onFrames);
            final frames = _frames ?? const <FrameTiming>[];
            _frames = null;
            double ms(Duration d) => d.inMicroseconds / 1000;
            Map<String, Object?> of(Duration Function(FrameTiming) part) {
              final v = [for (final f in frames) ms(part(f))]..sort();
              if (v.isEmpty) return const {};
              return {
                'avg': (v.reduce((a, b) => a + b) / v.length).toStringAsFixed(
                  1,
                ),
                'p90': v[(v.length * .9).floor().clamp(0, v.length - 1)]
                    .toStringAsFixed(1),
                'max': v.last.toStringAsFixed(1),
              };
            }

            return CommandResult.ok({
              'frames': frames.length,
              'build': of((f) => f.buildDuration),
              'raster': of((f) => f.rasterDuration),
              'total': of((f) => f.totalSpan),
              // Each frame's start, build and raster in ms, when asked.
              if (p['detail'] == true && frames.isNotEmpty)
                'list': [
                  for (final f in frames.take(80))
                    [
                      (f.timestampInMicroseconds(FramePhase.vsyncStart) -
                              frames.first.timestampInMicroseconds(
                                FramePhase.vsyncStart,
                              )) ~/
                          1000,
                      ms(f.buildDuration).round(),
                      ms(f.rasterDuration).round(),
                    ],
                ],
              'slow': frames
                  .where(
                    (f) =>
                        f.buildDuration.inMicroseconds > 16700 ||
                        f.rasterDuration.inMicroseconds > 16700,
                  )
                  .length,
            });
          },
        ),
      )
      ..register(
        Command(
          name: 'closeNativeDashboard',
          description: 'Close the native dashboard on screen.',
          handler: (_) async {
            close();
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'openNativePopup',
          description:
              "Open a native dashboard's popup over whatever is on screen. "
              'Asked for again while it is open, it starts its Close after '
              'over.',
          params: const {
            'popup':
                "the dashboard's path and the popup's link, such as "
                'home#entrance',
          },
          handler: (p) async {
            final wrong = openPopupLink('${p['popup'] ?? ''}');
            return wrong == null
                ? const CommandResult.ok()
                : CommandResult.fail(wrong);
          },
        ),
      )
      ..register(
        Command(
          name: 'closeNativePopup',
          description: 'Close the native dashboard popup on screen, if any.',
          handler: (_) async {
            closePopup();
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'nativeDashboardShown',
          description:
              'The ks://dashboard/<path>/<view> link of the native view on '
              'screen, or null when no native dashboard shows.',
          quiet: true,
          handler: (_) async => CommandResult.ok({'link': shownLink}),
        ),
      )
      ..register(
        Command(
          name: 'dashboardList',
          description: 'The native dashboards on this kiosk.',
          handler: (_) async => CommandResult.ok([
            for (final d in dashboards.value.values)
              {
                'id': d.id,
                'path': d.path,
                'title': d.title,
                'icon': ?d.icon,
                'theme': d.theme,
                'views': d.views.length,
                // The fleet leader that keeps it, when the fleet shares it.
                if (fromFleet(d.id)) 'leader': ?fleetLeader,
              },
          ]),
        ),
      )
      ..register(
        Command(
          name: 'dashboardRev',
          description:
              "One native dashboard's revision, or null when it is gone: "
              'the remote editor asks it when dashboards change, to tell a '
              'change of its own from one made elsewhere.',
          params: const {'id': 'the dashboard id'},
          handler: (p) async {
            final d = dashboards.value['${p['id']}'];
            return CommandResult.ok({
              'rev': d == null ? null : dashboardRev(d),
            });
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardGet',
          description: 'One native dashboard, by id or path.',
          params: const {'id': 'the dashboard id', 'path': 'or its path'},
          handler: (p) async {
            final d = dashboards.value['${p['id']}'] ?? byPath('${p['path']}');
            return d == null
                ? const CommandResult.fail('no such dashboard')
                : CommandResult.ok(d.toJson());
          },
        ),
      )
      ..register(
        Command(
          name: 'nativeDashboardsBackup',
          description:
              'Every native dashboard as its document, for a configuration '
              'backup.',
          quiet: true,
          handler: (_) async => CommandResult.ok({'dashboards': backup()}),
        ),
      )
      ..register(
        Command(
          name: 'nativeDashboardsRestore',
          description:
              'Put the native dashboards of a configuration backup, each in '
              'place of the one with its id. In a fleet that shares '
              'dashboards they are saved on the leader.',
          params: const {'dashboards': 'the dashboard documents'},
          handler: (p) async {
            final docs = p['dashboards'];
            if (docs is! List) {
              return const CommandResult.fail('dashboards required');
            }
            final r = await restore(docs);
            return CommandResult.ok({
              'restored': r.restored,
              'skipped': r.skipped,
            });
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardPut',
          description:
              'Save a native dashboard, replacing the one with the same id.',
          params: const {'doc': 'the dashboard document'},
          handler: (p) async {
            final doc = p['doc'];
            if (doc is! Map) return const CommandResult.fail('doc required');
            try {
              final d = await put(doc.cast<String, Object?>());
              return CommandResult.ok({'id': d.id, 'path': d.path});
            } on FormatException catch (e) {
              return CommandResult.fail(e.message);
            }
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardEdit',
          description:
              'Apply one edit to a native dashboard and save it, refused '
              'when rev is not the stored one.',
          params: const {
            'id': 'the dashboard id',
            'rev': 'the revision the edit was made on',
            'op':
                'card.set, card.add, card.move, section.add, view.set, doc ...',
          },
          handler: (p) async {
            if (p['id'] is String) noteRemoteEdit(p['id'] as String);
            final d = dashboards.value['${p['id']}'];
            if (d == null) return const CommandResult.fail('no such dashboard');
            final rev = dashboardRev(d);
            if (p['rev'] != null && p['rev'] != rev) {
              return CommandResult.fail('stale rev, now $rev');
            }
            try {
              final r = applyDashboardOp(d.toJson(), '${p['op']}', p);
              // An edit never moves to another dashboard.
              if (r.doc['id'] != null && r.doc['id'] != d.id) {
                return const CommandResult.fail('the id stays');
              }
              final saved = await put(r.doc);
              final preview = switch (p['preview']) {
                final Map m => await commands.execute('dashboardPreview', {
                  ...m.cast<String, Object?>(),
                  'id': saved.id,
                }),
                _ => null,
              };
              return CommandResult.ok({
                'rev': dashboardRev(saved),
                'doc': saved.toJson(),
                ...r.landed,
                if (preview != null && preview.ok) 'preview': preview.data,
                if (preview?.error == 'superseded') 'previewSuperseded': true,
              });
            } on FormatException catch (e) {
              return CommandResult.fail(e.message);
            }
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardPluginCards',
          description:
              'The native dashboard cards the enabled plugins bring, with '
              'their names, descriptions, icons and picker groups, for the '
              "remote editor's Add card picker.",
          quiet: true,
          handler: (_) async => CommandResult.ok([
            for (final card in dashboardPluginCards.all) card.toJson(),
          ]),
        ),
      )
      ..register(
        Command(
          name: 'nativeDashboardStatus',
          description:
              "The native dashboards' Home Assistant connection while no "
              'dashboard page is in use, as with a native start dashboard or '
              'Compass views that are all native: the dashboard on screen, '
              'if any, whether the connection is open and how many entities '
              'it watches. Null while the dashboard page is in use.',
          quiet: true,
          handler: (_) async {
            final d = home.value ?? current.value;
            return CommandResult.ok({
              'home': home.value == null && pageInUse()
                  ? null
                  : {
                      'title': d?.title,
                      'path': d?.path,
                      'connected': socket.connected.value,
                      'entities': _visibleIds.length,
                      // Why it is not connected, as the error said it.
                      'error': ?socket.failure.value,
                    },
            });
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardCreate',
          description: 'Create a native dashboard with one empty view.',
          params: const {'title': 'its name'},
          handler: (p) async {
            final title = '${p['title'] ?? ''}'.trim();
            if (title.isEmpty) return const CommandResult.fail('name required');
            final d = await put(
              createdOn(
                blankDashboard(title: title, path: _newPath(title)),
                screenSize,
              ),
            );
            return CommandResult.ok({'id': d.id, 'path': d.path});
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardEntityStates',
          description:
              'The states an entity can have with their words, for a '
              'visibility condition to pick from. Empty when they are free.',
          quiet: true,
          params: const {'entity': 'the entity id'},
          handler: (p) async => CommandResult.ok([
            for (final (state, word) in knownStates('${p['entity'] ?? ''}'))
              [state, word],
          ]),
        ),
      )
      ..register(
        Command(
          name: 'nativeDashboardUsage',
          description:
              'What Usage analytics reports of the native dashboards: '
              'counts and card kinds, never names, paths or entities.',
          quiet: true,
          handler: (_) async => CommandResult.ok(usage()),
        ),
      )
      ..register(
        Command(
          name: 'dashboardEditable',
          description:
              'Whether the native dashboards can be changed now: while the '
              'fleet shares them, only while its leader answers.',
          quiet: true,
          handler: (_) async {
            final why = await whyReadOnly();
            return why == null
                ? CommandResult.ok({'leader': ?fleetLeader})
                : CommandResult.fail(why.message);
          },
        ),
      )
      ..register(
        Command(
          name: 'editNativeDashboard',
          description: 'Open a native dashboard over the kiosk in edit mode.',
          params: const {
            'path': 'the dashboard path',
            'view': 'optional: the view path',
          },
          handler: (p) async {
            final path = '${p['path'] ?? ''}';
            if (byPath(path) == null) {
              return const CommandResult.fail('no such dashboard');
            }
            // The fleet's dashboards change only through a leader that
            // answers.
            final why = await whyReadOnly();
            if (why != null) return CommandResult.fail(why.message);
            return edit(path, view: p['view'] as String?)
                ? const CommandResult.ok()
                : const CommandResult.fail('no such dashboard');
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardDuplicate',
          description: 'Copy a native dashboard under a new name.',
          params: const {'id': 'the dashboard id', 'title': 'the copy name'},
          handler: (p) async {
            final d = dashboards.value['${p['id']}'];
            final title = '${p['title'] ?? ''}'.trim();
            if (d == null) return const CommandResult.fail('no such dashboard');
            if (title.isEmpty) return const CommandResult.fail('name required');
            final copy = await put(
              duplicateDashboard(
                d.toJson(),
                path: _newPath(title),
                title: title,
              ),
            );
            return CommandResult.ok({'id': copy.id, 'path': copy.path});
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardRename',
          description:
              'Rename a native dashboard. Its link stays, so nothing that '
              'opens it breaks.',
          params: const {'id': 'the dashboard id', 'title': 'the new name'},
          handler: (p) async {
            final d = dashboards.value['${p['id']}'];
            final title = '${p['title'] ?? ''}'.trim();
            if (d == null) return const CommandResult.fail('no such dashboard');
            if (title.isEmpty) return const CommandResult.fail('name required');
            await put({...d.toJson(), 'title': title});
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardDelete',
          description: 'Delete a native dashboard.',
          params: const {'id': 'the dashboard id'},
          handler: (p) async => await delete('${p['id']}')
              ? const CommandResult.ok()
              : const CommandResult.fail('no such dashboard'),
        ),
      );
  }

  void _statusMoved() => bus.publish(const RemoteStatusChanged('ha'));

  @override
  Future<void> dispose() async {
    _backgroundTimer?.cancel();
    _backgroundTimer = null;
    _backgroundMinutes = 0;
    _backgroundUnseen = false;
    for (final n in [home, current, screensaver]) {
      n.removeListener(backgroundShown);
    }
    home.removeListener(_statusMoved);
    current.removeListener(_statusMoved);
    socket.failure.removeListener(_statusMoved);
    socket.connected.removeListener(_statusMoved);
    socket.connected.removeListener(_reachMoved);
    _unreachableGrace?.cancel();
    await _network?.cancel();
    await _activeUserSub?.cancel();
    await _usersDirSub?.cancel();
    _idleReturnTimer?.cancel();
    _idleReturnVoiceCeiling?.cancel();
    for (final sub in _idleReturnSubs) {
      await sub.cancel();
    }
    closeOptionList();
    for (final sub in _optionListSubs) {
      await sub.cancel();
    }
    _cacheWrite?.cancel();
    socket.dispose();
    entities.dispose();
    dashboards.dispose();
    _minuteTimer?.cancel();
    preview.dispose();
    current.dispose();
    viewPath.dispose();
    compassPath.dispose();
    compassViewPath.dispose();
    compassKeptPaths.dispose();
    home.dispose();
    homeViewPath.dispose();
    words.dispose();
    precisions.dispose();
    answerConfirmation(false);
    confirmation.dispose();
    moreInfo.dispose();
    moreInfoHistory.dispose();
    popup.dispose();
    popupAsked.dispose();
    editor.value?.dispose();
    editor.dispose();
    themeId.dispose();
    background.dispose();
  }
}

/// [doc] as this version saves it, however it came: without the fields a
/// later version retired ([withoutRetiredFields]) and without a return to
/// a view it no longer has ([withoutLostIdleReturn]). A key renamed in a
/// later version is moved here, so a dashboard on a kiosk, one in a file
/// and code someone kept all follow with the same step.
Map<String, Object?> upToDateDashboard(Map<String, Object?> doc) =>
    withoutLostIdleReturn(withoutRetiredFields(doc) ?? doc);

/// [doc] without the per-kiosk values of the retired "Each kiosk picks"
/// (`per_kiosk` and `kiosk_values` on its cards), or null when it has none.
Map<String, Object?>? withoutRetiredFields(Map<String, Object?> doc) {
  var changed = false;
  Object? clean(Object? node) {
    if (node is Map) {
      final out = <String, Object?>{};
      for (final MapEntry(:key, :value) in node.entries) {
        if (key == 'per_kiosk' || key == 'kiosk_values') {
          changed = true;
          continue;
        }
        out['$key'] = clean(value);
      }
      return out;
    }
    if (node is List) return [for (final v in node) clean(v)];
    return node;
  }

  final out = clean(doc) as Map<String, Object?>;
  return changed ? out : null;
}

/// A question an action asks before it runs, as its `confirmation` sets
/// it: [text] is the action's own question, or null for the app's.
class ActionConfirmation {
  ActionConfirmation._(this.text, {this.code, this.input});

  final String? text;

  /// The code the question asks for: `number` for one typed on a keypad,
  /// `text` for one typed on the keyboard, null for a plain yes or no.
  final String? code;

  /// What the question asks for in place of a yes or no, as the action's
  /// `input` sets it: a text, a date, a time or both. Null for the rest.
  final ActionInput? input;
  String? _code;
  final _answer = Completer<bool>();
}

/// The range of a number entity and how fine it is, from its `min`, `max`
/// and `step`.
@immutable
class NumberRange {
  const NumberRange({
    required this.min,
    required this.max,
    required this.step,
    this.unit,
  });

  final double min;
  final double max;

  /// The gap between two values, 0 for a number of any fineness.
  final double step;
  final String? unit;

  /// The decimals a value can have. Home Assistant names no such number, so
  /// they follow from the step and from where the steps start: one for a
  /// step of 0.5, none for a step of 5. A step that came as a 32 bit float,
  /// such as 0.10000000149, counts as the 0.1 it stands for.
  int get decimals => step <= 0
      ? _most
      : math.max(_decimalsOf(step, step), _decimalsOf(min, step));

  static const _most = 6;

  static int _decimalsOf(double v, double step) {
    for (var d = 0; d < _most; d++) {
      if ((v - double.parse(v.toStringAsFixed(d))).abs() < step * 1e-4) {
        return d;
      }
    }
    return _most;
  }

  /// Whether [v] is in the range and on one of its steps.
  bool takes(double v) {
    if (!v.isFinite || v < min || v > max) return false;
    if (step <= 0) return true;
    final n = (v - min) / step;
    return (n - n.round()).abs() < 1e-3;
  }

  /// The value [by] steps from [v], on a step and in the range. From a
  /// value between two steps it goes to the next one that way.
  double moved(double v, int by) {
    final s = step > 0 ? step : 1.0;
    final n = (v - min) / s;
    final on = (n - n.round()).abs() < 1e-3;
    final next = on
        ? n.round() + by
        : by > 0
        ? n.ceil() + by - 1
        : n.floor() + by + 1;
    final last = ((max - min) / s + 1e-3).floor();
    return double.parse(
      (min + next.clamp(0, last < 0 ? 0 : last) * s).toStringAsFixed(decimals),
    );
  }
}

/// Whether [entity] is a text or a number a person types: its domain has a
/// `set_value` action in Home Assistant.
bool takesTypedValue(String? entity) => const {
  'input_text',
  'text',
  'input_number',
  'number',
}.contains(entity?.split('.').first);

/// What an action asks for before it runs, as its `input` sets it: a text
/// typed into a field, a day picked on a calendar, a time or a day and a
/// time. The action then reads it as `value`. [ActionInput.forEntity] asks
/// for the value of a text or a number entity the same way.
@immutable
class ActionInput {
  const ActionInput({
    required this.type,
    this.value,
    this.placeholder,
    this.maxLength = 255,
    this.required = true,
    this.clear = false,
    this.min,
    this.max,
    this.minLength = 0,
    this.pattern,
    this.patternWhenEmpty = false,
    this.password = false,
    this.number,
    this.entity = false,
  });

  /// `text`, `date`, `time` or `datetime`, or `number` for a number entity.
  final String type;

  /// What the dialog starts on: the text in the field, or the day and the
  /// time picked. Null for an empty field, today and now.
  final Object? value;

  /// What an empty text field says.
  final String? placeholder;

  /// The longest text the field takes.
  final int maxLength;

  /// Whether Confirm needs some text. An `input` with `required: false`
  /// also gives a text of nothing.
  final bool required;

  /// Whether a date has a Clear button, which gives a `value` of null.
  final bool clear;

  /// The first and the last day the calendar offers, null for no limit.
  final DateTime? min;
  final DateTime? max;

  /// The fewest characters a text needs.
  final int minLength;

  /// What the whole text has to match, and whether an empty one does too.
  final RegExp? pattern;
  final bool patternWhenEmpty;

  /// Whether the text is a password: typed as dots, into a field that
  /// starts empty.
  final bool password;

  /// The range of a number, null for the rest.
  final NumberRange? number;

  /// Whether this sets the value of an entity: the dialog then says what
  /// the entity takes.
  final bool entity;

  bool get isText => type == 'text';
  bool get isNumber => number != null;
  bool get hasDate => type == 'date' || type == 'datetime';
  bool get hasTime => type == 'time' || type == 'datetime';

  /// [input], an action's `input` with its expressions worked out. Null
  /// when its `type` is none of the four.
  static ActionInput? of(Map<String, Object?> input) {
    final type = input['type'] ?? 'text';
    if (!const {'text', 'date', 'time', 'datetime'}.contains(type)) {
      return null;
    }
    final longest = input['max_length'];
    final placeholder = '${input['placeholder'] ?? ''}'.trim();
    return ActionInput(
      type: type as String,
      value: input['value'],
      placeholder: placeholder.isEmpty ? null : placeholder,
      maxLength: longest is num ? longest.round().clamp(1, 4096) : 255,
      required: input['required'] != false,
      clear: input['clear'] == true,
      min: _day(inputTime(input['min'])),
      max: _day(inputTime(input['max'])),
    );
  }

  /// What the text or the number [s] takes, from its attributes, starting
  /// on the value it has. On a text `min` and `max` count characters. Null
  /// for any other entity and while it is unavailable.
  static ActionInput? forEntity(EntityState s) {
    if (!takesTypedValue(s.entityId) || s.state == 'unavailable') return null;
    final a = s.attributes;
    double? real(String key) => switch (a[key]) {
      final num n when n.isFinite => n.toDouble(),
      _ => null,
    };
    if (s.domain == 'number' || s.domain == 'input_number') {
      final low = real('min') ?? 0, high = real('max') ?? 100;
      final unit = a['unit_of_measurement'];
      return ActionInput(
        type: 'number',
        value: double.tryParse(s.state),
        entity: true,
        number: NumberRange(
          min: low,
          max: high < low ? low : high,
          step: real('step') ?? 1,
          unit: unit is String && unit.isNotEmpty ? unit : null,
        ),
      );
    }
    final password = a['mode'] == 'password';
    final most = real('max')?.round() ?? 255;
    final least = real('min')?.round() ?? 0;
    return ActionInput(
      type: 'text',
      value: password ? null : typedText(s),
      entity: true,
      password: password,
      required: least > 0,
      minLength: math.max(0, least),
      maxLength: most < 1 ? 255 : most,
      pattern: _whole(a['pattern']),
      // Home Assistant checks an empty input_text against nothing.
      patternWhenEmpty: s.domain == 'text',
    );
  }

  /// [pattern] over a whole text, as a field on a page checks it. Null for
  /// none and for one this cannot read, which Home Assistant then checks.
  static RegExp? _whole(Object? pattern) {
    if (pattern is! String || pattern.isEmpty) return null;
    for (final unicode in const [true, false]) {
      try {
        return RegExp('^(?:$pattern)\$', unicode: unicode);
      } on FormatException {
        continue;
      }
    }
    return null;
  }

  /// Whether a text of [text] is as long as this needs and no longer. Home
  /// Assistant counts code points, so an emoji may count as several.
  bool fits(String text) {
    final n = text.runes.length;
    return n >= minLength && n <= maxLength;
  }

  /// Whether [text] matches [pattern].
  bool matches(String text) =>
      pattern == null ||
      (text.isEmpty && !patternWhenEmpty) ||
      pattern!.hasMatch(text);

  static DateTime? _day(DateTime? t) =>
      t == null ? null : DateTime(t.year, t.month, t.day);

  /// The day an answer starts on and the `value` a date answers with:
  /// `2026-12-14`.
  static String dateText(DateTime t) =>
      '${'${t.year}'.padLeft(4, '0')}-${_two(t.month)}-${_two(t.day)}';

  /// The `value` a time answers with: `14:30`.
  static String timeText(int hour, int minute) =>
      '${_two(hour)}:${_two(minute)}';

  static String _two(int v) => '$v'.padLeft(2, '0');
}

/// The text an `input_text` or a `text` holds, exactly as it is. Nothing
/// for one that never had a text, whose state is `unknown`.
String typedText(EntityState s) => s.state == 'unknown' ? '' : s.state;

/// A time an `input` names, in the kiosk's own time: ISO text such as
/// `2026-12-14` or `2026-12-14T14:30:00+01:00`, a time of day such as
/// `14:30` (today at that time) or a number of seconds or milliseconds
/// since 1970, as a template's times are. Null for anything else.
DateTime? inputTime(Object? v) {
  if (v is DateTime) return v.toLocal();
  if (v is num && v.isFinite) {
    return DateTime.fromMillisecondsSinceEpoch(
      (v < 1e11 ? v * 1000 : v).round(),
    );
  }
  if (v is! String) return null;
  final text = v.trim();
  final clock = RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2})?$').firstMatch(text);
  if (clock != null) {
    final h = int.parse(clock[1]!), m = int.parse(clock[2]!);
    if (h > 23 || m > 59) return null;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, h, m);
  }
  return DateTime.tryParse(text)?.toLocal();
}

/// What someone answered to an action's `input`: the text typed or the
/// date or time picked, null for a date that was cleared.
@immutable
class InputAnswer {
  const InputAnswer(this.value);
  final String? value;
}

/// A template's result as Home Assistant rendered it, and the error it
/// reported, if any. The last good text stays with an error.
@immutable
class TemplateResult {
  const TemplateResult(this.text, {this.error});
  final String text;
  final String? error;

  @override
  bool operator ==(Object other) =>
      other is TemplateResult && other.text == text && other.error == error;

  @override
  int get hashCode => Object.hash(text, error);
}

/// A rendered result as text: Home Assistant answers a number, a boolean,
/// a list or an object where the template's output reads as one.
String templateText(Object? result) => switch (result) {
  null => '',
  String s => s,
  num() || bool() => '$result',
  _ => jsonEncode(result),
};

/// Whether [text] holds a Jinja template, rather than plain words that
/// need no Home Assistant to show.
bool isTemplate(String text) =>
    text.contains('{{') || text.contains('{%') || text.contains('{#');

/// A listenable its owner moves by hand.
class _Moves extends ChangeNotifier {
  void moved() => notifyListeners();
}
