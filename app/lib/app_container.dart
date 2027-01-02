import 'dart:async';
import 'dart:convert';
import 'ui/native_dashboard/dashboard_skins.dart';
import 'ui/native_dashboard/skins_worn.dart';
import 'ui/plugin_overlay.dart' show pluginSystemOverlayLook;
import 'ui/visualizer/visualizer_picture.dart';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';

import 'core/color_recents.dart';
import 'core/command_registry.dart';
import 'core/event_bus.dart';
import 'core/events.dart';
import 'core/headless.dart';
import 'core/locale_dates.dart';
import 'core/logging.dart';
import 'core/manager.dart';
import 'managers/plugins/plugin_camera.dart';
import 'managers/plugins/plugin_manager.dart';
import 'managers/plugins/plugin_host_api.dart';
import 'managers/plugins/plugin_microphone.dart';
import 'managers/plugins/plugin_views.dart';
import 'managers/shizuku/shizuku_manager.dart';
import 'managers/audio/audio_routing_manager.dart';
import 'managers/audio/adaptive_volume_manager.dart';
import 'managers/audio/noise_level_manager.dart';
import 'managers/browser/browser_manager.dart';
import 'managers/camera/camera_manager.dart';
import 'managers/device/device_details.dart';
import 'managers/device/device_manager.dart';
import 'managers/device/haptics.dart';
import 'managers/device/tap_sound.dart';
import 'managers/device_camera/device_camera_manager.dart';
import 'managers/btproxy/bt_proxy_manager.dart';
import 'managers/airplay/airplay_manager.dart';
import 'managers/dlna/dlna_manager.dart';
import 'managers/dlna/headless_dlna_player.dart';
import 'managers/files/files_manager.dart';
import 'managers/gestures/gesture_mappings.dart'
    show pluginActionNames, pluginViewNames;
import 'managers/gestures/gestures_manager.dart';
import 'managers/gestures/hardware_buttons.dart';
import 'managers/glance/glance_manager.dart';
import 'managers/home_assistant/custom_pages.dart'
    show isExternalCustomPagePath, viewPathUrl;
import 'managers/home_assistant/home_assistant_manager.dart';
import 'managers/home_assistant/plugin_ha_socket.dart';
import 'managers/sendspin/plugin_ma_socket.dart';
import 'managers/js_api/js_api_manager.dart';
import 'managers/js_api/page_ha_socket.dart';
import 'managers/js_api/page_state_manager.dart';
import 'managers/kiosk/drawer_items.dart';
import 'managers/kiosk/kiosk_manager.dart';
import 'managers/launcher/app_launcher_manager.dart';
import 'managers/launcher/home_launcher_manager.dart';
import 'managers/led/led_manager.dart';
import 'managers/flashlight/flashlight_manager.dart';
import 'managers/ground_control/face_light.dart';
import 'managers/motion/motion_entity_manager.dart';
import 'managers/motion/motion_manager.dart';
import 'managers/motion/onvif_events_manager.dart';
import 'managers/notifications/notification_manager.dart';
import 'managers/fleet/fleet_manager.dart';
import 'managers/fleet/fleet_sync_manager.dart';
import 'managers/intercom/intercom_manager.dart';
import 'managers/alarms/alarm_manager.dart';
import 'managers/alarms/alarm_model.dart';
import 'managers/calendar/calendar_manager.dart';
import 'managers/calendar/calendar_model.dart';
import 'managers/todo/todo_manager.dart';
import 'managers/todo/todo_model.dart';
import 'managers/camera/kiosk_cameras.dart';
import 'managers/native_dashboards/dashboard_media.dart';
import 'managers/native_dashboards/dashboard_alarms.dart';
import 'managers/native_dashboards/dashboard_calendar.dart';
import 'managers/native_dashboards/dashboard_todo.dart';
import 'managers/native_dashboards/dashboard_users.dart';
import 'managers/users/user_model.dart' show KioskRole, KioskUser, userColorHex;
import 'managers/native_dashboards/dashboard_timers.dart';
import 'managers/native_dashboards/native_dashboard_manager.dart';
import 'managers/music_library/music_library_manager.dart';
import 'managers/analytics/analytics_manager.dart';
import 'managers/analytics/usage_counters.dart';
import 'managers/broadcasts/event_broadcast_manager.dart';
import 'managers/location/location_manager.dart';
import 'managers/screensaver/celestial_location.dart';
import 'managers/person/person_sensor_manager.dart';
import 'managers/proximity/proximity_manager.dart';
import 'managers/proxy/proxy_manager.dart';
import 'managers/remote/remote_manager.dart';
import 'managers/screen/adaptive_light_manager.dart';
import 'managers/screen/screen_manager.dart';
import 'managers/screensaver/immich_manager.dart';
import 'managers/screensaver/screensaver_manager.dart';
import 'managers/browser/dashboard_page.dart';
import 'managers/sendspin/sendspin_manager.dart';
import 'managers/sendspin/visualizer_manager.dart';
import 'managers/service/service_manager.dart';
import 'managers/sound/sound_manager.dart';
import 'managers/settings/echo_defaults.dart';
import 'managers/settings/echo_image_settings.dart';
import 'managers/settings/rom_settings.dart';
import 'managers/settings/headless_settings.dart';
import 'managers/settings/provisioning.dart';
import 'managers/navigation/compass_layout.dart';
import 'managers/settings/settings_manager.dart';
import 'managers/update/android_update_policy_manager.dart';
import 'managers/update/system_update_manager.dart';
import 'managers/update/update_manager.dart';
import 'managers/voice/realtime/realtime_tools.dart';
import 'managers/voice/voice_manager.dart';
import 'managers/voice/voice_requests_manager.dart';
import 'managers/ground_control/ground_control_manager.dart';
import 'managers/ground_control/mine.dart';
import 'managers/ground_control/recognition_cards.dart';
import 'managers/users/user_manager.dart';
import 'managers/voice_timers/shared_timers_manager.dart';
import 'managers/companion/companion_manager.dart';
import 'managers/battery_saver/battery_saver_manager.dart';
import 'managers/voice_timers/voice_timer_manager.dart';
import 'managers/wake_word/wake_word_manager.dart';

