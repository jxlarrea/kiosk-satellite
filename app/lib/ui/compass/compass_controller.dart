import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show listEquals, setEquals, visibleForTesting;
import 'package:flutter/material.dart';

import '../../app_container.dart';
import '../../core/events.dart';
import '../../core/lifecycle.dart';
import '../../l10n/messages.dart';
import '../../managers/alarms/alarm_manager.dart';
import '../../managers/browser/carousel_script.dart';
import '../../managers/browser/dashboard_page.dart';
import '../../managers/browser/visibility_mask_script.dart';
import '../../managers/camera/models.dart';
import '../../managers/device/screen_capture.dart';
import '../../managers/home_assistant/custom_pages.dart';
import '../../managers/home_assistant/home_assistant_manager.dart';
import '../../managers/kiosk/kiosk_link.dart';
import '../../managers/native_dashboards/dashboard_model.dart'
    show NativeDashboard;
import '../../managers/navigation/compass_layout.dart';
import '../../managers/sendspin/music_assistant_api.dart';
import '../../managers/settings/definitions.dart' as defs;
import '../../managers/wake_word/background_listening.dart';
import '../dashboard_view_picker.dart';
import '../kiosk_drawer.dart';
import 'compass_stage.dart';

/// Compass navigation at run time: which view of the layout is on screen,
/// bringing a view up and putting the others away, and the snapshots the
/// swipe draws (compass_stage.dart).
///
/// Every view is the one the app already has, opened and closed through
/// the same commands the drawer, the gestures and Home Assistant use: a
/// dashboard view is the one WebView moved to its path, the others are
/// the full-screen pages drawn over it. So the layout costs nothing until
/// a view is swiped to, and the WebView never has a twin, however many
/// dashboard views the layout holds.
class CompassController {
  CompassController(this.c);

  final AppContainer c;

  /// The slot on screen.
  final current = ValueNotifier<CompassSlot>(CompassSlot.center);

  /// Whether the Menu view is up. It is Compass's own page, drawn by the
  /// kiosk screen from this.
  final menuVisible = ValueNotifier<bool>(false);

  /// The exit gesture (and the PIN, when one is set) earned the full Menu
  /// on a locked kiosk. Dropped when the Menu goes away, as the drawer
  /// drops it when it closes.
  final menuUnlocked = ValueNotifier<bool>(false);

  /// What the swipe is drawing, null while nothing moves.
  final stage = ValueNotifier<CompassStageModel?>(null);

  /// The swipe's stage covers the whole screen and the dashboard is out of
  /// the frame (the kiosk screen takes its plane offstage on this).
  final planeCovered = ValueNotifier<bool>(false);

  /// Takes the dashboard out of the frame under the swipe, or brings it
  /// back. The page is told nothing: the same mask the screensaver's freeze
  /// uses keeps it seeing itself visible, so a swipe never reads as the
  /// tab going to the background.
  Future<void> coverPlane(bool covered) async {
    if (planeCovered.value == covered) return;
    if (covered && c.browser.hasWebView) {
      unawaited(c.browser.runJs(maskVisibilityJs(true)));
    }
    planeCovered.value = covered;
    if (!covered && c.browser.hasWebView) {
      unawaited(c.browser.runJs(maskVisibilityJs(false)));
    }
  }

  /// Whether [view] keeps the dashboard out of the frame on its own: every
  /// opaque full-screen view freezes the page under it (BrowserManager
  /// .setCovered), which takes the plane offstage. A swipe that lands on one
  /// leaves the plane out and flushes the freeze right away rather than bring
  /// the plane back for a second: each time the plane enters or leaves the
  /// frame Flutter switches surfaces and the switch shows a black frame.
  bool keepsPlaneOut(CompassView view) => switch (view.kind) {
    'music_library' ||
    'calendar' ||
    'todo' ||
    'menu' ||
    'native_dashboard' ||
    'alarms' ||
    'timers' ||
    'app_launcher' ||
    'intercom' ||
    'camera' ||
    'plugin_view' => true,
    'now_playing' => c.screensaver.nowPlayingCovers.value,
    _ => false,
  };

  /// The plane in or out of the frame as the view on screen wants it,
  /// once no swipe is drawing. Completes when the change is made.
  Future<void> settlePlane() async {
    final keep = planeCovered.value && keepsPlaneOut(currentView);
    if (keep) c.browser.coverPainted();
    await coverPlane(keep);
  }

  CompassLayout _layout = const CompassLayout();
  CompassLayout get layout => _layout;

  /// Whether the layout holds a view to swipe to. With the center alone
  /// there is none, so every touch is the view's: no swipe, no bounce and
  /// nothing at the edges of the screen (issue #2077).
  final swipes = ValueNotifier<bool>(true);

  /// The size of the layer swipes are read on, for [pageEdge]. Set by
  /// [CompassGestureLayer].
  final layerSize = ValueNotifier<Size>(Size.zero);

  /// The width of the edge one-finger swipes start from, as a share of the
  /// screen, for the dashboard carousel in the page: it leaves a swipe
  /// pulled in from there to Compass. 0 while no swipe starts at an edge.
  double get pageEdge {
    final width = layerSize.value.width;
    if (!swipes.value || !edgeTrigger || width <= 0) return 0;
    return edgeWidth / width;
  }

  bool get enabled => true;
  bool get zoom => c.settings.get(defs.navCompassAnimation) != 'slide';
  bool get loops => c.settings.get(defs.navCompassLoop);
  bool get showPosition => c.settings.get(defs.navCompassPosition);
  String get triggerMode => c.settings.get(defs.navCompassTrigger);
  bool get oneFingerEnabled => triggerMode != 'two_finger';
  bool get edgeTrigger => triggerMode == 'edges';
  bool get twoFingerEnabled =>
      triggerMode == 'two_finger' || c.settings.get(defs.navCompassTwoFinger);
  double get edgeWidth => c.settings
      .get(defs.navCompassEdgeWidth)
      .toDouble()
      .clamp(
        defs.navCompassEdgeWidth.min!.toDouble(),
        defs.navCompassEdgeWidth.max!.toDouble(),
      );

  CompassView get currentView =>
      _layout.viewAt(current.value) ?? _layout.center;

  /// Set while this controller opens and closes views itself, so the
  /// visibility listeners below do not read its own moves as someone
  /// else's.
  bool _switching = false;

  final Map<String, ui.Image> _shots = {};
  final List<String> _shotOrder = [];
  int _shotGeneration = 0;
  final shotsCleared = ValueNotifier<int>(0);

  /// Snapshots kept at most: one for every view a full layout holds on
  /// larger tablets, capped to 5 on 1 GB panels where VRAM is tight.
  static const _shotLimit = 1 + 4 * compassSideLimit;
  int get _effectiveShotLimit =>
      c.nativeDashboards.smallDevice ? 5 : _shotLimit;

  /// Optional stage-driven transition attached by [CompassGestureLayer],
  /// used for user-driven close, back and menu moves when a snapshot can be
  /// drawn. Null when no stage layer is mounted (unit tests).
  Future<void> Function(CompassSlot slot)? animateSlot;

  /// Notified whenever [pageTouched] records or upgrades a touch hint from
  /// the active WebView or native plugin view.
  VoidCallback? onPageHintUpdated;

  /// Stands in for [ScreenCapture.captureImage] in widget tests.
  @visibleForTesting
  Future<ui.Image?> Function({required int width})? captureOverride;

  StreamSubscription<SettingChanged>? _settingsSub;
  StreamSubscription<ActiveUserChanged>? _activeUserSub;
  StreamSubscription<UsersDirectoryChanged>? _usersDirSub;
  StreamSubscription<ThemeStateChanged>? _themeSub;
  StreamSubscription<ActivityDetected>? _activitySub;
  StreamSubscription<UrlChanged>? _urlSub;
  Timer? _returnTimer;
  late final List<Listenable> _watched = [
    c.musicLibrary.visible,
    c.calendar.visible,
    c.todo.visible,
    c.alarms.visible,
    c.voiceTimers.visible,
    // Now Playing on screen is a screensaver session with its view.
    c.screensaver.activeView,
    c.screensaver.nowPlayingCovers,
    c.camera.activeViewId,
    c.launcher.visible,
    c.intercom.rosterVisible,
    c.nativeDashboards.current,
    c.nativeDashboards.viewPath,
    c.pluginViews.activeViewId,
    c.pluginViews.revision,
  ];

  /// The stored layout as it runs. With the remote admin off and no Menu
  /// placed, a Menu is added, or there would be no way back into Settings
  /// (the drawer keeps its Settings row for the same reason).
  /// With Enable timers off, a Timers center gives way to the dashboard
  /// the kiosk starts on. The view refuses to open then, and Compass would
  /// keep asking for it (issue #1508).
  ({String path, String? view})? _personalNativeTarget() {
    if (c.users.activeUser.value.dashboard.trim().isEmpty) return null;
    final action = kioskLinkAction(c.effectiveStartUrl);
    if (action?['type'] != 'native_dashboard') return null;
    final path = '${action!['path'] ?? ''}'.trim();
    if (path.isEmpty) return null;
    final sub = action['view'] as String?;
    return (path: path, view: sub != null && sub.isNotEmpty ? sub : null);
  }

  CompassLayout _readLayout() {
    // A native start dashboard (a ks://dashboard start URL) is the view
    // that stands for the start dashboard.
    final hasPersonal = c.users.activeUser.value.dashboard.trim().isNotEmpty;
    final native = nativeDashboardPath(
      hasPersonal ? c.effectiveStartUrl : c.settings.get(defs.startUrl),
    );
    final stored = CompassLayout.decode(
      c.settings.get(defs.navCompassLayout),
    ).withPersonalDashboard(
      nativePath: native,
      hasPersonalObjectOverride: hasPersonal,
    );
    final layout = c.settings.get(defs.remoteEnabled)
        ? stored
        : stored.withMenu();
    final resolved =
        ((layout.center.kind == 'timers' &&
                !c.settings.get(defs.timersEnabled)) ||
            (layout.center.kind == 'plugin_view' &&
                c.pluginViews.isDefinitelyUnavailable(layout.center.id)))
        ? layout
              .copyWith(center: CompassView.home)
              .withPersonalDashboard(
                nativePath: native,
                hasPersonalObjectOverride: hasPersonal,
              )
        : layout;
    if (c.users.rolePermissionsEnforced &&
        !menuUnlocked.value &&
        (c.kiosk.locked || !c.users.canAdminister)) {
      return resolved.whereSidesAllowed((v) => _allowedLocked(v));
    }
    return resolved;
  }

