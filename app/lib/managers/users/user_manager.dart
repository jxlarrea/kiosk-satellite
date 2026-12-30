import 'dart:async';
import 'dart:convert';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../analytics/usage_counters.dart';
import '../calendar/calendar_model.dart' show decodeCalendars;
import '../ground_control/mine.dart' show Speaking, thingsOf;
import '../music_library/music_pick.dart' show MusicPick;
import '../sendspin/music_assistant_api.dart' show MusicAssistantApi;
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import '../todo/todo_model.dart' show decodeTodoSources;
import '../voice/ha_socket.dart' show HaSocket;
import 'user_model.dart';

typedef HaAuthInfo = ({String? currentUserId, Set<String> adminUserIds});

typedef HaPersonRecord = ({
  String entity,
  String name,
  String haUserId,
  String? pictureUrl,
});

typedef MaUserRecord = ({
  String userId,
  String username,
  String displayName,
  String role,
});

/// Manages local users, customizable roles, active user sessions and account
/// links to Home Assistant, Music Assistant and Ground Control.
class UserManager extends Manager {
  UserManager(
    super.bus,
    super.commands,
    super.log,
    this._settings, {
    List<Map<String, Object?>> Function()? groundControlPeople,
    Future<List<Map<String, Object?>>> Function()? fetchHaStates,
    Future<({String type, Uint8List bytes})?> Function(String url)?
    fetchPictureBytes,
    Future<List<MaUserRecord>?> Function()? fetchMaUsers,
    Future<List<String>?> Function(String? userId)? fetchMaPlaylists,
    Future<String?> Function(String maUserId, String label)? createMaToken,
    HaSocket? haSocket,
    Future<HaAuthInfo> Function()? fetchHaAuthInfo,
    this._idleRevertUnit = const Duration(minutes: 1),
  }) : _groundControlPeople = groundControlPeople ?? _noGcPeople,
       _haSocket = haSocket {
    _fetchHaStates = fetchHaStates ?? _defaultFetchHaStates;
    _fetchPictureBytes = fetchPictureBytes ?? _defaultFetchPictureBytes;
    _fetchMaUsers = fetchMaUsers ?? _defaultFetchMaUsers;
    _fetchMaPlaylists = fetchMaPlaylists ?? _defaultFetchMaPlaylists;
    _createMaToken = createMaToken ?? _defaultCreateMaToken;
    _fetchHaAuthInfo =
        fetchHaAuthInfo ??
        (haSocket == null && fetchHaStates != null
            ? _emptyHaAuthInfo
            : _defaultFetchHaAuthInfo);
  }

  static List<Map<String, Object?>> _noGcPeople() => const [];

  static Future<HaAuthInfo> _emptyHaAuthInfo() async => (
    currentUserId: null,
    adminUserIds: const <String>{},
  );

  @override
  String get name => 'users';

  final SettingsManager _settings;
  final List<Map<String, Object?>> Function() _groundControlPeople;
  final HaSocket? _haSocket;
  final Duration _idleRevertUnit;
  late Future<List<Map<String, Object?>>> Function() _fetchHaStates;
  late Future<({String type, Uint8List bytes})?> Function(String url)
  _fetchPictureBytes;
  late Future<List<MaUserRecord>?> Function() _fetchMaUsers;
  late Future<List<String>?> Function(String? userId) _fetchMaPlaylists;
  late Future<String?> Function(String maUserId, String label) _createMaToken;
  late Future<HaAuthInfo> Function() _fetchHaAuthInfo;

  @visibleForTesting
  void debugSetHaHooks({
    Future<List<Map<String, Object?>>> Function()? fetchHaStates,
    Future<HaAuthInfo> Function()? fetchHaAuthInfo,
  }) {
    if (fetchHaStates != null) _fetchHaStates = fetchHaStates;
    if (fetchHaAuthInfo != null) _fetchHaAuthInfo = fetchHaAuthInfo;
  }
  List<MaUserRecord>? _cachedMaUsers;
  DateTime? _maUsersCachedAt;
  final Map<String, ({List<String> items, DateTime at})> _cachedMaPlaylists =
      {};
  final Map<String, String> _mintedMaTokensByMaUser = {};

  final roles = ValueNotifier<List<KioskRole>>(KioskRole.defaultRoles);
  final users = ValueNotifier<List<KioskUser>>(const []);
  final activeUser = ValueNotifier<KioskUser>(KioskUser.guest);
  final pictures = ValueNotifier<Map<String, String>>(const {});
  final revision = ValueNotifier<int>(0);

  KioskUser _guest = KioskUser.guest;
  Map<String, String> _pins = const {};
  Map<String, String> _haTokens = const {};
  Map<String, String> _maTokens = const {};
  Set<String> _allowed = const {};
  String _defaultProfileId = guestUserId;

  StreamSubscription<SettingChanged>? _settingsSub;
  StreamSubscription<RemoteStatusChanged>? _gcSub;
  StreamSubscription<ActivityDetected>? _activitySub;
  StreamSubscription<FaceArrived>? _faceArrivedSub;
  StreamSubscription<FaceLeft>? _faceLeftSub;
  StreamSubscription<FaceInViewChanged>? _faceInViewSub;
  StreamSubscription<VoiceSpeakerChanged>? _voiceSpeakerSub;
  StreamSubscription<CompanionSpeakerChanged>? _companionSpeakerSub;
  StreamSubscription<ScreensaverStateChanged>? _saverSub;
  Timer? _idleTimer;
  DateTime? _lastTouchAt;
  bool _activeByVision = false;
  String? _leadGcId;
  KioskUser? _currentVoiceSpeakerUser;
  final Set<String> _presentGcIds = {};
  final Set<String> _promptedGcIds = {};
  final Set<String> _manualDismissedGcIds = {};

  static const _visionTouchGuard = Duration(seconds: 15);

  static const _directorySettingKeys = {
    'users.directory',
    'users.guest',
    'users.roles',
    'users.pins',
    'users.ha_tokens',
    'users.ma_tokens',
    'users.default_profile',
    'users.allowed_profiles',
  };

  /// True once at least one household user exists.
  bool get multiUserConfigured => users.value.isNotEmpty;

  String _lastAnalyticsActiveUserId = '';

  /// True when at least one configured user holds an administrative role.
  bool get hasAdminUser =>
      users.value.any((u) => roleOf(u).permissions.admin);

  /// True when [user] holds an administrative role and no other configured
  /// user does, so deleting or demoting [user] would leave the kiosk without
  /// an administrator.
  bool isSoleAdmin(KioskUser user) =>
      !user.isGuest &&
      roleOf(user).permissions.admin &&
      !users.value.any((u) => u.id != user.id && roleOf(u).permissions.admin);

  bool get _hasOnlyUntouchedSeededAdmin {
    if (users.value.length != 1) return false;
    if (_guest != KioskUser.guest ||
        _haTokens.containsKey(guestUserId) ||
        _maTokens.containsKey(guestUserId)) {
      return false;
    }
    final u = users.value.single;
    return u.id == defaultAdminUserId &&
        u.name == 'Admin' &&
        u.roleId == adminRoleId &&
        u.personEntity.isEmpty &&
        u.dashboard.isEmpty &&
        u.calendars.isEmpty &&
        u.todoList.isEmpty &&
        u.playlist.isEmpty &&
        u.musicAssistantUserId.isEmpty &&
        u.groundControlId.isEmpty &&
        !u.privateCalendarTodo &&
        !_pins.containsKey(u.id) &&
        !_haTokens.containsKey(u.id) &&
        !_maTokens.containsKey(u.id);
  }

  /// The built-in Guest user with any shared-session overrides applied.
  KioskUser get guestUser => _guest;

  /// Every user including the Guest user at the end.
  List<KioskUser> get allUsers => [...users.value, _guest];

  /// Users available in the Profile Switcher on this kiosk.
  List<KioskUser> get selectableUsers {
    if (_allowed.isEmpty) return allUsers;
    final defId = defaultUser.id;
    final filtered = [
      for (final u in allUsers)
        if (_allowed.contains(u.id) ||
            u.id == defId ||
            roleOf(u).permissions.admin)
          u,
    ];
    return filtered.isEmpty ? [_guest] : filtered;
  }

  /// Whether the active user's role permits opening the Profile Switcher on
  /// this kiosk.
  bool get activeCanSwitchProfiles =>
      !multiUserConfigured ||
      activeRole.permissions.admin ||
      activeRole.permissions.switchProfiles;

  /// True when only the untouched initial Admin placeholder exists as the
  /// default profile, so Ground Control gates and profile-switcher menus treat
  /// the kiosk as an unconfigured single-user kiosk until users are customized.
  bool get _unconfiguredSingleAdmin =>
      _hasOnlyUntouchedSeededAdmin && defaultUser.id == defaultAdminUserId;

  /// Whether the Profile Switcher should appear in menus on this kiosk.
  /// Hidden when only the untouched default Admin user exists so single-user
  /// kiosks stay free of profile-switcher badges until users are configured.
  bool get showSwitcherInMenus =>
      users.value.isNotEmpty &&
      !_unconfiguredSingleAdmin &&
      _settings.get(defs.usersShowInDrawer) &&
      selectableUsers.length > 1 &&
      activeCanSwitchProfiles;

  /// The default user configured for this kiosk, falling back to Guest if the
  /// stored user was deleted or is not selectable here.
  KioskUser get defaultUser {
    if (_defaultProfileId == guestUserId || _defaultProfileId.isEmpty) {
      return _guest;
    }
    final match = userById(_defaultProfileId);
    if (match == null) return _guest;
    if (_allowed.isNotEmpty &&
        !_allowed.contains(match.id) &&
        !roleOf(match).permissions.admin) {
      return _guest;
    }
    return match;
  }

  KioskRole get activeRole => roleOf(activeUser.value);

  /// Whether role permissions currently restrict the kiosk UI: whenever users
  /// are configured, or when Kiosk Mode is enabled (where the built-in Guest
  /// role governs unauthenticated access).
  bool get rolePermissionsEnforced =>
      multiUserConfigured || _settings.get(defs.kioskEnabled);

  /// Whether any configured user requires a Personal PIN when switching
  /// manually.
  bool get anyUserRequiresPinToSwitch =>
      users.value.any(requiresPinForManualSwitch);

  /// Whether the active user may open Settings and edit Native Dashboards.
  /// Never locks out the owner when no Admin user has been created yet and
  /// Kiosk Mode is off.
  bool get canAdminister {
    if (!rolePermissionsEnforced) return true;
    if (activeRole.permissions.admin) return true;
    if (multiUserConfigured &&
        !hasAdminUser &&
        !_settings.get(defs.kioskEnabled)) {
      return true;
    }
    return false;
  }

  /// Whether the active user may create, edit, toggle and delete alarms rather
  /// than only viewing and stopping them.
  bool get canManageAlarms =>
      !rolePermissionsEnforced ||
      activeRole.permissions.admin ||
      (activeRole.permissions.alarmsTimers &&
          activeRole.permissions.alarmsManage);

  /// Whether the active user may open the Music Library view.
  bool get canOpenMusicLibrary =>
      !rolePermissionsEnforced ||
      activeRole.permissions.admin ||
      (activeRole.permissions.media && activeRole.permissions.musicLibrary);

  /// Whether the active user may open the Music Assistant web interface.
  bool get canOpenMusicAssistantWeb =>
      !rolePermissionsEnforced ||
      activeRole.permissions.admin ||
      (activeRole.permissions.media &&
          activeRole.permissions.musicAssistantWeb);

  /// Whether the active user may navigate to dashboards other than their
  /// effective personal/home dashboard.
  bool get canAccessOtherDashboards =>
      !rolePermissionsEnforced ||
      activeRole.permissions.admin ||
      (activeRole.permissions.dashboards &&
          activeRole.permissions.otherDashboards);

  /// Effective Home Assistant Kiosk Mode (hiding HA header/sidebar) for the
  /// active user.
  bool get effectiveHaKioskMode {
    final kioskVal = _settings.get(defs.haKioskMode);
    if (!rolePermissionsEnforced) return kioskVal;
    final perms = activeRole.permissions;
    if (perms.admin) return kioskVal;
    return switch (perms.haKioskMode) {
      RoleHaKioskMode.inherit => kioskVal,
      RoleHaKioskMode.enabled => true,
      RoleHaKioskMode.disabled => false,
    };
  }

  static String? _nativeDashboardSlug(String link) {
    final trimmed = link.trim().toLowerCase();
    if (!trimmed.startsWith('ks://dashboard/')) return null;
    final rest = trimmed.substring('ks://dashboard/'.length);
    final slash = rest.indexOf('/');
    final slug = (slash >= 0 ? rest.substring(0, slash) : rest).trim();
    return slug.isEmpty ? null : slug;
  }