/// Composition root. Construction does no work; [init] brings managers up in
/// dependency-safe order (settings first, remote last so everything it
/// administers already exists).
class AppContainer {
  AppContainer() {
    settings = SettingsManager(bus, commands, log);
    device = DeviceManager(bus, commands, log, settings);
    screen = ScreenManager(bus, commands, log, settings);
    batterySaver = BatterySaverManager(
      bus,
      commands,
      log,
      settings,
      readBattery: device.batteryStatus,
      readScreenOn: () => screen.isScreenOn,
    );
    service = ServiceManager(bus, commands, log, settings);
    proxy = ProxyManager(bus, commands, log, settings);
    browser = BrowserManager(bus, commands, log, settings);
    // Constructed before camera, which streams Home Assistant camera
    // entities through its WebRTC signaling (issue #124). Construction
    // order only; init order below is unchanged.
    homeAssistant = HomeAssistantManager(bus, commands, log, settings);
    camera = CameraManager(bus, commands, log, settings, homeAssistant);
    // After homeAssistant: it watches the light sensor entity through it.
    adaptiveLight = AdaptiveLightManager(
      bus,
      commands,
      log,
      settings,
      homeAssistant,
    );
    // Composition-root wiring, not a manager-to-manager reference: every
    // page load funnels through BrowserManager.loadUrl, and the proxy is
    // the one that knows whether the URL must move to the loopback origin.
    browser.urlMapper = proxy.mapUrl;
    kiosk = KioskManager(bus, commands, log, settings);
    launcher = AppLauncherManager(bus, commands, log, settings);
    homeLauncher = HomeLauncherManager(bus, commands, log, settings);
    gestures = GesturesManager(bus, commands, log, settings);
    screensaver = ScreensaverManager(
      bus,
      commands,
      log,
      settings,
      // The reading the Clock screensaver's Night mode decides by: the
      // Home Assistant entity adaptive brightness follows, else the
      // device sensor (issue #1636).
      lightReading: () => followsLightEntity(settings)
          ? adaptiveLight.roomLux
          : (device.hasLightSensor ? device.lightLux : null),
    );
    immich = ImmichManager(bus, commands, log, settings);
    // Before motion: its init runs the legacy motion-camera migration the
    // motion manager's gate reads.
    deviceCamera = DeviceCameraManager(bus, commands, log, settings);
    flashlight = FlashlightManager(bus, commands, log, settings);
    motion = MotionManager(bus, commands, log, settings);
    // Vision Match > Face light: Ground Control says when a face is too
    // dark to recognize, through the motion manager's vision socket.
    faceLight = FaceLight(bus, commands, log, settings, flashlight);
    motion.faceLight = faceLight;
    // It watches the motion sensor entity through homeAssistant.
    motionEntity = MotionEntityManager(
      bus,
      commands,
      log,
      settings,
      homeAssistant,
    );
    proximity = ProximityManager(bus, commands, log, settings);
    location = LocationManager(bus, commands, log, settings);
    celestial = CelestialLocator(
      bus,
      commands,
      log,
      settings,
      location,
      homeAssistant,
    );
    analytics = AnalyticsManager(bus, commands, log, settings);
    personSensor = PersonSensorManager(bus, commands, log, settings);
    // It watches its Home Assistant source through homeAssistant.
    onvifEvents = OnvifEventsManager(
      bus,
      commands,
      log,
      settings,
      homeAssistant,
    );
    // The Portal turns its own screen on for someone it sees, and only the
    // person sensor's log tail can tell that wake from the power button.
    screensaver.systemWakeSource = personSensor.wakeSource;
    // Before wakeWord: its init seeds the mic selector the engine reads at
    // start, and its SettingChanged subscription must run before wakeWord's
    // restart re-opens capture.
    audio = AudioRoutingManager(bus, commands, log, settings);
    wakeWord = WakeWordManager(bus, commands, log, settings);
    noiseLevel = NoiseLevelManager(bus, commands, log, settings: settings);
    adaptiveVolume = AdaptiveVolumeManager(bus, commands, log, settings);
    sendspin = SendspinManager(bus, commands, log, settings);
    visualizer = VisualizerManager(
      bus,
      commands,
      log,
      settings,
      nowPlaying: sendspin.nowPlaying,
      origin: () => sendspin.musicOrigin,
    );
    dlna = DlnaManager(bus, commands, log, settings);
    airplay = AirPlayManager(bus, commands, log, settings);
    btProxy = BtProxyManager(bus, commands, log, settings);
    // Composition-root wiring: the gesture actions tell Home Assistant
    // which kiosk ran them (issue #1259) by the device its ESPHome server
    // is adopted as.
    gestures.kioskDeviceId = () async =>
        homeAssistant.esphomeDeviceId(await btProxy.identityMac());
    // Composition-root wiring: the opaque full-screen overlays report their
    // visibility so the dashboard WebView stops compositing underneath
    // them. The settings route reports from the UI, where its transition
    // timing lives; these two have clean manager-side edges.
    camera.activeViewId.addListener(
      () => browser.setCovered(
        'camera view',
        covered: camera.activeViewId.value != null,
      ),
    );
    // Slid all the way in, the view hides the dashboard already: it can
    // stop compositing now.
    camera.viewCovers.addListener(() {
      if (camera.viewCovers.value) browser.coverPainted();
    });
    void syncDlnaCover() =>
        browser.setCovered('dlna', covered: dlna.coversScreen);
    dlna.media.addListener(syncDlnaCover);
    dlna.transportState.addListener(syncDlnaCover);
    dlna.pending.addListener(syncDlnaCover);
    files = FilesManager(bus, commands, log);
    sound = SoundManager(bus, commands, log, settings: settings);
    voiceTimers = VoiceTimerManager(bus, commands, log, settings: settings);
    voice = VoiceManager(
      bus,
      commands,
      log,
      settings,
      btProxy,
      wakeWord,
      haSocket: homeAssistant.createSocketClient(),
    )
      ..realtimeCameraToolbox = () => CameraToolbox(
        cameras: () async {
          final choices = <RealtimeCameraChoice>[];
          if (!Headless.active &&
              settings.get(cameraEnabled) &&
              await deviceCamera.cameraPresent()) {
            choices.add(
              const RealtimeCameraChoice(
                id: CameraToolbox.kioskCameraId,
                name: 'This kiosk',
                kiosk: true,
              ),
            );
          }
          for (final source in camera.config.cameras) {
            if (!source.hasSnapshot || source.missing) continue;
            choices.add(
              RealtimeCameraChoice(
                id: source.id,
                name: source.name,
                entityId: source.snapshotEntity ?? source.entityId,
              ),
            );
          }
          return choices;
        },
        capture: (choice) async {
          if (choice.kiosk) {
            return (
              bytes: await deviceCamera.onvifStill(),
              mimeType: 'image/jpeg',
            );
          }
          return camera.fetchSnapshot(choice.id);
        },
      );
    notifications = NotificationManager(bus, commands, log, settings);
    update = UpdateManager(
      bus,
      commands,
      log,
      useShizuku: () => settings.get(shizukuInstallUpdates),
      customSource: () => settings.get(updateSource) == 'custom'
          ? settings.get(updateSourceUrl).trim()
          : null,
      checkInterval: () =>
          updateCheckIntervalOf(settings.get(updateCheckInterval)),
      checkOnStart: () => settings.get(updateCheckOnStart),
    );
    systemUpdate = SystemUpdateManager(bus, commands, log);
    androidUpdates = AndroidUpdatePolicyManager(bus, commands, log, settings);
    // After homeAssistant: it reads states through it for the fallback.
    glance = GlanceManager(bus, commands, log, settings, homeAssistant)
      // A chip's tap action goes through the same runner as a gesture's.
      ..runAction = gestures.runGestureAction;
    shizuku = ShizukuManager(bus, commands, log);
    plugins = PluginManager(bus, commands, log)
      ..appVersion = (() => device.appVersion)
      ..systemOverlayLook = (() => pluginSystemOverlayLook(settings))
      ..updateFeed = PluginUpdateFeed(
        appCurrentVersion: () => update.currentVersion.isNotEmpty
            ? update.currentVersion
            : device.appVersion,
        appAvailableVersion: () => update.available.value?.version,
        appInProgress: () => update.progress.value != null || update.installing,
        systemSupported: () => systemUpdate.supported,
        systemTitle: () => systemUpdate.title,
        systemCurrentVersion: () {
          final current = systemUpdate.status.value?.current;
          return current != null && current.isNotEmpty
              ? current
              : device.romInfo?.version;
        },
        systemAvailableVersion: () {
          final s = systemUpdate.status.value;
          return s != null && s.available ? s.latest : null;
        },
        systemManualVersion: () => systemUpdate.manual.value?.version,
        systemInProgress: () => systemUpdate.status.value?.busy == true,
        systemRebootRequired: () =>
            systemUpdate.status.value?.rebootRequired == true,
      )
      ..voice = PluginVoiceFeed(
        view: voice.view,
        level: voice.level,
        settings: settings,
        companionState: () => voice.companionState,
        profile: voice.voiceProfile,
        profileChanges: voice.profileRevision,
        speak: voice.speakPlugin,
        cancelSpeech: voice.cancelPluginSpeech,
      )
      ..screensaverModes = PluginScreensaverModes(
        read: () => screensaver.modeState,
        hold: screensaver.setModeOverride,
        release: screensaver.clearModeOverride,
      )
      ..screensaverFeed = PluginScreensaverFeed(
        view: screensaver.activeView,
        night: screensaver.clockNight,
        nowPlaying: () => screensaver.nowPlayingShown,
        nowPlayingShared: () => screensaver.nowPlayingShared,
        settings: settings,
        setTint: screensaver.setPluginTint,
        clearTint: screensaver.clearPluginTint,
      )
      ..camera = PluginCamera(
        motion: motion,
        commands: commands,
        settings: settings,
        log: log,
      )
      ..microphone = PluginMicrophone(
        bus: bus,
        commands: commands,
        settings: settings,
        log: log,
      )
      ..runAction = gestures.runPluginSettingAction
      ..player = kioskMedia;
    pluginActionNames = plugins.actionNames;
    pluginViews = PluginViewsManager(plugins, commands.as('plugin_views'))
      ..registerCommands(isLockedDown: () => kiosk.lockdownActive)
      ..onWakeForOpen = (() async {
        await commands.execute('stopScreensaver', const {});
      })
      ..onRequestClose = (() {
        if (!(compassCloseToCenter?.call('plugin_view') ?? false)) {
          pluginViews.hideView();
        }
      })
      ..inCompass = _compassHoldsPluginView;
    pluginViewNames = (id) {
      final spec = pluginViews.byId(id);
      return spec == null ? null : (plugin: spec.pluginName, title: spec.title);
    };
    // A snapshot binding the camera mid-scan would take it from the scanner.
    deviceCamera.scannerActive = () => motion.scannerHeld;
    motion.onvifStill = deviceCamera.onvifStill;
    settings.pluginScreensavers = () => plugins.screensaverOptions;
    screensaver.pluginTouch = plugins.screensaverTouch;
    screensaver.pluginCloses = plugins.screensaverCloses;
    screensaver.pluginStep = plugins.stepScreensaver;
    screensaver.compassCenterIsNowPlaying = () =>
        compassCenter.value == 'now_playing';
    screensaver.dashboardPageInUse = () => browser.pageNeeded.value;
    homeAssistant.pageInUse = () => browser.pageNeeded.value;
    settings.pluginVoiceSkins = () => plugins.voiceSkinOptions;
    settings.pluginVisualizers = () => plugins.visualizerOptions;
    visualizer.plugins = plugins.visualizers;
    visualizer.picture = (style) => isPluginVisualizer(style)
        ? plugins.visualizerThumbnail(style)
        : visualizerPicturePng(style);
    settings.pluginDashboardSkins = () => dashboardSkins.names;
    // Native dashboard skins from the plugins that are on, read again when
    // a plugin is installed, updated, turned on or off.
    plugins.installed.addListener(_loadDashboardSkins);
    plugins.enabled.addListener(_loadDashboardSkins);
    remote = RemoteManager(bus, commands, log, settings);
    fleet = FleetManager(bus, commands, log, settings);
    fleetSync = FleetSyncManager(bus, commands, log, settings)
      ..plugins = plugins;
    plugins.fleetManaged = (id) =>
        fleetSync.following && fleetSync.syncedPlugins.containsKey(id);
    plugins.onActivity = (name) =>
        unawaited(UsageCounters.bump(settings, name));
    // A removed plugin's rows leave the drawer menu's list, so a reinstall
    // starts fresh like any new plugin action (issue #1194).
    plugins.onRemoved = (id) {
      final items = DrawerItems.decode(settings.get(uiDrawerItems));
      final pruned = items.withoutPlugin(id);
      if (pruned.encode() != items.encode()) {
        unawaited(settings.set(uiDrawerItems, pruned.encode()));
      }
    };
    // A Call button tapped on the kiosk this one called runs here, as a
    // gesture action.
    intercom = IntercomManager(bus, commands, log, settings)
      ..runAction = gestures.runGestureAction;
    sharedTimers = SharedTimersManager(
      bus,
      commands,
      log,
      settings,
      voiceTimers,
    );
    companion = CompanionManager(bus, commands, log, settings, voice)
      ..ducks = (() => sendspin.duckTargets);
    sendspin.companionDucks = () => companion.activeDucks;
    alarms =
        AlarmManager(
            bus,
            commands,
            log,
            settings,
            haSocket: homeAssistant.createSocketClient(),
          )
          ..screensaverModeOverride = (() => screensaver.modeOverride.value)
          ..screensaverTakesAlarms = plugins.screensaverAlarms;
    // A plugin screensaver showing an alarm that goes away hands the alarm
    // back to its own view.
    plugins.screensavers.addListener(
      () => unawaited(alarms.screensaversChanged()),
    );
    calendar = CalendarManager(
      bus,
      commands,
      log,
      settings,
      socket: homeAssistant.createSocketClient(),
    );
    todo = TodoManager(
      bus,
      commands,
      log,
      settings,
      socket: homeAssistant.createSocketClient(),
    );
    plugins.calendar = PluginCalendarFeed(
      calendars: calendar.calendars,
      hidden: calendar.hidden,
      filter: (c) =>
          users.calendarVisibleToActiveUser(c.entity, person: c.person),
    );
    plugins.todo = PluginTodoFeed(
      lists: todo.lists,
      read: todo.readLists,
      follow: (holder) => todo.watch(holder, entities: const {}),
      unfollow: todo.unwatch,
      filter: (l) =>
          users.todoListVisibleToActiveUser(l.entity, person: l.person),
    );
    nativeDashboards =
        NativeDashboardManager(
            bus,
            commands,
            log,
            baseUrl: () => homeAssistant.baseUrl,
            token: () => settings.get(haToken),
            language: () => settings.get(uiLanguage),
          )
          ..runKioskAction = gestures.runGestureAction
          ..allowsDashboard = ((path) => users.allowsNativeDashboardPath(
            path,
            effectiveStartUrl: effectiveRoleDashboardUrl,
          ))
          ..media = kioskMedia
          ..timers = _KioskDashboardTimers(this)
          ..alarms = _KioskDashboardAlarms(this)
          ..calendar = _KioskDashboardCalendar(this)
          ..todo = _KioskDashboardTodo(this)
          ..users = _KioskDashboardUsers(this)
          ..onFeedback = _nativeDashboardFeedback
          ..cameraStream = homeAssistant.cameraStreamUrl
          ..cameraSnapshot = homeAssistant.cameraSnapshotTarget
          ..cameras = kioskCameras
          ..showCamera = camera.showCamera
          ..onActivity = (name) =>
              unawaited(UsageCounters.bump(settings, name));
    // Native dashboards in Fleet Management: the leader pushes them, a
    // follower's changes go to the leader first.
    fleetSync.dashboards = nativeDashboards;
    nativeDashboards.fleetTransport = fleetSync.dashboardTransport;
    // How many views a dashboard keeps built follows the device's memory.
    unawaited(
      DeviceDetails.ram().then((ram) {
        nativeDashboards
          ..viewsToKeep = NativeDashboardManager.viewsToKeepFor(ram['total'])
          ..memoryGiB = switch (ram['total']) {
            final num n when n > 0 => n / (1024 * 1024 * 1024),
            _ => null,
          };
        log.info(
          'dashboards',
          'Keeping ${nativeDashboards.viewsToKeep} dashboard views built',
        );
      }),
    );
    musicLibrary = MusicLibraryManager(
      bus,
      commands,
      log,
      settings,
      ha: homeAssistant.createSocketClient(),
      nowPlaying: sendspin.nowPlaying,
      playerArtwork: sendspin.loadArtwork,
      ownMaPlayerId: () => sendspin.resolvedOwnMaPlayerId,
    );
    // The library is opaque and full screen too, as are the calendar,
    // alarms, timers, app launcher, intercom roster and Now Playing when it
    // does not share the screen.
    musicLibrary.visible.addListener(
      () => browser.setCovered(
        'music library',
        covered: musicLibrary.visible.value,
      ),
    );
    calendar.visible.addListener(
      () => browser.setCovered('calendar', covered: calendar.visible.value),
    );
    todo.visible.addListener(
      () => browser.setCovered('to-do', covered: todo.visible.value),
    );
    alarms.visible.addListener(
      () => browser.setCovered('alarms', covered: alarms.visible.value),
    );
    voiceTimers.visible.addListener(
      () => browser.setCovered('timers', covered: voiceTimers.visible.value),
    );
    launcher.visible.addListener(
      () => browser.setCovered('app launcher', covered: launcher.visible.value),
    );
    intercom.rosterVisible.addListener(
      () =>
          browser.setCovered('intercom', covered: intercom.rosterVisible.value),
    );
    // A native dashboard opened over the page hides it too. With the page
    // left drawing under it, Flutter composites through an image view on
    // older Android, and a dashboard that animates, such as a spinning
    // icon or a texture card, then costs a bitmap and a garbage collection
    // every few frames: 140% of a core on the Echo Show 5.
    nativeDashboards.current.addListener(
      () => browser.setCovered(
        'native dashboard',
        covered: nativeDashboards.current.value != null,
      ),
    );
    pluginViews.activeViewId.addListener(
      () => browser.setCovered(
        'plugin view',
        covered: pluginViews.activeViewId.value != null,
      ),
    );
    screensaver.nowPlayingCovers.addListener(
      () => browser.setCovered(
        'now playing',
        covered: screensaver.nowPlayingCovers.value,
      ),
    );
    intercom.videoOnScreen.addListener(
      () => browser.setCovered(
        'intercom video',
        covered: intercom.videoOnScreen.value,
      ),
    );
    voiceRequests = VoiceRequestsManager(
      bus,
      commands,
      log,
      settings,
      socket: homeAssistant.createSocketClient(),
    );
    groundControl = GroundControlManager(bus, commands, log, settings)
      ..checkHomeAssistant = homeAssistant.checkConnection;
    fleetSync.groundControlDescribe = groundControl.describe;
    recognitionCards = RecognitionCards(bus, commands, log, settings);
    users = UserManager(
      bus,
      commands,
      log,
      settings,
      groundControlPeople: () => groundControl.people,
      haSocket: homeAssistant.createSocketClient(),
    );
    browser.startUrlOverride = () => effectiveStartUrl;
    browser.onLoadStartWithoutDashboard = () async {
      if (browser.pageNeeded.value) return false;
      if (users.activeUser.value.dashboard.trim().isNotEmpty) return false;
      if (_compassDefaultDashboardUrl() != null) return false;
      return (await compassCloseOverlays?.call()) == true;
    };
    browser.haTokenOverride = () => effectiveHaWebToken;
    homeAssistant.startUrlOverride = () => effectiveStartUrl;
    musicLibrary.maTokenForPicker = users.resolveMaTokenForPicker;
    musicLibrary.activeMaToken = () => effectiveMaToken;
    musicLibrary.hiddenOverride = () => users.effectiveLibraryHidden;
    musicLibrary.resolveSpeakerMusic = (speaking) async {
      final u = speaking == null
          ? (users.activeUser.value.isGuest ? null : users.activeUser.value)
          : users.userForSpeaker(speaking);
      if (u == null || u.isGuest) {
        return (playlistPick: null, maSource: null);
      }
      final playlistPick = users.personalPlaylistPickOf(u);
      final maTok = users.maTokenOf(u.id)?.trim() ?? '';
      final maSource = maTok.isEmpty
          ? null
          : musicLibrary.maSourceForToken(maTok);
      return (playlistPick: playlistPick, maSource: maSource);
    };
    voice.realtimeHaToken = users.effectiveHaVoiceToken;
    voice.realtimeFallbackSpeaker = () {
      final u = users.activeUser.value;
      return u.isGuest ? '' : u.name;
    };
    voice.resolveVoiceMatchGate = users.resolveVoiceMatchGate;
    voice.speakerProfile = (id, name) {
      final things = thingsOf(id, groundControl.people);
      final user = users.userForSpeaker(
        Speaking(id: id, name: name, by: null, things: things),
      );
      final person = user?.personEntity ?? '';
      return (
        color: user == null ? null : userColorHex(user.color),
        person: person.isEmpty ? things['person'] ?? '' : person,
      );
    };
    groundControl.resolveVoiceMatchGate = users.resolveVoiceMatchGate;
    kiosk.users = users;
    launcher.resolveRoleAccess = () {
      if (!users.rolePermissionsEnforced) {
        return (restricted: false, appsAllowed: true, allowedPackages: null);
      }
      final perms = users.activeRole.permissions;
      if (perms.admin) {
        return (restricted: false, appsAllowed: true, allowedPackages: null);
      }
      return (
        restricted: true,
        appsAllowed: perms.apps,
        allowedPackages: perms.allowedApps?.toSet(),
      );
    };
    screensaver.allowedFaceInView = users.anyAllowedUserInView;
    motion.handsHeldOverride = () => users.rolePermissionsEnforced
        ? !(users.activeRole.permissions.gestures ||
              (users.multiUserConfigured && groundControl.faceRecognition))
        : false;
    gestures.touchAndClapsAllowed = () => users.rolePermissionsEnforced
        ? users.activeRole.permissions.gestures
        : true;
    gestures.fingerCameraArmed = () => users.rolePermissionsEnforced
        ? (users.activeRole.permissions.gestures ||
              (users.multiUserConfigured && groundControl.faceRecognition))
        : true;
    gestures.fingersAllowedForFaces = (inView) => users.allowsFingerGestures(
      facesInView: inView,
      faceRecognitionActive: groundControl.faceRecognition,
    );
    gestures.faceUnlocksScreensaverGesture = users.anyFaceInViewAllowsGestures;
    gestures.roleAllowsAction = (a) => switch ('${a['type']}') {
      'native_dashboard' => users.allowsNativeDashboardPath(
        '${a['path'] ?? ''}',
        effectiveStartUrl: effectiveRoleDashboardUrl,
      ),
      'navigate' => users.allowsHaViewPath(
        '${a['path'] ?? ''}',
        effectiveStartUrl: effectiveRoleDashboardUrl,
        effectiveHomeViewPath: homeAssistant.viewPathOfUrl(
          effectiveRoleDashboardUrl,
        ),
      ),
      'music_library' => users.canOpenMusicLibrary,
      'music_assistant' => users.canOpenMusicAssistantWeb,
      'plugin_view' =>
        !users.rolePermissionsEnforced ||
            users.activeRole.permissions.allowsPluginView('${a['id'] ?? ''}'),
      _ => true,
    };
    glance.evaluateTap = (inView, atKiosk) => users.evaluateGlanceTap(
      facesInView: inView,
      atKiosk: atKiosk,
      faceRecognitionActive: groundControl.faceRecognition,
    );
    Speaking? resolvedSpeaking() => users.effectiveSpeaking(
      groundControl.speaking,
      voiceMatchActive: groundControl.voiceMatchOn,
    );
    voiceRequests.speaking = resolvedSpeaking;
    groundControl.effectiveSpeaking = resolvedSpeaking;
    // Personal calendars, to-do lists, playlists and Home Assistant person
    // links come from Users & Roles when configured there, falling back to
    // Ground Control's legacy person properties.
    calendar.personThings = (id) => {
      ...thingsOf(id, groundControl.people),
      ...users.thingsForGroundControlId(id),
    };
    calendar.activeUserCalendar = () {
      final u = users.activeUser.value;
      if (u.isGuest || u.calendars.isEmpty) return null;
      return (calendar: u.calendars.first, name: u.name);
    };
    calendar.resolvePerson = users.resolvedPersonForCalendar;
    calendar.visibleToActiveUser = (c) =>
        users.calendarVisibleToActiveUser(c.entity, person: c.person);
    todo.personThings = (id) => {
      ...thingsOf(id, groundControl.people),
      ...users.thingsForGroundControlId(id),
    };
    todo.resolvePerson = users.resolvedPersonForTodo;
    todo.activeUserTodoList = () {
      final u = users.activeUser.value;
      final entity = u.todoList.trim();
      return u.isGuest || entity.isEmpty ? null : entity;
    };
    todo.visibleToActiveUser = (l) =>
        users.todoListVisibleToActiveUser(l.entity, person: l.person);
    todo.allowEditOverride = () => users.effectiveTodoAllowEdit;
    todo.allowDeleteOverride = () => users.effectiveTodoAllowDelete;
    groundControl.personEntityOf = (id) =>
        users.thingsForGroundControlId(id)['person'];
    groundControl.mineOverride = (thing, speaker) {
      final matched = users.userForSpeaker(speaker);
      return matched == null ? null : users.personalThingOf(matched, thing);
    };
    groundControl.mineFallback = (thing, speaker) {
      final matched = users.userForSpeaker(speaker);
      if (matched != null) {
        final configured = users.personalThingOf(matched, thing);
        if (configured != null) return configured;
      }
      return thing == 'todo_list'
          ? todo.listFor(speaker, everywhere: true)?.entity
          : null;
    };
    groundControl.mineOthers = (thing) =>
        users.anyUserHasThing(thing) ||
        (thing == 'todo_list' &&
            todo.lists.value.any((l) => l.on && l.person.isNotEmpty));
    groundControl.mineMultiUserOthers = users.anyUserHasThing;
    // It follows what the managers above are doing, through the bus and
    // the media players' own states.
    leds = LedManager(
      bus,
      commands,
      log,
      settings,
      sendspin.localPlaying,
      dlna.transportState,
    );
    broadcasts = EventBroadcastManager(bus, commands, log);
    // Composition-root wiring: it reads the state other managers own and
    // reports it to pages (kioskSatellite.getTheme / getKioskState).
    pageState = PageStateManager(
      bus,
      commands,
      log,
      settings,
      dashboardDark: homeAssistant.dashboardDark,
      kioskLocked: () => kiosk.locked,
      lockdownActive: () => kiosk.lockdownActive,
      screensaverActive: () => screensaver.isActive,
      screensaverView: screensaver.activeView,
      cameraView: camera.activeViewId,
      mediaSummary: () => sendspin.mediaSummary,
    )..haKioskModeOverride = () => users.effectiveHaKioskMode;
  }

