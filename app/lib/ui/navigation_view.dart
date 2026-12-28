import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app_container.dart';
import '../core/events.dart';
import 'compass/compass_controller.dart';

/// Which page or view the kiosk shows, and whether the plugin overlays of
/// the views layer may draw over it.
///
/// The view is the topmost surface in the kiosk's stack, the screensaver
/// left out (plugins hear it through screensaver.state) except Now
/// Playing, which reports itself while it is on screen with how it is
/// drawn. On the dashboard it reports whether a native dashboard or the
/// WebView page is on screen and names a native dashboard's confirmation,
/// more info dialog or popup when one is up. Each change is published as
/// [NavigationViewChanged].
class NavigationViewTracker {
  NavigationViewTracker(this.c, this.compass);

  final AppContainer c;
  final CompassController compass;

  final view = ValueNotifier<NavigationViewChanged>(
    const NavigationViewChanged(
      mode: 'compass',
      view: 'dashboard',
      type: 'webview',
    ),
  );

  /// The views layer stands down under the screensaver, Quick Controls and a
  /// Compass swipe in motion, whose snapshots already show it. Now Playing
  /// as the Compass view on screen is a view, not a screensaver.
  final viewsLayerHidden = ValueNotifier<bool>(false);

  late final Listenable _inputs = Listenable.merge([
    c.camera.activeViewId,
    c.pluginViews.activeViewId,
    c.pluginViews.compassViewId,
    c.musicLibrary.visible,
    c.musicLibrary.compassView,
    c.calendar.visible,
    c.calendar.compassView,
    c.todo.visible,
    c.todo.compassView,
    c.alarms.visible,
    c.alarms.compassView,
    c.voiceTimers.visible,
    c.voiceTimers.compassView,
    c.intercom.rosterVisible,
    c.intercom.compassView,
    c.launcher.visible,
    c.launcher.compassView,
    c.browser.overlayUrl,
    c.screensaver.activeView,
    c.screensaver.nowPlayingCovers,
    c.sendspin.fullscreenLayout,
    c.dlna.media,
    c.dlna.transportState,
    c.dlna.pending,
    compass.menuVisible,
    compass.current,
    compass.overlaysHidden,
    c.nativeDashboards.current,
    c.nativeDashboards.home,
    c.nativeDashboards.moreInfo,
    c.nativeDashboards.popup,
    c.nativeDashboards.confirmation,
  ]);
  StreamSubscription<AppEvent>? _sub;

  void start() {
    _inputs.addListener(_sync);
    _sub = c.bus.stream.listen((e) {
      if (e is ScreensaverStateChanged || e is FullscreenViewChanged) {
        _sync();
      }
    });
    _sync();
  }

  void dispose() {
    _inputs.removeListener(_sync);
    unawaited(_sub?.cancel());
    view.dispose();
    viewsLayerHidden.dispose();
  }

  bool get _nowPlayingUp =>
      c.screensaver.isActive && c.screensaver.nowPlayingShown;

  @visibleForTesting
  NavigationViewChanged resolve() {
    const mode = 'compass';
    NavigationViewChanged at(String view, [String? id]) =>
        NavigationViewChanged(mode: mode, view: view, id: id);
    // Top to bottom, as kiosk_screen.dart stacks them.
    final camera = c.camera.activeViewId.value;
    if (camera != null) return at('camera', camera);
    if (_nowPlayingUp) {
      return NavigationViewChanged(
        mode: mode,
        view: 'now_playing',
        nowPlaying: c.sendspin.fullscreenLayout.value,
      );
    }
    final pluginView = c.pluginViews.activeViewId.value;
    // Non-Compass overlays draw above the active Compass page, with Timers
    // at the top of the full-screen page group.
    if (c.voiceTimers.visible.value && !c.voiceTimers.compassView.value) {
      return at('timers');
    }
    if (pluginView != null && !c.pluginViews.showingCompassView) {
      return at('plugin_view', pluginView);
    }
    if (c.musicLibrary.visible.value && !c.musicLibrary.compassView.value) {
      return at('music_library');
    }
    if (c.todo.visible.value && !c.todo.compassView.value) return at('todo');
    if (c.calendar.visible.value && !c.calendar.compassView.value) {
      return at('calendar');
    }
    if (c.alarms.visible.value && !c.alarms.compassView.value) {
      return at('alarms');
    }
    if (c.intercom.rosterVisible.value && !c.intercom.compassView.value) {
      return at('intercom');
    }
    if (c.launcher.visible.value && !c.launcher.compassView.value) {
      return at('app_launcher');
    }
    if (c.voiceTimers.visible.value) return at('timers');
    if (pluginView != null) return at('plugin_view', pluginView);
    if (c.musicLibrary.visible.value) return at('music_library');
    if (c.todo.visible.value) return at('todo');
    if (c.calendar.visible.value) return at('calendar');
    if (c.alarms.visible.value) return at('alarms');
    if (c.intercom.rosterVisible.value) return at('intercom');
    if (c.launcher.visible.value) return at('app_launcher');
    if (compass.menuVisible.value) return at('menu');
    if (c.browser.overlayUrl.value != null) return at('overlay_page');
    // The question an action asks is over a native dashboard's more info
    // dialog, which is over any popup it opened from.
    final dashboards = c.nativeDashboards;
    return NavigationViewChanged(
      mode: mode,
      view: 'dashboard',
      type: dashboards.current.value != null || dashboards.home.value != null
          ? 'native'
          : 'webview',
      dialog: dashboards.confirmation.value != null
          ? 'confirmation'
          : dashboards.moreInfo.value != null
          ? 'more_info'
          : dashboards.popup.value != null
          ? 'popup'
          : null,
    );
  }

  @visibleForTesting
  bool layerHidden(NavigationViewChanged now) {
    if (compass.overlaysHidden.value) return true;
    if (now.view == 'menu') return true;
    if (c.dlna.coversScreen) return true;
    if (!c.screensaver.isActive) return false;
    return !(now.view == 'now_playing' &&
        compass.currentView.kind == 'now_playing');
  }

  void _sync() {
    final next = resolve();
    viewsLayerHidden.value = layerHidden(next);
    if (next == view.value) return;
    view.value = next;
    c.bus.publish(next);
  }
}