  bool _hasAllowedOverlayOverCenter(CompassView before) {
    bool allowedOther(bool up, CompassView overlay) =>
        up && before.kind != overlay.kind && _allowedLocked(overlay);
    if (allowedOther(menuVisible.value, CompassView.menu)) return true;
    if (allowedOther(
      c.musicLibrary.visible.value,
      const CompassView('music_library'),
    )) {
      return true;
    }
    if (allowedOther(c.calendar.visible.value, const CompassView('calendar'))) {
      return true;
    }
    if (allowedOther(c.todo.visible.value, const CompassView('todo'))) {
      return true;
    }
    if (allowedOther(c.alarms.visible.value, const CompassView('alarms'))) {
      return true;
    }
    if (allowedOther(c.voiceTimers.visible.value, const CompassView('timers'))) {
      return true;
    }
    if (allowedOther(_nowPlayingUp, const CompassView('now_playing'))) {
      return true;
    }
    final camera = c.camera.activeViewId.value;
    if (camera != null &&
        !(before.kind == 'camera' && before.id == camera) &&
        _allowedLocked(CompassView('camera', id: camera))) {
      return true;
    }
    final pluginView = c.pluginViews.activeViewId.value;
    if (pluginView != null &&
        !(before.kind == 'plugin_view' && before.id == pluginView) &&
        _allowedLocked(CompassView('plugin_view', id: pluginView))) {
      return true;
    }
    if (allowedOther(
      c.launcher.visible.value,
      const CompassView('app_launcher'),
    )) {
      return true;
    }
    if (allowedOther(
      c.intercom.rosterVisible.value,
      const CompassView('intercom'),
    )) {
      return true;
    }
    final native = c.nativeDashboards.current.value;
    if (native != null &&
        !(before.isNative && before.nativeDashboard == native.path) &&
        _allowedLocked(CompassView('native_dashboard', path: native.path))) {
      return true;
    }
    final overlayUrl = c.browser.overlayUrl.value;
    if (overlayUrl != null) {
      final isMa = isMusicAssistantOrigin(
        overlayUrl,
        c.settings.get(defs.sendspinMaUrl),
      );
      final kind = isMa
          ? const CompassView('music_library')
          : CompassView.home;
      if (_allowedLocked(kind)) return true;
    }
    return false;
  }

  void _refreshActiveLayout({
    bool switchToHome = false,
    bool switchedDashboard = false,
  }) {
    final beforeLayout = _layout;
    final before = currentView;
    _layout = _readLayout();
    if (switchedDashboard) {
      _shots.remove(CompassView.home.key)?.dispose();
      _shotOrder.remove(CompassView.home.key);
    }
    final disallowedMenu =
        menuVisible.value && !_allowedLocked(CompassView.menu);
    final disallowedCurrent =
        !current.value.isCenter && !_allowedLocked(before);
    if (disallowedMenu || disallowedCurrent) {
      switchToHome = true;
    }
    // Sent home by their role, a user lands on the home view itself, not
    // on the page the user before them left there.
    if (switchToHome) {
      _pageIsOn(null);
      _nativeSlotKey = null;
    }
    if (!switchToHome) {
      final keptSlot = _layout.slotOf(before);
      if (keptSlot != null) {
        current.value = keptSlot;
      } else if (_layout.viewAt(current.value) == null) {
        current.value = CompassSlot.center;
      }
    } else if (_layout.viewAt(current.value) == null) {
      current.value = CompassSlot.center;
    }
    _syncViewFlags();
    _dropStaleShots();
    if (!enabled) return;

    // Close any native dashboard open on screen that was held by the previous
    // Compass layout and is no longer held by the active layout (or is no
    // longer allowed for the active role), while keeping user-opened dashboard
    // link overlays intact.
    final openNative = c.nativeDashboards.current.value;
    final targetNative = nativeDashboardPath(c.effectiveStartUrl);
    final targetNativeSlug = targetNative == null
        ? null
        : CompassView('native_dashboard', path: targetNative).nativeDashboard;
    if (openNative != null) {
      final openView = CompassView('native_dashboard', path: openNative.path);
      final heldBefore = beforeLayout.slots.any(
        (s) => beforeLayout.viewAt(s)?.nativeDashboard == openNative.path,
      );
      final heldNow = _layout.slots.any(
        (s) => _layout.viewAt(s)?.nativeDashboard == openNative.path,
      );
      final droppedFromLayout = heldBefore && !heldNow;
      if (!_allowedLocked(openView) ||
          (switchToHome && openNative.path != targetNativeSlug) ||
          droppedFromLayout) {
        c.nativeDashboards.close();
        if (_nativeSeen == openNative.path) {
          _nativeSeen = null;
          _nativeViewSeen = null;
        }
        if (_nativeSlotDash == openNative.path) _nativeSlotKey = null;
      }
    }
    final openPluginView = c.pluginViews.activeViewId.value;
    if (openPluginView != null) {
      final openView = CompassView('plugin_view', id: openPluginView);
      final droppedFromLayout =
          beforeLayout.holds(openView) && !_layout.holds(openView);
      if (!_allowedLocked(openView) ||
          c.pluginViews.isDefinitelyUnavailable(openPluginView) ||
          droppedFromLayout) {
        c.pluginViews.hideView();
      }
    }

    if (switchToHome) {
      menuVisible.value = false;
      final homeTarget = targetNative != null
          ? CompassView('native_dashboard', path: targetNative)
          : CompassView.home;
      final homeSlot =
          _layout.slotOf(homeTarget) ??
          (targetNativeSlug == null
              ? null
              : _layout.slots
                    .where(
                      (s) =>
                          _layout.viewAt(s)?.nativeDashboard ==
                          targetNativeSlug,
                    )
                    .firstOrNull) ??
          CompassSlot.center;
      current.value = homeSlot;
      _syncViewFlags();
      unawaited(_bringUp());
      return;
    }
    final now = currentView;
    final nowDash = now.nativeDashboard;
    final personalSub = _personalNativeTarget();
    final wantView =
        now.nativeView ??
        (personalSub?.path == nowDash ? personalSub?.view : null);
    if (current.value.isCenter && _hasAllowedOverlayOverCenter(before)) {
      // An allowed overlay covers the center right now. Keep that overlay on
      // screen and update the center dashboard underneath when no secondary
      // native dashboard occupies current.
      final activeNative = c.nativeDashboards.current.value;
      final linkNativeUp =
          activeNative != null &&
          !(before.isNative && activeNative.path == before.nativeDashboard) &&
          !(now.isNative && activeNative.path == nowDash);
      if (now.isNative && !linkNativeUp) {
        if (!_underScreensaver) {
          c.nativeDashboards.open(nowDash, view: wantView);
          _nativeSlotKey = now.key;
          _nativeSlotDash = nowDash;
          _nativeSeen = c.nativeDashboards.current.value?.path;
          _nativeViewSeen = c.nativeDashboards.viewPath.value;
        } else {
          if (before.isNative) _staleOnWake.add(before);
          _bringUpOnWake = true;
        }
      } else if (now == CompassView.home &&
          (switchedDashboard || before.isNative)) {
        if (!_underScreensaver) {
          unawaited(_showDashboard(now.path));
        } else {
          if (before.isNative) _staleOnWake.add(before);
          _bringUpOnWake = true;
        }
      }
      return;
    }
    if (now.key != before.key ||
        now.path != before.path ||
        now.id != before.id ||
        (switchedDashboard && now == CompassView.home) ||
        (now.isNative &&
            (c.nativeDashboards.current.value?.path != nowDash ||
                (_nativeSlotKey != now.key &&
                    wantView != null &&
                    c.nativeDashboards.viewPath.value != wantView)))) {
      unawaited(_bringUp(replaced: before));
    }
  }

  void start() {
    _layout = _readLayout();
    _settingsSub = c.bus.on<SettingChanged>().listen((e) {
      if (e.key == defs.navCompassLayout.key ||
          e.key == defs.startUrl.key ||
          e.key == defs.remoteEnabled.key ||
          e.key == defs.timersEnabled.key) {
        final before = currentView;
        _layout = _readLayout();
        // A layout without the view on screen anymore lands on the center.
        if (_layout.viewAt(current.value) == null) {
          current.value = CompassSlot.center;
        }
        _syncViewFlags();
        _dropStaleShots();
        // A new view in hand, such as another center or the center's
        // dashboard view picked again, shows right away.
        final now = currentView;
        if (now.key != before.key ||
            now.path != before.path ||
            now.id != before.id) {
          unawaited(_bringUp(replaced: before));
        }
      } else if (e.key == defs.haHoldMode.key ||
          e.key == defs.navCompassReturnMinutes.key) {
        _armReturn();
      } else if (e.key == defs.uiTheme.key ||
          e.key == defs.haTheme.key ||
          e.key == defs.nativeDashboardsTheme.key) {
        clearShots();
      }
    });
    current.addListener(_syncViewFlags);
    _syncViewFlags();
    // A native dashboard center needs no async command bus and can be in
    // place from the very first frame. Command-backed centers follow right
    // after startup.
    if (enabled &&
        currentView.isNative &&
        c.nativeDashboards.byPath(currentView.nativeDashboard) != null) {
      unawaited(_bringUp(gentle: true));
    }
    _startTimer = Timer(
      const Duration(milliseconds: 50),
      () => unawaited(_bringUp(gentle: true)),
    );
    _activitySub = c.bus
        .on<ActivityDetected>()
        .where((e) => e.source == 'touch')
        .listen((_) => _armReturn());
    _activeUserSub = c.bus.on<ActiveUserChanged>().listen((e) {
      if (menuUnlocked.value && !c.users.canAdminister) {
        menuUnlocked.value = false;
      }
      clearShots();
      final switchedDashboard =
          e.dashboard.trim() != e.previousDashboard.trim();
      _refreshActiveLayout(switchedDashboard: switchedDashboard);
    });
    _usersDirSub = c.bus.on<UsersDirectoryChanged>().listen((_) {
      _refreshActiveLayout();
    });
    _themeSub = c.bus.on<ThemeStateChanged>().listen((_) {
      clearShots();
    });
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    _urlSub = c.bus.on<UrlChanged>().listen((e) => _onPageMoved(e.url));
    c.homeAssistant.returnHomeOverride = _returnHomePath;
    c.homeAssistant.compassNavigate = showPage;
    c.compassCloseToCenter = closeToCenter;
    c.compassCloseOverlays = closeOverlays;
    c.onNativePluginViewPointerDown = markNativeViewTouch;
    c.plugins.onNativeViewTouchHint = pageTouched;
    for (final l in _watched) {
      l.addListener(_onOverlayChanged);
    }
    stage.addListener(_onStageChanged);
    menuUnlocked.addListener(_onMenuUnlockedChanged);
    c.voiceTimers.timers.addListener(_onTimersChanged);
    c.voiceTimers.alerts.addListener(_onTimersChanged);
    menuVisible.addListener(() {
      if (!menuVisible.value) menuUnlocked.value = false;
      // Opaque and full screen, like the Music Library: the page under it
      // stops drawing, and with the dashboard out of the frame Flutter
      // draws the menu on its own surface. Left in, hybrid composition
      // drew the menu through overlay layers that cut the tops off its
      // small labels.
      c.browser.setCovered('compass menu', covered: menuVisible.value);
    });
  }

  Timer? _startTimer;

