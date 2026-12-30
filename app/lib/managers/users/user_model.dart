import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../calendar/calendar_model.dart' show calendarPalette, parseRgb;
import '../music_library/library_hidden.dart'
    show decodeLibraryHidden, encodeLibraryHidden;

const adminRoleId = 'admin';
const guestRoleId = 'guest';
const householdRoleId = 'household';
const restrictedRoleId = 'restricted';
const guestUserId = 'guest';
const defaultAdminUserId = 'u_admin';

/// Per-role 3-state override for a capability that has a baseline kiosk
/// setting: [inherit] uses the kiosk setting (`'default'`), [allow] enables
/// it (`'allow'`) and [block] disables it (`'block'`).
enum RoleOverride {
  inherit('default'),
  allow('allow'),
  block('block');

  const RoleOverride(this.jsonValue);
  final String jsonValue;

  static RoleOverride fromJson(
    Object? raw, {
    RoleOverride fallback = RoleOverride.inherit,
  }) => switch (raw) {
    'allow' || true => RoleOverride.allow,
    'block' || false => RoleOverride.block,
    'default' => RoleOverride.inherit,
    _ => fallback,
  };
}

/// Per-role 3-state override for Home Assistant Kiosk Mode: [inherit] uses
/// the kiosk setting (`'default'`), [enabled] enables HA Kiosk Mode
/// (`'enabled'`) and [disabled] disables it (`'disabled'`).
enum RoleHaKioskMode {
  inherit('default'),
  enabled('enabled'),
  disabled('disabled');

  const RoleHaKioskMode(this.jsonValue);
  final String jsonValue;

  static RoleHaKioskMode fromJson(
    Object? raw, {
    RoleHaKioskMode fallback = RoleHaKioskMode.inherit,
  }) => switch (raw) {
    'enabled' || true => RoleHaKioskMode.enabled,
    'disabled' || false => RoleHaKioskMode.disabled,
    'default' => RoleHaKioskMode.inherit,
    _ => fallback,
  };
}

const Object _keepLibraryHidden = Object();
const Object _keepAllowedApps = Object();
const Object _keepAllowedPluginViews = Object();

String? _parseLibraryHiddenOverride(Object? raw, {String? fallback}) {
  if (raw == null || raw == 'default') return null;
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == 'default') return null;
    return encodeLibraryHidden(decodeLibraryHidden(trimmed));
  }
  if (raw is Map) {
    return encodeLibraryHidden(decodeLibraryHidden(jsonEncode(raw)));
  }
  return fallback;
}

List<String>? _parseAllowedAppsOverride(
  Object? raw, {
  List<String>? fallback,
}) {
  if (raw == null || raw == 'all') return null;
  if (raw is List) {
    final out = <String>[];
    final seen = <String>{};
    for (final item in raw) {
      if (item is String) {
        final pkg = item.trim();
        if (pkg.isNotEmpty && seen.add(pkg)) out.add(pkg);
      }
    }
    return List.unmodifiable(out);
  }
  return fallback;
}

List<String>? _parseAllowedPluginViewsOverride(
  Object? raw, {
  List<String>? fallback,
}) {
  if (raw == null || raw == 'all') return null;
  if (raw is List) {
    final out = <String>[];
    final seen = <String>{};
    for (final item in raw) {
      if (item is String) {
        final id = item.trim();
        if (id.isNotEmpty && id.contains('/') && seen.add(id)) out.add(id);
      }
    }
    return List.unmodifiable(out);
  }
  return fallback;
}

/// Capabilities a role grants when multi-user mode is active.
@immutable
class RolePermissions {
  const RolePermissions({
    this.admin = false,
    this.switchProfiles = true,
    this.unlockLockdown = false,
    this.dashboards = true,
    this.haKioskMode = RoleHaKioskMode.inherit,
    this.otherDashboards = true,
    this.media = true,
    this.musicLibrary = true,
    this.musicAssistantWeb = false,
    this.librarySource = RoleOverride.inherit,
    this.librarySpeaker = RoleOverride.inherit,
    this.libraryHidden,
    this.nowPlayingSpeaker = RoleOverride.inherit,
    this.alarmsTimers = true,
    this.alarmsManage = false,
    this.calendarTodo = false,
    this.calendarEdit = RoleOverride.inherit,
    this.calendarDelete = RoleOverride.inherit,
    this.todoEdit = RoleOverride.inherit,
    this.todoDelete = RoleOverride.inherit,
    this.cameras = false,
    this.intercom = false,
    this.apps = false,
    this.allowedApps,
    this.pluginViews = false,
    this.allowedPluginViews,
    this.controls = false,
    this.gestures = false,
    this.glanceActions = false,
  });