  final bus = EventBus();
  final log = Logger();
  // The device's own UI executes through this handle; every manager
  // re-scopes it under its own name.
  late final commands = CommandRegistry(log).as('ui');

  /// The kind of the view Compass rests on (compass_layout.dart), while
  /// that view is the one on screen. Empty in Classic and on every other
  /// view. Closing that view lands on the center, which is the view
  /// itself, so it leaves its close button out (CompassCenterHides).
  final compassCenter = ValueNotifier<String>('');

  /// Set by Compass while it runs: a view's close button on a side of the
  /// layout hands its close to it (compassClose in compass_center.dart).
  bool Function(String kind)? compassCloseToCenter;

  /// Set by Compass while it runs: Close overlays from Home Assistant
  /// goes through it (CompassController.closeOverlays).
  Future<bool> Function()? compassCloseOverlays;

  /// Marks that the current touch went down inside a native plugin platform view.
  VoidCallback? onNativePluginViewPointerDown;

  late final SettingsManager settings;
  late final DeviceManager device;
  late final AdaptiveLightManager adaptiveLight;
  late final ScreenManager screen;
  late final BatterySaverManager batterySaver;
  late final ServiceManager service;
  late final ProxyManager proxy;
  late final BrowserManager browser;
  late final CameraManager camera;