  /// Tells the views which one Compass holds: that one leaves its own idle
  /// close and screensaver hold to Compass. The one in the center also
  /// drops its close button, which would only open it again.
  void _syncViewFlags() {
    swipes.value = _layout.slots.length > 1;
    final kind = enabled ? currentView.kind : '';
    c.musicLibrary.compassView.value = kind == 'music_library';
    c.calendar.compassView.value = kind == 'calendar';
    c.todo.compassView.value = kind == 'todo';
    c.alarms.compassView.value = kind == 'alarms';
    c.voiceTimers.compassView.value = kind == 'timers';
    c.launcher.compassView.value = kind == 'app_launcher';
    c.intercom.compassView.value = kind == 'intercom';
    c.camera.compassView.value = kind == 'camera';
    c.camera.compassViewId.value = kind == 'camera' ? currentView.id : null;
    c.pluginViews.compassView.value = kind == 'plugin_view';
    c.pluginViews.compassViewId.value = kind == 'plugin_view'
        ? currentView.id
        : null;
    c.nativeDashboards.compassPath.value = kind == 'native_dashboard'
        ? currentView.nativeDashboard
        : null;
    if (kind == 'native_dashboard') {
      final personal = _personalNativeTarget();
      final dash = currentView.nativeDashboard;
      c.nativeDashboards.compassViewPath.value =
          currentView.nativeView ??
          (personal?.path == dash ? personal?.view : null);
    } else {
      c.nativeDashboards.compassViewPath.value = null;
    }
    final keptNatives = <String>[];
    if (enabled) {
      for (final slot in _layout.slots) {
        if (_layout.viewAt(slot) case final v? when v.isNative) {
          final slug = v.nativeDashboard;
          if (!keptNatives.contains(slug)) keptNatives.add(slug);
        }
      }
    }
    if (!listEquals(c.nativeDashboards.compassKeptPaths.value, keptNatives)) {
      c.nativeDashboards.compassKeptPaths.value = List.unmodifiable(
        keptNatives,
      );
    }
    c.compassCenter.value = current.value.isCenter ? kind : '';
  }

  /// True while a swipe moves: the plugin overlays drawn on top step aside,
  /// since the snapshots under them already show them.
  final overlaysHidden = ValueNotifier<bool>(false);

  /// Shows the view in hand. [gentle] is for the start and for switching
  /// to Compass: it leaves the screen alone while something else is up,
  /// such as Now Playing launched by a track or the screensaver, and the
  /// center opens once that closes.
  void _onMenuUnlockedChanged() {
    _refreshActiveLayout();
  }

  Future<void> _bringUp({bool gentle = false, CompassView? replaced}) async {
    if (!enabled || stage.value != null || _switching) return;
    // Opening a view would end the screensaver. Once it ends, the overlay
    // listener brings the view in hand up.
    if (_underScreensaver) {
      if (!gentle) {
        if (replaced != null) _staleOnWake.add(replaced);
        _bringUpOnWake = true;
      }
      return;
    }
    _bringUpOnWake = false;
    _staleOnWake.clear();
    final view = currentView;
    if (gentle &&
        ((view.isDashboard && view.path.isEmpty) ||
            _isUp(view) ||
            _anythingUp ||
            c.screensaver.isActive)) {
      return;
    }
    await show(current.value);
  }

  void dispose() {
    current.removeListener(_syncViewFlags);
    c.compassCenter.value = '';
    c.nativeDashboards.compassKeptPaths.value = const [];
    animateSlot = null;
    onPageHintUpdated = null;
    captureOverride = null;
    if (c.compassCloseToCenter == closeToCenter) c.compassCloseToCenter = null;
    if (c.compassCloseOverlays == closeOverlays) c.compassCloseOverlays = null;
    if (c.onNativePluginViewPointerDown == markNativeViewTouch) {
      c.onNativePluginViewPointerDown = null;
    }
    if (c.plugins.onNativeViewTouchHint == pageTouched) {
      c.plugins.onNativeViewTouchHint = null;
    }
    _startTimer?.cancel();
    _verifyTimer?.cancel();
    _settingsSub?.cancel();
    _activeUserSub?.cancel();
    _usersDirSub?.cancel();
    _themeSub?.cancel();
    _activitySub?.cancel();
    _urlSub?.cancel();
    if (c.homeAssistant.returnHomeOverride == _returnHomePath) {
      c.homeAssistant.returnHomeOverride = null;
    }
    if (c.homeAssistant.compassNavigate == showPage) {
      c.homeAssistant.compassNavigate = null;
    }
    _returnTimer?.cancel();
    _lifecycle?.dispose();
    _settleTimer?.cancel();
    for (final l in _watched) {
      l.removeListener(_onOverlayChanged);
    }
    stage.removeListener(_onStageChanged);
    menuUnlocked.removeListener(_onMenuUnlockedChanged);
    c.voiceTimers.timers.removeListener(_onTimersChanged);
    c.voiceTimers.alerts.removeListener(_onTimersChanged);
    _clearShots();
    shotsCleared.dispose();
    current.dispose();
    swipes.dispose();
    layerSize.dispose();
    planeCovered.dispose();
    overlaysHidden.dispose();
    menuVisible.dispose();
    menuUnlocked.dispose();
    stage.dispose();
  }

  // ── What can show ───────────────────────────────────────────────────

  /// Whether [view] has anything to show right now. A swipe skips a view
  /// that does not, as it skips an empty place: Now Playing with nothing
  /// loaded, the intercom while it cannot call.
  bool available(CompassView view) =>
      _allowedLocked(view) && _hasSomething(view);

  /// What a locked or role-restricted kiosk lets someone reach: each view
  /// needs permission from the active user's role (Guest when no user is
  /// signed in), and Quick Controls shows while locked only with Allow Quick
  /// Controls while locked on and something to offer. Otherwise only the exit
  /// gesture (and its PIN) unlocks Quick Controls.
  bool _allowedLocked(CompassView view) {
    final restricted = c.users.rolePermissionsEnforced;
    if (!restricted) return true;
    if (menuUnlocked.value) return true;
    if (view.kind == 'menu') {
      if (c.kiosk.locked && !c.settings.get(defs.kioskAllowDrawer)) {
        return false;
      }
      if (!c.kiosk.locked && c.users.canAdminister) return true;
      return KioskDrawer.visibleItems(c, restricted: true).isNotEmpty ||
          c.users.showSwitcherInMenus;
    }
    if (c.users.canAdminister) return true;
    final perms = c.users.activeRole.permissions;
    if (!c.users.canAccessOtherDashboards) {
      final homeUrl = c.effectiveRoleDashboardUrl;
      if (view.kind == 'native_dashboard') {
        return c.users.allowsNativeDashboardPath(
          view.path,
          effectiveStartUrl: homeUrl,
        );
      }
      if (view.kind == 'dashboard') {
        return c.users.allowsHaViewPath(
          view.path.isEmpty ? homePath : view.path,
          effectiveStartUrl: homeUrl,
          effectiveHomeViewPath: c.homeAssistant.viewPathOfUrl(homeUrl),
        );
      }
    }
    if (view.kind == 'plugin_view') {
      return perms.allowsPluginView(view.id);
    }
    final kind = view.kind == 'app_launcher' ? 'apps' : view.kind;
    return perms.allowsCompassKind(kind);
  }

  bool _hasSomething(CompassView view) => switch (view.kind) {
    'menu' => true,
    'native_dashboard' =>
      c.nativeDashboards.byPath(view.nativeDashboard) != null,
    'plugin_view' => c.pluginViews.isAvailable(view.id),
    'now_playing' =>
      compassKindConfigurable(c, view.kind) &&
          c.sendspin.nowPlaying.value != null &&
          !c.screensaver.nowPlayingBlocked,
    'camera' => compassCameraViews(c).any((v) => v.id == view.id),
    'app_launcher' =>
      compassKindConfigurable(c, view.kind) && c.launcher.shown.isNotEmpty,
    'intercom' => c.intercom.enabled && c.intercom.available,
    _ => compassKindConfigurable(c, view.kind),
  };

  /// Whether a swipe may start now: Compass is on and the view on screen
  /// is the one the layout says, with nothing else drawn over it. A camera
  /// view opened by the doorbell, a ringing alarm, a call, a link page or
  /// the screensaver all keep the swipe out until they are gone.
  bool get swipeReady => swipeBlocker == null;

  /// What keeps a swipe from starting now, for the log, or null when one
  /// may start ([swipeReady]).
  String? get swipeBlocker {
    if (!enabled) return 'Compass is off';
    if (stage.value != null) return 'a swipe is in motion';
    if (c.voice.covers.value) return 'the voice overlay is up';
    // Now Playing runs as a screensaver session. As a Compass view it is
    // the one on screen, not a screensaver to wake from.
    final nowPlaying = currentView.kind == 'now_playing' && _nowPlayingUp;
    if (c.screensaver.isActive && !nowPlaying) return 'the screensaver is up';
    if (c.kiosk.lockdownActive) return 'Lockdown Mode is on';
    if (c.browser.overlayUrl.value != null) return 'a link page is open';
    // A plugin's window draws over the dashboard, in its layer. On another
    // view it waits underneath, hidden, and must not hold the swipe up.
    if (c.plugins.windows.value.isNotEmpty && currentView.isDashboard) {
      return 'a plugin window is open';
    }
    if (c.dlna.coversScreen) return 'DLNA media is playing';
    final phase = c.alarms.status.value.phase;
    if (phase == AlarmPhase.ringing || phase == AlarmPhase.sunrise) {
      return 'an alarm is ringing';
    }
    if (c.intercom.screenShown && !c.intercom.rosterVisible.value) {
      return 'an intercom call is up';
    }
    // Now Playing draws over every other view. One left open under it,
    // such as the library a track was started from, is not in the way,
    // and it is where the kiosk lands when Now Playing closes.
    if (nowPlaying) return null;
    final view = currentView;
    // A native dashboard in edit mode keeps its touches, and one other
    // than the view in hand, as a link opened, is in the way.
    if (c.nativeDashboards.editor.value != null) {
      return 'a native dashboard is in edit mode';
    }
    // A question an action asks is answered before the kiosk moves on.
    if (c.nativeDashboards.confirmation.value != null) {
      return 'a native dashboard confirmation is open';
    }
    // A more info dialog keeps its drags, such as a cover's edge or a
    // light's brightness, and closes before the kiosk moves on.
    if (c.nativeDashboards.moreInfo.value != null) {
      return 'a native dashboard more info dialog is open';
    }
    // A popup keeps its drags too, such as a slider on one of its cards.
    if (c.nativeDashboards.popup.value != null) {
      return 'a native dashboard popup is open';
    }
    final native = c.nativeDashboards.current.value;
    if (native != null &&
        !(view.isNative && view.nativeDashboard == native.path)) {
      return 'native dashboard ${native.path} is open';
    }
    final camera = c.camera.activeViewId.value;
    final up = <String, bool>{
      'music_library': c.musicLibrary.visible.value,
      'calendar': c.calendar.visible.value,
      'todo': c.todo.visible.value,
      'alarms': c.alarms.visible.value,
      'timers': c.voiceTimers.visible.value,
      'now_playing': _nowPlayingUp,
      'app_launcher': c.launcher.visible.value,
      'intercom': c.intercom.rosterVisible.value,
      'menu': menuVisible.value,
    };
    for (final MapEntry(:key, :value) in up.entries) {
      if (value && view.kind != key) return 'the $key view is open';
    }
    if (camera != null && (view.kind != 'camera' || view.id != camera)) {
      return 'camera view $camera is open';
    }
    final pluginView = c.pluginViews.activeViewId.value;
    if (pluginView != null &&
        (view.kind != 'plugin_view' || view.id != pluginView)) {
      return 'plugin view $pluginView is open';
    }
    return null;
  }