  static String _normalizeViewPath(String path) =>
      path.trim().replaceAll(RegExp(r'^/+|/+$'), '');

  /// Whether the active user may open Native Dashboard [path] given their
  /// [effectiveStartUrl].
  bool allowsNativeDashboardPath(
    String path, {
    required String effectiveStartUrl,
  }) {
    if (!rolePermissionsEnforced || activeRole.permissions.admin) return true;
    if (!activeRole.permissions.dashboards) return false;
    if (activeRole.permissions.otherDashboards) return true;
    final homeSlug = _nativeDashboardSlug(effectiveStartUrl);
    final trimmed = path.trim().toLowerCase();
    final slash = trimmed.indexOf('/');
    final targetSlug = (slash >= 0 ? trimmed.substring(0, slash) : trimmed)
        .trim();
    return homeSlug != null && homeSlug == targetSlug;
  }

  /// Whether the active user may navigate to Home Assistant view path
  /// [viewPath] given their [effectiveStartUrl] and [effectiveHomeViewPath].
  bool allowsHaViewPath(
    String viewPath, {
    required String effectiveStartUrl,
    required String? effectiveHomeViewPath,
  }) {
    if (!rolePermissionsEnforced || activeRole.permissions.admin) return true;
    if (!activeRole.permissions.dashboards) return false;
    if (activeRole.permissions.otherDashboards) return true;
    if (effectiveStartUrl.trim().isEmpty) return false;
    if (_nativeDashboardSlug(effectiveStartUrl) != null) return false;
    final target = _normalizeViewPath(viewPath);
    if (target.isEmpty) return true;
    final home = _normalizeViewPath(effectiveHomeViewPath ?? '');
    if (home.isEmpty) {
      // Bare HA origin with no personal view path: allow the default lovelace
      // panel only.
      final panel = target.split('/').first;
      return panel == 'lovelace';
    }
    final homePanel = home.split('/').first;
    final targetPanel = target.split('/').first;
    if (homePanel != 'lovelace' && home.contains('/')) {
      return targetPanel == homePanel;
    }
    if (!home.contains('/')) return targetPanel == homePanel;
    return target == home;
  }

  /// Resolves a 3-state [override] against [kioskValue] when role permissions
  /// are enforced. Administrative roles always allow every capability.
  bool effectiveBoolSetting(
    RoleOverride override,
    bool kioskValue, {
    bool parentAllowed = true,
  }) {
    if (!rolePermissionsEnforced) return kioskValue;
    if (activeRole.permissions.admin) return true;
    if (!parentAllowed) return false;
    return switch (override) {
      RoleOverride.inherit => kioskValue,
      RoleOverride.allow => true,
      RoleOverride.block => false,
    };
  }

  bool get showLibrarySourcePicker => effectiveBoolSetting(
    activeRole.permissions.librarySource,
    _settings.get(defs.librarySourcePicker),
    parentAllowed:
        activeRole.permissions.media && activeRole.permissions.musicLibrary,
  );

  bool get showLibrarySpeakerPill => effectiveBoolSetting(
    activeRole.permissions.librarySpeaker,
    _settings.get(defs.librarySpeakerPill),
    parentAllowed:
        activeRole.permissions.media && activeRole.permissions.musicLibrary,
  );

  bool get showNowPlayingSpeakerPill => effectiveBoolSetting(
    activeRole.permissions.nowPlayingSpeaker,
    _settings.get(defs.sendspinSpeakerPill),
    parentAllowed: activeRole.permissions.media,
  );

  String get effectiveLibraryHidden {
    if (rolePermissionsEnforced && !activeRole.permissions.admin) {
      final override = activeRole.permissions.libraryHidden;
      if (override != null) return override;
    }
    return _settings.get(defs.libraryHidden);
  }

  bool get effectiveCalendarAllowEdit => effectiveBoolSetting(
    activeRole.permissions.calendarEdit,
    _settings.get(defs.calendarAllowEdit),
    parentAllowed: activeRole.permissions.calendarTodo,
  );

  bool get effectiveCalendarAllowDelete => effectiveBoolSetting(
    activeRole.permissions.calendarDelete,
    _settings.get(defs.calendarAllowDelete),
    parentAllowed: activeRole.permissions.calendarTodo,
  );

  bool get effectiveTodoAllowEdit => effectiveBoolSetting(
    activeRole.permissions.todoEdit,
    _settings.get(defs.todoAllowEdit),
    parentAllowed: activeRole.permissions.calendarTodo,
  );

  bool get effectiveTodoAllowDelete => effectiveBoolSetting(
    activeRole.permissions.todoDelete,
    _settings.get(defs.todoAllowDelete),
    parentAllowed: activeRole.permissions.calendarTodo,
  );

  /// Whether the active user may turn off Lockdown Mode without a PIN.
  bool get activeCanUnlockLockdown =>
      rolePermissionsEnforced && activeRole.permissions.unlockLockdown;

  KioskUser? userById(String id) {
    if (id == guestUserId) return _guest;
    for (final u in users.value) {
      if (u.id == id) return u;
    }
    return null;
  }

  KioskRole roleById(String id) {
    for (final r in roles.value) {
      if (r.id == id) return r;
    }
    for (final r in roles.value) {
      if (r.id == householdRoleId) return r;
    }
    return KioskRole.builtInGuest;
  }

  KioskRole roleOf(KioskUser user) =>
      user.isGuest ? roleById(guestRoleId) : roleById(user.roleId);

  bool hasPin(String userId) =>
      userId != guestUserId && (_pins[userId]?.isNotEmpty ?? false);

  bool hasHaToken(String userId) => _haTokens[userId]?.isNotEmpty ?? false;

  bool hasMaToken(String userId) => _maTokens[userId]?.isNotEmpty ?? false;

  String? haTokenOf(String userId) => _haTokens[userId];

  String? maTokenOf(String userId) => _maTokens[userId];

  bool requiresPinForManualSwitch(KioskUser user) =>
      !user.isGuest && user.requirePinToSwitch && hasPin(user.id);

  bool verifyUserPin(String userId, String pin) {
    if (userId == guestUserId || pin.isEmpty) return false;
    final stored = _pins[userId];
    return stored != null && stored.isNotEmpty && stored == pin;
  }

  /// Length of [userId]'s saved PIN when it consists solely of digits 0-9, or
  /// null when unset or non-numeric.
  int? numericPinLength(String userId) {
    if (userId == guestUserId) return null;
    final stored = _pins[userId];
    if (stored == null || stored.isEmpty) return null;
    return RegExp(r'^\d+$').hasMatch(stored) ? stored.length : null;
  }

  /// Whether any user with administrative (or lockdown unlock) privileges has
  /// a personal PIN configured.
  bool hasUnlockPin({bool lockdown = false}) => users.value.any((u) {
    final perms = roleOf(u).permissions;
    final allowed = lockdown ? (perms.admin || perms.unlockLockdown) : perms.admin;
    return allowed && hasPin(u.id);
  });

  /// Finds the first user whose personal PIN matches [pin] and whose role
  /// permits unlocking Kiosk Mode (or Lockdown Mode when [lockdown] is true).
  KioskUser? matchUnlockPin(String pin, {bool lockdown = false}) {
    if (pin.isEmpty) return null;
    for (final u in users.value) {
      final perms = roleOf(u).permissions;
      final allowed =
          lockdown ? (perms.admin || perms.unlockLockdown) : perms.admin;
      if (allowed && _pins[u.id] == pin) return u;
    }
    return null;
  }

  /// Returns the explicit Ground Control person ID linked to [user], or `''`
  /// when not linked.
  String resolvedGroundControlId(KioskUser user) {
    if (user.isGuest) return '';
    return user.groundControlId;
  }

  Map<String, Object?>? _matchGroundControlPerson({
    required String personEntity,
    required String name,
    required List<Map<String, Object?>> gcPeople,
    required Set<String> takenIds,
  }) {
    if (personEntity.isNotEmpty) {
      for (final gp in gcPeople) {
        final pid = '${gp['id'] ?? ''}'.trim();
        if (pid.isEmpty || takenIds.contains(pid)) continue;
        if (thingsOf(pid, gcPeople)['person'] == personEntity) {
          return gp;
        }
      }
    }
    final nameLower = name.trim().toLowerCase();
    final slugLower = personEntity.startsWith('person.')
        ? personEntity.substring('person.'.length).trim().toLowerCase()
        : '';
    if (nameLower.isEmpty && slugLower.isEmpty) return null;
    for (final gp in gcPeople) {
      final pid = '${gp['id'] ?? ''}'.trim();
      if (pid.isEmpty || takenIds.contains(pid)) continue;
      final gpName = '${gp['name'] ?? ''}'.trim().toLowerCase();
      if (gpName.isEmpty) continue;
      if ((nameLower.isNotEmpty && gpName == nameLower) ||
          (slugLower.isNotEmpty && gpName == slugLower)) {
        return gp;
      }
    }
    return null;
  }

  /// Finds the Kiosk Satellite user linked to Ground Control person [gcId].
  KioskUser? userForGroundControlId(String? gcId) {
    final trimmed = (gcId ?? '').trim();
    if (trimmed.isEmpty) return null;
    for (final u in users.value) {
      if (resolvedGroundControlId(u) == trimmed) return u;
    }
    return null;
  }

  /// Whether non-Guest user [user] is allowed to use this kiosk.
  bool isUserAllowedOnKiosk(KioskUser user) {
    if (user.isGuest) return false;
    return selectableUsers.any((s) => s.id == user.id);
  }

  /// Finds the allowed non-Guest Kiosk Satellite user on this kiosk linked to
  /// Ground Control person [gcId], or null if unlinked or excluded here.
  KioskUser? allowedUserForGroundControlId(String? gcId) {
    final u = userForGroundControlId(gcId);
    if (u == null || !isUserAllowedOnKiosk(u)) return null;
    return u;
  }

  /// Ground Control person IDs linked to non-Guest users allowed on this kiosk.
  List<String> get allowedGroundControlIdsOnKiosk {
    final seen = <String>{};
    return [
      for (final u in users.value)
        if (isUserAllowedOnKiosk(u))
          if (resolvedGroundControlId(u) case final id
              when id.isNotEmpty && seen.add(id))
            id,
    ];
  }

  /// Whether any Ground Control person ID in [gcIdsInView] belongs to an
  /// allowed non-Guest user on this kiosk. When no users are configured yet,
  /// any recognized Ground Control person counts.
  bool anyAllowedUserInView(Set<String> gcIdsInView) {
    if (gcIdsInView.isEmpty) return false;
    if (!multiUserConfigured || _unconfiguredSingleAdmin) return true;
    return gcIdsInView.any((id) => allowedUserForGroundControlId(id) != null);
  }

  /// First face in [facesInView] linked to an allowed user on this kiosk whose
  /// role satisfies [predicate], or null.
  ({String id, String name})? matchingFaceInView(
    Map<String, String> facesInView,
    bool Function(KioskUser user, KioskRole role) predicate,
  ) {
    if (!multiUserConfigured || facesInView.isEmpty) return null;
    if (_unconfiguredSingleAdmin) {
      final u = defaultUser;
      if (predicate(u, roleOf(u))) {
        final first = facesInView.entries.first;
        final label = first.value.trim().isNotEmpty ? first.value : u.name;
        return (id: first.key, name: label);
      }
      return null;
    }
    for (final entry in facesInView.entries) {
      final u = allowedUserForGroundControlId(entry.key);
      if (u == null) continue;
      if (predicate(u, roleOf(u))) {
        final label = entry.value.trim().isNotEmpty ? entry.value : u.name;
        return (id: entry.key, name: label);
      }
    }
    return null;
  }

  /// Whether finger gestures are allowed for [facesInView].
  /// Evaluated via the active role plus any allowed user currently in view
  /// when Face Recognition is active.
  bool allowsFingerGestures({
    required Set<String> facesInView,
    required bool faceRecognitionActive,
  }) {
    if (!rolePermissionsEnforced) return true;
    if (activeRole.permissions.gestures) return true;
    if (!multiUserConfigured || !faceRecognitionActive || facesInView.isEmpty) {
      return false;
    }
    return facesInView.any((id) {
      final u = allowedUserForGroundControlId(id);
      return u != null && roleOf(u).permissions.gestures;
    });
  }

  /// Whether an allowed user in [facesInView] has a role with `gestures`
  /// permission (used to let finger gestures past a face-locked screensaver).
  bool anyFaceInViewAllowsGestures(Set<String> facesInView) {
    if (!multiUserConfigured || _unconfiguredSingleAdmin) {
      return (!rolePermissionsEnforced || activeRole.permissions.gestures) &&
          facesInView.isNotEmpty;
    }
    return facesInView.any((id) {
      final u = allowedUserForGroundControlId(id);
      return u != null && roleOf(u).permissions.gestures;
    });
  }