  static const all = RolePermissions(
    admin: true,
    switchProfiles: true,
    unlockLockdown: true,
    dashboards: true,
    haKioskMode: RoleHaKioskMode.inherit,
    otherDashboards: true,
    media: true,
    musicLibrary: true,
    musicAssistantWeb: true,
    librarySource: RoleOverride.allow,
    librarySpeaker: RoleOverride.allow,
    nowPlayingSpeaker: RoleOverride.allow,
    alarmsTimers: true,
    alarmsManage: true,
    calendarTodo: true,
    calendarEdit: RoleOverride.allow,
    calendarDelete: RoleOverride.allow,
    todoEdit: RoleOverride.allow,
    todoDelete: RoleOverride.allow,
    cameras: true,
    intercom: true,
    apps: true,
    pluginViews: true,
    controls: true,
    gestures: true,
    glanceActions: true,
  );

  static const householdDefault = RolePermissions(
    admin: false,
    switchProfiles: true,
    unlockLockdown: true,
    dashboards: true,
    haKioskMode: RoleHaKioskMode.inherit,
    otherDashboards: true,
    media: true,
    musicLibrary: true,
    musicAssistantWeb: true,
    alarmsTimers: true,
    alarmsManage: true,
    calendarTodo: true,
    cameras: true,
    intercom: true,
    apps: true,
    pluginViews: true,
    controls: true,
    gestures: true,
    glanceActions: true,
  );

  static const restrictedDefault = RolePermissions(
    admin: false,
    switchProfiles: false,
    unlockLockdown: false,
    dashboards: true,
    haKioskMode: RoleHaKioskMode.inherit,
    otherDashboards: false,
    media: true,
    musicLibrary: true,
    musicAssistantWeb: false,
    alarmsTimers: true,
    alarmsManage: false,
    calendarTodo: true,
    cameras: false,
    intercom: false,
    apps: false,
    controls: false,
    gestures: false,
    glanceActions: false,
  );

  static const guestDefault = RolePermissions(
    admin: false,
    switchProfiles: true,
    unlockLockdown: false,
    dashboards: true,
    haKioskMode: RoleHaKioskMode.inherit,
    otherDashboards: true,
    media: true,
    musicLibrary: true,
    musicAssistantWeb: false,
    alarmsTimers: true,
    alarmsManage: false,
    calendarTodo: false,
    cameras: false,
    intercom: false,
    apps: false,
    controls: false,
    gestures: false,
    glanceActions: false,
  );

  final bool admin;
  final bool switchProfiles;
  final bool unlockLockdown;
  final bool dashboards;
  final RoleHaKioskMode haKioskMode;
  final bool otherDashboards;
  final bool media;
  final bool musicLibrary;
  final bool musicAssistantWeb;
  final RoleOverride librarySource;
  final RoleOverride librarySpeaker;
  final String? libraryHidden;
  final RoleOverride nowPlayingSpeaker;
  final bool alarmsTimers;
  final bool alarmsManage;
  final bool calendarTodo;
  final RoleOverride calendarEdit;
  final RoleOverride calendarDelete;
  final RoleOverride todoEdit;
  final RoleOverride todoDelete;
  final bool cameras;
  final bool intercom;
  final bool apps;
  final List<String>? allowedApps;
  final bool pluginViews;
  final List<String>? allowedPluginViews;
  final bool controls;
  final bool gestures;
  final bool glanceActions;

  bool allowsAppPackage(String package) =>
      admin ||
      (apps && (allowedApps == null || allowedApps!.contains(package)));

  bool allowsPluginView(String viewId) =>
      admin ||
      (pluginViews &&
          (allowedPluginViews == null ||
              allowedPluginViews!.contains(viewId)));

  static const permissionKeys = [
    'admin',
    'switchProfiles',
    'unlockLockdown',
    'dashboards',
    'otherDashboards',
    'media',
    'musicLibrary',
    'musicAssistantWeb',
    'alarmsTimers',
    'alarmsManage',
    'calendarTodo',
    'cameras',
    'intercom',
    'apps',
    'pluginViews',
    'controls',
    'gestures',
    'glanceActions',
  ];

  bool allowsDrawerItem(String id) {
    if (id.startsWith('plugin_view:')) {
      return allowsPluginView(id.substring('plugin_view:'.length));
    }
    return switch (id) {
      'settings' || 'clear_cache' || 'restart' || 'exit' => admin,
      'dashboard' || 'reload' => dashboards || admin,
      'ha_kiosk' =>
        admin || (dashboards && haKioskMode == RoleHaKioskMode.inherit),
      'music_assistant' => admin || (media && musicAssistantWeb),
      'music_library' => admin || (media && musicLibrary),
      'player' || 'now_playing' => media || admin,
      'alarms' || 'timers' => alarmsTimers || admin,
      'calendar' || 'todo' => calendarTodo || admin,
      'camera' => cameras || admin,
      'intercom' => intercom || admin,
      'apps' => apps || admin,
      'screensaver' || 'lockdown' || 'hold' || 'battery_saver' || 'theme' =>
        controls || admin,
      _ => controls || admin,
    };
  }