  // ── The dashboard carousel ──────────────────────────────────────────
  // Settings > Native Dashboards > User Interface > Dashboard carousel: a
  // swipe along its direction slides the native dashboard on screen to
  // its next or previous view. The dashboard reads and draws that swipe
  // itself (NativeDashboardScreen). Compass only stands down for it, and
  // takes the swipe past the dashboard's first or last view, wherever on
  // the screen it starts.
  //
  // Settings > Home Assistant > User Interface > Enable dashboard carousel
  // is the same for the page's dashboards. The page reads and draws that
  // swipe (carousel_script.dart) and says with each touch which ways it
  // can go ([CompassPageHint.carousel]).

  /// The native dashboard the carousel moves as the Compass view on screen,
  /// with its view.
  ({NativeDashboard dashboard, String view})? get _nativeCarousel {
    final view = currentView;
    if (!view.isNative) return null;
    final shown = c.nativeDashboards.carouselShown;
    return shown != null && shown.dashboard.path == view.nativeDashboard
        ? shown
        : null;
  }

  /// Whether the view on screen has a carousel, so a one-finger swipe away
  /// from the screen edges may still be Compass's: the one past its first
  /// or last view.
  bool get carouselOn => currentView.isDashboard
      ? c.settings.get(defs.haDashboardCarousel)
      : _nativeCarousel != null;

  /// Whether a swipe toward [move] goes past the first or last view of the
  /// carousel on screen. For a dashboard in the page, whether it runs the
  /// way its views lie: the page's hint has the rest.
  bool carouselEnds(CompassMove move) {
    final sideways = move == CompassMove.left || move == CompassMove.right;
    if (currentView.isDashboard) return carouselOn && sideways;
    return _nativeCarousel != null &&
        sideways != c.nativeDashboards.carouselVertical.value &&
        !carouselTakes(move);
  }

  /// Whether a swipe toward [move] belongs to the dashboard carousel: it
  /// is on, the swipe runs along its direction and the native dashboard
  /// on screen has a view that way.
  bool carouselTakes(CompassMove move) {
    final dashboards = c.nativeDashboards;
    final shown = dashboards.carouselShown;
    if (shown == null) return false;
    final sideways = move == CompassMove.left || move == CompassMove.right;
    if (sideways == dashboards.carouselVertical.value) return false;
    return dashboards.carouselNeighbor(
          shown.dashboard,
          shown.view,
          forward: move == CompassMove.right || move == CompassMove.down,
        ) !=
        null;
  }

  /// The view a Compass swipe toward [move] opens the native dashboard
  /// [view] on, with the dashboard carousel on: its last view when the
  /// swipe comes in from past it, so the swipe back out of a dashboard
  /// lands on the view it left. Null for the view it starts on. A dashboard
  /// in the page opens on [_lastView], which only the page can name.
  String? carouselEntry(CompassView view, CompassMove move) {
    if (view.isDashboard) {
      return move == CompassMove.left &&
              c.settings.get(defs.haDashboardCarousel)
          ? _lastView
          : null;
    }
    final dashboards = c.nativeDashboards;
    if (!dashboards.carousel.value || !view.isNative) return null;
    final back = dashboards.carouselVertical.value
        ? move == CompassMove.up
        : move == CompassMove.left;
    if (!back) return null;
    final dashboard = dashboards.byPath(view.nativeDashboard);
    if (dashboard == null) return null;
    final views = dashboards.carouselViews(dashboard);
    return views.isEmpty ? null : views.last.path;
  }

  static const _lastView = '*last';

  /// [target], a dashboard view's path, or the path of its dashboard's last
  /// view in the carousel. [target] itself for a Custom Page, a dashboard
  /// that builds its own views and a page that does not answer in time.
  Future<String> _lastViewOf(String target) async {
    if (isCustomPagePath(target) || !c.browser.canCallAsync) return target;
    final dashboard = viewRoute(target).split('/').first;
    if (dashboard.isEmpty) return target;
    try {
      final key = await c.browser.callAsync(
        lastDashboardViewJs(dashboard),
        timeout: const Duration(milliseconds: 1000),
      );
      if (key is String && key.isNotEmpty) return '$dashboard/$key';
    } catch (_) {
      // No answer: the view the layout holds.
    }
    return target;
  }

  // ── Moving ──────────────────────────────────────────────────────────

  /// Brings the view at [slot] up and puts every other Compass view away.
  /// Completes once the view has been asked to show; a dashboard view
  /// completes when the page has moved. [part] is the view a native
  /// dashboard opens on ([carouselEntry]). Without it the dashboard opens
  /// on the view it starts on.
  Future<void> show(CompassSlot slot, {String? part}) async {
    final view = _layout.viewAt(slot);
    if (view == null) return;
    current.value = slot;
    _switching = true;
    _overlayChangedDuringSwitch = false;
    try {
      if (view.kind == 'now_playing') {
        // The screensaver refuses Now Playing over a camera view, so the
        // other views go first. The camera's state reaches the screensaver
        // over the bus, a turn later.
        await _closeAllBut(view);
        await Future<void>.delayed(Duration.zero);
        await _open(view);
      } else {
        await _open(view, part: part);
        await _closeAllBut(view);
      }
    } finally {
      _finishSwitch(view);
    }
    // Moved without a swipe (back, the timer, a page closed by hand): a
    // plane a swipe left out comes back if this view shows the dashboard.
    if (stage.value == null) await settlePlane();
    _armReturn();
    _verifyShown(slot);
  }

  Timer? _verifyTimer;

  /// A view can refuse to open, such as Now Playing during a voice turn.
  /// Once it has had time to come up, a view still missing is handled like
  /// one that closed: the kiosk lands on what is up, or the center.
  void _verifyShown(CompassSlot slot) {
    _verifyTimer?.cancel();
    _verifyTimer = Timer(const Duration(milliseconds: 1500), () {
      if (current.value != slot || stage.value != null || _switching) return;
      if (_underScreensaver) return;
      final view = currentView;
      if (view.isDashboard || _isUp(view)) return;
      _settle();
    });
  }

  /// To the center: animated when [animated] asks for it and a stage layer
  /// is mounted (back and a side view's close button), direct for timers
  /// and remote commands.
  Future<void> goCenter({bool animated = false}) {
    final run = animated ? animateSlot : null;
    return run != null ? run(CompassSlot.center) : show(CompassSlot.center);
  }

  /// Returns from Quick Controls to the Home Assistant dashboard view the
  /// page is currently on (or the first Home Assistant dashboard view in
  /// the layout), dropping its cached swipe snapshot so the reload shows
  /// right away.
  Future<void> returnToDashboard() async {
    _readPageLoads();
    CompassSlot? target;
    if (_pageSign != null) {
      for (final slot in _layout.slots) {
        final view = _layout.viewAt(slot);
        if (view != null &&
            view.isDashboard &&
            _pageSign == _pageSignOf(view.path)) {
          target = slot;
          break;
        }
      }
    }
    if (target == null) {
      if (_layout.center.isDashboard) {
        target = CompassSlot.center;
      } else {
        for (final slot in _layout.slots) {
          final view = _layout.viewAt(slot);
          if (view != null && view.isDashboard) {
            target = slot;
            break;
          }
        }
      }
    }
    if (target == null) return;
    final view = _layout.viewAt(target)!;
    _shots.remove(view.key)?.dispose();
    _shotOrder.remove(view.key);
    shotsCleared.value++;
    final run = animateSlot;
    await (run != null ? run(target) : show(target));
  }

  /// The view in hand closed by hand, its close button or back, on a side
  /// of the layout: the kiosk goes to the center instead. The center opens
  /// first and the view closes under it. Closed first, the view would
  /// leave nothing up for the moment [_settle] waits before it opens the
  /// center: the dashboard flashed through, or black where the view had
  /// the dashboard out of the frame. False leaves the close to the view:
  /// Compass is off or moving, the view is the center, [kind] is not the
  /// view in hand, or another page is up with it, such as a call or the
  /// library Now Playing was opened from, which closing should uncover.
  bool closeToCenter(String kind) {
    if (_switching || current.value.isCenter || !swipeReady) return false;
    final view = currentView;
    if (view.kind != kind || !_isUp(view)) return false;
    if (_anythingUpBut(view)) return false;
    unawaited(goCenter(animated: true));
    return true;
  }

  /// Close overlays from Home Assistant: the page floating over the views
  /// goes, and the kiosk lands on the center with everything else closed
  /// under it, the way back does. Closing each page in turn would close
  /// the center too, and Compass would open it again a moment later over
  /// an empty screen. False in Classic.
  Future<bool> closeOverlays() async {
    if (!enabled) return false;
    c.browser.dismissOverlay();
    _nativeSlotKey = null;
    await goCenter();
    return true;
  }

  /// Whether a page other than [view] is up, whether the layout holds it
  /// or not.
  bool _anythingUpBut(CompassView view) {
    bool other(bool up, String kind) => up && view.kind != kind;
    final camera = c.camera.activeViewId.value;
    final pluginView = c.pluginViews.activeViewId.value;
    final native = c.nativeDashboards.current.value;
    return (native != null &&
            !(view.isNative && view.nativeDashboard == native.path)) ||
        other(c.musicLibrary.visible.value, 'music_library') ||
        other(c.calendar.visible.value, 'calendar') ||
        other(c.todo.visible.value, 'todo') ||
        other(c.alarms.visible.value, 'alarms') ||
        other(c.voiceTimers.visible.value, 'timers') ||
        other(_nowPlayingUp, 'now_playing') ||
        (camera != null && !(view.kind == 'camera' && view.id == camera)) ||
        (pluginView != null &&
            !(view.kind == 'plugin_view' && view.id == pluginView)) ||
        other(c.launcher.visible.value, 'app_launcher') ||
        other(c.intercom.rosterVisible.value, 'intercom') ||
        other(menuVisible.value, 'menu');
  }

  /// To the Menu, [unlocked] for the full one on a locked kiosk. Returns
  /// false when the layout does not hold Quick Controls.
  Future<bool> goMenu({bool unlocked = false}) async {
    final wasUnlocked = menuUnlocked.value;
    if (unlocked) menuUnlocked.value = true;
    final slot = _layout.slotOf(CompassView.menu);
    if (slot == null) {
      if (unlocked && !wasUnlocked) menuUnlocked.value = false;
      return false;
    }
    // A locked kiosk without its quick menu opens the Menu only through
    // the exit gesture, which asks for [unlocked].
    if (!unlocked && !available(CompassView.menu)) return false;
    menuUnlocked.value = unlocked;
    final run = animateSlot;
    if (run != null) {
      await run(slot);
    } else {
      await show(slot);
    }
    // show() drops the unlock with the Menu it reopens from scratch.
    menuUnlocked.value = unlocked;
    return true;
  }