  /// The cameras of Settings > Cameras as native players reach them: the
  /// camera view and a native dashboard's camera card.
  late final KioskCameras kioskCameras = _KioskCameras(this);
  late final KioskManager kiosk;
  late final AppLauncherManager launcher;
  late final HomeLauncherManager homeLauncher;
  late final GesturesManager gestures;
  late final ScreensaverManager screensaver;
  late final ImmichManager immich;
  late final DeviceCameraManager deviceCamera;
  late final FlashlightManager flashlight;
  late final FaceLight faceLight;
  late final MotionManager motion;
  late final MotionEntityManager motionEntity;
  late final ProximityManager proximity;
  late final LocationManager location;
  late final CelestialLocator celestial;
  late final AnalyticsManager analytics;
  late final PersonSensorManager personSensor;
  late final OnvifEventsManager onvifEvents;
  late final HomeAssistantManager homeAssistant;
  late final AudioRoutingManager audio;
  late final EventBroadcastManager broadcasts;
  late final WakeWordManager wakeWord;
  late final NoiseLevelManager noiseLevel;
  late final AdaptiveVolumeManager adaptiveVolume;
  late final SendspinManager sendspin;
  late final VisualizerManager visualizer;
  late final DlnaManager dlna;
  late final AirPlayManager airplay;
  late final BtProxyManager btProxy;
  late final FilesManager files;
  late final GlanceManager glance;
  late final SoundManager sound;
  late final VoiceTimerManager voiceTimers;
  late final VoiceManager voice;
  late final NotificationManager notifications;
  late final UpdateManager update;
  late final SystemUpdateManager systemUpdate;
  late final AndroidUpdatePolicyManager androidUpdates;
  late final ShizukuManager shizuku;
  late final PluginManager plugins;
  late final PluginViewsManager pluginViews;
  late final RemoteManager remote;
  late final FleetManager fleet;
  late final FleetSyncManager fleetSync;
  late final IntercomManager intercom;
  late final SharedTimersManager sharedTimers;
  late final CompanionManager companion;
  late final AlarmManager alarms;
  late final CalendarManager calendar;
  late final TodoManager todo;
  late final NativeDashboardManager nativeDashboards;