  bool allowsCompassKind(String kind) => switch (kind) {
    'dashboard' || 'native_dashboard' => dashboards || admin,
    'music_assistant' => admin || (media && musicAssistantWeb),
    'music_library' => admin || (media && musicLibrary),
    'now_playing' => media || admin,
    'alarms' || 'timers' => alarmsTimers || admin,
    'calendar' || 'todo' => calendarTodo || admin,
    'camera' => cameras || admin,
    'intercom' => intercom || admin,
    'apps' => apps || admin,
    'plugin_view' => pluginViews || admin,
    'menu' =>
      admin ||
          dashboards ||
          media ||
          alarmsTimers ||
          calendarTodo ||
          cameras ||
          intercom ||
          apps ||
          pluginViews ||
          controls,
    _ => controls || admin,
  };

  factory RolePermissions.fromJson(
    Object? raw, {
    RolePermissions fallback = guestDefault,
  }) {
    if (raw is! Map) return fallback;
    bool flag(String key, bool def) =>
        raw[key] is bool ? raw[key] as bool : def;
    final adminOn = flag('admin', fallback.admin);
    if (adminOn) return all;
    RoleOverride tri(String key, RoleOverride def) =>
        raw.containsKey(key) ? RoleOverride.fromJson(raw[key], fallback: def) : def;
    final haKiosk = raw.containsKey('haKioskMode')
        ? RoleHaKioskMode.fromJson(
            raw['haKioskMode'],
            fallback: fallback.haKioskMode,
          )
        : fallback.haKioskMode;
    final libHidden = raw.containsKey('libraryHidden')
        ? _parseLibraryHiddenOverride(
            raw['libraryHidden'],
            fallback: fallback.libraryHidden,
          )
        : fallback.libraryHidden;
    final allowedAppsList = raw.containsKey('allowedApps')
        ? _parseAllowedAppsOverride(
            raw['allowedApps'],
            fallback: fallback.allowedApps,
          )
        : fallback.allowedApps;
    final allowedPluginViewsList = raw.containsKey('allowedPluginViews')
        ? _parseAllowedPluginViewsOverride(
            raw['allowedPluginViews'],
            fallback: fallback.allowedPluginViews,
          )
        : fallback.allowedPluginViews;
    final legacyGesturesGlance = raw['gesturesGlance'] is bool
        ? raw['gesturesGlance'] as bool
        : null;
    return RolePermissions(
      admin: false,
      switchProfiles: flag('switchProfiles', fallback.switchProfiles),
      unlockLockdown: flag('unlockLockdown', fallback.unlockLockdown),
      dashboards: flag('dashboards', fallback.dashboards),
      haKioskMode: haKiosk,
      otherDashboards: flag('otherDashboards', fallback.otherDashboards),
      media: flag('media', fallback.media),
      musicLibrary: flag('musicLibrary', fallback.musicLibrary),
      musicAssistantWeb: flag('musicAssistantWeb', fallback.musicAssistantWeb),
      librarySource: tri('librarySource', fallback.librarySource),
      librarySpeaker: tri('librarySpeaker', fallback.librarySpeaker),
      libraryHidden: libHidden,
      nowPlayingSpeaker: tri('nowPlayingSpeaker', fallback.nowPlayingSpeaker),
      alarmsTimers: flag('alarmsTimers', fallback.alarmsTimers),
      alarmsManage: flag('alarmsManage', fallback.alarmsManage),
      calendarTodo: flag('calendarTodo', fallback.calendarTodo),
      calendarEdit: tri('calendarEdit', fallback.calendarEdit),
      calendarDelete: tri('calendarDelete', fallback.calendarDelete),
      todoEdit: tri('todoEdit', fallback.todoEdit),
      todoDelete: tri('todoDelete', fallback.todoDelete),
      cameras: flag('cameras', fallback.cameras),
      intercom: flag('intercom', fallback.intercom),
      apps: flag('apps', fallback.apps),
      allowedApps: allowedAppsList,
      pluginViews: flag('pluginViews', fallback.pluginViews),
      allowedPluginViews: allowedPluginViewsList,
      controls: flag('controls', fallback.controls),
      gestures: flag('gestures', legacyGesturesGlance ?? fallback.gestures),
      glanceActions: flag(
        'glanceActions',
        legacyGesturesGlance ?? fallback.glanceActions,
      ),
    );
  }