  Future<void> _open(CompassView view, {String? part}) async {
    switch (view.kind) {
      case 'menu':
        menuVisible.value = true;
      case 'dashboard':
        await _showDashboard(view.path, last: part == _lastView);
      case 'music_library':
        await c.commands.execute('openMusicLibrary', const {});
      case 'calendar':
        await c.commands.execute('openCalendar', const {});
      case 'todo':
        await c.commands.execute('openTodo', const {});
      case 'alarms':
        await c.commands.execute('openAlarms', const {});
      case 'timers':
        await c.commands.execute('openTimers', const {});
      case 'now_playing':
        await c.sendspin.showFullscreen();
      case 'camera':
        if (c.camera.activeViewId.value != view.id) {
          await c.camera.showView(view.id, instant: true);
        }
      case 'app_launcher':
        c.launcher.open(unlocked: !c.kiosk.locked);
      case 'intercom':
        await c.commands.execute('intercomOpen', const {});
      case 'native_dashboard':
        final dashPath = view.nativeDashboard;
        final personal = _personalNativeTarget();
        final configuredView =
            view.nativeView ??
            (personal?.path == dashPath ? personal?.view : null);
        final sameSlot =
            _nativeSlotKey == view.key &&
            _nativeSlotDash == dashPath &&
            c.nativeDashboards.viewPath.value != null;
        final targetView =
            part ??
            (sameSlot ? c.nativeDashboards.viewPath.value : configuredView);
        final switchingSlot = _nativeSlotKey != view.key;
        _nativeSlotKey = view.key;
        _nativeSlotDash = dashPath;
        if (c.nativeDashboards.current.value?.path != dashPath ||
            part != null ||
            (switchingSlot &&
                targetView != null &&
                c.nativeDashboards.viewPath.value != targetView)) {
          c.nativeDashboards.open(dashPath, view: targetView);
        }
      case 'plugin_view':
        if (c.pluginViews.activeViewId.value != view.id) {
          c.pluginViews.showView(view.id);
        }
    }
  }

  Future<void> _closeAllBut(CompassView view) async {
    if (view.kind != 'menu') menuVisible.value = false;
    if (view.kind != 'music_library' && c.musicLibrary.visible.value) {
      await c.commands.execute('hideMusicLibrary', const {});
    }
    if (view.kind != 'calendar' && c.calendar.visible.value) {
      await c.commands.execute('hideCalendar', const {});
    }
    if (view.kind != 'todo' && c.todo.visible.value) {
      await c.commands.execute('hideTodo', const {});
    }
    if (view.kind != 'alarms' && c.alarms.visible.value) {
      await c.commands.execute('hideAlarms', const {});
    }
    if (view.kind != 'timers' && c.voiceTimers.visible.value) {
      await c.commands.execute('hideTimers', const {});
    }
    if (view.kind != 'now_playing' && _nowPlayingUp) {
      await c.commands.execute('hideNowPlaying', const {});
    }
    final camera = c.camera.activeViewId.value;
    if (camera != null && !(view.kind == 'camera' && view.id == camera)) {
      c.camera.hideView(instant: true);
    }
    if (view.kind != 'app_launcher' && c.launcher.visible.value) {
      c.launcher.visible.value = false;
    }
    if (view.kind != 'intercom' && c.intercom.rosterVisible.value) {
      c.intercom.rosterVisible.value = false;
    }
    final native = c.nativeDashboards.current.value;
    if (native != null &&
        !(view.isNative && view.nativeDashboard == native.path)) {
      c.nativeDashboards.close();
    }
    final pluginView = c.pluginViews.activeViewId.value;
    if (pluginView != null &&
        !(view.kind == 'plugin_view' && view.id == pluginView)) {
      c.pluginViews.hideView();
    }
  }

  Future<void> _close(CompassView view) async {
    switch (view.kind) {
      case 'music_library':
        await c.commands.execute('hideMusicLibrary', const {});
      case 'calendar':
        await c.commands.execute('hideCalendar', const {});
      case 'todo':
        await c.commands.execute('hideTodo', const {});
      case 'alarms':
        await c.commands.execute('hideAlarms', const {});
      case 'timers':
        await c.commands.execute('hideTimers', const {});
      case 'now_playing':
        await c.commands.execute('hideNowPlaying', const {});
      case 'camera':
        c.camera.hideView(instant: true);
      case 'app_launcher':
        c.launcher.visible.value = false;
      case 'intercom':
        c.intercom.rosterVisible.value = false;
      case 'native_dashboard':
        if (c.nativeDashboards.current.value?.path == view.nativeDashboard) {
          c.nativeDashboards.close();
        }
      case 'plugin_view':
        if (c.pluginViews.activeViewId.value == view.id) {
          c.pluginViews.hideView();
        }
    }
  }

  /// The navigation path the kiosk starts on, the one the home dashboard
  /// ("") stands for. Empty when the start page is not a Home Assistant
  /// view.
  String get homePath =>
      dashboardPathOfUrl(
        c.browser.pageStartUrl,
        c.homeAssistant.baseUrl,
        pages: c.homeAssistant.customPages,
      ) ??
      '';

  /// Whether the last dashboard view shown moved the page, so there is a
  /// new view to wait for ([dashboardLanded]).
  bool _pageMoved = false;

  /// The dashboard view the page is on, as [_pageSignOf] writes it: the
  /// one Compass last took it to, whatever page of Home Assistant it went
  /// on to from there. Null when nobody can say whose page it is.
  String? _pageSign;

  /// BrowserManager.pageLoads when [_pageSign] was written, for
  /// [_readPageLoads].
  int _pageLoads = -1;

  /// What stands for the dashboard view at [path] and the page it leads
  /// to. A new start URL, or another user's own dashboard, makes the home
  /// view ("") another page.
  String _pageSignOf(String path) {
    final target = path.isEmpty ? homePath : path;
    return '$path\n${target.isEmpty ? c.browser.pageStartUrl : target}';
  }

  /// The page is on the dashboard view at [path] from now on, or on none
  /// Compass knows of for null.
  void _pageIsOn(String? path) {
    _pageSign = path == null ? null : _pageSignOf(path);
    _pageLoads = c.browser.pageLoads;
  }

  /// The app loaded the page without Compass asking: a command, a WebView
  /// built again, a user sent back to their own dashboard. The start URL
  /// is the home view's page. Any other address is a page of the
  /// dashboard view in hand, as it is when a card leads there. Under
  /// another view, the Timers say, nobody can tell whose page it is.
  void _readPageLoads() {
    if (c.browser.pageLoads == _pageLoads) return;
    final start = c.browser.pageStartUrl;
    final view = currentView;
    _pageIsOn(
      start.isNotEmpty && c.browser.lastPageLoad == start
          ? ''
          : view.isDashboard
          ? view.path
          : null,
    );
  }

  /// Whether the page is still the one the dashboard view at [path] was
  /// left with, so going back to that view moves nothing. Someone who
  /// went from their dashboard to another page of Home Assistant, through
  /// its sidebar or a card, finds that page again after a look at Quick
  /// Controls or the calendar (issue #2071). Moving the page there took
  /// them back to the start URL each time, with a full load when the
  /// start URL names no dashboard and a wait for a view change that never
  /// came when it names a dashboard without its view.
  ///
  /// The page moves as before when it was last on another dashboard view
  /// of the layout, when it is on a path another place holds and when it
  /// has nothing loaded.
  bool _pageStays(String path) {
    _readPageLoads();
    if (_pageSign != _pageSignOf(path)) return false;
    final url = c.browser.currentUrl;
    if (url.isEmpty || c.browser.loadFailed.value) return false;
    final route = compassRouteOfUrl(url, c.homeAssistant.customPages);
    if (route == null) return true;
    for (final slot in _layout.slots) {
      final view = _layout.viewAt(slot);
      if (view == null || !view.isDashboard || view.path == path) continue;
      if (_routeOf(view) == route) return false;
    }
    return true;
  }

  /// With [last] a page that moves opens the dashboard on its last view.
  Future<void> _showDashboard(String path, {bool last = false}) async {
    _pageMoved = false;
    if (_pageStays(path)) return;
    var target = path.isEmpty ? homePath : path;
    if (last && target.isNotEmpty) target = await _lastViewOf(target);
    if (target.isEmpty) {
      if (c.browser.currentUrl != c.browser.pageStartUrl) {
        await c.browser.runJs(_markViewJs);
        await c.commands.execute('loadUrl', {'url': c.browser.pageStartUrl});
        _pageMoved = true;
      }
      _pageIsOn(path);
      return;
    }
    await c.browser.runJs(_markViewJs);
    final moved = await c.homeAssistant.navigateToViewPath(
      target,
      awaitSelfHeal: false,
    );
    _pageMoved = moved == 'navigated';
    // A page that did not move is asked again the next time.
    _pageIsOn(moved == 'navigated' || moved == 'already' ? path : null);
  }

  /// How long a swipe keeps its snapshot up waiting for the page.
  static const _landingLimit = Duration(milliseconds: 2500);

  /// How long the last landing waited on the page, for the swipe's log
  /// line. -1 when the page did not move.
  int landingMs = -1;