  /// Evaluates whether an At a Glance tap action is allowed right now,
  /// returning `faceAllowedId` when Face Recognition unlocked the tap for a
  /// recognized allowed user while the active role did not allow it.
  ({bool allowed, String? faceAllowedId}) evaluateGlanceTap({
    required Set<String> facesInView,
    required String? atKiosk,
    required bool faceRecognitionActive,
  }) {
    if (!rolePermissionsEnforced) {
      return (allowed: true, faceAllowedId: null);
    }
    if (multiUserConfigured && faceRecognitionActive && facesInView.isNotEmpty) {
      bool qualifies(String id) {
        final u = allowedUserForGroundControlId(id);
        return u != null && roleOf(u).permissions.glanceActions;
      }

      String? matchedFace;
      if (atKiosk != null &&
          facesInView.contains(atKiosk) &&
          qualifies(atKiosk)) {
        matchedFace = atKiosk;
      } else {
        for (final id in facesInView) {
          if (qualifies(id)) {
            matchedFace = id;
            break;
          }
        }
      }
      if (matchedFace != null) {
        return (
          allowed: true,
          faceAllowedId: activeRole.permissions.glanceActions
              ? null
              : matchedFace,
        );
      }
    }
    return (allowed: activeRole.permissions.glanceActions, faceAllowedId: null);
  }

  /// Resolves the Ground Control Voice Match policy and person IDs for the
  /// configured `voice_match.policy` setting (`'anyone'` or `'allowed'`).
  ({String policy, List<String> people}) resolveVoiceMatchGate(
    String policySetting,
  ) {
    if (policySetting != 'allowed' && policySetting != 'people') {
      return (policy: 'anyone', people: const <String>[]);
    }
    if (!multiUserConfigured || _unconfiguredSingleAdmin) {
      return (policy: 'enrolled', people: const <String>[]);
    }
    final ids = allowedGroundControlIdsOnKiosk;
    return (
      policy: 'people',
      people: ids.isEmpty ? const <String>['__none__'] : ids,
    );
  }

  /// Personal feature associations configured on the user linked to [gcId].
  Map<String, String> thingsForGroundControlId(String? gcId) {
    final u = userForGroundControlId(gcId);
    if (u == null) return const {};
    return personalThingsMap(u);
  }