  RolePermissions copyWith({
    bool? admin,
    bool? switchProfiles,
    bool? unlockLockdown,
    bool? dashboards,
    RoleHaKioskMode? haKioskMode,
    bool? otherDashboards,
    bool? media,
    bool? musicLibrary,
    bool? musicAssistantWeb,
    RoleOverride? librarySource,
    RoleOverride? librarySpeaker,
    Object? libraryHidden = _keepLibraryHidden,
    RoleOverride? nowPlayingSpeaker,
    bool? alarmsTimers,
    bool? alarmsManage,
    bool? calendarTodo,
    RoleOverride? calendarEdit,
    RoleOverride? calendarDelete,
    RoleOverride? todoEdit,
    RoleOverride? todoDelete,
    bool? cameras,
    bool? intercom,
    bool? apps,
    Object? allowedApps = _keepAllowedApps,
    bool? pluginViews,
    Object? allowedPluginViews = _keepAllowedPluginViews,
    bool? controls,
    bool? gestures,
    bool? glanceActions,
  }) {
    final nextAdmin = admin ?? this.admin;
    if (nextAdmin) return all;
    final nextLibHidden = identical(libraryHidden, _keepLibraryHidden)
        ? this.libraryHidden
        : _parseLibraryHiddenOverride(libraryHidden);
    final nextAllowedApps = identical(allowedApps, _keepAllowedApps)
        ? this.allowedApps
        : _parseAllowedAppsOverride(allowedApps);
    final nextAllowedPluginViews =
        identical(allowedPluginViews, _keepAllowedPluginViews)
        ? this.allowedPluginViews
        : _parseAllowedPluginViewsOverride(allowedPluginViews);
    return RolePermissions(
      admin: false,
      switchProfiles: switchProfiles ?? this.switchProfiles,
      unlockLockdown: unlockLockdown ?? this.unlockLockdown,
      dashboards: dashboards ?? this.dashboards,
      haKioskMode: haKioskMode ?? this.haKioskMode,
      otherDashboards: otherDashboards ?? this.otherDashboards,
      media: media ?? this.media,
      musicLibrary: musicLibrary ?? this.musicLibrary,
      musicAssistantWeb: musicAssistantWeb ?? this.musicAssistantWeb,
      librarySource: librarySource ?? this.librarySource,
      librarySpeaker: librarySpeaker ?? this.librarySpeaker,
      libraryHidden: nextLibHidden,
      nowPlayingSpeaker: nowPlayingSpeaker ?? this.nowPlayingSpeaker,
      alarmsTimers: alarmsTimers ?? this.alarmsTimers,
      alarmsManage: alarmsManage ?? this.alarmsManage,
      calendarTodo: calendarTodo ?? this.calendarTodo,
      calendarEdit: calendarEdit ?? this.calendarEdit,
      calendarDelete: calendarDelete ?? this.calendarDelete,
      todoEdit: todoEdit ?? this.todoEdit,
      todoDelete: todoDelete ?? this.todoDelete,
      cameras: cameras ?? this.cameras,
      intercom: intercom ?? this.intercom,
      apps: apps ?? this.apps,
      allowedApps: nextAllowedApps,
      pluginViews: pluginViews ?? this.pluginViews,
      allowedPluginViews: nextAllowedPluginViews,
      controls: controls ?? this.controls,
      gestures: gestures ?? this.gestures,
      glanceActions: glanceActions ?? this.glanceActions,
    );
  }

  Map<String, Object?> toJson() => {
    'admin': admin,
    'switchProfiles': switchProfiles,
    'unlockLockdown': unlockLockdown,
    'dashboards': dashboards,
    'haKioskMode': haKioskMode.jsonValue,
    'otherDashboards': otherDashboards,
    'media': media,
    'musicLibrary': musicLibrary,
    'musicAssistantWeb': musicAssistantWeb,
    'librarySource': librarySource.jsonValue,
    'librarySpeaker': librarySpeaker.jsonValue,
    'libraryHidden': libraryHidden,
    'nowPlayingSpeaker': nowPlayingSpeaker.jsonValue,
    'alarmsTimers': alarmsTimers,
    'alarmsManage': alarmsManage,
    'calendarTodo': calendarTodo,
    'calendarEdit': calendarEdit.jsonValue,
    'calendarDelete': calendarDelete.jsonValue,
    'todoEdit': todoEdit.jsonValue,
    'todoDelete': todoDelete.jsonValue,
    'cameras': cameras,
    'intercom': intercom,
    'apps': apps,
    if (allowedApps != null) 'allowedApps': allowedApps,
    'pluginViews': pluginViews,
    if (allowedPluginViews != null) 'allowedPluginViews': allowedPluginViews,
    'controls': controls,
    'gestures': gestures,
    'glanceActions': glanceActions,
  };