  /// Completes once the dashboard view the page was just moved to is the
  /// one it shows, built and with content: the swipe holds its snapshot of
  /// the target until then. Dashboard views share the one WebView, so a
  /// swipe from one to another is a view swap in the page, and a first
  /// visit builds the view's cards. Lifting the snapshot before that would
  /// show the view left behind, or a half-built one.
  ///
  /// The wait is bounded: whatever the page shows after [_landingLimit],
  /// the snapshot lifts. A page that is not a dashboard (a Custom Page, an
  /// app page such as Energy) has no view to watch, so it lands once its
  /// document has loaded and stayed that way for a few looks.
  Future<void> dashboardLanded() async {
    landingMs = -1;
    if (!_pageMoved) return;
    _pageMoved = false;
    final clock = Stopwatch()..start();
    var loaded = 0;
    while (clock.elapsed < _landingLimit) {
      final remaining = _landingLimit - clock.elapsed;
      if (c.browser.canCallAsync) {
        try {
          final res = await c.browser.callAsync(
            _waitLandedAsyncJs(remaining.inMilliseconds),
            timeout: remaining,
          );
          if ('$res' == 'ready' || '$res' == 'timeout') break;
        } catch (_) {
          // Document changed mid-navigation so retry on the new document.
        }
        await Future<void>.delayed(const Duration(milliseconds: 40));
        continue;
      }
      var state = '';
      try {
        final result = await c.commands
            .execute('evalJs', const {'code': _landedJs})
            .timeout(remaining);
        if (result.ok) state = '${result.data}';
      } catch (_) {
        // The page did not answer in time, or is between two documents.
      }
      if (state == 'ready') break;
      loaded = state == 'none:complete' ? loaded + 1 : 0;
      if (loaded >= 5) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    landingMs = clock.elapsedMilliseconds;
  }

  /// Where Return to home dashboard view takes the page while Compass is
  /// on: the dashboard view picked for the place in hand, not the start
  /// URL, which is only one of the layout's dashboard views. Null leaves
  /// it to the start URL: Compass off, a view that is not a dashboard, or
  /// the place that shows the start URL itself.
  String? _returnHomePath() {
    if (!enabled) return null;
    final view = currentView;
    return view.isDashboard && view.path.isNotEmpty ? view.path : null;
  }

  /// The page moved on its own, through a navigation card, Home Assistant
  /// or the dashboard select, to a dashboard view or a Custom Page the
  /// layout holds in another place: that place is the one on screen now. A
  /// path the layout does not hold changes nothing, the kiosk is still on
  /// the view it swiped to.
  void _onPageMoved(String url) {
    _readPageLoads();
    if (!enabled || _switching || stage.value != null) return;
    if (!currentView.isDashboard) return;
    final path = compassRouteOfUrl(url, c.homeAssistant.customPages);
    if (path == null) return;
    final here = _routeOf(currentView);
    // The view in hand, or a bare dashboard opening on its first view.
    if (here != null && (path == here || path.startsWith('$here/'))) return;
    for (final slot in _layout.slots) {
      final view = _layout.viewAt(slot);
      if (view == null || !view.isDashboard || slot == current.value) continue;
      if (_routeOf(view) != path) continue;
      current.value = slot;
      _pageIsOn(view.path);
      _armReturn();
      return;
    }
  }

  String? _routeOf(CompassView view) =>
      compassRouteOfPath(view.path.isEmpty ? homePath : view.path);

  /// The place that shows the page at [path]: the dashboard view in hand
  /// when the path is its own, else the place that holds the path. A path
  /// the layout does not hold shows in the dashboard view in hand, as it
  /// does when a navigation card leads there, else in the center, else in
  /// the first dashboard view placed. Null when the layout holds no
  /// dashboard view.
  CompassSlot? _pageSlot(String path) {
    final route = compassRouteOfPath(path);
    if (route == null) return null;
    final view = currentView;
    if (view.isDashboard) {
      final here = _routeOf(view);
      if (here != null && (route == here || route.startsWith('$here/'))) {
        return current.value;
      }
    }
    CompassSlot? first;
    for (final slot in _layout.slots) {
      final candidate = _layout.viewAt(slot);
      if (candidate == null || !candidate.isDashboard) continue;
      if (_routeOf(candidate) == route) return slot;
      first ??= slot;
    }
    return view.isDashboard ? current.value : first;
  }

  /// haNavigate asked for the dashboard view at [path], from a plugin, a
  /// gesture or the Dashboard view select in Home Assistant. The kiosk
  /// goes to the place that shows it ([_pageSlot]) and every other view
  /// closes, a page opened over the layout too: from the Timers view the
  /// page only moved underneath, and the way back to the center moved it
  /// off the view again (issue #1909). The page moves first, under the
  /// view on screen, which closes once the page is there and stays up
  /// when the page did not move.
  ///
  /// Answers what the move did, as navigateToViewPath does. Null leaves
  /// the move to the command: Compass is off or moving, the layout holds
  /// no dashboard view, or the kiosk is on that view with nothing over it.
  Future<String?> showPage(String path) async {
    if (!enabled || _switching || stage.value != null) return null;
    final slot = _pageSlot(path);
    if (slot == null) return null;
    if (slot == current.value && !_anythingUp) return null;
    final view = _layout.viewAt(slot)!;
    final String moved;
    _switching = true;
    _overlayChangedDuringSwitch = false;
    try {
      moved = await c.homeAssistant.navigateToViewPath(
        path,
        awaitSelfHeal: false,
      );
      if (moved != 'navigated' && moved != 'already') return moved;
      current.value = slot;
      // The page is this view's now, on a path the layout may not hold,
      // and stays there when the kiosk comes back to the view.
      _pageIsOn(view.path);
      await _closeAllBut(view);
    } finally {
      _finishSwitch(view);
    }
    // A swipe that landed on the calendar, say, left the page out of the
    // frame.
    if (stage.value == null) await settlePlane();
    _armReturn();
    return moved;
  }

  /// Someone else opened or closed a page: a gesture, Home Assistant, the
  /// page's own close button. Opening a view the layout holds makes it the
  /// current one. Closing the view on screen lands on the center, which
  /// always shows.
  Timer? _settleTimer;

  /// Return to center came due while the screensaver was up.
  bool _returnOnWake = false;

  /// The active view changed under the screensaver and needs opening on wake.
  bool _bringUpOnWake = false;

  /// Views replaced while the screensaver was up, closed on wake.
  final Set<CompassView> _staleOnWake = {};

  /// An overlay listener fired while [_switching] was running.
  bool _overlayChangedDuringSwitch = false;

  /// The layout views up at the last look, for telling which one just came
  /// up when two are.
  Set<String> _lastUp = const {};

  /// The native dashboard open at the last look, by its path, for telling
  /// one that just opened.
  String? _nativeSeen;
  String? _nativeViewSeen;
  String? _nativeSlotKey;
  String? _nativeSlotDash;

  void _finishSwitch(CompassView target) {
    _switching = false;
    final expectedUp = {
      if (!target.isDashboard && !target.isMenu && _isUp(target)) target.key,
    };
    final expectedNative =
        target.isNative &&
            c.nativeDashboards.current.value?.path == target.nativeDashboard
        ? target.nativeDashboard
        : null;
    _lastUp = expectedUp;
    _nativeSeen = expectedNative;
    _nativeViewSeen = expectedNative != null
        ? c.nativeDashboards.viewPath.value
        : null;
    final dirty = _overlayChangedDuringSwitch;
    _overlayChangedDuringSwitch = false;
    if (dirty &&
        (!setEquals(_upKeys(), expectedUp) ||
            c.nativeDashboards.current.value?.path != expectedNative)) {
      _onOverlayChanged();
    }
  }

  /// Moves to [slot] when the screensaver ends without closing unrelated
  /// overlays that may be opening on the same wake edge (such as a camera
  /// view or a shared timer). Only [previous] and views replaced under the
  /// screensaver are closed.
  Future<void> _switchOnWake(
    CompassSlot slot, {
    required CompassView previous,
  }) async {
    final stale = [..._staleOnWake];
    _staleOnWake.clear();
    final view = _layout.viewAt(slot);
    if (view == null) return;
    // Another layout view already opened on this wake: let [_settle] adopt it.
    if (_upKeys().any((k) => k != previous.key && k != view.key)) {
      _onOverlayChanged();
      return;
    }
    if (view.kind == 'now_playing') {
      menuVisible.value = false;
      if (previous.key != view.key) await _close(previous);
      for (final old in stale) {
        if (old.key != view.key && old.key != previous.key) await _close(old);
      }
      current.value = slot;
      // Let [_settle] decide after openers finish whether nothing else is up
      // and Now Playing should take the screen.
      _onOverlayChanged();
      return;
    }
    current.value = slot;
    _switching = true;
    _overlayChangedDuringSwitch = false;
    try {
      menuVisible.value = false;
      await _open(view);
      if (previous.key != view.key) await _close(previous);
      for (final old in stale) {
        if (old.key != view.key && old.key != previous.key) await _close(old);
      }
    } finally {
      _finishSwitch(view);
    }
    if (stage.value == null && !_anythingUpBut(view)) await settlePlane();
    _armReturn();
    _verifyShown(slot);
  }

  Set<String> _upKeys() => {
    for (final slot in _layout.slots)
      if (_layout.viewAt(slot) case final view?
          when !view.isDashboard && !view.isMenu && _isUp(view))
        view.key,
  };

  bool _saverWasUp = false;

  /// Pages change in steps that are not one moment: Now Playing's library
  /// button stops the screensaver and opens the library a beat later. The
  /// layout is read again once things have settled, not on every edge,
  /// or the gap between the two reads as the view in hand going away.
  void _onOverlayChanged() {
    if (!enabled || stage.value != null) return;
    if (_switching) {
      _overlayChangedDuringSwitch = true;
      return;
    }
    final saverUp = _underScreensaver;
    final woke = _saverWasUp && !saverUp;
    _saverWasUp = saverUp;
    if (woke) {
      // Return to center came due under the screensaver: go there the
      // moment it ends, before the view in hand shows again. Not when a
      // timer that finished or is near its end ended the screensaver to
      // show the Timers view (issue #1671).
      if (_returnOnWake && !current.value.isCenter && !_timerHeld) {
        _returnOnWake = false;
        _bringUpOnWake = false;
        _nativeSlotKey = null;
        unawaited(_switchOnWake(CompassSlot.center, previous: currentView));
        return;
      }
      _returnOnWake = false;
      if (_bringUpOnWake && !_timerHeld) {
        _bringUpOnWake = false;
        unawaited(_switchOnWake(current.value, previous: currentView));
        return;
      }
      _bringUpOnWake = false;
      _staleOnWake.clear();
    }
    _settleTimer?.cancel();
    // A native dashboard opens in one step, so the kiosk goes to it at
    // once: it draws under most views, and a link to it from the Timers
    // view would show nothing for the wait.
    final native = c.nativeDashboards.current.value;
    final nativeMoved =
        native != null &&
        (native.path != _nativeSeen ||
            c.nativeDashboards.viewPath.value != _nativeViewSeen);
    _settleTimer = Timer(
      nativeMoved ? Duration.zero : const Duration(milliseconds: 300),
      _settle,
    );
  }

  /// A swipe ended. A view that opened or closed while it moved was left
  /// alone then, and is looked at now: the center closed under a swipe
  /// that went back stayed closed, with nothing on the screen.
  void _onStageChanged() {
    if (stage.value == null) _onOverlayChanged();
  }

  /// The screensaver runs over the view in hand. Nothing under it moves
  /// while it is up, except Now Playing, which is a screensaver itself.
  bool get _underScreensaver => c.screensaver.isActive && !_nowPlayingUp;

  void _settle() {
    if (_switching || !enabled || stage.value != null) return;
    if (_underScreensaver) return;
    final view = currentView;
    // A view of the layout came up over the one in hand: it is the
    // current one now, the one that just came up first. The rest close, as
    // a swipe would close them, except under Now Playing: the library a
    // track started from waits there and shows again when it closes.
    final up = _upKeys();
    final before = _lastUp;
    _lastUp = up;
    final native = c.nativeDashboards.current.value;
    final nativeOpened = native != null && native.path != _nativeSeen;
    _nativeSeen = native?.path;
    _nativeViewSeen = native != null ? c.nativeDashboards.viewPath.value : null;
    if (native != null &&
        !_layout.slots.any(
          (s) => _layout.viewAt(s)?.nativeDashboard == native.path,
        )) {
      _nativeSlotKey = null;
      _nativeSlotDash = null;
    }
    CompassSlot? picked;
    var pickedFresh = false;
    for (final slot in _layout.slots) {
      final candidate = _layout.viewAt(slot);
      if (candidate == null || candidate.key == view.key) continue;
      if (!up.contains(candidate.key)) continue;
      if (!before.contains(candidate.key)) {
        picked = slot;
        pickedFresh = true;
        break;
      }
      if (!_isUp(view) && !nativeOpened) picked ??= slot;
    }
    if (picked != null) {
      final candidate = _layout.viewAt(picked)!;
      if (candidate.isNative) {
        _nativeSlotKey = candidate.key;
        _nativeSlotDash = candidate.nativeDashboard;
      }
      current.value = picked;
      menuVisible.value = false;
      // Only a view that just opened clears everything else. One that was
      // already waiting underneath Now Playing keeps any non-Compass overlay
      // (such as a camera view or shared timer) that dismissed Now Playing.
      if (pickedFresh && candidate.kind != 'now_playing') {
        unawaited(_closeAllBut(candidate));
      }
      // Nobody touched the screen to get here: a timer opened its view, or
      // Home Assistant opened one. The countdown starts with the view, or
      // the view stayed until the next touch (issue #1575).
      _armReturn();
      return;
    }
    // A native dashboard the layout does not hold just opened, from a link
    // or Home Assistant, under the view in hand: every view but a
    // dashboard and the Menu draws over it. The view closes and the
    // dashboard keeps the screen over the center, where the kiosk lands
    // once it closes.
    if (nativeOpened &&
        !view.isDashboard &&
        !view.isNative &&
        !view.isMenu &&
        _isUp(view)) {
      current.value = CompassSlot.center;
      unawaited(_close(view));
      _armReturn();
      return;
    }
    if (view.isDashboard || _isUp(view)) return;
    // The view in hand went away. A page the layout does not hold may have
    // taken its place (the library from Now Playing): it keeps the screen,
    // and the center comes back once it closes.
    if (_anythingUp) {
      current.value = CompassSlot.center;
      return;
    }
    unawaited(goCenter());
  }

  /// Now Playing is on screen: a screensaver session showing its view.
  /// The player's own fullscreenActive only says a track would take the
  /// screensaver's place, and stays on for as long as music plays.
  bool get _nowPlayingUp =>
      c.screensaver.isActive && c.screensaver.nowPlayingShown;

  /// Any page Compass could be under, whether the layout holds it or not.
  bool get _anythingUp =>
      c.musicLibrary.visible.value ||
      c.calendar.visible.value ||
      c.todo.visible.value ||
      c.alarms.visible.value ||
      c.voiceTimers.visible.value ||
      _nowPlayingUp ||
      c.camera.activeViewId.value != null ||
      c.pluginViews.activeViewId.value != null ||
      c.launcher.visible.value ||
      c.intercom.rosterVisible.value ||
      c.nativeDashboards.current.value != null ||
      menuVisible.value;

  bool _isNativeViewUp(CompassView view) {
    final active = c.nativeDashboards.current.value;
    if (active == null || active.path != view.nativeDashboard) return false;
    final sharing = [
      for (final slot in _layout.slots)
        if (_layout.viewAt(slot) case final v?
            when v.isNative && v.nativeDashboard == active.path)
          v,
    ];
    if (sharing.length <= 1) return true;
    String? canonical(CompassView v) =>
        v.nativeView ?? active.views.firstOrNull?.path;
    final shown =
        c.nativeDashboards.viewPath.value ?? active.views.firstOrNull?.path;
    if (sharing.any((v) => canonical(v) == shown)) {
      return canonical(view) == shown;
    }
    final here = currentView;
    if (here.isNative && here.nativeDashboard == active.path) {
      return view.key == here.key;
    }
    return view.key == sharing.first.key;
  }

  bool _isUp(CompassView view) => switch (view.kind) {
    'music_library' => c.musicLibrary.visible.value,
    'calendar' => c.calendar.visible.value,
    'todo' => c.todo.visible.value,
    'alarms' => c.alarms.visible.value,
    'timers' => c.voiceTimers.visible.value,
    'now_playing' => _nowPlayingUp,
    'camera' => c.camera.activeViewId.value == view.id,
    'plugin_view' => c.pluginViews.activeViewId.value == view.id,
    'app_launcher' => c.launcher.visible.value,
    'intercom' => c.intercom.rosterVisible.value,
    'menu' => menuVisible.value,
    'native_dashboard' => _isNativeViewUp(view),
    _ => true,
  };

  /// Hold Mode pins the view on screen, so the timer stands down while it
  /// is on and starts over when it goes off.
  void _armReturn() {
    _returnTimer?.cancel();
    final minutes = c.settings.get(defs.navCompassReturnMinutes).toInt();
    if (!enabled || minutes <= 0 || c.settings.get(defs.haHoldMode)) return;
    _returnTimer = Timer(Duration(minutes: minutes), () async {
      if (!_returnDue) return;
      // Opening the center now would end the screensaver: the kiosk goes
      // back to the center as the screensaver ends instead.
      if (_underScreensaver) {
        _returnOnWake = true;
        return;
      }
      if (_nowPlayingForScreensaver) return;
      // A ringing alarm or a call keeps its screen; the next touch arms
      // the timer again.
      if (!swipeReady) return;
      // So does the Timers view with a finished timer or one near its end.
      // The countdown starts over once the timer is dismissed or gone.
      if (_timerHeld) return;
      // Another app is in front, opened from the Menu, say. Most views
      // bring the kiosk forward as they open, so going to the center
      // would pull it back over that app (issue #1453). The App
      // Launcher's Return after decides when the kiosk comes back, and
      // the countdown starts over then.
      if (await behindAnotherApp()) return;
      if (!_returnDue || _underScreensaver || !swipeReady) return;
      if (_nowPlayingForScreensaver) return;
      _nativeSlotKey = null;
      unawaited(goCenter());
    });
  }

  /// The timers on the Timers view at the last look.
  String _timersSeen = '';

  /// A timer that starts, ends or is dismissed on the Timers view counts
  /// as activity there, by voice or from another kiosk as much as by hand.
  /// The countdown runs from the last change, or a voice timer cancelled a
  /// minute after it started took the kiosk to the center at once. Only a
  /// change of which timers show counts: the lists are sent again on every
  /// shared heartbeat.
  void _onTimersChanged() {
    final t = c.voiceTimers;
    final seen = [
      for (final timer in t.timers.value) timer.id,
      '|',
      for (final timer in t.alerts.value) timer.id,
    ].join(',');
    if (seen == _timersSeen) return;
    _timersSeen = seen;
    if (enabled && currentView.kind == 'timers') _armReturn();
  }

  /// A finished timer rings on the Timers view in hand.
  bool get _timerRinging =>
      currentView.kind == 'timers' &&
      c.voiceTimers.alerts.value.isNotEmpty &&
      !c.voiceTimers.alertHidden.value;

  /// The Timers view in hand shows a timer that asks for attention: one
  /// that rings, or one inside Show Timers view when near completion. Return
  /// to center leaves it on screen (issue #1671).
  bool get _timerHeld =>
      _timerRinging ||
      (currentView.kind == 'timers' && c.voiceTimers.nearCompletion);

  /// Now Playing came up in the screensaver's place, on the idle clock or
  /// as a track started, and nobody opened it. It is the view in hand all
  /// the same, since the layout holds it, but going to the center would
  /// close it and the idle clock would bring it back, over and over for
  /// as long as the music plays (issue #1557). The timer leaves it up, as
  /// it leaves the screensaver, and the next touch arms it again.
  bool get _nowPlayingForScreensaver =>
      _nowPlayingUp && !c.screensaver.openedByHand;

  /// The return timer still has somewhere to go.
  bool get _returnDue =>
      enabled &&
      !current.value.isCenter &&
      stage.value == null &&
      !c.settings.get(defs.haHoldMode);

  /// Whether another app is in front of the kiosk, unless a test says
  /// otherwise. A dark panel does not count: the kiosk is still the app
  /// on screen.
  @visibleForTesting
  Future<bool> Function() behindAnotherApp = () async {
    try {
      return await BackgroundListening.isBehindAnotherApp();
    } catch (_) {
      return false;
    }
  };

  AppLifecycleListener? _lifecycle;
  final _returned = ReturnWatch();

  /// Back on screen from another app or a dark panel: the time away was
  /// not time on this view, so the countdown starts over.
  void _onLifecycle(AppLifecycleState state) {
    if (_returned.returned(state)) _armReturn();
  }

  // ── The page's word on a touch ──────────────────────────────────────

  CompassPageHint? _hint;
  DateTime? _hintAt;
  DateTime? _nativeTouchAt;

  void markNativeViewTouch() {
    _nativeTouchAt = DateTime.now();
  }

  bool expectsPageHintSince(DateTime since) {
    final at = _nativeTouchAt;
    if (at == null) return false;
    return !at.isBefore(since.subtract(const Duration(milliseconds: 24)));
  }

  /// The page probe's report on the touch that just went down
  /// (compass_page_script.dart or PluginViewHost).
  void pageTouched(Object? args) {
    _hint = CompassPageHint.fromJson(args);
    _hintAt = DateTime.now();
    onPageHintUpdated?.call();
  }

  void clearPageHint({bool clearNativeTouch = false}) {
    _hint = null;
    _hintAt = null;
    final nativeAt = _nativeTouchAt;
    if (clearNativeTouch ||
        (nativeAt != null &&
            DateTime.now().difference(nativeAt) >
                const Duration(milliseconds: 24))) {
      _nativeTouchAt = null;
    }
  }

  /// The page's report, if one came in after [since]: the touch that went
  /// down then.
  CompassPageHint? pageHintSince(DateTime since) {
    final at = _hintAt;
    if (at == null || at.isBefore(since)) return null;
    return _hint;
  }

  // ── Snapshots ───────────────────────────────────────────────────────

  ui.Image? shotOf(CompassView view) => _shots[view.key];

  /// The display as it is now, kept for [view]. Captured via hardware
  /// PixelCopy on a dedicated native background thread so Flutter's UI and
  /// raster threads never stall re-rendering the scene.
  Future<ui.Image?> capture(CompassView view, {required int width}) async {
    final generation = _shotGeneration;
    final override = captureOverride;
    final image = override != null
        ? await override(width: width)
        : await ScreenCapture.captureImage(width: width);
    if (image == null) return null;
    if (generation == _shotGeneration) {
      _keep(view.key, image.clone());
    }
    return image;
  }

  void _keep(String key, ui.Image image) {
    _shots.remove(key)?.dispose();
    _shotOrder.remove(key);
    _shots[key] = image;
    _shotOrder.add(key);
    final limit = _effectiveShotLimit;
    while (_shotOrder.length > limit) {
      _shots.remove(_shotOrder.removeAt(0))?.dispose();
    }
  }

  void _dropStaleShots() {
    final keys = {for (final s in _layout.slots) _layout.viewAt(s)?.key};
    for (final key in [..._shotOrder]) {
      if (!keys.contains(key)) {
        _shots.remove(key)?.dispose();
        _shotOrder.remove(key);
      }
    }
  }

  void clearShots() => _clearShots();

  void _clearShots() {
    _shotGeneration++;
    for (final image in _shots.values) {
      image.dispose();
    }
    _shots.clear();
    _shotOrder.clear();
    shotsCleared.value++;
  }
}

/// The view element the dashboard on screen holds, for the two scripts
/// below. Home Assistant keeps the default dashboard's panel in the page,
/// hidden, while another panel shows, so the panel is the one not hidden.
/// Nothing here reads layout.
const _currentViewJs = '''
  function ksView() {
    var ha = document.querySelector('home-assistant');
    if (!ha) return 'none';
    var hass = ha.hass;
    if (!hass || !hass.panels) return 'boot';
    var info = hass.panels[hass.panelUrl];
    if (!info || info.component_name !== 'lovelace') return 'none';
    var main = ha.shadowRoot &&
      ha.shadowRoot.querySelector('home-assistant-main');
    var panels = main && main.shadowRoot
      ? main.shadowRoot.querySelectorAll('ha-panel-lovelace') : [];
    for (var i = 0; i < panels.length; i++) {
      var p = panels[i];
      if (p.style && p.style.display === 'none') continue;
      var hr = p.shadowRoot && p.shadowRoot.querySelector('hui-root');
      var box = hr && hr.shadowRoot &&
        (hr.shadowRoot.querySelector('hui-view-container') ||
         hr.shadowRoot.querySelector('#view'));
      if (box && box.lastElementChild) return box.lastElementChild;
    }
    return 'boot';
  }
''';

/// Run before a dashboard view is shown: remembers the view the page
/// holds now. A new document starts without the mark.
const _markViewJs =
    '''
(function () {
  $_currentViewJs
  try {
    var el = ksView();
    window.__ksCompassPrev = typeof el === 'string' ? null : el;
  } catch (_) { window.__ksCompassPrev = null; }
})();
''';

/// Where the page is after the move: 'ready' once the dashboard holds
/// another view than the marked one and that view has content, 'wait'
/// until then, and 'none:' with the document's state on a page with no
/// dashboard view to watch.
const _landedJs =
    '''
(function () {
  $_currentViewJs
  try {
    var el = ksView();
    if (el === 'none') return 'none:' + document.readyState;
    if (el === 'boot' || el === window.__ksCompassPrev) return 'wait';
    var built = el.childElementCount > 0 ||
      (el.shadowRoot && el.shadowRoot.childElementCount > 0);
    if (!built) return 'wait';
    window.__ksCompassPrev = null;
    return 'ready';
  } catch (_) { return 'wait'; }
})();
''';

/// In-page frame waiter for [CompassController.dashboardLanded]: watches
/// per animation frame without Dart-to-WebView polling and resolves once the
/// target view has built and painted two frames.
String _waitLandedAsyncJs(int timeoutMs) =>
    '''
$_currentViewJs
var deadline = Date.now() + $timeoutMs;
return await new Promise(function (resolve) {
  var noneCount = 0;
  function check() {
    if (Date.now() >= deadline) { resolve('timeout'); return; }
    try {
      var el = ksView();
      if (el === 'none') {
        if (document.readyState === 'complete' && ++noneCount >= 2) {
          requestAnimationFrame(function () {
            requestAnimationFrame(function () { resolve('ready'); });
          });
          return;
        }
      } else {
        noneCount = 0;
        if (el !== 'boot' && el !== window.__ksCompassPrev) {
          var built = el.childElementCount > 0 ||
            (el.shadowRoot && el.shadowRoot.childElementCount > 0);
          if (built) {
            window.__ksCompassPrev = null;
            requestAnimationFrame(function () {
              requestAnimationFrame(function () { resolve('ready'); });
            });
            return;
          }
        }
      }
    } catch (_) {}
    requestAnimationFrame(check);
  }
  check();
});
''';

/// What the swipe draws, frame by frame. The painter listens to it; the
/// widgets never rebuild while it moves.
class CompassStageModel extends ChangeNotifier {
  CompassStageModel({
    required this.from,
    required this.move,
    required this.target,
    required this.travel,
    required this.tiles,
    required this.zoom,
    this.part,
    this.bounce = false,
    this.positionSlots = const [],
    this.posMinX = 0,
    this.posMaxX = 0,
    this.posMinY = 0,
    this.posMaxY = 0,
  });