  String _resolveDashboardUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('ks:') ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (isExternalCustomPagePath(trimmed)) {
      return viewPathUrl('', trimmed);
    }
    final base = homeAssistant.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return base.isNotEmpty ? viewPathUrl(base, trimmed) : '';
  }

  /// The primary dashboard URL configured in the Compass layout (center
  /// first, then up, right, down and left), or null when the layout holds
  /// no dashboard view at all.
  String? _compassDefaultDashboardUrl() {
    final layout = CompassLayout.decode(settings.get(navCompassLayout));
    for (final slot in layout.slots) {
      final view = layout.viewAt(slot);
      if (view == null) continue;
      if (view.isNative) {
        return 'ks://dashboard/${view.path}';
      }
      if (view.isDashboard) {
        if (view.path.isEmpty) return settings.get(startUrl);
        final resolved = _resolveDashboardUrl(view.path);
        return resolved.isNotEmpty ? resolved : settings.get(startUrl);
      }
    }
    return null;
  }

  /// The start dashboard URL for the active user session: their personal
  /// Home Assistant view or Native Dashboard when configured, else the
  /// primary dashboard in the Compass layout, else `browser.start_url`.
  String get effectiveStartUrl {
    final personal = users.activeUser.value.dashboard.trim();
    if (personal.isNotEmpty) {
      final resolved = _resolveDashboardUrl(personal);
      if (resolved.isNotEmpty) return resolved;
    }
    final compassUrl = _compassDefaultDashboardUrl();
    if (compassUrl != null && compassUrl.isNotEmpty) {
      return compassUrl;
    }
    return settings.get(startUrl);
  }

  /// The home dashboard URL allowed for a role with Access other
  /// dashboards turned off: the active user's personal dashboard when set,
  /// else the primary dashboard in the Compass layout, or empty when the
  /// layout holds no dashboard at all.
  String get effectiveRoleDashboardUrl {
    final personal = users.activeUser.value.dashboard.trim();
    if (personal.isNotEmpty) return _resolveDashboardUrl(personal);
    return _compassDefaultDashboardUrl() ?? '';
  }

  /// The Home Assistant access token for the dashboard WebView: the active
  /// user's personal token when saved, else the main Home Assistant token.
  String get effectiveHaWebToken {
    final personal = users.haTokenOf(users.activeUser.value.id)?.trim() ?? '';
    return personal.isNotEmpty ? personal : settings.get(haToken);
  }

  /// The Music Assistant access token for the active user session: their
  /// personal token when saved, else the shared Music Assistant server token.
  String get effectiveMaToken {
    final personal = users.maTokenOf(users.activeUser.value.id)?.trim() ?? '';
    return personal.isNotEmpty ? personal : settings.get(sendspinMaToken);
  }

  /// The player Now Playing shows, as native dashboards and plugins read
  /// and steer it.
  late final DashboardMedia kioskMedia = _KioskDashboardMedia(this);

  /// Edit mode on the kiosk's screen dismisses the screensaver and keeps
  /// it away until editing ends, which starts its countdown again.
  void _holdScreensaverWhileEditing() {
    var editing = false;
    nativeDashboards.editor.addListener(() {
      final now = nativeDashboards.editor.value != null;
      if (now == editing) return;
      editing = now;
      unawaited(
        commands.execute('holdScreensaver', {
          'holder': 'native-dashboard-editor',
          'held': now,
        }),
      );
      if (now) unawaited(commands.execute('stopScreensaver', const {}));
    });
  }

  /// The background Settings > Native Dashboards > Theme picks over the
  /// theme's own: a color, an image, or null for the theme's.
  /// What native dashboards' visibility conditions read from the kiosk:
  /// who Face Recognition sees at it, what it is doing,
  /// and its fleet id, with the people and kiosks the editor offers.
  void _followDashboardConditions() {
    final d = nativeDashboards;
    d.kioskId = settings.get(fleetId);
    bus.on<SettingChanged>().listen((e) {
      if (e.key == fleetId.key) d.kioskId = settings.get(fleetId);
    });
    // At the kiosk from arrival until a minute out of view, as the
    // calendar's focus reads it.
    bus.on<FaceArrived>().listen(
      (e) => d.peopleAtKiosk.value = {...d.peopleAtKiosk.value, e.id},
    );
    bus.on<FaceLeft>().listen(
      (e) => d.peopleAtKiosk.value = {...d.peopleAtKiosk.value}..remove(e.id),
    );
    void states() {
      final next = {
        ...voiceTimers.dashboardStates,
        if (alarms.status.value.phase == AlarmPhase.ringing) 'alarm_ringing',
      };
      if (!setEquals(next, d.kioskStates.value)) d.kioskStates.value = next;
    }

    voiceTimers.timers.addListener(states);
    voiceTimers.alerts.addListener(states);
    alarms.status.addListener(states);
    states();
    d.people = () => [
      for (final p in groundControl.people)
        if (p['id'] case final String id) (id: id, name: '${p['name'] ?? id}'),
    ];
    d.userList = () => [
      for (final u in users.users.value) (id: u.id, name: u.name),
      (id: KioskUser.guest.id, name: KioskUser.guest.name),
    ];
    d.roleList = () => [
      for (final r in users.roles.value) (id: r.id, name: r.name),
    ];
    // This kiosk first, named when the fleet knows it.
    d.kiosks = () {
      final known = [for (final k in fleet.devices) (id: k.id, name: k.name)];
      return [
        if (d.kioskId.isNotEmpty && !known.any((k) => k.id == d.kioskId))
          (id: d.kioskId, name: ''),
        ...known,
      ];
    };
    d.kioskHosts = () => [
      for (final k in fleet.devices)
        (id: k.id, name: k.name, addresses: k.allAddresses, port: k.port),
    ];
  }

  /// The plugins' skins as last read, so a list that did not change for
  /// them reads nothing again.
  String _skinPlugins = '';
  Future<void>? _skinsLoading;

  /// Whether the Compass layout of the active user holds the plugin view
  /// [id], center or side. Read from the settings as CompassController
  /// resolves them, since a plugin can ask before the kiosk screen is up.
  bool _compassHoldsPluginView(String id) {
    final hasPersonal = users.activeUser.value.dashboard.trim().isNotEmpty;
    final stored = CompassLayout.decode(settings.get(navCompassLayout))
        .withPersonalDashboard(
          nativePath: nativeDashboardPath(
            hasPersonal ? effectiveStartUrl : settings.get(startUrl),
          ),
          hasPersonalObjectOverride: hasPersonal,
        );
    var layout = settings.get(remoteEnabled) ? stored : stored.withMenu();
    if (!users.canAdminister) {
      final role = users.activeRole.permissions;
      layout = layout.whereSidesAllowed(
        (view) => !view.isPluginView || role.allowsPluginView(view.id),
      );
    }
    return layout.holds(CompassView('plugin_view', id: id));
  }

  void _loadDashboardSkins() {
    final found = plugins.dashboardSkinPlugins;
    final key = [for (final p in found) '${p['id']}@${p['sha256']}'].join(',');
    if (key == _skinPlugins) return;
    _skinPlugins = key;
    final previous = _skinsLoading ?? Future<void>.value();
    _skinsLoading = previous.then(
      (_) => loadPluginSkins(
        found,
        plugins.dashboardAsset,
        warn: (message) => log.warn('dashboards', message),
      ),
    );
  }

  /// Whether a native dashboard is visible on screen: the Native Dashboard
  /// screensaver when Now Playing does not fill the screen or an opened or
  /// start dashboard with no covering screensaver over it.
  bool _dashboardBackgroundSeen() =>
      (nativeDashboards.screensaver.value != null &&
          !screensaver.nowPlayingCovers.value) ||
      ((nativeDashboards.current.value != null ||
              nativeDashboards.home.value != null) &&
          !screensaverHidesDashboard(screensaver.activeView.value));

  /// Fetches an Image URL background again every Refresh image minutes while
  /// a native dashboard is visible on screen and once behind a covering
  /// screensaver so the next picture is ready on wake.
  /// Nothing with 0, another kind of background or no address.
  void _armDashboardBackgroundRefresh() {
    final minutes = settings.get(nativeDashboardsBackgroundRefresh).round();
    final on =
        settings.get(nativeDashboardsBackground) == 'image_url' &&
        settings.get(nativeDashboardsBackgroundUrl).trim().isNotEmpty;
    nativeDashboards.refreshBackgroundEvery(
      on ? minutes : 0,
      seen: _dashboardBackgroundSeen,
    );
  }

  /// Keeps [nativeDashboards]'s background and its refresh timer in step with
  /// Settings and with what covers the dashboard.
  @visibleForTesting
  void watchDashboardBackground() {
    _followDashboardBackground();
    _armDashboardBackgroundRefresh();
    // Once a covering screensaver or Now Playing clears, restart the refresh
    // interval from wake if a picture was preloaded behind it.
    screensaver.activeView.addListener(nativeDashboards.backgroundShown);
    screensaver.nowPlayingCovers.addListener(nativeDashboards.backgroundShown);
    bus.on<ScreensaverStateChanged>().listen((e) {
      if (!e.active) nativeDashboards.backgroundShown();
    });
    bus.on<SettingChanged>().listen((e) {
      if (!e.key.startsWith('dashboards.background')) return;
      _followDashboardBackground();
      // Writing the address fetches it again, the same address included,
      // as the clock screensaver's URL background: how Home Assistant
      // asks for a new picture.
      if (e.key == nativeDashboardsBackgroundUrl.key) {
        nativeDashboards.backgroundFetch.value++;
      }
      _armDashboardBackgroundRefresh();
    });
  }

  void _followDashboardBackground() {
    final image = settings.get(nativeDashboardsBackgroundImage).trim();
    final url = settings.get(nativeDashboardsBackgroundUrl).trim();
    nativeDashboards.background.value = switch (settings.get(
      nativeDashboardsBackground,
    )) {
      'color' => (
        kind: 'color',
        value: settings.get(nativeDashboardsBackgroundColor),
      ),
      'gradient' => (
        kind: 'gradient',
        value: settings.get(nativeDashboardsBackgroundGradient),
      ),
      'image' when image.isNotEmpty => (kind: 'image', value: image),
      'image_url' when url.isNotEmpty => (kind: 'image', value: url),
      _ => null,
    };
  }

  /// The image types a background upload may be, the ones every Android
  /// the app runs on decodes.
  static const _backgroundImageTypes = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
  };

  /// An image uploaded from the remote admin, kept where the device's own
  /// gallery pick goes (app documents, dashboard_bg) in place of the one
  /// before, and made the background. At most 25 MB.
  Future<CommandResult> _receiveDashboardBackground(
    Map<String, Object?> p,
  ) async {
    final body = p['stream'];
    if (body is! Stream<List<int>>) return const CommandResult.fail('no body');
    final name = '${p['name'] ?? ''}'.split('/').last.replaceAll('\\', '_');
    final dot = name.lastIndexOf('.');
    final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
    if (name.isEmpty || !_backgroundImageTypes.contains(ext)) {
      await body.drain<void>();
      return const CommandResult.fail('not an image');
    }
    const limit = 25 * 1024 * 1024;
    final length = (p['length'] as num?)?.toInt() ?? -1;
    if (length > limit) {
      await body.drain<void>();
      return const CommandResult.fail('too large');
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/dashboard_bg');
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final file = File('${dir.path}/$name');
    final sink = file.openWrite();
    var written = 0;
    try {
      await for (final chunk in body) {
        written += chunk.length;
        if (written > limit) throw const FileSystemException('too large');
        sink.add(chunk);
      }
      await sink.close();
    } catch (e) {
      await sink.close();
      if (await dir.exists()) await dir.delete(recursive: true);
      return CommandResult.fail(e is FileSystemException ? 'too large' : '$e');
    }
    await settings.setFromJson(nativeDashboardsBackgroundImage.key, file.path);
    await settings.setFromJson(nativeDashboardsBackground.key, 'image');
    return CommandResult.ok({'name': name});
  }

  /// A touch on a native dashboard, as Settings > Native Dashboards asks:
  /// a buzz at the chosen strength and the theme's sound at the chosen
  /// share of the media volume. A drag's steps buzz one level softer and
  /// play quieter. The only sound a theme names today is the tock.
  void _nativeDashboardFeedback(TouchFeedback kind, String sound) {
    final tick = kind == TouchFeedback.tick;
    if (settings.get(nativeDashboardsHaptics)) {
      final strength = settings.get(nativeDashboardsHapticsStrength);
      tick ? Haptics.tick(strength: strength) : Haptics.tap(strength: strength);
    }
    if (settings.get(nativeDashboardsTapSound)) {
      final volume = settings.get(nativeDashboardsTapSoundVolume) / 100;
      TapSound.tock(volume: tick ? volume * .4 : volume.toDouble());
    }
  }

  late final MusicLibraryManager musicLibrary;
  late final VoiceRequestsManager voiceRequests;
  late final GroundControlManager groundControl;
  late final RecognitionCards recognitionCards;
  late final UserManager users;
  late final LedManager leds;
  late final PageStateManager pageState;

  /// Built after [device.init] so it can carry the app version.
  late final JsApiManager jsApi;

  List<Manager> get _ordered => [
    settings,
    device,
    // Before the managers whose events it mirrors start publishing them.
    broadcasts,
    // After device, whose sensor it reads, and before screen, which starts
    // adaptive brightness from its reading.
    adaptiveLight,
    screen,
    batterySaver,
    service,
    proxy,
    browser,
    camera,
    jsApi,
    users,
    kiosk,
    // After kiosk: it listens for the AppLaunched its launchApp emits,
    // and its bringToFront/screenOn calls resolve at execute time.
    launcher,
    // Same placement logic: its role relays arrive as bus events KioskManager
    // forwards, and its acquire path invokes the kiosk_lock channel.
    homeLauncher,
    screensaver,
    immich,
    deviceCamera,
    // Before btProxy, whose first catalog lists the Flashlight switch only
    // where there is one, and before the remote admin reads its hidden rows.
    flashlight,
    // After flashlight: it hides its Light choice where there is no flash.
    faceLight,
    motion,
    // After screensaver, which takes its motion.
    motionEntity,
    proximity,
    location,
    celestial,
    // After device (its info feeds every report) and settings; its first
    // report waits minutes anyway.
    analytics,
    personSensor,
    // After personSensor: its init asks for the current presence.
    onvifEvents,
    homeAssistant,
    audio,
    // After kiosk (it relays GestureDetected) and after audio: gestures may
    // open the shared microphone for clap detection at init, and the capture
    // selector and tuning must be seeded first. Commands resolve at execute
    // time, so running late costs nothing.
    gestures,
    wakeWord,
    // After wakeWord: it seeds from the engine's state. Before btProxy,
    // whose first refresh reads the level.
    noiseLevel,
    // After noiseLevel, whose windows it counts.
    adaptiveVolume,
    sendspin,
    // After sendspin, whose track it draws. After wakeWord, whose mute it
    // follows.
    visualizer,
    dlna,
    // After sendspin: the surfaces it drives follow an AirPlay session.
    airplay,
    // Before btProxy, whose first catalog lists the LED Control Idle
    // entities only once ledStatus says there are lights, and before the
    // remote admin's first request reads its hidden settings. It follows
    // the other managers through the bus, so starting before them costs
    // nothing.
    leds,
    // Before btProxy too: its first catalog lists the Firmware entity only
    // once getSystemUpdateStatus says the image updates itself.
    systemUpdate,
    // Before remote, whose first request reads the rows it hides on a
    // device that is not the device owner.
    androidUpdates,
    btProxy,
    files,
    glance,
    sound,
    voiceTimers,
    // After the ESPHome server (its voice link), the wake word engine it
    // configures, and the sound and timer managers it plays and shows
    // through.
    voice,
    notifications,
    update,
    shizuku,
    plugins,
    remote,
    // After remote: it announces the admin server the remote manager runs.
    fleet,
    // After fleet: it reads this kiosk's id and the others from it.
    fleetSync,
    // After fleet too: the roster is the switcher's list. After sound: it
    // chimes through it.
    intercom,
    // After fleet, whose list names the kiosks to share with, and after
    // voice, whose timers it shares.
    sharedTimers,
    // After fleet, whose list says where the other kiosks are, and after
    // voice, whose overlay it streams or feeds.
    companion,
    // Its first check can ring at once, and a ring reaches for the
    // screen, the screensaver, the kiosk and the wake word's stop word.
    alarms,
    // Nothing reaches Home Assistant until a screen watches some days.
    calendar,
    // Nor until a screen watches a list.
    todo,
    nativeDashboards,
    // Nothing connects until the library opens. Its plays go through the
    // Sendspin manager's commands.
    musicLibrary,
    // After intercom and alarms: it runs their commands.
    voiceRequests,
    groundControl,
    recognitionCards,
    // Last: it reads the state every manager above keeps.
    pageState,
  ];

  Future<void> init() async {
    await settings.init();
    // Load any imported Home Assistant mTLS client certificate immediately
    // after settings are initialized, before managers open HA sockets.
    await settings.clientTls.load();
    // Dates and numbers follow the app's language, not Android's. First on
    // the bus, so a language change lands before any listener formats.
    applyAppDateLanguage(settings.get(uiLanguage));
    bus.on<SettingChanged>().listen((e) {
      if (e.key == uiLanguage.key) {
        applyAppDateLanguage(settings.get(uiLanguage));
      }
    });
    // The dashboard page exists only while something uses it.
    followDashboardPage(
      settings,
      bus,
      browser.pageNeeded,
      startUrlOverride: () => users.activeUser.value.dashboard.trim().isEmpty
          ? ''
          : effectiveStartUrl,
    );
    // Compass opens a native start dashboard as one of its native dashboard
    // views rather than taking the dashboard page's place directly.
    nativeDashboards.homeInPlace = () => false;
    nativeDashboards.pageInUse = () => browser.pageNeeded.value;
    browser.pageNeeded.addListener(nativeDashboards.placeHome);
    browser.pageNeeded.addListener(nativeDashboards.statusMoved);
    nativeDashboards.setHomeLink(effectiveStartUrl);
    bus.on<ActiveUserChanged>().listen((_) {
      nativeDashboards.setHomeLink(effectiveStartUrl);
    });
    bus.on<UsersDirectoryChanged>().listen((_) {
      nativeDashboards.setHomeLink(effectiveStartUrl);
    });
    // A dashboard that goes back to a view when idle stays where it is in
    // Hold mode, and under a Now Playing whose After dismissing is Last
    // view.
    nativeDashboards.viewHeld = () => settings.get(haHoldMode);
    nativeDashboards.keepsViewUnderNowPlaying = () =>
        settings.get(sendspinFullscreenReturn) == 'last';
    bus.on<SettingChanged>().listen((e) {
      if (e.key == haHoldMode.key) nativeDashboards.idleReturnMoved();
    });
    // A start dashboard that is gone gives way to Home Assistant's default
    // dashboard, the page a native start URL keeps under it.
    nativeDashboards.onHomeGone = () async {
      final page = browser.pageStartUrl;
      if (page.isNotEmpty) {
        await settings.set(startUrl, page, source: 'native_dashboards');
      }
    };
    // A native dashboard that is gone leaves the Compass layout as well.
    // Left in the center it had nothing to draw: the screen was black. It
    // showed the dashboard page under it when the layout held one (issue
    // #1785).
    nativeDashboards.onDashboardsGone = () async {
      final stored = CompassLayout.decode(settings.get(navCompassLayout));
      final layout = stored.withNativesAmong({
        for (final d in nativeDashboards.dashboards.value.values) d.path,
      });
      if (identical(layout, stored)) return;
      await settings.setFromJson(
        navCompassLayout.key,
        layout.encode(),
        source: 'native_dashboards',
      );
    };
    nativeDashboards.themeId.value = settings.get(nativeDashboardsTheme);
    // Followed rather than read once: the platform seeds it after start,
    // and a kiosk that starts with no network hears no change of it.
    void followNetwork() =>
        nativeDashboards.networkUp.value = device.networkUp.value;
    followNetwork();
    device.networkUp.addListener(followNetwork);
    // Settings > Native Dashboards' UI scale and Text scale, as fractions.
    void followScales() {
      nativeDashboards.uiScale.value =
          settings.get(nativeDashboardsUiScale).toDouble() / 100;
      nativeDashboards.textScale.value =
          settings.get(nativeDashboardsTextScale).toDouble() / 100;
    }

    followScales();
    bus.on<SettingChanged>().listen((e) {
      if (e.key == nativeDashboardsUiScale.key ||
          e.key == nativeDashboardsTextScale.key) {
        followScales();
      }
    });
    // Settings > Native Dashboards > User Interface > Dashboard carousel.
    void followCarousel() {
      nativeDashboards.carousel.value = settings.get(nativeDashboardsCarousel);
      nativeDashboards.carouselVertical.value =
          settings.get(nativeDashboardsCarouselDirection) == 'vertical';
    }

    followCarousel();
    bus.on<SettingChanged>().listen((e) {
      if (e.key == nativeDashboardsCarousel.key ||
          e.key == nativeDashboardsCarouselDirection.key) {
        followCarousel();
      }
    });
    watchDashboardBackground();
    _followDashboardConditions();
    _holdScreensaverWhileEditing();
    commands.register(
      Command(
        name: 'dashboardBackgroundUpload',
        description:
            'Keep an uploaded image, the raw body, as the native '
            "dashboards' background image.",
        params: const {'name': 'the file name', 'stream': 'the body'},
        quiet: true,
        handler: _receiveDashboardBackground,
      ),
    );
    // The gallery image behind the native dashboards travels with a
    // configuration backup: the setting alone names a file this kiosk
    // keeps, which a new device would not have.
    commands.register(
      Command(
        name: 'dashboardBackgroundBackup',
        description:
            "The native dashboards' background image from the gallery, as "
            'base64, for a configuration backup.',
        quiet: true,
        handler: (_) async {
          final path = settings.get(nativeDashboardsBackgroundImage).trim();
          final file = File(path);
          if (path.isEmpty || !await file.exists()) {
            return const CommandResult.fail('no background image');
          }
          if (await file.length() > 25 * 1024 * 1024) {
            return const CommandResult.fail('too large');
          }
          return CommandResult.ok({
            'name': path.split('/').last,
            'data': base64Encode(await file.readAsBytes()),
          });
        },
      ),
    );
    commands.register(
      Command(
        name: 'dashboardBackgroundRestore',
        description:
            "Keep the background image of a configuration backup as the "
            "native dashboards' background image.",
        params: const {'name': 'the file name', 'data': 'the image, base64'},
        secretParams: const {'data'},
        handler: (p) async {
          final List<int> bytes;
          try {
            bytes = base64Decode('${p['data'] ?? ''}');
          } on FormatException {
            return const CommandResult.fail('not base64');
          }
          return _receiveDashboardBackground({
            'name': p['name'],
            'stream': Stream<List<int>>.value(bytes),
            'length': bytes.length,
          });
        },
      ),
    );
    // The color picker's last colors, which the remote admin's picker
    // shows and adds to as the app's does.
    commands.register(
      Command(
        name: 'colorRecents',
        description:
            "The color picker's last colors, newest first, as r,g,b or "
            'r,g,b,a when see-through.',
        quiet: true,
        handler: (_) async => CommandResult.ok(await ColorRecents.load()),
      ),
    );
    commands.register(
      Command(
        name: 'colorRemember',
        description: "Put a color first among the color picker's last ones.",
        params: const {
          'rgb': 'the color as r,g,b, or r,g,b,a with its alpha from 0 to 255',
        },
        quiet: true,
        handler: (p) async {
          final rgb = '${p['rgb'] ?? ''}';
          if (!RegExp(r'^\d{1,3},\d{1,3},\d{1,3}(,\d{1,3})?$').hasMatch(rgb)) {
            return const CommandResult.fail('rgb must be r,g,b or r,g,b,a');
          }
          return CommandResult.ok(await ColorRecents.remember(rgb));
        },
      ),
    );
    commands.register(
      Command(
        name: 'compassCloseOverlays',
        description:
            'Under Compass navigation: close the page floating over the '
            'views and go to the center view. Fails in Classic.',
        handler: (_) async => (await compassCloseOverlays?.call() ?? false)
            ? const CommandResult.ok()
            : const CommandResult.fail('Compass is off'),
      ),
    );
    // An Echo or custom ROM image's first start: before the provisioning
    // below, which may override it, and before any manager reads its settings.
    await EchoDefaults(settings, log).apply();
    final romSettings = RomSettings(settings, bus, log);
    await romSettings.applyDefaults();
    // Apply any adb/MDM intent provisioning before other managers read
    // their settings; the channel also handles pushes while running.
    await ProvisioningChannel(settings, log).init();
    // A device without a screen hides and pins the display settings before
    // any manager reads them.
    if (Headless.active) await HeadlessSettings(settings, bus, log).init();
    // The Echo and custom ROM images pin their own settings on every start.
    await EchoImageSettings(settings, bus, log).init();
    await romSettings.init();
    await device.init();
    jsApi = JsApiManager(bus, commands, log, device.appVersion)
      ..faceRecognitionOrigins = (() => browser.faceRecognitionOrigins)
      ..haSockets = PageHaSockets(
        baseUrl: () => homeAssistant.baseUrl,
        token: () => settings.get(haToken),
        allowed: () async =>
            settings.get(haCustomPagesSocket) &&
            browser.isCustomPage(await browser.liveUrl()),
        log: log,
        onOpen: () =>
            unawaited(UsageCounters.bump(settings, 'custom_page_ha_sockets')),
      );
    plugins.haSocket = HaPluginSocket(
      baseUrl: () => homeAssistant.baseUrl,
      token: () => settings.get(haToken),
      log: log,
    );
    plugins.maSocket = MaPluginSocket(
      baseUrl: () => settings.get(sendspinMaUrl),
      token: () => settings.get(sendspinMaToken),
      log: log,
    );
    // Switched off: the sockets open now close, and the page's reconnects
    // hear no.
    bus.on<SettingChanged>().listen((e) {
      if (e.key == haCustomPagesSocket.key && e.value != true) {
        jsApi.haSockets?.closeAll('setting off', notify: true);
      }
      if (e.key == haUrl.key || e.key == haToken.key) {
        plugins.haSocket?.restart();
        nativeDashboards.socket.reconnect();
      }
      if (e.key == startUrl.key ||
          e.key == haUrl.key ||
          e.key == navCompassLayout.key) {
        nativeDashboards.setHomeLink(effectiveStartUrl);
      }
      if (e.key == nativeDashboardsTheme.key) {
        nativeDashboards.themeId.value = settings.get(nativeDashboardsTheme);
        // Only the skins worn keep their images and baked cards in
        // memory: a dashboard with a skin of its own keeps wearing it.
        skinsWorn.sweep();
      }
      // Home Assistant's words on the native dashboards follow the app's
      // language.
      if (e.key == uiLanguage.key) {
        unawaited(nativeDashboards.socket.refreshWords());
      }
      if (e.key == sendspinMaUrl.key || e.key == sendspinMaToken.key) {
        plugins.maSocket?.restart();
      }
    });
    for (final manager in _ordered.skip(2)) {
      await manager.init();
    }
    if (Headless.active) {
      // Without a screen there is no DLNA overlay to own the player.
      HeadlessDlnaPlayer(dlna, device.mediaGain, log).start();
    }
    if (Headless.active || Headless.romButtons) {
      await HardwareButtons(
        bus: bus,
        commands: commands,
        log: log,
        settings: settings,
        alarms: alarms,
        intercom: intercom,
        voice: voice,
        voiceTimers: voiceTimers,
        sendspin: sendspin,
      ).start();
    }
    log.info('app', 'all managers initialized');
  }

  Future<void> dispose() async {
    screensaver.activeView.removeListener(nativeDashboards.backgroundShown);
    screensaver.nowPlayingCovers.removeListener(
      nativeDashboards.backgroundShown,
    );
    pluginViews.dispose();
    for (final manager in _ordered.reversed) {
      await manager.dispose();
    }
    await log.dispose();
    await bus.dispose();
  }
}