  @override
  bool operator ==(Object other) =>
      other is RolePermissions &&
      other.admin == admin &&
      other.switchProfiles == switchProfiles &&
      other.unlockLockdown == unlockLockdown &&
      other.dashboards == dashboards &&
      other.haKioskMode == haKioskMode &&
      other.otherDashboards == otherDashboards &&
      other.media == media &&
      other.musicLibrary == musicLibrary &&
      other.musicAssistantWeb == musicAssistantWeb &&
      other.librarySource == librarySource &&
      other.librarySpeaker == librarySpeaker &&
      other.libraryHidden == libraryHidden &&
      other.nowPlayingSpeaker == nowPlayingSpeaker &&
      other.alarmsTimers == alarmsTimers &&
      other.alarmsManage == alarmsManage &&
      other.calendarTodo == calendarTodo &&
      other.calendarEdit == calendarEdit &&
      other.calendarDelete == calendarDelete &&
      other.todoEdit == todoEdit &&
      other.todoDelete == todoDelete &&
      other.cameras == cameras &&
      other.intercom == intercom &&
      other.apps == apps &&
      listEquals(other.allowedApps, allowedApps) &&
      other.pluginViews == pluginViews &&
      listEquals(other.allowedPluginViews, allowedPluginViews) &&
      other.controls == controls &&
      other.gestures == gestures &&
      other.glanceActions == glanceActions;

  @override
  int get hashCode => Object.hashAll([
    admin,
    switchProfiles,
    unlockLockdown,
    dashboards,
    haKioskMode,
    otherDashboards,
    media,
    musicLibrary,
    musicAssistantWeb,
    librarySource,
    librarySpeaker,
    libraryHidden,
    nowPlayingSpeaker,
    alarmsTimers,
    alarmsManage,
    calendarTodo,
    calendarEdit,
    calendarDelete,
    todoEdit,
    todoDelete,
    cameras,
    intercom,
    apps,
    allowedApps == null ? null : Object.hashAll(allowedApps!),
    pluginViews,
    allowedPluginViews == null ? null : Object.hashAll(allowedPluginViews!),
    controls,
    gestures,
    glanceActions,
  ]);
}

/// A role that users can hold. Admin and Guest are non-removable. Household,
/// Restricted and custom roles can be edited, renamed and deleted.
@immutable
class KioskRole {
  const KioskRole({
    required this.id,
    required this.name,
    required this.permissions,
  });

  static const builtInAdmin = KioskRole(
    id: adminRoleId,
    name: 'Admin',
    permissions: RolePermissions.all,
  );

  static const seededHousehold = KioskRole(
    id: householdRoleId,
    name: 'Household',
    permissions: RolePermissions.householdDefault,
  );

  static const seededRestricted = KioskRole(
    id: restrictedRoleId,
    name: 'Restricted',
    permissions: RolePermissions.restrictedDefault,
  );

  static const builtInGuest = KioskRole(
    id: guestRoleId,
    name: 'Guest',
    permissions: RolePermissions.guestDefault,
  );

  static const defaultRoles = [
    builtInAdmin,
    seededHousehold,
    seededRestricted,
    builtInGuest,
  ];

  final String id;
  final String name;
  final RolePermissions permissions;

  bool get isAdminRole => id == adminRoleId;
  bool get isGuestRole => id == guestRoleId;
  bool get removable => !isAdminRole && !isGuestRole;

  KioskRole normalized() {
    if (isAdminRole) {
      return KioskRole(
        id: adminRoleId,
        name: name.trim().isEmpty ? 'Admin' : name.trim(),
        permissions: RolePermissions.all,
      );
    }
    if (isGuestRole) {
      return KioskRole(
        id: guestRoleId,
        name: name.trim().isEmpty ? 'Guest' : name.trim(),
        permissions: permissions.copyWith(admin: false),
      );
    }
    return KioskRole(
      id: id.trim(),
      name: name.trim(),
      permissions: permissions,
    );
  }

  static KioskRole? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}'.trim();
    if (id.isEmpty || id.length > 64) return null;
    final fallbackName = switch (id) {
      adminRoleId => 'Admin',
      householdRoleId => 'Household',
      restrictedRoleId => 'Restricted',
      guestRoleId => 'Guest',
      _ => '',
    };
    final name = '${raw['name'] ?? ''}'.trim();
    final effectiveName = name.isEmpty ? fallbackName : name;
    if (effectiveName.isEmpty) return null;
    final fallbackPerms = switch (id) {
      adminRoleId => RolePermissions.all,
      householdRoleId => RolePermissions.householdDefault,
      restrictedRoleId => RolePermissions.restrictedDefault,
      _ => RolePermissions.guestDefault,
    };
    return KioskRole(
      id: id,
      name: effectiveName,
      permissions: id == adminRoleId
          ? RolePermissions.all
          : RolePermissions.fromJson(
              raw['permissions'],
              fallback: fallbackPerms,
            ),
    ).normalized();
  }

  KioskRole copyWith({
    String? name,
    RolePermissions? permissions,
  }) => KioskRole(
    id: id,
    name: name ?? this.name,
    permissions: permissions ?? this.permissions,
  ).normalized();

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'removable': removable,
    'permissions': permissions.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is KioskRole &&
      other.id == id &&
      other.name == name &&
      other.permissions == permissions;

  @override
  int get hashCode => Object.hash(id, name, permissions);
}