  /// The slot the swipe started on.
  final CompassSlot from;
  final CompassMove move;
  final CompassSlot target;

  /// The view the native dashboard at [target] opens on, null for the one
  /// it starts on ([CompassController.carouselEntry]).
  final String? part;

  /// True when the swipe is at the end of an arm and pulls back to [from].
  final bool bounce;

  /// Available slots and grid bounds precomputed once per swipe so the
  /// position map never queries settings or allocates lists per frame.
  final List<CompassSlot> positionSlots;
  final int posMinX;
  final int posMaxX;
  final int posMinY;
  final int posMaxY;

  /// Where [target] lies from [from], in view widths and heights.
  final Offset travel;

  /// Every view drawn: the one the swipe started on at (0, 0) and its
  /// neighbors at their offsets in view widths and heights.
  final List<CompassTile> tiles;
  final bool zoom;

  /// The current view's snapshot arrived: until then nothing is drawn.
  bool ready = false;

  /// How far toward [target], 0 to 1.
  double progress = 0;

  /// The size the views are drawn at, 1 for full screen.
  double scale = 1;

  /// The whole stage fades over the live view at the end of a landing.
  double opacity = 1;

  /// The display could not be captured: the swipe switches views on
  /// release with nothing drawn.
  bool noSnapshot = false;