/// The Sendspin player and the Music Library as a native dashboard's Mini
/// media player card sees them: the player the Now Playing surfaces
/// follow, and the library when a source is set up.
/// [now] when there is one, else [queued].
class _PlayerTrack extends ValueNotifier<Map<String, Object?>?> {
  _PlayerTrack(this.now, this.queued) : super(now.value ?? queued.value) {
    now.addListener(_follow);
    queued.addListener(_follow);
  }

  final ValueListenable<Map<String, Object?>?> now;
  final ValueListenable<Map<String, Object?>?> queued;

  void _follow() => value = now.value ?? queued.value;
}

/// The kiosk's cameras for the native players, from Settings > Cameras.
class _KioskCameras implements KioskCameras {
  _KioskCameras(this.c);

  final AppContainer c;

  @override
  List<({String id, String name})> get list => [
    for (final camera in c.camera.config.cameras)
      (id: camera.id, name: camera.name),
  ];

  @override
  String? sourceOf(String id) => c.camera.config.sourceKey(id);

  @override
  List<String> transports(String id) => c.camera.viewTransports(id);

  @override
  Future<Map<String, Object?>?> rtcConfig(String id) =>
      c.camera.rtcConfigFor(id);

  @override
  Future<({String answer, Future<void> Function() close})> offer(
    String id,
    String offer,
    void Function(Map<String, Object?> candidate) onCandidate, {
    bool fullscreen = false,
  }) => c.camera.nativeOffer(
    cameraId: id,
    offer: offer,
    onCandidate: onCandidate,
    fullscreen: fullscreen,
  );