/// Converts either `#RRGGBB` (Ground Control) or `R,G,B` (Calendar/To-do
/// palette) into normalized `R,G,B`.
String normalizeUserColor(String? raw, {int index = 0}) {
  final trimmed = (raw ?? '').trim();
  if (trimmed.startsWith('#') && trimmed.length == 7) {
    final r = int.tryParse(trimmed.substring(1, 3), radix: 16);
    final g = int.tryParse(trimmed.substring(3, 5), radix: 16);
    final b = int.tryParse(trimmed.substring(5, 7), radix: 16);
    if (r != null && g != null && b != null) return '$r,$g,$b';
  }
  if (trimmed.contains(',')) {
    final rgb = parseRgb(trimmed);
    if (rgb != null) return '${rgb.$1},${rgb.$2},${rgb.$3}';
  }
  return calendarPalette[index % calendarPalette.length].rgb;
}

/// Converts normalized `R,G,B` to `#RRGGBB`.
String userColorHex(String rgb) {
  final (r, g, b) = parseRgb(rgb) ?? (107, 114, 128);
  String hex(int v) => v.clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '#${hex(r)}${hex(g)}${hex(b)}';
}

/// A local user in Kiosk Satellite. Guest is fixed and never linked to
/// external accounts.
@immutable
class KioskUser {
  const KioskUser({
    required this.id,
    required this.name,
    required this.roleId,
    this.color = '107,114,128',
    this.personEntity = '',
    this.haUserId = '',
    this.groundControlId = '',
    this.musicAssistantUserId = '',
    this.requirePinToSwitch = false,
    this.dashboard = '',
    this.calendars = const [],
    this.todoList = '',
    this.privateCalendarTodo = false,
    this.playlist = '',
    this.pipeline = '',
  });

  static const guest = KioskUser(
    id: guestUserId,
    name: 'Guest',
    roleId: guestRoleId,
    color: '107,114,128',
  );

  static KioskUser guestWith({
    String dashboard = '',
    String musicAssistantUserId = '',
  }) {
    final dash = dashboard.trim();
    final maId = musicAssistantUserId.trim();
    if (dash.isEmpty && maId.isEmpty) return guest;
    return KioskUser(
      id: guestUserId,
      name: 'Guest',
      roleId: guestRoleId,
      color: '107,114,128',
      dashboard: dash,
      musicAssistantUserId: maId,
    );
  }

  static const defaultAdmin = KioskUser(
    id: defaultAdminUserId,
    name: 'Admin',
    roleId: adminRoleId,
    color: '72,130,132',
  );

  final String id;
  final String name;
  final String roleId;
  final String color;
  final String personEntity;
  final String haUserId;
  final String groundControlId;
  final String musicAssistantUserId;
  final bool requirePinToSwitch;
  final String dashboard;
  final List<String> calendars;
  final String todoList;
  final bool privateCalendarTodo;
  final String playlist;
  final String pipeline;

  bool get isGuest => id == guestUserId;

  static KioskUser? fromJson(Object? raw, {int index = 0}) {
    if (raw is! Map) return null;
    final id = '${raw['id'] ?? ''}'.trim();
    if (id.isEmpty || id.length > 64 || id == guestUserId) return null;
    final name = '${raw['name'] ?? ''}'.trim();
    if (name.isEmpty) return null;
    final roleId = '${raw['roleId'] ?? ''}'.trim();
    final person = '${raw['personEntity'] ?? ''}'.trim();
    final calendarsRaw = raw['calendars'];
    final calendars = <String>[
      if (calendarsRaw is List)
        for (final item in calendarsRaw)
          if ('$item'.trim().startsWith('calendar.')) '$item'.trim(),
    ];
    final todo = '${raw['todoList'] ?? ''}'.trim();
    return KioskUser(
      id: id,
      name: name,
      roleId: roleId.isEmpty ? householdRoleId : roleId,
      color: normalizeUserColor('${raw['color'] ?? ''}', index: index),
      personEntity: person.startsWith('person.') ? person : '',
      haUserId: '${raw['haUserId'] ?? ''}'.trim(),
      groundControlId: '${raw['groundControlId'] ?? ''}'.trim(),
      musicAssistantUserId: '${raw['musicAssistantUserId'] ?? ''}'.trim(),
      requirePinToSwitch: raw['requirePinToSwitch'] == true,
      dashboard: '${raw['dashboard'] ?? ''}'.trim(),
      calendars: List.unmodifiable(calendars),
      todoList: todo.startsWith('todo.') ? todo : '',
      privateCalendarTodo: raw['privateCalendarTodo'] == true,
      playlist: '${raw['playlist'] ?? ''}'.trim(),
      pipeline: '${raw['pipeline'] ?? ''}'.trim(),
    );
  }