  void update({double? progress, double? scale, double? opacity}) {
    if (progress != null) this.progress = progress;
    if (scale != null) this.scale = scale;
    if (opacity != null) this.opacity = opacity;
    notifyListeners();
  }

  void markReady() {
    ready = true;
    notifyListeners();
  }
}

class CompassTile {
  CompassTile({
    required this.view,
    required this.dx,
    required this.dy,
    required this.label,
    required this.icon,
    this.image,
  });

  final CompassView view;
  final int dx;
  final int dy;
  final String label;
  final IconData icon;
  ui.Image? image;
}

/// Whether a kind of view is set up on this kiosk at all, so the layout
/// can hold it: the Music Library needs a source to browse, Now Playing
/// the Sendspin player, a camera a camera view, the App Launcher its
/// apps and the intercom the intercom.
bool compassKindConfigurable(AppContainer c, String kind) => switch (kind) {
  'dashboard' || 'menu' || 'calendar' || 'todo' || 'alarms' => true,
  'timers' => c.settings.get(defs.timersEnabled),
  'music_library' => c.musicLibrary.available.isNotEmpty,
  'now_playing' => c.settings.get(defs.sendspinPlayerActive),
  'camera' => compassCameraViews(c).isNotEmpty,
  'app_launcher' =>
    c.settings.get(defs.launcherEnabled) && c.launcher.apps.isNotEmpty,
  'intercom' => c.intercom.enabled,
  'native_dashboard' => c.nativeDashboards.dashboards.value.isNotEmpty,
  'plugin_view' => c.pluginViews.enabledViews.isNotEmpty,
  _ => false,
};

/// The camera views a layout can show: the ones with cameras in them. An
/// empty view shows nothing, so the kiosk menu leaves it out too.
List<CameraViewConfig> compassCameraViews(AppContainer c) => [
  for (final v in c.camera.config.views)
    if (v.cameraIds.isNotEmpty) v,
];

/// The glyph a view is known by, the one the drawer and the settings use.
IconData compassViewIcon(CompassView view) => switch (view.kind) {
  'menu' => Icons.tune,
  'dashboard' => Icons.dashboard_outlined,
  'music_library' => Icons.library_music_outlined,
  'calendar' => Icons.calendar_month_outlined,
  'todo' => Icons.checklist_rounded,
  'alarms' => Icons.alarm,
  'timers' => Icons.timer_outlined,
  'now_playing' => Icons.album_outlined,
  'camera' => Icons.videocam_outlined,
  'app_launcher' => Icons.apps_outlined,
  'intercom' => Icons.speaker_phone_outlined,
  'native_dashboard' => Icons.dashboard_customize_outlined,
  'plugin_view' => Icons.extension_outlined,
  _ => Icons.crop_square,
};

/// The name a view goes by on the map, the dialog and the swipe.
String compassViewLabel(
  BuildContext context,
  AppContainer c,
  CompassView view,
) {
  final strings = l10n(context);
  switch (view.kind) {
    case 'menu':
      return strings.compassQuickControlsView;
    case 'dashboard':
      if (view.path.isEmpty) return strings.compassHomeDashboard;
      final list = DashboardCatalog.current.value;
      final match = list == null
          ? null
          : DashboardCatalog.match(list, view.path);
      if (match == null) return view.path;
      final d = match.dashboard;
      return match.view == null || d.page || d.views.length < 2
          ? d.label(context)
          : match.view!.title;
    case 'music_library':
      return strings.libraryTitle;
    case 'calendar':
      return strings.calendarTitle;
    case 'todo':
      return strings.todoTitle;
    case 'alarms':
      return strings.alarmsTitle;
    case 'timers':
      return strings.voiceTimersViewTitle;
    case 'now_playing':
      return strings.drawerNowPlaying;
    case 'camera':
      for (final v in c.camera.config.views) {
        if (v.id == view.id) return v.name;
      }
      return strings.drawerCameraView;
    case 'app_launcher':
      return strings.compassAppLauncher;
    case 'intercom':
      return strings.drawerIntercom;
    case 'native_dashboard':
      final d = c.nativeDashboards.byPath(view.nativeDashboard);
      if (d == null) return strings.compassKindNativeDashboard;
      final sub = view.nativeView;
      if (sub == null || d.views.length < 2) return d.title;
      for (final v in d.views) {
        if (v.path == sub) return v.title;
      }
      return d.title;
    case 'plugin_view':
      return c.pluginViews.byId(view.id)?.title ??
          strings.compassKindPluginView;
  }
  return view.kind;
}

/// The route a Compass dashboard view stands for, compared with
/// [compassRouteOfUrl] to tell which place the page is on: the route in
/// Home Assistant for a dashboard view, the whole navigation path for a
/// Custom Page, since its query and fragment pick the page. Null for no
/// path.
String? compassRouteOfPath(String navPath) {
  if (navPath.isEmpty) return null;
  if (isCustomPagePath(navPath)) return navPath;
  return _plainRoute(viewRoute(navPath));
}

/// The same for a URL the page is on. A dashboard view goes by its path,
/// whatever origin serves it (the secure context proxy's, say). A page on
/// another server goes by its navigation path among the Custom [pages].
String? compassRouteOfUrl(String url, List<CustomPage> pages) {
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  final external = externalPageNavPath(url, pages);
  if (external != null) return external;
  final nav = navPathOfUri(uri);
  if (isCustomPagePath(nav)) return nav;
  final path = _plainRoute(uri.path);
  return path.isEmpty ? null : path;
}

String _plainRoute(String path) {
  var out = path;
  while (out.startsWith('/')) {
    out = out.substring(1);
  }
  while (out.endsWith('/')) {
    out = out.substring(0, out.length - 1);
  }
  try {
    return Uri.decodeComponent(out);
  } catch (_) {
    return out;
  }
}