  @override
  Future<String?> hlsUrl(String id) => c.camera.nativeHlsUrl(id);

  @override
  Future<String?> go2rtcHlsUrl(String id, {bool fullscreen = false}) =>
      c.camera.nativeGo2RtcHls(id, fullscreen: fullscreen);

  @override
  void releaseGo2rtcHls(String url) => c.camera.releaseNativeHls(url);

  @override
  CameraMjpegTarget? mjpegTarget(String id, {bool fullscreen = false}) =>
      c.camera.nativeMjpegTarget(id, fullscreen: fullscreen);

  @override
  Future<String?> snapshotUrl(String id, {bool fullscreen = false}) async {
    final r = await c.camera.snapshotEndpoint(
      cameraId: id,
      fullscreen: fullscreen,
    );
    return r['ok'] == true ? r['url'] as String? : null;
  }

  @override
  bool get allowH265 => c.settings.get(cameraAllowH265);
}

class _KioskDashboardTimers implements DashboardTimers {
  _KioskDashboardTimers(this.c);

  final AppContainer c;

  @override
  ValueListenable<List<VoiceTimer>> get running => c.voiceTimers.timers;

  @override
  ValueListenable<List<VoiceTimer>> get finished => c.voiceTimers.alerts;

  @override
  bool get enabled => c.voiceTimers.enabled;

  @override
  bool get canStart => c.voiceTimers.canStart;

  @override
  bool canEdit(VoiceTimer timer) => c.voiceTimers.canEdit(timer);

  @override
  Future<String?> start(int seconds) => c.voiceTimers.start(seconds: seconds);

  @override
  void control(String id, String action) => c.voiceTimers.control(id, action);