  KioskUser copyWith({
    String? name,
    String? roleId,
    String? color,
    String? personEntity,
    String? haUserId,
    String? groundControlId,
    String? musicAssistantUserId,
    bool? requirePinToSwitch,
    String? dashboard,
    List<String>? calendars,
    String? todoList,
    bool? privateCalendarTodo,
    String? playlist,
    String? pipeline,
  }) => isGuest
      ? guestWith(
          dashboard: dashboard ?? this.dashboard,
          musicAssistantUserId:
              musicAssistantUserId ?? this.musicAssistantUserId,
        )
      : KioskUser(
          id: id,
          name: name ?? this.name,
          roleId: roleId ?? this.roleId,
          color: color ?? this.color,
          personEntity: personEntity ?? this.personEntity,
          haUserId: haUserId ?? this.haUserId,
          groundControlId: groundControlId ?? this.groundControlId,
          musicAssistantUserId:
              musicAssistantUserId ?? this.musicAssistantUserId,
          requirePinToSwitch: requirePinToSwitch ?? this.requirePinToSwitch,
          dashboard: dashboard ?? this.dashboard,
          calendars: calendars == null
              ? this.calendars
              : List.unmodifiable(calendars),
          todoList: todoList ?? this.todoList,
          privateCalendarTodo: privateCalendarTodo ?? this.privateCalendarTodo,
          playlist: playlist ?? this.playlist,
          pipeline: pipeline ?? this.pipeline,
        );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'roleId': roleId,
    'color': color,
    if (personEntity.isNotEmpty) 'personEntity': personEntity,
    if (haUserId.isNotEmpty) 'haUserId': haUserId,
    if (groundControlId.isNotEmpty) 'groundControlId': groundControlId,
    if (musicAssistantUserId.isNotEmpty)
      'musicAssistantUserId': musicAssistantUserId,
    if (requirePinToSwitch) 'requirePinToSwitch': true,
    if (dashboard.isNotEmpty) 'dashboard': dashboard,
    if (calendars.isNotEmpty) 'calendars': calendars,
    if (todoList.isNotEmpty) 'todoList': todoList,
    if (privateCalendarTodo) 'privateCalendarTodo': true,
    if (playlist.isNotEmpty) 'playlist': playlist,
    if (pipeline.isNotEmpty) 'pipeline': pipeline,
  };

  @override
  bool operator ==(Object other) =>
      other is KioskUser &&
      other.id == id &&
      other.name == name &&
      other.roleId == roleId &&
      other.color == color &&
      other.personEntity == personEntity &&
      other.haUserId == haUserId &&
      other.groundControlId == groundControlId &&
      other.musicAssistantUserId == musicAssistantUserId &&
      other.requirePinToSwitch == requirePinToSwitch &&
      other.dashboard == dashboard &&
      listEquals(other.calendars, calendars) &&
      other.todoList == todoList &&
      other.privateCalendarTodo == privateCalendarTodo &&
      other.playlist == playlist &&
      other.pipeline == pipeline;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    roleId,
    color,
    personEntity,
    haUserId,
    groundControlId,
    musicAssistantUserId,
    requirePinToSwitch,
    dashboard,
    Object.hashAll(calendars),
    todoList,
    privateCalendarTodo,
    playlist,
    pipeline,
  );
}

/// Decodes `users.roles`. Empty means the default four roles; any stored list
/// preserves custom roles and deletions of Household or Restricted while
/// guaranteeing Admin and Guest are present.
List<KioskRole> decodeRoles(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return KioskRole.defaultRoles;
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is! List) return KioskRole.defaultRoles;
    final seen = <String>{};
    final parsed = <KioskRole>[];
    for (final entry in decoded) {
      final role = KioskRole.fromJson(entry);
      if (role != null && seen.add(role.id)) parsed.add(role);
    }
    if (!seen.contains(adminRoleId)) {
      parsed.insert(0, KioskRole.builtInAdmin);
    }
    if (!seen.contains(guestRoleId)) {
      parsed.add(KioskRole.builtInGuest);
    }
    return List.unmodifiable(parsed);
  } catch (_) {
    return KioskRole.defaultRoles;
  }
}

String encodeRoles(Iterable<KioskRole> roles) {
  final seen = <String>{};
  final out = <KioskRole>[];
  for (final role in roles) {
    final norm = role.normalized();
    if (norm.id.isNotEmpty && norm.name.isNotEmpty && seen.add(norm.id)) {
      out.add(norm);
    }
  }
  if (!seen.contains(adminRoleId)) out.insert(0, KioskRole.builtInAdmin);
  if (!seen.contains(guestRoleId)) out.add(KioskRole.builtInGuest);
  return jsonEncode([for (final r in out) r.toJson()]);
}