  /// Parsed `MusicPick` when [user]'s personal playlist was chosen via the
  /// Music picker, or null when unset or stored as a plain name string.
  MusicPick? personalPlaylistPickOf(KioskUser user) {
    final raw = user.playlist.trim();
    if (!raw.startsWith('{')) return null;
    try {
      return MusicPick.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  /// Clean playlist title or query string for [user]'s personal playlist.
  String? personalPlaylistTitleOf(KioskUser user) {
    final raw = user.playlist.trim();
    if (raw.isEmpty) return null;
    final pick = personalPlaylistPickOf(user);
    if (pick != null) {
      final title = (pick.item?.title ?? pick.random?.name ?? '').trim();
      return title.isEmpty ? null : title;
    }
    return raw;
  }

  /// Map of `"my"` associations configured on [user] in Users & Roles.
  Map<String, String> personalThingsMap(KioskUser user) {
    if (user.isGuest) return const {};
    final playlistTitle = personalPlaylistTitleOf(user);
    return {
      if (user.personEntity.isNotEmpty) 'person': user.personEntity,
      if (user.calendars.isNotEmpty) 'calendar': user.calendars.first,
      if (user.todoList.isNotEmpty) 'todo_list': user.todoList,
      'playlist': ?playlistTitle,
    };
  }

  /// Resolves the Kiosk Satellite user matching Voice Match [speaker].
  KioskUser? userForSpeaker(Speaking speaker) {
    final byGc = userForGroundControlId(speaker.id);
    if (byGc != null) return byGc;
    final person = speaker.things['person']?.trim() ?? '';
    if (person.isNotEmpty) {
      for (final u in users.value) {
        if (u.personEntity == person) return u;
      }
    }
    final lower = speaker.name.trim().toLowerCase();
    if (lower.isNotEmpty) {
      for (final u in users.value) {
        if (u.name.trim().toLowerCase() == lower) return u;
      }
    }
    return null;
  }

  /// Enriches Ground Control's [voiceMatchSpeaking] with the matched user's
  /// associations from Users & Roles, or falls back to the active non-Guest
  /// kiosk user when Voice Match is off (`!voiceMatchActive`).
  Speaking? effectiveSpeaking(
    Speaking? voiceMatchSpeaking, {
    required bool voiceMatchActive,
  }) {
    if (voiceMatchSpeaking != null) {
      final matched = userForSpeaker(voiceMatchSpeaking);
      if (matched == null) return voiceMatchSpeaking;
      return Speaking(
        id: voiceMatchSpeaking.id,
        name: voiceMatchSpeaking.name,
        by: voiceMatchSpeaking.by,
        things: {
          ...voiceMatchSpeaking.things,
          ...personalThingsMap(matched),
        },
      );
    }
    if (!voiceMatchActive) {
      final active = activeUser.value;
      if (!active.isGuest) {
        final gcId = resolvedGroundControlId(active);
        return Speaking(
          id: gcId.isEmpty ? null : gcId,
          name: active.name,
          by: 'active_user',
          things: personalThingsMap(active),
        );
      }
    }
    return null;
  }

  /// Personal Home Assistant token for the recognized speaker in the current
  /// voice turn, falling back to the active user's personal HA token, or the
  /// kiosk's main HA token.
  String effectiveHaVoiceToken() {
    final speakerUser = _currentVoiceSpeakerUser;
    if (speakerUser != null) {
      final tok = haTokenOf(speakerUser.id)?.trim() ?? '';
      if (tok.isNotEmpty) return tok;
    }
    final active = activeUser.value;
    final tok = haTokenOf(active.id)?.trim() ?? '';
    if (tok.isNotEmpty) return tok;
    return _settings.get(defs.haToken);
  }

  /// Safe public snapshot of the active user and their role (no PINs or
  /// tokens), used by the WebView JS API and Plugin SDK.
  Map<String, Object?> activeUserPublicJson() {
    final u = activeUser.value;
    final r = roleOf(u);
    return {
      'id': u.id,
      'name': u.name,
      'isGuest': u.isGuest,
      'color': u.color,
      'personEntity': u.personEntity,
      'role': {
        'id': r.id,
        'name': r.name,
        'permissions': r.permissions.toJson(),
      },
    };
  }

  /// Reads one personal association (`person`, `calendar`, `todo_list` or
  /// `playlist`) configured on [user], or null if unset.
  String? personalThingOf(KioskUser user, String thing) => switch (thing) {
    'person' => user.personEntity.isEmpty ? null : user.personEntity,
    'calendar' => user.calendars.isEmpty ? null : user.calendars.first,
    'todo_list' => user.todoList.isEmpty ? null : user.todoList,
    'playlist' => personalPlaylistTitleOf(user),
    _ => null,
  };

  /// True when at least one configured user has [thing] set.
  bool anyUserHasThing(String thing) =>
      users.value.any((u) => personalThingOf(u, thing) != null);

  /// Resolves the Home Assistant `person.*` entity for [calendarEntity] from
  /// Users & Roles, falling back to [storedPerson] when no user claims it.
  String resolvedPersonForCalendar(
    String calendarEntity, {
    String storedPerson = '',
  }) {
    for (final u in users.value) {
      if (u.calendars.contains(calendarEntity) && u.personEntity.isNotEmpty) {
        return u.personEntity;
      }
    }
    return storedPerson;
  }

  /// Resolves the Home Assistant `person.*` entity for [todoEntity] from
  /// Users & Roles, falling back to [storedPerson] when no user claims it.
  String resolvedPersonForTodo(
    String todoEntity, {
    String storedPerson = '',
  }) {
    for (final u in users.value) {
      if (u.todoList == todoEntity && u.personEntity.isNotEmpty) {
        return u.personEntity;
      }
    }
    return storedPerson;
  }

  /// Whether [entity] (with optional Home Assistant `person.*` link [person])
  /// should be shown to the currently active user when a user keeps their
  /// personal calendar and to-do list private.
  bool calendarVisibleToActiveUser(String entity, {String person = ''}) {
    if (!multiUserConfigured) return true;
    final owners = [
      for (final u in users.value)
        if (u.calendars.contains(entity) ||
            (person.isNotEmpty && u.personEntity == person))
          u,
    ];
    if (owners.isEmpty || !owners.any((u) => u.privateCalendarTodo)) {
      return true;
    }
    final activeId = activeUser.value.id;
    return owners.any((u) => u.id == activeId);
  }

  /// Whether to-do list [entity] (with optional Home Assistant `person.*` link
  /// [person]) should be shown to the currently active user when a user keeps
  /// their personal calendar and to-do list private.
  bool todoListVisibleToActiveUser(String entity, {String person = ''}) {
    if (!multiUserConfigured) return true;
    final owners = [
      for (final u in users.value)
        if (u.todoList == entity ||
            (person.isNotEmpty && u.personEntity == person))
          u,
    ];
    if (owners.isEmpty || !owners.any((u) => u.privateCalendarTodo)) {
      return true;
    }
    final activeId = activeUser.value.id;
    return owners.any((u) => u.id == activeId);
  }

  /// Auth headers for loading [personEntity] pictures from Home Assistant.
  ({String url, Map<String, String> headers})? pictureRequest(
    String personEntity,
  ) {
    final url = pictures.value[personEntity];
    final token = _settings.get(defs.haToken);
    if (url == null || url.isEmpty || token.isEmpty) return null;
    return (url: url, headers: {'Authorization': 'Bearer $token'});
  }

  @override
  Future<void> init() async {
    _reloadFromSettings(initial: true);
    _settingsSub = bus.on<SettingChanged>().listen((e) {
      if (_directorySettingKeys.contains(e.key)) {
        _reloadFromSettings();
      } else if (e.key == defs.usersShowInDrawer.key ||
          e.key == defs.kioskEnabled.key) {
        revision.value++;
        bus.publish(const UsersDirectoryChanged());
      } else if (e.key == defs.usersIdleRevertMinutes.key) {
        _armIdleRevert();
      } else if (e.key == defs.usersVisionSwitch.key ||
          e.key == defs.usersVisionSwitchPin.key) {
        _promptedGcIds.clear();
        _manualDismissedGcIds.clear();
        final candidate =
            _leadGcId ?? (_presentGcIds.isEmpty ? null : _presentGcIds.first);
        if (candidate != null) _evaluateVisionFace(candidate);
      } else if (e.key == defs.voiceEnabled.key ||
          e.key == defs.voiceCompanionMode.key) {
        if (_settings.companionScreen || !_settings.get(defs.voiceEnabled)) {
          _currentVoiceSpeakerUser = null;
        }
      } else if (e.key == defs.haUrl.key || e.key == defs.haToken.key) {
        unawaited(refreshPersonDetails());
      } else if (e.key == defs.sendspinMaUrl.key ||
          e.key == defs.sendspinMaToken.key) {
        _cachedMaUsers = null;
        _maUsersCachedAt = null;
        _cachedMaPlaylists.clear();
        _bump();
      }
    });
    _gcSub = bus.on<RemoteStatusChanged>().listen((e) {
      if (e.topic == 'ground-control') {
        _bump();
      }
    });
    _activitySub = bus.on<ActivityDetected>().listen((e) {
      if (e.source == 'touch') noteInteraction();
    });
    _faceInViewSub = bus.on<FaceInViewChanged>().listen(_onFaceInView);
    _faceArrivedSub = bus.on<FaceArrived>().listen(_onFaceArrived);
    _faceLeftSub = bus.on<FaceLeft>().listen(_onFaceLeft);
    _voiceSpeakerSub = bus.on<VoiceSpeakerChanged>().listen(_onVoiceSpeaker);
    _companionSpeakerSub = bus
        .on<CompanionSpeakerChanged>()
        .listen(_onCompanionSpeaker);
    _saverSub = bus.on<ScreensaverStateChanged>().listen((e) {
      if (e.active) {
        _manualDismissedGcIds.clear();
        if (_activeByVision && _presentGcIds.isEmpty) {
          _revertVisionSession('screensaver');
        }
      }
    });
    _registerCommands();
    if (_haBase.isNotEmpty && _settings.get(defs.haToken).isNotEmpty) {
      unawaited(refreshPersonDetails());
    }
  }

  @override
  Future<void> dispose() async {
    _idleTimer?.cancel();
    await _settingsSub?.cancel();
    await _gcSub?.cancel();
    await _activitySub?.cancel();
    await _faceInViewSub?.cancel();
    await _faceArrivedSub?.cancel();
    await _faceLeftSub?.cancel();
    await _voiceSpeakerSub?.cancel();
    await _companionSpeakerSub?.cancel();
    await _saverSub?.cancel();
    await _haSocket?.close();
  }

  void _reloadFromSettings({bool initial = false}) {
    final prevActive = activeUser.value;
    roles.value = decodeRoles(_settings.get(defs.usersRoles));
    users.value = decodeUsers(_settings.get(defs.usersDirectory));
    _guest = decodeGuestUser(_settings.get(defs.usersGuest));
    _pins = decodeUserSecrets(_settings.get(defs.usersPins));
    _haTokens = decodeUserSecrets(
      _settings.get(defs.usersHaTokens),
      allowGuest: true,
    );
    _maTokens = decodeUserSecrets(
      _settings.get(defs.usersMaTokens),
      allowGuest: true,
    );
    _defaultProfileId = _settings.get(defs.usersDefaultProfile).trim();
    _allowed = decodeAllowedProfiles(_settings.get(defs.usersAllowedProfiles));

    KioskUser nextActive;
    if (initial) {
      nextActive = defaultUser;
    } else {
      final stillThere = userById(prevActive.id);
      final selectable = selectableUsers.any((u) => u.id == prevActive.id);
      nextActive = (stillThere != null && selectable) ? stillThere : defaultUser;
    }
    final changedUser = nextActive.id != prevActive.id || nextActive != prevActive;
    activeUser.value = nextActive;
    if (initial) {
      _lastAnalyticsActiveUserId = nextActive.id;
    }
    if (changedUser && nextActive.id != prevActive.id) {
      _activeByVision = false;
    }
    _armIdleRevert();
    _bump(
      publishActive: !initial && changedUser,
      previousDashboard: prevActive.dashboard,
    );
    if (users.value.any((u) => u.personEntity.isNotEmpty)) {
      unawaited(refreshPersonDetails());
    }
  }

  void _bump({bool publishActive = false, String previousDashboard = ''}) {
    revision.value++;
    bus.publish(const RemoteStatusChanged('users'));
    bus.publish(const UsersDirectoryChanged());
    if (publishActive) {
      final u = activeUser.value;
      if (u.id != _lastAnalyticsActiveUserId) {
        _lastAnalyticsActiveUserId = u.id;
        unawaited(UsageCounters.bump(_settings, 'users_switches'));
      }
      bus.publish(
        ActiveUserChanged(
          userId: u.id,
          name: u.name,
          roleId: roleOf(u).id,
          dashboard: u.dashboard,
          previousDashboard: previousDashboard,
        ),
      );
    }
  }

  /// Resets the idle revert clock while someone interacts with the kiosk.
  void noteInteraction() {
    _lastTouchAt = DateTime.now();
    if (_idleTimer != null) _armIdleRevert();
  }

  void _armIdleRevert() {
    _idleTimer?.cancel();
    _idleTimer = null;
    final defUser = defaultUser;
    if (activeUser.value.id == defUser.id) return;
    final minutes =
        int.tryParse(_settings.get(defs.usersIdleRevertMinutes).trim()) ?? 2;
    if (minutes <= 0) return;
    _idleTimer = Timer(_idleRevertUnit * minutes, () {
      _idleTimer = null;
      final fallback = defaultUser;
      if (activeUser.value.id == fallback.id) return;
      log.info(
        name,
        'idle timeout: switching from ${activeUser.value.name} back to '
        '${fallback.name}',
      );
      final prevDash = activeUser.value.dashboard;
      _activeByVision = false;
      _manualDismissedGcIds.clear();
      activeUser.value = fallback;
      _bump(publishActive: true, previousDashboard: prevDash);
    });
  }

  bool get _touchActiveRecently {
    final last = _lastTouchAt;
    if (last == null) return false;
    return DateTime.now().difference(last) < _visionTouchGuard;
  }

  void _onFaceInView(FaceInViewChanged e) {
    final nextPresent = <String>{for (final p in e.people) p.id, ?e.id};
    _promptedGcIds.removeWhere((id) => !nextPresent.contains(id));
    _manualDismissedGcIds.removeWhere((id) => !nextPresent.contains(id));
    _leadGcId = e.id;
    _presentGcIds
      ..clear()
      ..addAll(nextPresent);
    final candidate =
        e.id ?? (nextPresent.isEmpty ? null : nextPresent.first);
    if (candidate != null) _evaluateVisionFace(candidate);
  }

  void _onFaceArrived(FaceArrived e) {
    _presentGcIds.add(e.id);
    _leadGcId ??= e.id;
    _promptedGcIds.remove(e.id);
    _manualDismissedGcIds.remove(e.id);
    _evaluateVisionFace(e.id);
  }

  void _evaluateVisionFace(String gcId) {
    if (!multiUserConfigured) return;
    if (!_settings.visible(defs.usersVisionSwitch)) return;
    final mode = _settings.get(defs.usersVisionSwitch);
    if (mode == 'off') return;

    final target = userForGroundControlId(gcId);
    if (target == null) return;
    if (!selectableUsers.any((u) => u.id == target.id)) return;
    if (target.id == activeUser.value.id) {
      _promptedGcIds.remove(gcId);
      return;
    }

    // If someone manually switched away while this person was already in view,
    // honor that choice until they leave the camera view or the session resets.
    if (_manualDismissedGcIds.contains(gcId)) {
      return;
    }

    // Never hijack the screen mid-touch if another non-default user is
    // actively operating the kiosk.
    final current = activeUser.value;
    if (current.id != defaultUser.id &&
        !current.isGuest &&
        _touchActiveRecently) {
      return;
    }

    if (mode == 'ask') {
      if (_promptedGcIds.add(gcId)) {
        bus.publish(
          FaceProfilePromptRequested(
            id: gcId,
            name: target.name,
            userId: target.id,
          ),
        );
      }
      return;
    }

    // Automatic mode: respect PIN-protected profiles unless
    // usersVisionSwitchPin explicitly allows Vision Match to unlock them.
    final needsPin = requiresPinForManualSwitch(target);
    if (needsPin && !_settings.get(defs.usersVisionSwitchPin)) {
      if (_promptedGcIds.add(gcId)) {
        bus.publish(
          FaceProfilePromptRequested(
            id: gcId,
            name: target.name,
            userId: target.id,
          ),
        );
      }
      return;
    }

    final prevDash = current.dashboard;
    activeUser.value = target;
    _activeByVision = true;
    _promptedGcIds.remove(gcId);
    _armIdleRevert();
    log.info(
      name,
      'Vision Match switched profile to ${target.name} (${roleOf(target).name})',
    );
    _bump(publishActive: true, previousDashboard: prevDash);
    bus.publish(FaceProfileSwitched(id: gcId, name: target.name));
  }

  void _onFaceLeft(FaceLeft e) {
    _presentGcIds.remove(e.id);
    _promptedGcIds.remove(e.id);
    if (_leadGcId == e.id) _leadGcId = null;
    _manualDismissedGcIds.remove(e.id);
    if (!_activeByVision) return;
    final current = activeUser.value;
    if (resolvedGroundControlId(current) != e.id) return;
    if (_touchActiveRecently) return;
    // If another recognized allowed user is still standing at the kiosk in
    // automatic mode, hand off to them; otherwise revert to defaultUser.
    if (_settings.visible(defs.usersVisionSwitch) &&
        _settings.get(defs.usersVisionSwitch) == 'auto') {
      for (final otherGcId in _presentGcIds) {
        if (_manualDismissedGcIds.contains(otherGcId)) continue;
        final other = userForGroundControlId(otherGcId);
        if (other != null &&
            selectableUsers.any((u) => u.id == other.id) &&
            (!requiresPinForManualSwitch(other) ||
                _settings.get(defs.usersVisionSwitchPin))) {
          final prevDash = current.dashboard;
          activeUser.value = other;
          _activeByVision = true;
          _armIdleRevert();
          _bump(publishActive: true, previousDashboard: prevDash);
          bus.publish(FaceProfileSwitched(id: otherGcId, name: other.name));
          return;
        }
      }
    }
    _revertVisionSession('departure');
  }

  KioskUser? _matchVoiceSpeaker({
    required String name,
    String? id,
    String? by,
    String? person,
  }) {
    final gcThings = thingsOf(id, _groundControlPeople());
    return userForSpeaker(
      Speaking(
        id: id,
        name: name,
        by: by,
        things: {
          ...gcThings,
          if ((gcThings['person'] ?? '').isEmpty &&
              person != null &&
              person.trim().isNotEmpty)
            'person': person.trim(),
        },
      ),
    );
  }

  void _onVoiceSpeaker(VoiceSpeakerChanged e) {
    if (_settings.companionScreen) return;
    if (e.name.trim().isEmpty) {
      _currentVoiceSpeakerUser = null;
      return;
    }
    final matched = _matchVoiceSpeaker(
      name: e.name,
      id: e.id,
      by: e.by,
      person: e.person,
    );
    _currentVoiceSpeakerUser = matched;
    _switchProfileForVoiceSpeaker(matched);
  }

  void _onCompanionSpeaker(CompanionSpeakerChanged e) {
    if (!_settings.companionScreen) return;
    if (e.name.trim().isEmpty) return;
    final matched = _matchVoiceSpeaker(
      name: e.name,
      id: e.id,
      by: e.by,
      person: e.person,
    );
    _switchProfileForVoiceSpeaker(matched);
  }

  void _switchProfileForVoiceSpeaker(KioskUser? matched) {
    if (matched == null || !multiUserConfigured) return;
    if (!_settings.visible(defs.usersVoiceSwitch)) return;
    if (_settings.get(defs.usersVoiceSwitch) != 'auto') return;
    if (!selectableUsers.any((u) => u.id == matched.id)) return;
    if (matched.id == activeUser.value.id) return;
    final needsPin = requiresPinForManualSwitch(matched);
    if (needsPin && !_settings.get(defs.usersVoiceSwitchPin)) return;

    final prevDash = activeUser.value.dashboard;
    activeUser.value = matched;
    _activeByVision = false;
    _promptedGcIds.clear();
    _armIdleRevert();
    log.info(
      name,
      'Voice Match switched profile to ${matched.name} (${roleOf(matched).name})',
    );
    _bump(publishActive: true, previousDashboard: prevDash);
  }

  void _revertVisionSession(String reason) {
    final fallback = defaultUser;
    final current = activeUser.value;
    _activeByVision = false;
    if (current.id == fallback.id) return;
    log.info(
      name,
      'Vision Match $reason: switching from ${current.name} back to '
      '${fallback.name}',
    );
    final prevDash = current.dashboard;
    activeUser.value = fallback;
    _armIdleRevert();
    _bump(publishActive: true, previousDashboard: prevDash);
  }

  /// Handles tapping a Vision Match "Tap to switch profile" recognition card:
  /// switches directly when no PIN is required, or opens the Profile Switcher
  /// PIN keypad targeted to [userId].
  void activateFromVisionPrompt(String userId) {
    final target = userById(userId);
    if (target == null) return;
    if (!selectableUsers.any((u) => u.id == target.id)) return;
    if (requiresPinForManualSwitch(target)) {
      bus.publish(ProfileSwitcherRequested(targetUserId: target.id));
      return;
    }
    final prevDash = activeUser.value.dashboard;
    final changed = activeUser.value.id != target.id;
    final targetGc = resolvedGroundControlId(target);
    if (targetGc.isNotEmpty) _manualDismissedGcIds.remove(targetGc);
    activeUser.value = target;
    _activeByVision = true;
    _armIdleRevert();
    if (changed) {
      log.info(name, 'Vision Match prompt activated: ${target.name}');
      _bump(publishActive: true, previousDashboard: prevDash);
    }
  }

  /// Switches the active user session. Returns an error code (`no_such_user`,
  /// `not_allowed`, `pin_required` or `wrong_pin`) on refusal, or null on
  /// success.
  String? switchActiveUser(
    String userId, {
    String? pin,
    bool bypassPin = false,
    bool fromDeviceTouch = false,
  }) {
    final target = userById(userId.trim().isEmpty ? guestUserId : userId.trim());
    if (target == null) return 'no_such_user';
    if (!selectableUsers.any((u) => u.id == target.id)) return 'not_allowed';
    if (!bypassPin &&
        target.id != activeUser.value.id &&
        requiresPinForManualSwitch(target)) {
      if (pin == null || pin.isEmpty) return 'pin_required';
      if (!verifyUserPin(target.id, pin)) return 'wrong_pin';
    }
    final prevUser = activeUser.value;
    final prevDash = prevUser.dashboard;
    final changed = prevUser.id != target.id;
    activeUser.value = target;
    _activeByVision = false;
    _promptedGcIds.clear();
    if (changed) {
      if (fromDeviceTouch) noteInteraction();
      final prevGc = resolvedGroundControlId(prevUser);
      final targetGc = resolvedGroundControlId(target);
      _manualDismissedGcIds
        ..addAll(_presentGcIds)
        ..removeWhere((id) => id.isEmpty);
      if (prevGc.isNotEmpty) _manualDismissedGcIds.add(prevGc);
      if (targetGc.isNotEmpty) _manualDismissedGcIds.remove(targetGc);
      _armIdleRevert();
      log.info(name, 'active user: ${target.name} (${roleOf(target).name})');
      _bump(publishActive: true, previousDashboard: prevDash);
    } else {
      _armIdleRevert();
    }
    return null;
  }

  String get _haBase =>
      _settings.get(defs.haUrl).trim().replaceFirst(RegExp(r'/+$'), '');

  Future<List<Map<String, Object?>>> _defaultFetchHaStates() async {
    final base = _haBase;
    final token = _settings.get(defs.haToken);
    if (base.isEmpty || token.isEmpty) return const [];
    final r = await http
        .get(
          Uri.parse('$base/api/states'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return const [];
    final decoded = jsonDecode(r.body);
    if (decoded is! List) return const [];
    return [
      for (final item in decoded)
        if (item is Map) item.cast<String, Object?>(),
    ];
  }

  Future<({String type, Uint8List bytes})?> _defaultFetchPictureBytes(
    String url,
  ) async {
    final token = _settings.get(defs.haToken);
    if (url.isEmpty || token.isEmpty) return null;
    final r = await http
        .get(
          Uri.parse(url),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    if (r.statusCode != 200 || r.bodyBytes.isEmpty) return null;
    if (r.bodyBytes.length > 4 * 1024 * 1024) return null;
    final type = (r.headers['content-type'] ?? 'image/jpeg')
        .split(';')
        .first
        .trim();
    return (type: type.isEmpty ? 'image/jpeg' : type, bytes: r.bodyBytes);
  }

  Future<HaAuthInfo> _defaultFetchHaAuthInfo() async {
    final base = _haBase;
    final token = _settings.get(defs.haToken).trim();
    if (base.isEmpty || token.isEmpty) {
      return (currentUserId: null, adminUserIds: const <String>{});
    }
    final shared = _haSocket;
    final socket =
        shared ??
        HaSocket(
          baseUrl: () => _settings.get(defs.haUrl),
          token: () => _settings.get(defs.haToken),
        );
    String? currentUserId;
    final adminIds = <String>{};
    try {
      try {
        final current = await socket
            .request(const {'type': 'auth/current_user'})
            .timeout(const Duration(seconds: 4));
        if (current is Map) {
          final id = '${current['id'] ?? ''}'.trim();
          if (id.isNotEmpty) {
            currentUserId = id;
            if (current['is_admin'] == true || current['is_owner'] == true) {
              adminIds.add(id);
            }
          }
        }
      } catch (_) {}
      try {
        final list = await socket
            .request(const {'type': 'config/auth/list'})
            .timeout(const Duration(seconds: 4));
        if (list is List) {
          for (final item in list) {
            if (item is! Map) continue;
            if (item['system_generated'] == true ||
                item['is_active'] == false) {
              continue;
            }
            if (item['is_admin'] == true || item['is_owner'] == true) {
              final id = '${item['id'] ?? ''}'.trim();
              if (id.isNotEmpty) adminIds.add(id);
            }
          }
        }
      } catch (_) {}
    } finally {
      if (shared == null) {
        await socket.close();
      }
    }
    return (currentUserId: currentUserId, adminUserIds: adminIds);
  }

  /// Picks which imported Home Assistant person entities should default to
  /// `Admin` when no admin role was chosen explicitly: first the owner of
  /// Kiosk Satellite's Home Assistant token, else any Home Assistant
  /// administrator account, else a sole imported person.
  static Set<String> preferredImportedAdminEntities(
    List<HaPersonRecord> candidates,
    HaAuthInfo auth,
  ) {
    final tokenOwners = <String>{
      if (auth.currentUserId != null && auth.currentUserId!.isNotEmpty)
        for (final p in candidates)
          if (p.haUserId == auth.currentUserId) p.entity,
    };
    if (tokenOwners.isNotEmpty) return tokenOwners;
    final haAdmins = <String>{
      for (final p in candidates)
        if (p.haUserId.isNotEmpty && auth.adminUserIds.contains(p.haUserId))
          p.entity,
    };
    if (haAdmins.isNotEmpty) return haAdmins;
    if (candidates.length == 1) return {candidates.first.entity};
    return const <String>{};
  }

  /// Reads every `person.*` entity from Home Assistant.
  Future<List<HaPersonRecord>> fetchHaPersons() async {
    try {
      final states = await _fetchHaStates();
      final base = _haBase;
      final out = <HaPersonRecord>[];
      final nextPictures = <String, String>{...pictures.value};
      var updatedUsers = false;
      final currentUsers = [...users.value];
      for (final s in states) {
        final entity = '${s['entity_id'] ?? ''}'.trim();
        if (!entity.startsWith('person.')) continue;
        final attrs = s['attributes'];
        final map = attrs is Map ? attrs : const <Object?, Object?>{};
        final friendly = '${map['friendly_name'] ?? ''}'.trim();
        final fallback = entity.substring('person.'.length);
        final haUser = '${map['user_id'] ?? ''}'.trim();
        final rawPic = '${map['entity_picture'] ?? ''}'.trim();
        final picUrl = rawPic.isEmpty
            ? null
            : rawPic.startsWith('http://') || rawPic.startsWith('https://')
            ? rawPic
            : base.isEmpty
            ? null
            : '$base${rawPic.startsWith('/') ? '' : '/'}$rawPic';
        if (picUrl != null) {
          nextPictures[entity] = picUrl;
        } else {
          nextPictures.remove(entity);
        }
        out.add((
          entity: entity,
          name: friendly.isEmpty ? fallback : friendly,
          haUserId: haUser,
          pictureUrl: picUrl,
        ));
        for (var i = 0; i < currentUsers.length; i++) {
          final u = currentUsers[i];
          if (u.personEntity == entity && haUser.isNotEmpty && u.haUserId != haUser) {
            currentUsers[i] = u.copyWith(haUserId: haUser);
            updatedUsers = true;
          }
        }
      }
      out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      if (!mapEquals(pictures.value, nextPictures)) {
        pictures.value = Map.unmodifiable(nextPictures);
        _bump();
      }
      if (updatedUsers) {
        await _settings.set(defs.usersDirectory, encodeUsers(currentUsers));
      }
      return out;
    } catch (e) {
      log.debug(name, 'Home Assistant person lookup skipped: $e');
      return const [];
    }
  }

  Future<void> refreshPersonDetails() async {
    await fetchHaPersons();
  }

  bool get maConfigured =>
      _settings.get(defs.sendspinMaUrl).trim().isNotEmpty &&
      _settings.get(defs.sendspinMaToken).trim().isNotEmpty;

  String get _maTokenLabel {
    final dev = _settings.get(defs.deviceName).trim();
    return dev.isEmpty ? 'Kiosk Satellite' : 'Kiosk Satellite ($dev)';
  }

  Future<List<MaUserRecord>?> _defaultFetchMaUsers() async {
    final baseUrl = _settings.get(defs.sendspinMaUrl).trim();
    final token = _settings.get(defs.sendspinMaToken).trim();
    if (baseUrl.isEmpty || token.isEmpty) return null;
    final api = MusicAssistantApi(baseUrl: baseUrl, token: token);
    final res = await api.call(
      'auth/users',
      timeout: const Duration(seconds: 8),
    );
    if (!res.ok || res.result is! List) return null;
    final out = <MaUserRecord>[];
    for (final raw in res.result as List) {
      if (raw is! Map) continue;
      if (raw['enabled'] == false) continue;
      final role = '${raw['role'] ?? 'user'}'.trim();
      final username = '${raw['username'] ?? ''}'.trim();
      final userId = '${raw['user_id'] ?? ''}'.trim();
      if (userId.isEmpty || username.isEmpty) continue;
      // Skip Music Assistant's internal service accounts.
      if (role == 'service' || username == 'homeassistant_system') continue;
      final display = '${raw['display_name'] ?? ''}'.trim();
      out.add((
        userId: userId,
        username: username,
        displayName: display.isEmpty ? username : display,
        role: role,
      ));
    }
    out.sort(
      (a, b) => a.displayName.toLowerCase().compareTo(
        b.displayName.toLowerCase(),
      ),
    );
    return out;
  }

  Future<String?> _defaultCreateMaToken(String maUserId, String label) async {
    final baseUrl = _settings.get(defs.sendspinMaUrl).trim();
    final token = _settings.get(defs.sendspinMaToken).trim();
    if (baseUrl.isEmpty || token.isEmpty || maUserId.trim().isEmpty) {
      return null;
    }
    final api = MusicAssistantApi(baseUrl: baseUrl, token: token);
    final res = await api.call(
      'auth/token/create',
      args: {'name': label, 'user_id': maUserId.trim()},
      timeout: const Duration(seconds: 8),
    );
    if (!res.ok || res.result is! String) return null;
    final minted = (res.result as String).trim();
    return minted.isEmpty ? null : minted;
  }

  /// Lists Music Assistant user accounts when Music Assistant is configured
  /// and the server token has permission to read `auth/users`.
  Future<List<MaUserRecord>?> fetchMaUsers({bool force = false}) async {
    final now = DateTime.now();
    if (!force &&
        _cachedMaUsers != null &&
        _maUsersCachedAt != null &&
        now.difference(_maUsersCachedAt!) < const Duration(seconds: 45)) {
      return _cachedMaUsers;
    }
    final loaded = await _fetchMaUsers();
    if (loaded != null) {
      _cachedMaUsers = List.unmodifiable(loaded);
      _maUsersCachedAt = now;
    }
    return loaded;
  }

  Future<List<String>?> _defaultFetchMaPlaylists(String? userId) async {
    final baseUrl = _settings.get(defs.sendspinMaUrl).trim();
    final serverToken = _settings.get(defs.sendspinMaToken).trim();
    final userToken = userId == null ? '' : (_maTokens[userId]?.trim() ?? '');
    final primaryToken = userToken.isNotEmpty ? userToken : serverToken;
    if (baseUrl.isEmpty || primaryToken.isEmpty) return null;

    Future<List<String>?> queryWith(String token) async {
      final api = MusicAssistantApi(baseUrl: baseUrl, token: token);
      final res = await api.call(
        'music/playlists/library_items',
        args: const {'limit': 200, 'order_by': 'sort_name'},
        timeout: const Duration(seconds: 8),
      );
      if (!res.ok) return null;
      final rawItems = res.result is List
          ? res.result as List
          : (res.result is Map && (res.result as Map)['items'] is List)
          ? (res.result as Map)['items'] as List
          : null;
      if (rawItems == null) return null;
      final seen = <String>{};
      final names = <String>[];
      for (final item in rawItems) {
        if (item is! Map) continue;
        final title = '${item['name'] ?? ''}'.trim();
        if (title.isNotEmpty && seen.add(title.toLowerCase())) {
          names.add(title);
        }
      }
      names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      return names;
    }

    final first = await queryWith(primaryToken);
    if (first != null) return first;
    if (userToken.isNotEmpty &&
        serverToken.isNotEmpty &&
        userToken != serverToken) {
      return queryWith(serverToken);
    }
    return null;
  }

  /// Resolves the Music Assistant token to use when browsing playlists for
  /// a user being added or edited.
  ///
  /// Uses [maToken] when typed in the form, else [userId]'s saved token
  /// when it belongs to [maUserId] (or no [maUserId] is picked), else an
  /// existing or newly minted personal token for [maUserId]. Returns null
  /// when the shared server token should be used instead.
  Future<String?> resolveMaTokenForPicker({
    String? userId,
    String? maUserId,
    String? maToken,
    bool clearMaToken = false,
  }) async {
    final manual = (maToken ?? '').trim();
    if (manual.isNotEmpty) return manual;

    final uid = (userId ?? '').trim();
    final pickedMaId = (maUserId ?? '').trim();
    if (!clearMaToken && uid.isNotEmpty) {
      final existing = userById(uid);
      final savedTok = (_maTokens[uid] ?? '').trim();
      if (savedTok.isNotEmpty &&
          (pickedMaId.isEmpty || existing?.musicAssistantUserId == pickedMaId)) {
        return savedTok;
      }
    }

    if (pickedMaId.isEmpty) return null;

    for (final u in users.value) {
      if (u.musicAssistantUserId == pickedMaId) {
        final tok = (_maTokens[u.id] ?? '').trim();
        if (tok.isNotEmpty) return tok;
      }
    }
    final cached = _mintedMaTokensByMaUser[pickedMaId];
    if (cached != null && cached.isNotEmpty) return cached;

    final minted = await _createMaToken(pickedMaId, _maTokenLabel);
    if (minted != null && minted.isNotEmpty) {
      _mintedMaTokensByMaUser[pickedMaId] = minted;
      return minted;
    }
    return null;
  }

  /// Lists Music Assistant library playlist names for the personal playlist
  /// picker, preferring [userId]'s personal token when saved.
  Future<List<String>?> fetchMaPlaylists({
    String? userId,
    bool force = false,
  }) async {
    final cacheKey = (userId ?? '').trim();
    final now = DateTime.now();
    final hit = _cachedMaPlaylists[cacheKey];
    if (!force &&
        hit != null &&
        now.difference(hit.at) < const Duration(seconds: 45)) {
      return hit.items;
    }
    final loaded = await _fetchMaPlaylists(
      cacheKey.isEmpty ? null : cacheKey,
    );
    if (loaded != null) {
      _cachedMaPlaylists[cacheKey] = (
        items: List.unmodifiable(loaded),
        at: now,
      );
    }
    return loaded;
  }

  static String _newId(String prefix, String name, Set<String> taken) {
    var slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (slug.isEmpty) slug = 'item';
    if (slug.length > 24) slug = slug.substring(0, 24);
    var candidate = '${prefix}_$slug';
    if (!taken.contains(candidate)) return candidate;
    final rand = Random();
    for (var i = 0; i < 20; i++) {
      candidate = '${prefix}_${slug}_${rand.nextInt(9000) + 1000}';
      if (!taken.contains(candidate)) return candidate;
    }
    return '${prefix}_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
  }

  Map<String, Object?> statusJson() {
    final gcPeople = _groundControlPeople();
    final counts = <String, int>{guestRoleId: 1};
    for (final u in users.value) {
      final rid = roleOf(u).id;
      counts[rid] = (counts[rid] ?? 0) + 1;
    }
    Map<String, Object?> userEntry(KioskUser u) {
      final role = roleOf(u);
      final gcId = resolvedGroundControlId(u);
      return {
        ...u.toJson(),
        'calendar': u.calendars.isEmpty ? '' : u.calendars.first,
        'builtIn': u.isGuest,
        'effectiveRoleId': role.id,
        'roleName': role.name,
        'isAdmin': role.permissions.admin,
        'hasPin': hasPin(u.id),
        'hasHaToken': hasHaToken(u.id),
        'hasMaToken': hasMaToken(u.id),
        'requiresPin': requiresPinForManualSwitch(u),
        'picture':
            u.personEntity.isNotEmpty &&
            pictures.value.containsKey(u.personEntity),
        'isSoleAdmin': isSoleAdmin(u),
        'resolvedGroundControlId': gcId,
        if (_cachedMaUsers != null && u.musicAssistantUserId.isNotEmpty)
          for (final mu in _cachedMaUsers!)
            if (mu.userId == u.musicAssistantUserId)
              'musicAssistantUserName': mu.displayName,
      };
    }

    return {
      'multiUserConfigured': multiUserConfigured,
      'hasOnlyDefaultAdmin':
          _hasOnlyUntouchedSeededAdmin && defaultUser.id == defaultAdminUserId,
      'maConfigured': maConfigured,
      'gcConfigured': _settings.get(defs.groundControlEnabled),
      'anyPinSwitchUser': anyUserRequiresPinToSwitch,
      'hasAdminUser': hasAdminUser,
      'activeUserId': activeUser.value.id,
      'activeRoleId': activeRole.id,
      'canAdminister': canAdminister,
      'canSwitchProfiles': activeCanSwitchProfiles,
      'defaultProfile': defaultUser.id,
      'storedDefaultProfile': _defaultProfileId,
      'allowedProfiles': _allowed.toList()..sort(),
      'showInDrawer': _settings.get(defs.usersShowInDrawer),
      'idleRevertMinutes': _settings.get(defs.usersIdleRevertMinutes),
      'users': [for (final u in users.value) userEntry(u)],
      'guest': userEntry(_guest),
      'selectableIds': [for (final u in selectableUsers) u.id],
      'roles': [
        for (final r in roles.value)
          {
            ...r.toJson(),
            'userCount': counts[r.id] ?? 0,
          },
      ],
      'groundControlPeople': [
        for (final p in gcPeople)
          if ('${p['id'] ?? ''}'.trim().isNotEmpty)
            {
              'id': '${p['id']}'.trim(),
              'name': '${p['name'] ?? ''}'.trim(),
              if (p['color'] is String) 'color': p['color'],
            },
      ],
    };
  }

  Future<CommandResult> _saveGuestUser(Map<String, Object?> p) async {
    final maId = p.containsKey('musicAssistantUserId')
        ? '${p['musicAssistantUserId'] ?? ''}'.trim()
        : _guest.musicAssistantUserId;
    final dash = p.containsKey('dashboard')
        ? '${p['dashboard'] ?? ''}'.trim()
        : _guest.dashboard;

    final nextHaTokens = {..._haTokens};
    if (p['clearHaToken'] == true) {
      nextHaTokens.remove(guestUserId);
    } else if (p.containsKey('haToken') && p['haToken'] != null) {
      final tok = '${p['haToken']}'.trim();
      if (tok.isEmpty) {
        nextHaTokens.remove(guestUserId);
      } else {
        nextHaTokens[guestUserId] = tok;
      }
    }

    final nextMaTokens = {..._maTokens};
    final manualMaProvided =
        p.containsKey('maToken') &&
        p['maToken'] != null &&
        '${p['maToken']}'.trim().isNotEmpty;
    if (p['clearMaToken'] == true) {
      nextMaTokens.remove(guestUserId);
    } else if (p.containsKey('maToken') && p['maToken'] != null) {
      final tok = '${p['maToken']}'.trim();
      if (tok.isEmpty) {
        nextMaTokens.remove(guestUserId);
      } else {
        nextMaTokens[guestUserId] = tok;
      }
    }

    final prevMaId = _guest.musicAssistantUserId;
    if (!manualMaProvided) {
      if (maId.isEmpty &&
          prevMaId.isNotEmpty &&
          p.containsKey('musicAssistantUserId')) {
        if (p['clearMaToken'] != true && !p.containsKey('maToken')) {
          nextMaTokens.remove(guestUserId);
        }
      } else if (p['clearMaToken'] != true &&
          maId.isNotEmpty &&
          (!nextMaTokens.containsKey(guestUserId) || maId != prevMaId)) {
        final minted =
            _mintedMaTokensByMaUser.remove(maId) ??
            await _createMaToken(maId, _maTokenLabel);
        if (minted != null && minted.isNotEmpty) {
          nextMaTokens[guestUserId] = minted;
        }
      }
    }

    final savedGuest = KioskUser.guestWith(
      dashboard: dash,
      musicAssistantUserId: maId,
    );
    await _settings.set(defs.usersGuest, encodeGuestUser(savedGuest));
    if (!mapEquals(nextHaTokens, _haTokens)) {
      await _settings.set(
        defs.usersHaTokens,
        encodeUserSecrets(nextHaTokens, allowGuest: true),
      );
    }
    if (!mapEquals(nextMaTokens, _maTokens)) {
      await _settings.set(
        defs.usersMaTokens,
        encodeUserSecrets(nextMaTokens, allowGuest: true),
      );
    }
    _reloadFromSettings();
    return CommandResult.ok(statusJson());
  }

  Future<CommandResult> _saveUser(Map<String, Object?> p) async {
    final requestedId = '${p['id'] ?? ''}'.trim();
    if (requestedId == guestUserId) {
      return _saveGuestUser(p);
    }
    final name = '${p['name'] ?? ''}'.trim();
    if (name.isEmpty) {
      return const CommandResult.fail('Name is required');
    }
    final current = [...users.value];
    final existingIdx = requestedId.isEmpty
        ? -1
        : current.indexWhere((u) => u.id == requestedId);
    final existing = existingIdx >= 0 ? current[existingIdx] : null;
    final taken = {guestUserId, for (final u in current) u.id};
    final id = existing?.id ?? _newId('u', name, taken);

    final askedRole = '${p['roleId'] ?? existing?.roleId ?? ''}'.trim();
    final role = askedRole.isEmpty
        ? (hasAdminUser ? roleById(householdRoleId) : roleById(adminRoleId))
        : roleById(askedRole);
    if (existing != null && !role.permissions.admin && isSoleAdmin(existing)) {
      return const CommandResult.fail(
        'At least one user must have an administrative role',
      );
    }

    final person = p.containsKey('personEntity')
        ? '${p['personEntity'] ?? ''}'.trim()
        : (existing?.personEntity ?? '');
    final validPerson = person.startsWith('person.') ? person : '';
    var haUserId = p.containsKey('haUserId')
        ? '${p['haUserId'] ?? ''}'.trim()
        : (existing?.haUserId ?? '');
    if (validPerson.isEmpty) haUserId = '';

    final gcId = p.containsKey('groundControlId')
        ? '${p['groundControlId'] ?? ''}'.trim()
        : (existing?.groundControlId ?? '');

    final maId = p.containsKey('musicAssistantUserId')
        ? '${p['musicAssistantUserId'] ?? ''}'.trim()
        : (existing?.musicAssistantUserId ?? '');

    final color = normalizeUserColor(
      p.containsKey('color') ? '${p['color'] ?? ''}' : existing?.color,
      index: existingIdx >= 0 ? existingIdx : current.length,
    );

    final nextPins = {..._pins};
    if (p['clearPin'] == true) {
      nextPins.remove(id);
    } else if (p.containsKey('pin') && p['pin'] != null) {
      final pin = '${p['pin']}'.trim();
      if (pin.isEmpty) {
        nextPins.remove(id);
      } else {
        if (!RegExp(r'^\d{4,8}$').hasMatch(pin)) {
          return const CommandResult.fail('Enter a 4 to 8 digit PIN.');
        }
        nextPins[id] = pin;
      }
    }

    final nextHaTokens = {..._haTokens};
    if (p['clearHaToken'] == true) {
      nextHaTokens.remove(id);
    } else if (p.containsKey('haToken') && p['haToken'] != null) {
      final tok = '${p['haToken']}'.trim();
      if (tok.isEmpty) {
        nextHaTokens.remove(id);
      } else {
        nextHaTokens[id] = tok;
      }
    }

    final nextMaTokens = {..._maTokens};
    final manualMaProvided =
        p.containsKey('maToken') &&
        p['maToken'] != null &&
        '${p['maToken']}'.trim().isNotEmpty;
    if (p['clearMaToken'] == true) {
      nextMaTokens.remove(id);
    } else if (p.containsKey('maToken') && p['maToken'] != null) {
      final tok = '${p['maToken']}'.trim();
      if (tok.isEmpty) {
        nextMaTokens.remove(id);
      } else {
        nextMaTokens[id] = tok;
      }
    }

    final prevMaId = existing?.musicAssistantUserId ?? '';
    if (!manualMaProvided) {
      if (maId.isEmpty && prevMaId.isNotEmpty && p.containsKey('musicAssistantUserId')) {
        if (p['clearMaToken'] != true && !p.containsKey('maToken')) {
          nextMaTokens.remove(id);
        }
      } else if (p['clearMaToken'] != true &&
          maId.isNotEmpty &&
          (!nextMaTokens.containsKey(id) || maId != prevMaId)) {
        final minted =
            _mintedMaTokensByMaUser.remove(maId) ??
            await _createMaToken(maId, _maTokenLabel);
        if (minted != null && minted.isNotEmpty) {
          nextMaTokens[id] = minted;
        }
      }
    }

    final requirePin = p.containsKey('requirePinToSwitch')
        ? p['requirePinToSwitch'] == true
        : (existing?.requirePinToSwitch ??
              (role.permissions.admin && nextPins.containsKey(id)));

    final calendarsRaw = p['calendars'];
    final List<String> calendars;
    if (p.containsKey('calendar')) {
      final single = '${p['calendar'] ?? ''}'.trim();
      calendars = single.startsWith('calendar.') ? [single] : const <String>[];
    } else if (p.containsKey('calendars')) {
      calendars = <String>[
        if (calendarsRaw is List)
          for (final c in calendarsRaw)
            if ('$c'.trim().startsWith('calendar.')) '$c'.trim(),
      ];
    } else {
      calendars = existing?.calendars ?? const <String>[];
    }

    final todoRaw = p.containsKey('todoList')
        ? '${p['todoList'] ?? ''}'.trim()
        : (existing?.todoList ?? '');
    final privateCalTodo = p.containsKey('privateCalendarTodo')
        ? p['privateCalendarTodo'] == true
        : (existing?.privateCalendarTodo ?? false);

    final saved = KioskUser(
      id: id,
      name: name,
      roleId: role.id,
      color: color,
      personEntity: validPerson,
      haUserId: haUserId,
      groundControlId: gcId,
      musicAssistantUserId: maId,
      requirePinToSwitch: requirePin,
      dashboard: p.containsKey('dashboard')
          ? '${p['dashboard'] ?? ''}'.trim()
          : (existing?.dashboard ?? ''),
      calendars: calendars,
      todoList: todoRaw.startsWith('todo.') ? todoRaw : '',
      privateCalendarTodo: privateCalTodo,
      playlist: p.containsKey('playlist')
          ? '${p['playlist'] ?? ''}'.trim()
          : (existing?.playlist ?? ''),
      pipeline: p.containsKey('pipeline')
          ? '${p['pipeline'] ?? ''}'.trim()
          : (existing?.pipeline ?? ''),
    );

    if (existingIdx >= 0) {
      current[existingIdx] = saved;
    } else {
      current.add(saved);
    }

    await _settings.set(defs.usersDirectory, encodeUsers(current));
    if (!mapEquals(nextPins, _pins)) {
      await _settings.set(defs.usersPins, encodeUserSecrets(nextPins));
    }
    if (!mapEquals(nextHaTokens, _haTokens)) {
      await _settings.set(
        defs.usersHaTokens,
        encodeUserSecrets(nextHaTokens, allowGuest: true),
      );
    }
    if (!mapEquals(nextMaTokens, _maTokens)) {
      await _settings.set(
        defs.usersMaTokens,
        encodeUserSecrets(nextMaTokens, allowGuest: true),
      );
    }
    _reloadFromSettings();
    return CommandResult.ok(statusJson());
  }

  Future<CommandResult> _deleteUser(Map<String, Object?> p) async {
    final id = '${p['id'] ?? ''}'.trim();
    if (id.isEmpty || id == guestUserId) {
      return const CommandResult.fail('Guest cannot be deleted');
    }
    final target = userById(id);
    if (target == null || target.isGuest) {
      return const CommandResult.fail('User not found');
    }
    if (isSoleAdmin(target)) {
      return const CommandResult.fail(
        'At least one user must have an administrative role',
      );
    }
    final next = users.value.where((u) => u.id != id).toList();
    final nextPins = {..._pins}..remove(id);
    final nextHa = {..._haTokens}..remove(id);
    final nextMa = {..._maTokens}..remove(id);
    final nextAllowed = {..._allowed}..remove(id);

    await _settings.set(defs.usersDirectory, encodeUsers(next));
    if (!mapEquals(nextPins, _pins)) {
      await _settings.set(defs.usersPins, encodeUserSecrets(nextPins));
    }
    if (!mapEquals(nextHa, _haTokens)) {
      await _settings.set(
        defs.usersHaTokens,
        encodeUserSecrets(nextHa, allowGuest: true),
      );
    }
    if (!mapEquals(nextMa, _maTokens)) {
      await _settings.set(
        defs.usersMaTokens,
        encodeUserSecrets(nextMa, allowGuest: true),
      );
    }
    if (!setEquals(nextAllowed, _allowed)) {
      await _settings.set(
        defs.usersAllowedProfiles,
        encodeAllowedProfiles(nextAllowed),
      );
    }
    if (_defaultProfileId == id) {
      final fallbackAdmin = next
          .where((u) => roleOf(u).permissions.admin)
          .firstOrNull;
      await _settings.set(
        defs.usersDefaultProfile,
        fallbackAdmin?.id ?? guestUserId,
      );
    }
    _reloadFromSettings();
    return CommandResult.ok(statusJson());
  }

  Future<CommandResult> _reorderUsers(Map<String, Object?> p) async {
    final raw = p['ids'];
    if (raw is! List) return const CommandResult.fail('ids must be a list');
    final byId = {for (final u in users.value) u.id: u};
    final ordered = <KioskUser>[];
    final seen = <String>{};
    for (final item in raw) {
      final id = '$item'.trim();
      final user = byId[id];
      if (user != null && seen.add(id)) ordered.add(user);
    }
    for (final u in users.value) {
      if (seen.add(u.id)) ordered.add(u);
    }
    await _settings.set(defs.usersDirectory, encodeUsers(ordered));
    _reloadFromSettings();
    return CommandResult.ok(statusJson());
  }

  Future<CommandResult> _importHaPersons(Map<String, Object?> p) async {
    final replaceSetup = p['replaceSetup'] == true;
    final requested = p['entities'];
    final requestedList = requested is List
        ? [
            for (final e in requested)
              if ('$e'.trim().isNotEmpty) '$e'.trim(),
          ]
        : null;
    if (replaceSetup && (requestedList == null || requestedList.isEmpty)) {
      await _settings.set(
        defs.usersDirectory,
        encodeUsers(const [KioskUser.defaultAdmin]),
      );
      await _settings.set(defs.usersDefaultProfile, defaultAdminUserId);
      if (_maTokens.isNotEmpty) {
        await _settings.set(defs.usersMaTokens, '');
      }
      _reloadFromSettings();
      return CommandResult.ok({...statusJson(), 'added': 0});
    }
    final persons = await fetchHaPersons();
    if (persons.isEmpty) {
      return const CommandResult.fail('No Home Assistant person entities found');
    }
    final filter = requestedList?.toSet();
    final rolesArg = p['roles'];
    final requestedRoles = rolesArg is Map
        ? {
            for (final entry in rolesArg.entries)
              '${entry.key}'.trim(): '${entry.value}'.trim(),
          }
        : const <String, String>{};
    final validNonGuestRoleIds = {
      for (final r in roles.value)
        if (r.id != guestRoleId) r.id,
    };
    final linked = replaceSetup
        ? const <String>{}
        : {
            for (final u in users.value)
              if (u.personEntity.isNotEmpty) u.personEntity,
          };
    final replaceSeededAdmin = replaceSetup || _hasOnlyUntouchedSeededAdmin;
    final current = replaceSetup
        ? <KioskUser>[]
        : [
            for (final u in users.value)
              if (!replaceSeededAdmin || u.id != defaultAdminUserId) u,
          ];
    final taken = {guestUserId, for (final u in current) u.id};
    final gcPeople = _groundControlPeople();
    final linkedGcIds = {
      for (final u in current)
        if (u.groundControlId.isNotEmpty) u.groundControlId,
    };
    final maUsers = await fetchMaUsers() ?? const <MaUserRecord>[];
    final linkedMaIds = {
      for (final u in current)
        if (u.musicAssistantUserId.isNotEmpty) u.musicAssistantUserId,
    };
    final nextMaTokens = replaceSetup ? <String, String>{} : {..._maTokens};
    var adminExists = current.any((u) => roleOf(u).permissions.admin);
    final defaultNonAdminRole = roles.value.any((r) => r.id == householdRoleId)
        ? householdRoleId
        : guestRoleId;
    var added = 0;

    final auth = await _fetchHaAuthInfo();
    final orderedPersons = replaceSetup && requestedList != null
        ? [
            for (final entity in requestedList)
              ?persons.where((x) => x.entity == entity).firstOrNull,
          ]
        : persons;
    final candidates = [
      for (final person in orderedPersons)
        if (!linked.contains(person.entity) &&
            (filter == null || filter.contains(person.entity)))
          person,
    ];
    final preferredAdmins = preferredImportedAdminEntities(candidates, auth);

    for (final person in candidates) {
      final id = _newId('u', person.name, taken);
      taken.add(id);

      String gcId = '';
      String? gcColor;
      Map<String, String> gcThings = const {};
      final matchedGc = _matchGroundControlPerson(
        personEntity: person.entity,
        name: person.name,
        gcPeople: gcPeople,
        takenIds: linkedGcIds,
      );
      if (matchedGc != null) {
        gcId = '${matchedGc['id'] ?? ''}'.trim();
        if (gcId.isNotEmpty) {
          linkedGcIds.add(gcId);
          if (matchedGc['color'] is String) gcColor = matchedGc['color'] as String;
          gcThings = thingsOf(gcId, gcPeople);
        }
      }

      String maUserId = '';
      final personSlug = person.entity.substring('person.'.length).toLowerCase();
      final personLower = person.name.trim().toLowerCase();
      for (final mu in maUsers) {
        if (linkedMaIds.contains(mu.userId)) continue;
        final muDisplay = mu.displayName.trim().toLowerCase();
        final muUser = mu.username.trim().toLowerCase();
        if (muDisplay == personLower ||
            muUser == personLower ||
            muUser == personSlug ||
            muDisplay == personSlug) {
          maUserId = mu.userId;
          linkedMaIds.add(mu.userId);
          break;
        }
      }
      if (maUserId.isNotEmpty) {
        final minted = await _createMaToken(maUserId, _maTokenLabel);
        if (minted != null && minted.isNotEmpty) {
          nextMaTokens[id] = minted;
        }
      }

      final wantedRole = requestedRoles[person.entity];
      final isKnownHaAdmin =
          person.haUserId.isNotEmpty &&
          (person.haUserId == auth.currentUserId ||
              auth.adminUserIds.contains(person.haUserId));
      final roleId =
          wantedRole != null && validNonGuestRoleIds.contains(wantedRole)
          ? wantedRole
          : !adminExists && preferredAdmins.isNotEmpty
          ? (preferredAdmins.contains(person.entity)
                ? adminRoleId
                : defaultNonAdminRole)
          : !adminExists && preferredAdmins.isEmpty
          ? (candidates.indexOf(person) == 0
                ? adminRoleId
                : defaultNonAdminRole)
          : (isKnownHaAdmin ? adminRoleId : defaultNonAdminRole);
      if (roles.value
              .where((r) => r.id == roleId)
              .firstOrNull
              ?.permissions
              .admin ==
          true) {
        adminExists = true;
      }

      var resolvedCalendar = gcThings['calendar'] ?? '';
      if (!resolvedCalendar.startsWith('calendar.')) {
        final legacyCal = decodeCalendars(
          _settings.get(defs.calendarCalendars),
        ).where((c) => c.person == person.entity).firstOrNull;
        resolvedCalendar = legacyCal?.entity ?? '';
      }
      var resolvedTodo = gcThings['todo_list'] ?? '';
      if (!resolvedTodo.startsWith('todo.')) {
        final legacyTodo = decodeTodoSources(
          _settings.get(defs.todoLists),
        ).where((l) => l.person == person.entity).firstOrNull;
        resolvedTodo = legacyTodo?.entity ?? '';
      }

      current.add(
        KioskUser(
          id: id,
          name: person.name,
          roleId: roleId,
          color: normalizeUserColor(gcColor, index: current.length),
          personEntity: person.entity,
          haUserId: person.haUserId,
          groundControlId: gcId,
          musicAssistantUserId: maUserId,
          calendars: [
            if (resolvedCalendar.startsWith('calendar.')) resolvedCalendar,
          ],
          todoList: resolvedTodo.startsWith('todo.') ? resolvedTodo : '',
          playlist: gcThings['playlist'] ?? '',
        ),
      );
      added++;
    }

    if (added > 0) {
      if (!current.any((u) => roleOf(u).permissions.admin)) {
        current[0] = current[0].copyWith(roleId: adminRoleId);
      }
      await _settings.set(defs.usersDirectory, encodeUsers(current));
      final requestedDefault = '${p['defaultProfile'] ?? ''}'.trim();
      if (requestedDefault == guestUserId) {
        await _settings.set(defs.usersDefaultProfile, guestUserId);
      } else if (requestedDefault.isNotEmpty) {
        final matched = current
            .where(
              (u) =>
                  u.personEntity == requestedDefault ||
                  u.id == requestedDefault,
            )
            .firstOrNull;
        final fallbackAdmin = current
            .where((u) => roleOf(u).permissions.admin)
            .firstOrNull;
        final targetId = matched?.id ?? fallbackAdmin?.id;
        if (targetId != null) {
          await _settings.set(defs.usersDefaultProfile, targetId);
        }
      } else if (replaceSeededAdmin &&
          _defaultProfileId == defaultAdminUserId) {
        final tokenOwnerAdmin =
            auth.currentUserId == null || auth.currentUserId!.isEmpty
            ? null
            : current
                  .where(
                    (u) =>
                        roleOf(u).permissions.admin &&
                        u.haUserId == auth.currentUserId,
                  )
                  .firstOrNull;
        final newAdmin =
            tokenOwnerAdmin ??
            current.where((u) => roleOf(u).permissions.admin).firstOrNull;
        if (newAdmin != null) {
          await _settings.set(defs.usersDefaultProfile, newAdmin.id);
        }
      }
      if (!mapEquals(nextMaTokens, _maTokens)) {
        await _settings.set(
          defs.usersMaTokens,
          encodeUserSecrets(nextMaTokens, allowGuest: true),
        );
      }
      _reloadFromSettings();
    }
    return CommandResult.ok({...statusJson(), 'added': added});
  }

  Future<CommandResult> _saveRole(Map<String, Object?> p) async {
    final requestedId = '${p['id'] ?? ''}'.trim();
    final name = '${p['name'] ?? ''}'.trim();
    if (name.isEmpty) return const CommandResult.fail('Role name is required');
    final current = [...roles.value];
    final existingIdx = requestedId.isEmpty
        ? -1
        : current.indexWhere((r) => r.id == requestedId);
    final existing = existingIdx >= 0 ? current[existingIdx] : null;
    final taken = {for (final r in current) r.id};
    final id = existing?.id ?? _newId('role', name, taken);

    final perms = RolePermissions.fromJson(
      p['permissions'],
      fallback:
          existing?.permissions ??
          (id == adminRoleId
              ? RolePermissions.all
              : RolePermissions.householdDefault),
    );
    final saved = KioskRole(
      id: id,
      name: name,
      permissions: id == adminRoleId
          ? perms.copyWith(admin: true)
          : id == guestRoleId
          ? perms.copyWith(admin: false)
          : perms,
    ).normalized();

    if (existingIdx >= 0) {
      current[existingIdx] = saved;
    } else {
      // Place custom roles just ahead of Guest.
      final guestIdx = current.indexWhere((r) => r.id == guestRoleId);
      if (guestIdx >= 0) {
        current.insert(guestIdx, saved);
      } else {
        current.add(saved);
      }
    }
    await _settings.set(defs.usersRoles, encodeRoles(current));
    _reloadFromSettings();
    return CommandResult.ok(statusJson());
  }

  Future<CommandResult> _deleteRole(Map<String, Object?> p) async {
    final id = '${p['id'] ?? ''}'.trim();
    if (id == adminRoleId || id == guestRoleId) {
      return const CommandResult.fail('This built-in role cannot be deleted');
    }
    final nextRoles = roles.value.where((r) => r.id != id).toList();
    if (nextRoles.length == roles.value.length) {
      return const CommandResult.fail('Role not found');
    }
    final fallbackAsk = '${p['fallbackRoleId'] ?? ''}'.trim();
    final fallback = nextRoles.any((r) => r.id == fallbackAsk)
        ? fallbackAsk
        : nextRoles.any((r) => r.id == householdRoleId)
        ? householdRoleId
        : guestRoleId;

    var reassigned = false;
    final nextUsers = [
      for (final u in users.value)
        if (u.roleId == id)
          (() {
            reassigned = true;
            return u.copyWith(roleId: fallback);
          })()
        else
          u,
    ];
    await _settings.set(defs.usersRoles, encodeRoles(nextRoles));
    if (reassigned) {
      await _settings.set(defs.usersDirectory, encodeUsers(nextUsers));
    }
    _reloadFromSettings();
    return CommandResult.ok(statusJson());
  }

  Future<CommandResult> _setKioskProfiles(Map<String, Object?> p) async {
    if (p.containsKey('defaultProfile')) {
      final asked = '${p['defaultProfile'] ?? ''}'.trim();
      final nextDefault =
          asked.isEmpty || userById(asked) == null ? guestUserId : asked;
      await _settings.set(defs.usersDefaultProfile, nextDefault);
    }
    if (p.containsKey('allowedProfiles')) {
      final raw = p['allowedProfiles'];
      if (raw is! List) {
        return const CommandResult.fail('allowedProfiles must be a list');
      }
      final valid = [
        for (final item in raw)
          if (userById('$item'.trim()) != null) '$item'.trim(),
      ];
      await _settings.set(
        defs.usersAllowedProfiles,
        encodeAllowedProfiles(valid),
      );
    }
    _reloadFromSettings();
    return CommandResult.ok(statusJson());
  }

  void _registerCommands() {
    commands
      ..register(
        Command(
          name: 'usersStatus',
          description: 'Read users, roles and active profile status.',
          quiet: true,
          handler: (_) async => CommandResult.ok(statusJson()),
        ),
      )
      ..register(
        Command(
          name: 'usersMaUsers',
          description:
              'List Music Assistant user accounts when Music Assistant is '
              'configured and the server token has user-read access.',
          params: const {'refresh': 'optional bool to bypass cache'},
          quiet: true,
          handler: (p) async {
            final configured = maConfigured;
            final list = configured
                ? await fetchMaUsers(force: p['refresh'] == true)
                : null;
            final byMa = {
              if (_guest.musicAssistantUserId.isNotEmpty)
                _guest.musicAssistantUserId: guestUserId,
              for (final u in users.value)
                if (u.musicAssistantUserId.isNotEmpty)
                  u.musicAssistantUserId: u.id,
            };
            return CommandResult.ok({
              'configured': configured,
              'canListUsers': list != null,
              'users': [
                if (list != null)
                  for (final mu in list)
                    {
                      'userId': mu.userId,
                      'username': mu.username,
                      'displayName': mu.displayName,
                      'role': mu.role,
                      'linkedUserId': ?byMa[mu.userId],
                    },
              ],
            });
          },
        ),
      )
      ..register(
        Command(
          name: 'usersMaPlaylists',
          description:
              'List Music Assistant library playlists for the personal '
              'playlist picker.',
          params: const {
            'userId': 'optional Kiosk Satellite user ID',
            'refresh': 'optional bool to bypass cache',
          },
          quiet: true,
          handler: (p) async {
            final uid = '${p['userId'] ?? ''}'.trim();
            final configured =
                maConfigured || (uid.isNotEmpty && hasMaToken(uid));
            final list = configured
                ? await fetchMaPlaylists(
                    userId: uid.isEmpty ? null : uid,
                    force: p['refresh'] == true,
                  )
                : null;
            return CommandResult.ok({
              'configured': configured,
              'playlists': list ?? const <String>[],
            });
          },
        ),
      )
      ..register(
        Command(
          name: 'usersHaPersons',
          description:
              'List Home Assistant person entities for user linking and import.',
          quiet: true,
          handler: (_) async {
            final personsFuture = fetchHaPersons();
            final authFuture = _fetchHaAuthInfo();
            final persons = await personsFuture;
            final auth = await authFuture;
            final byPerson = {
              for (final u in users.value)
                if (u.personEntity.isNotEmpty) u.personEntity: u.id,
            };
            final gcPeople = _groundControlPeople();
            final takenGcIds = {
              for (final u in users.value)
                if (u.groundControlId.isNotEmpty) u.groundControlId,
            };
            final maUsers = maConfigured
                ? (await fetchMaUsers() ?? const <MaUserRecord>[])
                : const <MaUserRecord>[];
            final takenMaIds = {
              if (_guest.musicAssistantUserId.isNotEmpty)
                _guest.musicAssistantUserId,
              for (final u in users.value)
                if (u.musicAssistantUserId.isNotEmpty) u.musicAssistantUserId,
            };
            return CommandResult.ok({
              'needsAdmin': _hasOnlyUntouchedSeededAdmin || !hasAdminUser,
              'persons': [
                for (final (idx, p) in persons.indexed)
                  (() {
                    String? matchedGcId;
                    String? gcColor;
                    if (!byPerson.containsKey(p.entity)) {
                      final gp = _matchGroundControlPerson(
                        personEntity: p.entity,
                        name: p.name,
                        gcPeople: gcPeople,
                        takenIds: takenGcIds,
                      );
                      final pid = '${gp?['id'] ?? ''}'.trim();
                      if (pid.isNotEmpty) {
                        matchedGcId = pid;
                        takenGcIds.add(pid);
                        if (gp?['color'] is String) {
                          gcColor = gp!['color'] as String;
                        }
                      }
                    }
                    var maMatched = false;
                    if (maUsers.isNotEmpty && p.entity.startsWith('person.')) {
                      final slug = p.entity
                          .substring('person.'.length)
                          .toLowerCase();
                      final lower = p.name.trim().toLowerCase();
                      for (final mu in maUsers) {
                        if (takenMaIds.contains(mu.userId)) continue;
                        final d = mu.displayName.trim().toLowerCase();
                        final u = mu.username.trim().toLowerCase();
                        if (d == lower ||
                            u == lower ||
                            u == slug ||
                            d == slug) {
                          maMatched = true;
                          takenMaIds.add(mu.userId);
                          break;
                        }
                      }
                    }
                    final isTokenOwner =
                        auth.currentUserId != null &&
                        auth.currentUserId!.isNotEmpty &&
                        p.haUserId == auth.currentUserId;
                    final isHaAdmin =
                        p.haUserId.isNotEmpty &&
                        auth.adminUserIds.contains(p.haUserId);
                    return {
                      'entity': p.entity,
                      'name': p.name,
                      'color': normalizeUserColor(gcColor, index: idx),
                      if (p.haUserId.isNotEmpty) 'haUserId': p.haUserId,
                      if (isTokenOwner) 'isTokenOwner': true,
                      if (isHaAdmin) 'isHaAdmin': true,
                      'picture': p.pictureUrl != null,
                      if (maMatched) 'maMatched': true,
                      'linkedUserId': ?byPerson[p.entity],
                      'groundControlId': ?matchedGcId,
                    };
                  })(),
              ],
            });
          },
        ),
      )
      ..register(
        Command(
          name: 'usersImportHaPersons',
          description: 'Import unlinked Home Assistant person entities as users.',
          params: const {'entities': 'optional list of person.* entity IDs'},
          handler: _importHaPersons,
        ),
      )
      ..register(
        Command(
          name: 'usersSaveUser',
          description: 'Create or update a Kiosk Satellite user.',
          handler: _saveUser,
        ),
      )
      ..register(
        Command(
          name: 'usersDeleteUser',
          description: 'Delete a Kiosk Satellite user.',
          params: const {'id': 'The user ID'},
          handler: _deleteUser,
        ),
      )
      ..register(
        Command(
          name: 'usersReorderUsers',
          description: 'Save the display order of users.',
          params: const {'ids': 'Ordered list of user IDs'},
          handler: _reorderUsers,
        ),
      )
      ..register(
        Command(
          name: 'usersSaveRole',
          description: 'Create or update a Kiosk Satellite role.',
          handler: _saveRole,
        ),
      )
      ..register(
        Command(
          name: 'usersDeleteRole',
          description: 'Delete a custom or removable role.',
          params: const {
            'id': 'The role ID',
            'fallbackRoleId': 'optional role ID for reassigned users',
          },
          handler: _deleteRole,
        ),
      )
      ..register(
        Command(
          name: 'usersSetKioskProfiles',
          description:
              'Configure the default user and allowed users for this kiosk.',
          handler: _setKioskProfiles,
        ),
      )
      ..register(
        Command(
          name: 'usersSwitchActive',
          description: 'Switch the active user on this kiosk.',
          params: const {
            'userId': 'Target user ID (or guest)',
            'pin': 'optional PIN when the user requires one',
          },
          handler: (p) async {
            final err = switchActiveUser(
              '${p['userId'] ?? guestUserId}',
              pin: p['pin'] is String ? p['pin'] as String : null,
              bypassPin: p['bypassPin'] == true,
            );
            if (err != null) return CommandResult.fail(err);
            return CommandResult.ok(statusJson());
          },
        ),
      )
      ..register(
        Command(
          name: 'getActiveUser',
          description:
              'Read the currently active user profile and role on this kiosk.',
          quiet: true,
          handler: (_) async => CommandResult.ok(activeUserPublicJson()),
        ),
      )
      ..register(
        Command(
          name: 'openProfileSwitcher',
          description: 'Open the Profile Switcher sheet on the kiosk.',
          params: const {'userId': 'optional user ID to select or prompt for'},
          handler: (p) async {
            if (!activeCanSwitchProfiles) {
              return const CommandResult.fail(
                'Current role cannot switch profiles',
              );
            }
            final target = '${p['userId'] ?? ''}'.trim();
            bus.publish(
              ProfileSwitcherRequested(
                targetUserId: target.isEmpty ? null : target,
              ),
            );
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'usersPersonPicture',
          description:
              'Read a Home Assistant person entity picture as base64 bytes.',
          params: const {'person': 'The person.* entity ID'},
          quiet: true,
          handler: (p) async {
            final entity = '${p['person'] ?? ''}'.trim();
            if (!entity.startsWith('person.')) {
              return const CommandResult.fail('no picture');
            }
            var url = pictures.value[entity];
            if (url == null) {
              await fetchHaPersons();
              url = pictures.value[entity];
            }
            if (url == null) return const CommandResult.fail('no picture');
            final loaded = await _fetchPictureBytes(url);
            if (loaded == null) return const CommandResult.fail('no picture');
            return CommandResult.ok({
              'type': loaded.type,
              'data': base64Encode(loaded.bytes),
            });
          },
        ),
      );
  }
}