  @override
  void setRemaining(String id, int seconds) =>
      c.voiceTimers.setRemaining(id, seconds);
}

class _KioskDashboardAlarms extends ChangeNotifier implements DashboardAlarms {
  _KioskDashboardAlarms(this.c);

  final AppContainer c;
  bool _watching = false;
  Object? _last;

  /// Listens once a card asks, and from then on for the app's life as the
  /// other cards' sources do.
  @override
  Listenable get changes {
    if (!_watching) {
      _watching = true;
      _last = _shown;
      c.bus.on<AlarmStateChanged>().listen((_) => _tell());
      c.bus.on<SettingChanged>().listen((e) {
        if (e.key == alarmsClock24h.key) _tell();
      });
      c.users.activeUser.addListener(_tell);
      c.users.revision.addListener(_tell);
    }
    return this;
  }

  /// What the cards draw. The alarms tell of their state every few
  /// seconds, and only a change redraws the cards.
  Object get _shown {
    final out = skipped(DateTime.now());
    return (
      c.alarms.alarms.value,
      c.alarms.status.value,
      out?.at,
      out?.ids.join(','),
      clock24h,
      canManage,
    );
  }

  void _tell() {
    final now = _shown;
    if (now == _last) return;
    _last = now;
    notifyListeners();
  }

  @override
  List<Alarm> get alarms => c.alarms.alarms.value;

  @override
  AlarmStatus get status => c.alarms.status.value;

  @override
  DateTime? upcoming(Alarm alarm, DateTime now) =>
      c.alarms.upcoming(alarm, now);

  @override
  bool leftOut(String id, DateTime at) => c.alarms.leavesOut(id, at);

  @override
  ({List<String> ids, DateTime at})? skipped(DateTime now) =>
      c.alarms.skippedNext(now);

  @override
  bool get clock24h => c.settings.get(alarmsClock24h);

  @override
  bool get canManage => c.users.canManageAlarms;

  @override
  Future<({Alarm alarm, bool existed})> set(
    int hour,
    int minute,
    List<int> days,
  ) async {
    try {
      final alarm = await c.alarms.save(
        Alarm(
          id: newAlarmId(),
          hour: hour,
          minute: minute,
          days: days,
          sunrise: c.settings.get(alarmsSunriseOnNew),
        ),
      );
      return (alarm: alarm, existed: false);
    } on DuplicateAlarm catch (e) {
      if (!e.existing.on) await c.alarms.setEnabled(e.existing.id, true);
      return (alarm: e.existing, existed: true);
    }
  }

  @override
  Future<void> setEnabled(String id, bool on) => c.alarms.setEnabled(id, on);

  @override
  Future<void> skip() => c.alarms.skip(source: 'dashboard');

  @override
  Future<void> unskip() => c.alarms.unskip(source: 'dashboard');

  @override
  Future<void> stop() => c.alarms.stop(source: 'dashboard');

  @override
  void open([String? id]) {
    final perms = c.users.activeRole.permissions;
    if (c.users.rolePermissionsEnforced &&
        !perms.admin &&
        !perms.alarmsTimers) {
      return;
    }
    c.alarms.focus.value = id;
    c.alarms.visible.value = true;
  }
}

class _KioskDashboardCalendar implements DashboardCalendar {
  _KioskDashboardCalendar(this.c);

  final AppContainer c;

  @override
  late final Listenable changes = Listenable.merge([
    c.calendar.snapshot,
    c.calendar.calendars,
    c.calendar.hidden,
    c.calendar.pictures,
  ]);

  @override
  List<CalendarSource> get calendars => c.calendar.enabled;

  @override
  Set<String> get hidden => c.calendar.hidden.value;

  @override
  List<CalendarEvent> get events => c.calendar.snapshot.value.events;

  @override
  bool get clock24h => c.settings.get(calendarClock24h);

  @override
  ({String url, Map<String, String> headers})? picture(String entity) {
    final person = c.calendar.source(entity)?.person ?? '';
    final url = person.isEmpty ? null : c.calendar.pictures.value[person];
    if (url == null) return null;
    return (
      url: url,
      headers: {'Authorization': 'Bearer ${c.settings.get(haToken)}'},
    );
  }

  @override
  void watch(Object holder, DateTime from, DateTime to) =>
      c.calendar.watch(holder, from, to);

  @override
  void unwatch(Object holder) => c.calendar.unwatch(holder);
}

class _KioskDashboardUsers implements DashboardUsers {
  _KioskDashboardUsers(this.c);

  final AppContainer c;

  @override
  late final Listenable changes = Listenable.merge([
    c.users.activeUser,
    c.users.revision,
    c.users.pictures,
  ]);

  @override
  KioskUser get activeUser => c.users.activeUser.value;

  @override
  KioskRole get activeRole => c.users.activeRole;

  @override
  List<KioskUser> get selectableUsers => c.users.selectableUsers;

  @override
  bool get canSwitch =>
      c.users.selectableUsers.length > 1 && c.users.activeCanSwitchProfiles;

  @override
  KioskRole roleOf(KioskUser user) => c.users.roleOf(user);

  @override
  bool requiresPin(KioskUser user) => c.users.requiresPinForManualSwitch(user);

  @override
  ({String url, Map<String, String> headers})? picture(String personEntity) =>
      c.users.pictureRequest(personEntity);

  @override
  void openSwitcher({String? userId}) {
    if (!canSwitch) return;
    c.bus.publish(ProfileSwitcherRequested(targetUserId: userId));
  }
}

class _KioskDashboardTodo implements DashboardTodo {
  _KioskDashboardTodo(this.c);

  final AppContainer c;

  @override
  late final Listenable changes = Listenable.merge([
    c.todo.lists,
    c.todo.items,
    c.todo.link,
    c.todo.pictures,
    c.users.activeUser,
    c.users.revision,
  ]);

  @override
  List<TodoList> get lists => c.todo.shown;

  @override
  List<TodoList> get all => [
    for (final l in c.todo.lists.value)
      if (c.todo.visibleToActiveUser?.call(l) ?? true) l,
  ];

  @override
  TodoList? list(String entity) {
    final l = c.todo.list(entity);
    if (l == null) return null;
    return (c.todo.visibleToActiveUser?.call(l) ?? true) ? l : null;
  }

  @override
  List<TodoItem>? items(String entity) => c.todo.items.value[entity];

  @override
  bool get offline => c.todo.link.value == TodoLink.offline;

  @override
  bool get allowEdit => c.todo.allowEdit;

  @override
  ({String url, Map<String, String> headers})? picture(String entity) {
    final person = c.todo.list(entity)?.person ?? '';
    final url = person.isEmpty ? null : c.todo.pictures.value[person];
    if (url == null) return null;
    return (
      url: url,
      headers: {'Authorization': 'Bearer ${c.settings.get(haToken)}'},
    );
  }

  @override
  void watch(Object holder, {Set<String>? entities}) =>
      c.todo.watch(holder, entities: entities);

  @override
  void unwatch(Object holder) => c.todo.unwatch(holder);

  @override
  Future<void> setDone(String entity, TodoItem item, bool done) =>
      c.todo.setDone(entity, item, done);

  @override
  Future<void> addItem(String entity, String summary) =>
      c.todo.addItem(entity, summary);
}

class _KioskDashboardMedia implements DashboardMedia {
  _KioskDashboardMedia(this.c);

  final AppContainer c;

  /// The track on show, or the one queued while nothing has played yet,
  /// as the Overview names it.
  @override
  late final ValueListenable<Map<String, Object?>?> nowPlaying = _PlayerTrack(
    c.sendspin.nowPlaying,
    c.sendspin.queued,
  );

  @override
  String get playerName => c.sendspin.playerChipName;

  @override
  bool get volumeAvailable => c.sendspin.volumeAvailable;

  @override
  int? get volumeLevel => c.sendspin.volumeLevel;

  @override
  Future<void> control(String command) => c.sendspin.control(command);

  @override
  Future<void> setVolume(int percent) => c.sendspin.setVolume(percent);

  @override
  bool get muted => c.sendspin.muted;

  @override
  Future<void> toggleMute() => c.sendspin.toggleMute();

  @override
  Future<void> setMuted(bool muted) => c.sendspin.setMuted(muted);

  @override
  bool get grouped => c.sendspin.groupVolumeActive;

  @override
  Future<List<GroupSpeaker>?> readSpeakers() async {
    final group = await c.sendspin.fetchGroup();
    if (group == null) return null;
    final own = c.sendspin.followedPlayerName.isEmpty ? group.selfId : null;
    return [
      for (final s in group.speakers)
        (
          id: s.id,
          name: s.name,
          volume: s.volume,
          available: s.available,
          thisDevice: s.id == own || c.sendspin.isOwnPlayer(s.id),
        ),
    ];
  }

  @override
  Future<void> setSpeakerVolume(String id, int percent) =>
      c.sendspin.setMemberVolume(id, percent);

  @override
  Future<Uint8List?> artwork(String url) => c.sendspin.loadArtwork(url);

  @override
  bool get libraryAvailable => c.musicLibrary.available.isNotEmpty;

  @override
  Future<void> showNowPlaying() => c.sendspin.showFullscreen();

  @override
  ValueListenable<List<Map<String, Object?>>> get queue =>
      c.sendspin.queueItems;

  @override
  ValueListenable<int> get queueUpNext => c.sendspin.queueUpNext;

  @override
  void holdQueue(Object holder) => c.sendspin.holdQueue(holder);

  @override
  void releaseQueue(Object holder) => c.sendspin.releaseQueue(holder);

  @override
  bool get queueAvailable => c.sendspin.queueAvailable;

  @override
  Future<({List<Map<String, Object?>> items, int upNext})> readQueue() =>
      c.sendspin.readQueue();

  @override
  Future<bool> playQueueItem(String id) => c.sendspin.playQueueItem(id);
}