/// Decodes `users.directory` (excludes the fixed Guest user, which is always
/// implicit).
List<KioskUser> decodeUsers(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return const [];
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is! List) return const [];
    final seen = <String>{guestUserId};
    final out = <KioskUser>[];
    for (var i = 0; i < decoded.length; i++) {
      final user = KioskUser.fromJson(decoded[i], index: i);
      if (user != null && seen.add(user.id)) out.add(user);
    }
    return List.unmodifiable(out);
  } catch (_) {
    return const [];
  }
}

String encodeUsers(Iterable<KioskUser> users) => jsonEncode([
  for (final u in users)
    if (!u.isGuest) u.toJson(),
]);

/// Decodes `users.guest` (optional shared-session overrides for Guest).
KioskUser decodeGuestUser(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return KioskUser.guest;
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) return KioskUser.guest;
    return KioskUser.guestWith(
      dashboard: '${decoded['dashboard'] ?? ''}',
      musicAssistantUserId: '${decoded['musicAssistantUserId'] ?? ''}',
    );
  } catch (_) {
    return KioskUser.guest;
  }
}

String encodeGuestUser(KioskUser guest) {
  final dash = guest.dashboard.trim();
  final maId = guest.musicAssistantUserId.trim();
  if (dash.isEmpty && maId.isEmpty) return '{}';
  return jsonEncode({
    if (dash.isNotEmpty) 'dashboard': dash,
    if (maId.isNotEmpty) 'musicAssistantUserId': maId,
  });
}

String? validateGuestUserJson(Object? raw) {
  if (raw is! String) return 'Guest profile must be a JSON string';
  if (raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map ? null : 'Guest profile must be a JSON object';
  } catch (_) {
    return 'Guest profile is not valid JSON';
  }
}

/// Decodes a `{"<userId>": "<secret>"}` JSON map (`users.pins`,
/// `users.ha_tokens`, `users.ma_tokens`).
Map<String, String> decodeUserSecrets(String raw, {bool allowGuest = false}) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return const {};
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is! Map) return const {};
    final out = <String, String>{};
    for (final e in decoded.entries) {
      final k = '${e.key}'.trim();
      final v = '${e.value ?? ''}'.trim();
      if (k.isNotEmpty && (allowGuest || k != guestUserId) && v.isNotEmpty) {
        out[k] = v;
      }
    }
    return Map.unmodifiable(out);
  } catch (_) {
    return const {};
  }
}

String encodeUserSecrets(
  Map<String, String> secrets, {
  bool allowGuest = false,
}) {
  final keys = secrets.keys
      .where(
        (k) =>
            k.trim().isNotEmpty &&
            (allowGuest || k != guestUserId) &&
            (secrets[k]?.trim().isNotEmpty ?? false),
      )
      .toList()
    ..sort();
  if (keys.isEmpty) return '{}';
  return jsonEncode({for (final k in keys) k: secrets[k]!.trim()});
}

/// Decodes `users.allowed_profiles`: an empty set means every user is shown
/// on this kiosk.
Set<String> decodeAllowedProfiles(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return const {};
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is! List) return const {};
    return Set.unmodifiable({
      for (final item in decoded)
        if ('$item'.trim().isNotEmpty) '$item'.trim(),
    });
  } catch (_) {
    return const {};
  }
}

String encodeAllowedProfiles(Iterable<String> ids) => jsonEncode([
  for (final id in ids)
    if (id.trim().isNotEmpty) id.trim(),
]);

String? validateUsersJson(Object? raw) {
  if (raw is! String) return 'Users directory must be a JSON string';
  if (raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    return decoded is List ? null : 'Users directory must be a JSON array';
  } catch (_) {
    return 'Users directory is not valid JSON';
  }
}

String? validateRolesJson(Object? raw) {
  if (raw is! String) return 'Roles must be a JSON string';
  if (raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    return decoded is List ? null : 'Roles must be a JSON array';
  } catch (_) {
    return 'Roles must be valid JSON';
  }
}

String? validateUserSecretsJson(Object? raw) {
  if (raw is! String) return 'User credentials must be a JSON string';
  if (raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map ? null : 'User credentials must be a JSON object';
  } catch (_) {
    return 'User credentials are not valid JSON';
  }
}

String? validateAllowedProfilesJson(Object? raw) {
  if (raw is! String) return 'Allowed users must be a JSON string';
  if (raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    return decoded is List ? null : 'Allowed users must be a JSON array';
  } catch (_) {
    return 'Allowed users is not valid JSON';
  }
}
