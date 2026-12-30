import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../native_dashboards/dashboard_media.dart';
import '../native_dashboards/plugin_cards.dart';
import '../../core/command_registry.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../alarms/alarm_manager.dart';
import '../browser/dashboard_state.dart';
import '../calendar/calendar_model.dart';
import '../home_assistant/plugin_entities.dart';
import '../home_assistant/plugin_ha_socket.dart';
import '../intercom/intercom_sensors.dart';
import '../kiosk/kiosk_link.dart';
import '../sendspin/plugin_ma_socket.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import '../todo/todo_model.dart';
import '../voice/assist_view.dart';
import '../voice/voice_manager.dart' show VoiceManager;
import '../voice_timers/voice_timer_manager.dart';

/// What plugins follow of a voice turn: the overlay's view, the level its
/// bar follows and the settings that pick what it shows.
class PluginVoiceFeed {
  const PluginVoiceFeed({
    required this.view,
    required this.level,
    required this.settings,
    this.companionState,
    this.profile,
    this.profileChanges,
    this.speak,
    this.cancelSpeech,
  });

  final ValueListenable<AssistView> view;
  final ValueListenable<double> level;
  final SettingsManager settings;

  /// The state of the turn a companion screen shows, null when this kiosk
  /// is not a companion screen ([VoiceManager.companionState]).
  final String? Function()? companionState;

  /// Read-only assistant profile for getVoiceProfile and voice.profile.
  final Map<String, Object?> Function()? profile;
  final Listenable? profileChanges;

  /// Starts speaking [text] for [owner] in [assistant]'s configured voice.
  final Future<CommandResult> Function({
    required String owner,
    required String text,
    int assistant,
    bool chime,
    bool overlay,
  })?
  speak;

  /// Cancels an active utterance owned by [owner] (matching [id] when given).
  final bool Function(String owner, {String? id})? cancelSpeech;
}

/// The calendars of Settings > Calendar and the ones hidden with their
/// chips on this kiosk, for getCalendars and calendars.state.
class PluginCalendarFeed {
  const PluginCalendarFeed({
    required this.calendars,
    required this.hidden,
    this.filter,
  });

  final ValueListenable<List<CalendarSource>> calendars;
  final ValueListenable<Set<String>> hidden;
  final bool Function(CalendarSource source)? filter;
}

  /// Home Assistant's to-do lists as Settings > To-do names, colors and
/// orders them, for getTodoLists and todo.state.
class PluginTodoFeed {
  const PluginTodoFeed({
    required this.lists,
    required this.read,
    required this.follow,
    required this.unfollow,
    this.filter,
  });

  /// The lists as the kiosk last read them.
  final ValueListenable<List<TodoList>> lists;

  /// Reads the lists from Home Assistant now.
  final Future<List<TodoList>> Function() read;

  /// Keeps [lists] read from Home Assistant while a holder follows them.
  final void Function(Object holder) follow;
  final void Function(Object holder) unfollow;
  final bool Function(TodoList list)? filter;
}

/// Read-only app and system image update state for getUpdateState and
/// update.state.
class PluginUpdateFeed {
  const PluginUpdateFeed({
    required this.appCurrentVersion,
    required this.appAvailableVersion,
    required this.appInProgress,
    required this.systemSupported,
    required this.systemTitle,
    required this.systemCurrentVersion,
    required this.systemAvailableVersion,
    required this.systemManualVersion,
    required this.systemInProgress,
    required this.systemRebootRequired,
  });

  final String? Function() appCurrentVersion;
  final String? Function() appAvailableVersion;
  final bool Function() appInProgress;
  final bool Function() systemSupported;
  final String? Function() systemTitle;
  final String? Function() systemCurrentVersion;
  final String? Function() systemAvailableVersion;
  final String? Function() systemManualVersion;
  final bool Function() systemInProgress;
  final bool Function() systemRebootRequired;
}

/// The screensaver mode plugins with the screensaver.mode capability read
/// and hold, through the screensaver manager.
class PluginScreensaverModes {
  const PluginScreensaverModes({
    required this.read,
    required this.hold,
    required this.release,
  });

  /// {mode, saved, schedule, override, active, modes}.
  final Map<String, Object?> Function() read;

  /// Holds the screensaver on a mode for an owner. False for a mode the
  /// device cannot show.
  final bool Function(String owner, String mode) hold;

  /// Drops the owner's hold.
  final void Function(String owner) release;
}

/// What plugins follow of the screensaver's look: the view on screen, the
/// Clock screensaver's Night mode decision and the settings that color it.
class PluginScreensaverFeed {
  const PluginScreensaverFeed({
    required this.view,
    required this.night,
    required this.nowPlaying,
    required this.nowPlayingShared,
    required this.settings,
    this.setTint,
    this.clearTint,
  });

  final ValueListenable<String?> view;
  final ValueListenable<bool> night;

  /// Tints the widgets over a plugin's own screensaver while it is on
  /// screen, false when it is not. Null where nothing can be tinted.
  final bool Function(String pluginId, int color)? setTint;

  /// Drops a plugin's tint.
  final void Function(String pluginId)? clearTint;

  /// Whether the Now Playing player is on screen, alone or sharing the
  /// screen with the view.
  final bool Function() nowPlaying;

  /// Whether the view stays in sight beside the player.
  final bool Function() nowPlayingShared;
  final SettingsManager settings;
}

/// Explicit SDK 1 host surface. Registry additions do not expand plugin access.
class PluginHostApi {
  PluginHostApi(
    this.commands,
    EventBus bus,
    this.sendEvent, {
    this.ha,
    this.ma,
    this.voice,
    this.screensaverModes,
    this.screensaver,
    this.player,
    this.calendar,
    this.todo,
    this.updates,
  }) {
    _events = bus.stream.listen(_onEvent);
    ha?.emit = _onHaEvent;
    ma?.emit = _onMaEvent;
    voice?.view.addListener(_onVoice);
    voice?.level.addListener(_onVoiceLevel);
    voice?.profileChanges?.addListener(_onVoiceProfile);
    _voiceProfileSent = jsonEncode(_voiceProfile());
    screensaver?.view.addListener(_onScreensaverAppearance);
    screensaver?.night.addListener(_onScreensaverAppearance);
    _screensaverAppearanceSent = jsonEncode(_screensaverAppearance());
    player?.nowPlaying.addListener(_onNowPlaying);
    player?.queue.addListener(_onQueue);
    player?.queueUpNext.addListener(_onQueue);
    pluginCardPresence.state.addListener(_onCards);
    pluginCardPresence.cards.addListener(_onCardSettings);
    dashboardPluginCards.addListener(_onCardSettings);
    calendar?.calendars.addListener(_onCalendars);
    calendar?.hidden.addListener(_onCalendars);
    _calendarsSent = jsonEncode(_calendars());
    todo?.lists.addListener(_onTodo);
    _todoSent = jsonEncode(_todoLists(todo?.lists.value));
    _updateStateSent = jsonEncode(_updateState());
  }

  final CommandRegistry commands;

  /// Home Assistant commands and subscriptions for sessions that declare
  /// the `ha` capability.
  final HaPluginSocket? ha;

  /// Music Assistant commands and events for sessions that declare the
  /// `ma` capability.
  final MaPluginSocket? ma;
  final Future<void> Function(Map<String, Object?>) sendEvent;

  /// The voice turn, for voice.text, voice.level and voice.skin.
  final PluginVoiceFeed? voice;

  /// The screensaver mode, for sessions that declare screensaver.mode.
  final PluginScreensaverModes? screensaverModes;

  /// The screensaver's look, for screensaver.appearance.
  final PluginScreensaverFeed? screensaver;

  /// The player Now Playing shows, for getNowPlaying, the queue and the
  /// player controls.
  final DashboardMedia? player;

  /// The calendars, for getCalendars and calendars.state.
  final PluginCalendarFeed? calendar;

  /// The to-do lists, for getTodoLists and todo.state.
  final PluginTodoFeed? todo;

  /// The cached app and system update state, for getUpdateState and
  /// update.state.
  final PluginUpdateFeed? updates;
  late final StreamSubscription<AppEvent> _events;
  final _sessions = <String, _HostSession>{};
  bool _disposed = false;
  String? _intercomSent;
  String? _alarmSent;
  String? _timersSent;
  String? _userSent;
  String? _updateStateSent;
  String? _voiceTextSent;
  String? _voiceProfileSent;
  String _overlaySent = 'hidden';
  String _companionStateSent = 'idle';
  int? _companionAssistantSent;
  double _voiceLevelSent = 0;
  String? _screensaverAppearanceSent;
  final _speechTimestamps = <String, List<DateTime>>{};

  /// The page or view on screen, for getNavigationView. The kiosk screen
  /// publishes the first one as it starts.
  NavigationViewChanged _navigationView = const NavigationViewChanged(
    mode: 'compass',
    view: 'dashboard',
    type: 'webview',
  );

  static const commandNames = [
    'getHostApi',
    'isScreensaverActive',
    'getScreensaverDue',
    'getScreensaverSuppressed',
    'getScreensaverAppearance',
    'isScreenOn',
    'getBrightness',
    'getAmbientDisplay',
    'getVolume',
    'getLightLevel',
    'getStats',
    'getUptime',
    'getDeviceInfo',
    'getMotionEnabled',
    'getFaceEnabled',
    'getProximityEnabled',
    'getCameraViewState',
    'getNavigationView',
    'getWakeWordState',
    'getVoiceState',
    'getVoiceAppearance',
    'getVoiceProfile',
    'getIntercomState',
    'haStatus',
    'getHaEntityState',
    'getDashboardState',
    'getCameraViews',
    'getPluginViews',
    'getDashboards',
    'getSendspinPlayer',
    'getLauncherApps',
    'getAlarmState',
    'getCardState',
    'getCardSettings',
    'getTimers',
    'getCalendars',
    'getTodoLists',
    'getActiveUser',
    'getUpdateState',
  ];

  /// The player Now Playing shows and its queue, read and steered here
  /// rather than through the command registry.
  static const playerCommandNames = [
    'getNowPlaying',
    'getPlayerQueue',
    'getPlayerArtwork',
  ];
  static const playerControlNames = [
    'playQueueItem',
    'setPlayerVolume',
    'setPlayerMuted',
  ];
  static const controlNames = [
    'startScreensaver',
    'stopScreensaver',
    'postponeScreensaver',
    'nextScreensaverSlide',
    'previousScreensaverSlide',
    'screenOn',
    'screenOff',
    'showCameraView',
    'hideCameraView',
    'focusCamera',
    'showNowPlaying',
    'hideNowPlaying',
    'sendspinControl',
    'setVolume',
    'setWakeWordMuted',
    'showAppLauncher',
    'hideAppLauncher',
    'launchApp',
    'showOverlayPage',
    'showLinkPage',
    'hideOverlayPage',
    'showMusicAssistant',
    'openCalendar',
    'hideCalendar',
    'openPluginView',
    'hidePluginView',
    'openAlarms',
    'hideAlarms',
    'snoozeAlarm',
    'stopAlarm',
    'skipNextAlarm',
    'endAlarmSunrise',
    'sayAlarm',
    'startTimer',
    'controlTimer',
    'setTimerRemaining',
    'openKioskLink',
    'loadUrl',
    'loadDashboard',
    'loadStartUrl',
    'haNavigate',
    'reload',
  ];

  /// The room's noise level, for sessions that also declare the noise
  /// capability (issue #910): a plugin that reads how loud the room is says
  /// so in its manifest.
  static const noiseCommandNames = ['getNoiseLevel'];
  static const noiseEventNames = ['audio.noise'];

  /// What was said and answered, for sessions that also declare the
  /// voice.text capability (issue #1027). It follows the Conversation
  /// settings the overlay follows.
  static const voiceTextCommandNames = ['getVoiceText'];
  static const voiceTextEventNames = ['voice.text'];

  /// The longest command or answer a plugin gets, in characters.
  static const maxVoiceText = 16000;

  /// Who Vision Match sees at the kiosk, for sessions that also declare
  /// the vision.match capability: a plugin that learns who is at the kiosk
  /// says so in its manifest.
  static const visionMatchCommandNames = ['getVisionMatch'];
  static const visionMatchEventNames = ['vision.match', 'vision.arrival'];

  /// Who Voice Match placed in the voice turn, for sessions that also
  /// declare the voice.match capability: a plugin that learns who is
  /// speaking says so in its manifest.
  static const voiceMatchCommandNames = ['getVoiceMatch', 'getSpeakerPicture'];
  static const voiceMatchEventNames = ['voice.match'];

  /// Host-managed announcements spoken in the configured assistant voice,
  /// for sessions that declare the voice.speak capability (issue #2189).
  static const voiceSpeakCommandNames = ['speak', 'cancelSpeech'];
  static const voiceSpeakEventNames = ['voice.speech'];
  static const maxSpeakText = 500;
  static const maxSpeechesPerMinute = 12;

  /// Which screensaver shows, for sessions that declare the
  /// screensaver.mode capability. A plugin holds a mode in place of the
  /// schedule and the setting until it clears it or its session ends.
  static const screensaverModeCommandNames = [
    'getScreensaverMode',
    'setScreensaverMode',
    'clearScreensaverMode',
  ];

  /// The corner widgets and At a Glance row over a plugin's own
  /// screensaver, for sessions that declare the screensaver capability
  /// (issue #1299). The tint ends when that screensaver leaves the screen.
  static const screensaverTintCommandNames = [
    'setScreensaverTint',
    'clearScreensaverTint',
  ];

  static bool _volumeChannel(Map params) =>
      !params.containsKey('channel') ||
      const [
        'master',
        'media',
        'assistant',
        'intercom',
      ].contains(params['channel']);

  static bool validArguments(String name, Map params) {
    final maxArgs = name == 'speak' ? 4 : 2;
    if (params.length > maxArgs ||
        params.entries.any(
          (e) =>
              e.key is! String ||
              (e.key as String).length > 32 ||
              !(e.value is bool ||
                  (e.value is String && (e.value as String).length <= 2048) ||
                  (name == 'openPluginView' &&
                      e.key == 'args' &&
                      e.value is List)),
        )) {
      return false;
    }
    bool keys(Set<String> allowed) => params.keys.every(allowed.contains);
    bool text(String key, {bool empty = false}) =>
        params[key] is String &&
        (empty || (params[key] as String).trim().isNotEmpty);
    bool path(String key) =>
        text(key) &&
        RegExp(
          r'^/?[a-zA-Z0-9_-]+(?:/[a-zA-Z0-9_-]+)*$',
        ).hasMatch(params[key] as String);
    // A view path with an optional query and fragment, such as
    // cameras/0?camera=garage. Segments may hold dots, as custom pages do,
    // but never stand for a parent folder.
    bool viewPath(String key) {
      if (!text(key)) return false;
      final value = params[key] as String;
      final route = value.split(RegExp(r'[?#]')).first;
      return RegExp(
            r'^/?[a-zA-Z0-9_.-]+(?:/[a-zA-Z0-9_.-]+)*/?(?:\?[^\s#]*)?(?:#\S*)?$',
          ).hasMatch(value) &&
          !route.split('/').any((segment) => segment == '.' || segment == '..');
    }

    switch (name) {
      case 'getHaEntityState':
        return keys({'entityId'}) &&
            HaPluginEntities.validId(params['entityId']);
      case 'getBrightness':
        return keys({'panel', 'ceiling'}) &&
            params.values.every((v) => v is bool) &&
            !(params['panel'] == true && params['ceiling'] == true);
      case 'showCameraView':
        return keys({'viewId', 'toggle'}) &&
            text('viewId') &&
            (!params.containsKey('toggle') || params['toggle'] is bool);
      case 'focusCamera':
        return keys({'cameraId'}) &&
            (params.isEmpty || text('cameraId', empty: true));
      case 'getVolume':
        return keys({'channel'}) && _volumeChannel(params);
      case 'setVolume':
        final percent = params['percent'];
        final value = percent is String ? num.tryParse(percent.trim()) : null;
        return keys({'percent', 'channel'}) &&
            _volumeChannel(params) &&
            value != null &&
            value >= 0 &&
            value <= 100;
      case 'setWakeWordMuted':
      case 'setPlayerMuted':
        return params.length == 1 && params['muted'] is bool;
      case 'getPlayerArtwork':
        return keys({'id'}) && (params.isEmpty || text('id'));
      case 'playQueueItem':
        return keys({'id'}) && text('id');
      case 'setPlayerVolume':
        final percent = params['percent'];
        final value = percent is String ? num.tryParse(percent.trim()) : null;
        return keys({'percent'}) && value != null && value >= 0 && value <= 100;
      case 'sendspinControl':
        return keys({'command'}) &&
            const [
              'play',
              'pause',
              'next',
              'previous',
            ].contains(params['command']);
      case 'showOverlayPage':
      case 'showLinkPage':
      case 'loadUrl':
        if (!keys({'url'}) || !text('url')) return false;
        final uri = Uri.tryParse(params['url'] as String);
        return uri != null &&
            const ['http', 'https'].contains(uri.scheme) &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty;
      case 'openCalendar':
        final date = params['date'];
        return keys({'view', 'date'}) &&
            (!params.containsKey('view') ||
                const [
                  'day',
                  'week',
                  'month',
                  'schedule',
                ].contains(params['view'])) &&
            (date == null ||
                (date is String &&
                    RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) &&
                    DateTime.tryParse(date) != null));
      case 'openAlarms':
        return keys({'alarm'}) && (params.isEmpty || params['alarm'] == 'next');
      case 'openPluginView':
        final rawArgs = params['args'];
        return keys({'id', 'args'}) &&
            text('id') &&
            (!params.containsKey('args') ||
                (rawArgs is List &&
                    rawArgs.length <= 8 &&
                    rawArgs.every(
                      (a) => a is String && a.isNotEmpty && a.length <= 256,
                    )));
      case 'sayAlarm':
        // An optional percent, like setVolume's, can only make the speech
        // quieter than the alarm volume (issue #1585).
        return keys({'text', 'percent'}) &&
            text('text') &&
            (params['text'] as String).trim().length <=
                AlarmManager.sayMaxLength &&
            (!params.containsKey('percent') ||
                _sayPercent(params['percent']) != null);
      case 'speak':
        return keys({'text', 'assistant', 'chime', 'overlay'}) &&
            text('text') &&
            (params['text'] as String).trim().length <= maxSpeakText &&
            (!params.containsKey('assistant') ||
                const ['1', '2'].contains(params['assistant'])) &&
            (!params.containsKey('chime') || params['chime'] is bool) &&
            (!params.containsKey('overlay') || params['overlay'] is bool);
      case 'cancelSpeech':
        return keys({'id'}) &&
            (params.isEmpty ||
                (text('id') && (params['id'] as String).trim().length <= 64));
      case 'startTimer':
        // The duration is seconds as text, like setVolume's percent
        // (issue #1814).
        final name = params['name'];
        return keys({'seconds', 'name'}) &&
            _timerSeconds(params['seconds']) != null &&
            (!params.containsKey('name') ||
                (name is String && name.trim().length <= timerNameMaxLength));
      case 'controlTimer':
        return params.length == 2 &&
            text('id') &&
            const [
              'pause',
              'resume',
              'cancel',
              'dismiss',
            ].contains(params['action']);
      case 'setTimerRemaining':
        return params.length == 2 &&
            text('id') &&
            _timerSeconds(params['seconds']) != null;
      case 'openKioskLink':
        // Any ks:// link a dashboard can use (issue #1213). The command
        // refuses the few a plugin may not run.
        return keys({'url'}) &&
            text('url') &&
            kioskLinkAction(params['url'] as String) != null;
      case 'loadDashboard':
        return keys({'dashboard'}) && path('dashboard');
      case 'setScreensaverMode':
        return params.length == 1 && text('mode');
      case 'setScreensaverTint':
        return params.length == 1 &&
            text('color') &&
            RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(params['color'] as String);
      case 'launchApp':
        return params.length == 1 &&
            text('package') &&
            RegExp(
              r'^[a-zA-Z][a-zA-Z0-9_]*(?:\.[a-zA-Z][a-zA-Z0-9_]*)+$',
            ).hasMatch(params['package'] as String);
      case 'haNavigate':
        return keys({'path'}) && viewPath('path');
      default:
        return params.isEmpty;
    }
  }

  static const eventNames = [
    'screensaver.state',
    'screensaver.countdown',
    'screensaver.view',
    'screensaver.appearance',
    'screensaver.slide',
    'screen.state',
    'screen.brightness',
    'screen.ambient',
    'device.power',
    'device.network',
    'device.volume',
    'device.light',
    'device.key',
    'detection.motion',
    'detection.face',
    'detection.proximity',
    'detection.person',
    'detection.presence',
    'voice.interaction',
    'voice.state',
    'voice.level',
    'voice.overlay',
    'voice.skin',
    'voice.appearance',
    'voice.profile',
    'intercom.state',
    'wakeword.state',
    'wakeword.detected',
    'stopword.detected',
    'camera.view',
    'navigation.view',
    'browser.state',
    'sendspin.player',
    'alarm.state',
    'timers.state',
    'player.state',
    'player.queue',
    'dashboard.cards',
    'cards.settings',
    'calendars.state',
    'todo.state',
    'user.state',
    'update.state',
  ];

  /// The controls that run an alarm command. They answer with the reason
  /// one did not happen, such as no alarm ringing.
  static const _alarmControls = {
    'snoozeAlarm': 'alarmSnooze',
    'stopAlarm': 'alarmStop',
    'skipNextAlarm': 'alarmSkip',
    'endAlarmSunrise': 'alarmEndSunrise',
    'sayAlarm': 'alarmSay',
  };

  /// sayAlarm's percent, 5 to 100 as text like setVolume's, or null.
  static num? _sayPercent(Object? percent) {
    final value = percent is String ? num.tryParse(percent.trim()) : null;
    return value != null && value >= AlarmManager.sayMinPercent && value <= 100
        ? value
        : null;
  }

  /// The controls that run a timer command (issue #1814).
  static const _timerControls = {
    'startTimer': 'timerStart',
    'controlTimer': 'timerControl',
    'setTimerRemaining': 'timerControl',
  };

  /// Why a timer control did not happen, in the timer commands' own fixed
  /// words. Anything else, such as Home Assistant's answer to a timer it
  /// refused, stays with the kiosk.
  static const _timerReasons = {
    'Voice Satellite is off',
    'timers are off on this kiosk',
    'no such timer',
    'this timer cannot be changed',
  };

  /// The longest name startTimer takes, what the timers view's own field
  /// holds.
  static const timerNameMaxLength = 40;

  /// A timer's length or time left, 1 to 86399 seconds as text, or null.
  static int? _timerSeconds(Object? seconds) {
    final value = seconds is String ? int.tryParse(seconds.trim()) : null;
    return value != null && value >= 1 && value <= VoiceTimerManager.maxSeconds
        ? value
        : null;
  }

  /// What a timer control hands its command: numbers for the seconds a
  /// plugin sends as text, and `set` for setTimerRemaining.
  static Map<String, Object?> _timerParams(String name, Map params) =>
      switch (name) {
        'startTimer' => {
          'seconds': _timerSeconds(params['seconds']),
          if ('${params['name'] ?? ''}'.trim().isNotEmpty)
            'name': (params['name'] as String).trim(),
        },
        'setTimerRemaining' => {
          'id': params['id'],
          'action': 'set',
          'seconds': _timerSeconds(params['seconds']),
        },
        _ => {'id': params['id'], 'action': params['action']},
      };

  /// What plugins see of the timers (issue #1814): the `timersStatus`
  /// shape the JS API's getTimers gives, every timer this kiosk shows with
  /// its own and the shared ones, field by field so nothing added to the
  /// status later reaches a plugin unasked.
  static Map<String, Object?> timersState(Map status) {
    final rows = status['timers'];
    return {
      'canStart': status['canStart'] == true,
      'now': status['now'] is int ? status['now'] : null,
      'timers': [
        if (rows is List)
          for (final row in rows)
            if (row is Map && row['id'] is String)
              {
                'id': row['id'],
                'name': row['name'] is String ? row['name'] : '',
                'remaining': row['remaining'] is int ? row['remaining'] : 0,
                'duration': row['duration'] is int ? row['duration'] : 0,
                'active': row['active'] == true,
                'finished': row['finished'] == true,
                'origin': row['origin'] is String ? row['origin'] : '',
                'canEdit': row['canEdit'] == true,
                'endsAt': row['endsAt'] is int ? row['endsAt'] : null,
              },
      ],
    };
  }

  /// What of [state] a change must touch for timers.state to fire: all of
  /// it but the clock and the time left on a running timer, which move on
  /// their own.
  static String _timersSignature(Map<String, Object?> state) => jsonEncode([
    state['canStart'],
    for (final row in state['timers'] as List)
      [
        for (final entry in (row as Map).entries)
          if (entry.key != 'remaining' || row['endsAt'] == null) entry.value,
      ],
  ]);

  /// What plugins see of the alarms (issue #1585): the phase, the ringing
  /// alarm's name, its ring time, the end of a snooze and the next ring.
  /// The list itself stays private.
  static Map<String, Object?> alarmState(Map status) {
    final labels = status['labels'];
    final next = status['next'];
    String? time(Object? value) => value is String ? value : null;
    return {
      'phase':
          const [
            'idle',
            'sunrise',
            'ringing',
            'snoozed',
          ].contains(status['phase'])
          ? status['phase']
          : 'idle',
      'label': labels is List
          ? labels.whereType<String>().firstWhere(
              (l) => l.trim().isNotEmpty,
              orElse: () => '',
            )
          : '',
      'at': time(status['at']),
      'snoozedUntil': time(status['snoozedUntil']),
      'next': next is Map ? time(next['at']) : null,
    };
  }

  /// A person as plugins see them in vision.match, vision.arrival and
  /// voice.match (GroundControlManager.who): only these fields, as plain
  /// values. Null for anything else.
  static Map<String, Object?>? who(Object? raw) {
    if (raw is! Map) return null;
    String text(Object? value, [int max = 255]) => value is String
        ? (value.length > max ? value.substring(0, max) : value)
        : '';
    String? id(Object? value) =>
        value is String && value.isNotEmpty && value.length <= 128
        ? value
        : null;
    final color = raw['color'];
    final score = raw['score'];
    return {
      'id': id(raw['id']),
      'name': text(raw['name']),
      'color': color is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(color)
          ? color
          : null,
      'person': text(raw['person']),
      'personName': text(raw['personName']),
      'user': id(raw['user']),
      'score': score is num && score.isFinite
          ? score.clamp(0, 1).toDouble()
          : null,
    };
  }

  /// What plugins see of Vision Match (the visionMatchState command's
  /// answer): only these fields, as plain values, with at most
  /// [maxPeopleInView] people in view. Null for anything else.
  static Map<String, Object?>? visionMatch(Object? state) {
    if (state is! Map) return null;
    bool? flag(Object? value) => value is bool ? value : null;
    final people = state['people'];
    return {
      'enabled': state['enabled'] == true,
      'atKiosk': who(state['atKiosk']),
      'people': [
        if (people is List)
          for (final p in people.take(maxPeopleInView)) ?who(p),
      ],
      'present': flag(state['present']),
      'looking': flag(state['looking']),
    };
  }

  /// Ground Control names up to three faces at once. A few more leave room
  /// without letting the list grow unbounded.
  static const maxPeopleInView = 8;

  /// What plugins see of Voice Match (the voiceMatchState command's
  /// answer): only these fields, as plain values. Null for anything else.
  static Map<String, Object?>? voiceMatch(Object? state) {
    if (state is! Map) return null;
    const states = {'none', 'matching', 'recognized', 'unknown'};
    const placedBy = {'voice', 'wake_word', 'only_person', 'face'};
    final phase = state['state'];
    final raw = state['speaker'];
    final speaker = who(raw);
    final by = raw is Map ? raw['by'] : null;
    return {
      'enabled': state['enabled'] == true,
      'show': state['show'] == true,
      'showPicture': state['showPicture'] == true,
      'state': states.contains(phase) ? phase : 'none',
      'speaker': speaker == null
          ? null
          : {
              ...speaker,
              'by': placedBy.contains(by) ? by : null,
              'picture': raw is Map && raw['picture'] == true,
            },
    };
  }

  static const _fields = {
    'getLightLevel': ['present', 'lux', 'live', 'source'],
    'getNoiseLevel': ['available', 'dbfs', 'held', 'updated'],
    'getStats': [
      'battery',
      'charging',
      'cpu',
      'cpuClock',
      'temp',
      'batteryTemp',
      'memFree',
      'memTotal',
    ],
    'getUptime': ['app', 'network'],
    'getDeviceInfo': [
      'name',
      'model',
      'device',
      'board',
      'manufacturer',
      'abis',
      'ramFree',
      'ramTotal',
      'storageFree',
      'storageTotal',
      'ip',
      'ipv6',
      'battery',
      'brightness',
      'screenOn',
      'screenWidth',
      'screenHeight',
      'screenDensity',
      'os',
      'osVersion',
      'sdkInt',
      'appVersion',
      'buildNumber',
      'buildMode',
      'package',
    ],
    'getCameraViewState': ['active', 'viewId', 'viewName', 'focusedCameraId'],
    'getWakeWordState': [
      'available',
      'stopWordAvailable',
      'enabled',
      'active',
      'listening',
      'engine',
      'engineLabel',
      'status',
      'statusLabel',
      'muted',
    ],
    'getVoiceState': [
      'enabled',
      'state',
      'companion',
      'assistant',
      'skinSelected',
      'overlay',
    ],
    'getIntercomState': ['enabled', 'state', 'kiosk', 'dnd'],
    'haStatus': ['configured', 'connected'],
    'getSendspinPlayer': [
      'enabled',
      'running',
      'connected',
      'playing',
      'clientId',
      'playerName',
      'serverName',
      'maConfigured',
      'maPlayerId',
      'maServerId',
      'maServerName',
      'maServerVersion',
    ],
    'getDashboardState': [
      'homeAssistantUrl',
      'startUrl',
      'currentUrl',
      'currentPath',
    ],
  };

  void open(Map args) {
    if (_disposed) return;
    final id = args['id'];
    final token = args['session'];
    if (id is! String || token is! String || token.isEmpty) return;
    final capabilities = args['capabilities'];
    if (capabilities is! List ||
        !capabilities.any(
          (c) =>
              c == 'host.read' ||
              c == 'host.control' ||
              c == 'ha' ||
              c == 'ma' ||
              c == 'screensaver.mode' ||
              c == 'voice.speak' ||
              // A renderer alone may tint the widgets over itself.
              c == 'screensaver',
        )) {
      return;
    }
    final previous = _sessions.remove(id);
    if (previous != null) _closeSession(previous);
    _sessions[id] = _HostSession(
      id,
      token,
      capabilities.contains('host.read'),
      capabilities.contains('host.control'),
      canNoise: capabilities.contains('noise'),
      canHa: capabilities.contains('ha'),
      canMa: capabilities.contains('ma'),
      canVoiceText: capabilities.contains('voice.text'),
      canVisionMatch: capabilities.contains('vision.match'),
      canVoiceMatch: capabilities.contains('voice.match'),
      canVoiceSpeak: capabilities.contains('voice.speak'),
      canScreensaverMode: capabilities.contains('screensaver.mode'),
      canScreensaver: capabilities.contains('screensaver'),
    );
  }

  void close(Map args) {
    final session = _session(args);
    if (session == null) return;
    _sessions.remove(session.id);
    _closeSession(session);
  }

  void _closeSession(_HostSession session) {
    session.close();
    player?.releaseQueue(session);
    todo?.unfollow(session);
    unawaited(
      commands.execute('haPluginUnwatchEntity', {'owner': session.owner}),
    );
    if (session.canHa) ha?.release(session.owner);
    if (session.canMa) ma?.release(session.owner);
    if (session.canScreensaverMode) {
      screensaverModes?.release(session.owner);
    }
    if (session.canVoiceSpeak) {
      voice?.cancelSpeech?.call(session.owner);
    }
    if (session.canScreensaver) screensaver?.clearTint?.call(session.id);
  }

  static String? entityEventId(String event) {
    if (!event.startsWith('ha.entity.')) return null;
    final id = event.substring('ha.entity.'.length);
    return HaPluginEntities.validId(id) ? id : null;
  }

  _HostSession? _session(Map args) {
    final session = _sessions[args['id']];
    return !_disposed && session != null && session.token == args['session']
        ? session
        : null;
  }

  void subscription(Map args) {
    final session = _session(args);
    final name = args['event'];
    final allowedSpeechEvent =
        session != null &&
        session.canVoiceSpeak &&
        voiceSpeakEventNames.contains(name);
    if (session == null ||
        name is! String ||
        (!allowedSpeechEvent &&
            (!session.canRead ||
                (!eventNames.contains(name) &&
                    !(session.canNoise && noiseEventNames.contains(name)) &&
                    !(session.canVoiceText &&
                        voiceTextEventNames.contains(name)) &&
                    !(session.canVisionMatch &&
                        visionMatchEventNames.contains(name)) &&
                    !(session.canVoiceMatch &&
                        voiceMatchEventNames.contains(name)) &&
                    entityEventId(name) == null)))) {
      return;
    }
    final entityId = entityEventId(name);
    if (args['subscribed'] == true) {
      if (session.subscriptions.contains(name)) return;
      if (entityId != null &&
          session.subscriptions.where((e) => entityEventId(e) != null).length >=
              16) {
        return;
      }
      session.subscriptions.add(name);
      // A plugin that follows the queue keeps it fetched meanwhile.
      if (name == 'player.queue') player?.holdQueue(session);
      // The to-do lists come from Home Assistant, read while followed.
      if (name == 'todo.state') todo?.follow(session);
      if (name == 'dashboard.cards') {
        _cardsSent[session.token] = jsonEncode(cardState(session.id));
      }
      if (name == 'cards.settings') {
        _cardSettingsSent[session.token] = jsonEncode(cardSettings(session.id));
      }
      if (entityId != null) {
        unawaited(
          commands.execute('haPluginWatchEntity', {
            'owner': session.owner,
            'entityId': entityId,
          }),
        );
      }
    } else {
      session.subscriptions.remove(name);
      session.pending.remove(name);
      if (name == 'player.queue') player?.releaseQueue(session);
      if (name == 'todo.state') todo?.unfollow(session);
      if (entityId != null) {
        unawaited(
          commands.execute('haPluginUnwatchEntity', {
            'owner': session.owner,
            'entityId': entityId,
          }),
        );
      }
    }
  }

  Future<Map<String, Object?>> execute(Map args) async {
    final session = _session(args);
    if (session == null) {
      return const CommandResult.fail(
        'Plugin session is no longer active',
      ).toJson();
    }
    final name = args['command'];
    final params = args['arguments'];
    final isControl =
        controlNames.contains(name) || playerControlNames.contains(name);
    if (name is! String ||
        (name != 'getHostApi' &&
            !(session.canRead && commandNames.contains(name)) &&
            !(session.canRead && playerCommandNames.contains(name)) &&
            !(session.canRead &&
                session.canNoise &&
                noiseCommandNames.contains(name)) &&
            !(session.canRead &&
                session.canVoiceText &&
                voiceTextCommandNames.contains(name)) &&
            !(session.canRead &&
                session.canVisionMatch &&
                visionMatchCommandNames.contains(name)) &&
            !(session.canRead &&
                session.canVoiceMatch &&
                voiceMatchCommandNames.contains(name)) &&
            !(session.canVoiceSpeak &&
                voiceSpeakCommandNames.contains(name)) &&
            !(session.canScreensaverMode &&
                screensaverModeCommandNames.contains(name)) &&
            !(session.canScreensaver &&
                screensaverTintCommandNames.contains(name)) &&
            !(session.canControl && isControl))) {
      return const CommandResult.fail(
        'Command is not available through this plugin session',
      ).toJson();
    }
    if (params is! Map || !validArguments(name, params)) {
      return const CommandResult.fail(
        'Invalid host command arguments',
      ).toJson();
    }
    if (name == 'getHostApi') {
      return CommandResult.ok({
        'apiVersion': 1,
        'entitySubscriptions': session.canRead
            ? {'eventPrefix': 'ha.entity.', 'maxEntities': 16}
            : null,
        'haSubscriptions': session.canHa && ha != null
            ? {
                'eventPrefix': 'ha.subscription.',
                'maxSubscriptions': HaPluginSocket.maxSubscriptions,
              }
            : null,
        'maSubscriptions': session.canMa && ma != null
            ? {
                'eventPrefix': 'ma.subscription.',
                'maxSubscriptions': MaPluginSocket.maxSubscriptions,
              }
            : null,
        'capabilities': [
          if (session.canRead) 'host.read',
          if (session.canControl) 'host.control',
          if (session.canRead && session.canNoise) 'noise',
          if (session.canHa && ha != null) 'ha',
          if (session.canMa && ma != null) 'ma',
          if (session.canRead && session.canVoiceText) 'voice.text',
          if (session.canRead && session.canVisionMatch) 'vision.match',
          if (session.canRead && session.canVoiceMatch) 'voice.match',
          if (session.canVoiceSpeak && voice?.speak != null) 'voice.speak',
          if (session.canScreensaverMode && screensaverModes != null)
            'screensaver.mode',
        ],
        'commands': [
          'getHostApi',
          if (session.canRead) ...commandNames.skip(1),
          if (session.canRead) ...playerCommandNames,
          if (session.canRead && session.canNoise) ...noiseCommandNames,
          if (session.canRead && session.canVoiceText) ...voiceTextCommandNames,
          if (session.canRead && session.canVisionMatch)
            ...visionMatchCommandNames,
          if (session.canRead && session.canVoiceMatch)
            ...voiceMatchCommandNames,
          if (session.canVoiceSpeak && voice?.speak != null)
            ...voiceSpeakCommandNames,
          if (session.canScreensaverMode && screensaverModes != null)
            ...screensaverModeCommandNames,
          if (session.canScreensaver && screensaver?.setTint != null)
            ...screensaverTintCommandNames,
          if (session.canControl) ...controlNames,
          if (session.canControl) ...playerControlNames,
        ],
        'events': [
          if (session.canRead) ...eventNames,
          if (session.canRead && session.canNoise) ...noiseEventNames,
          if (session.canRead && session.canVoiceText) ...voiceTextEventNames,
          if (session.canRead && session.canVisionMatch)
            ...visionMatchEventNames,
          if (session.canRead && session.canVoiceMatch) ...voiceMatchEventNames,
          if (session.canVoiceSpeak && voice?.speak != null)
            ...voiceSpeakEventNames,
        ],
      }).toJson();
    }
    if (playerCommandNames.contains(name) ||
        playerControlNames.contains(name)) {
      return (await _playerCommand(name, params)).toJson();
    }
    if (name == 'getCardState') {
      return CommandResult.ok(cardState(session.id)).toJson();
    }
    if (name == 'getCardSettings') {
      final settings = cardSettings(session.id);
      if (utf8.encode(jsonEncode(settings)).length > 32768) {
        return const CommandResult.fail('Read response is too large').toJson();
      }
      return CommandResult.ok(settings).toJson();
    }
    if (name == 'getNavigationView') {
      return CommandResult.ok(_navigationView.toJson()).toJson();
    }
    if (name == 'getCalendars') {
      final state = _calendars();
      if (state == null) {
        return const CommandResult.fail(
          'KS could not complete this command. The feature may be unavailable.',
        ).toJson();
      }
      if (utf8.encode(jsonEncode(state)).length > 32768) {
        return const CommandResult.fail('Read response is too large').toJson();
      }
      return CommandResult.ok(state).toJson();
    }
    if (name == 'getTodoLists') {
      final feed = todo;
      if (feed == null) {
        return const CommandResult.fail(
          'KS could not complete this command. The feature may be unavailable.',
        ).toJson();
      }
      final state = _todoLists(await feed.read())!;
      if (utf8.encode(jsonEncode(state)).length > 32768) {
        return const CommandResult.fail('Read response is too large').toJson();
      }
      return CommandResult.ok(state).toJson();
    }
    if (name == 'getScreensaverAppearance') {
      final appearance = _screensaverAppearance();
      return appearance == null
          ? const CommandResult.fail(
              'KS could not complete this command. The feature may be unavailable.',
            ).toJson()
          : CommandResult.ok(appearance).toJson();
    }
    if (screensaverTintCommandNames.contains(name)) {
      final set = screensaver?.setTint;
      final clear = screensaver?.clearTint;
      if (set == null || clear == null) {
        return const CommandResult.fail(
          'KS could not complete this command. The feature may be unavailable.',
        ).toJson();
      }
      if (name == 'clearScreensaverTint') {
        clear(session.id);
        return const CommandResult.ok().toJson();
      }
      final rgb = int.parse(
        (params['color'] as String).substring(1),
        radix: 16,
      );
      return set(session.id, 0xFF000000 | rgb)
          ? const CommandResult.ok().toJson()
          : const CommandResult.fail(
              'None of this plugin\'s screensavers is on screen',
            ).toJson();
    }
    if (name == 'getVoiceAppearance') {
      final appearance = _appearance();
      return appearance == null
          ? const CommandResult.fail(
              'KS could not complete this command. The feature may be unavailable.',
            ).toJson()
          : CommandResult.ok(appearance).toJson();
    }
    if (name == 'getVoiceProfile') {
      final profile = _voiceProfile();
      return profile == null
          ? const CommandResult.fail(
              'KS could not complete this command. The feature may be unavailable.',
            ).toJson()
          : CommandResult.ok(profile).toJson();
    }
    if (name == 'getUpdateState') {
      final state = _updateState();
      return state == null
          ? const CommandResult.fail(
              'KS could not complete this command. The feature may be unavailable.',
            ).toJson()
          : CommandResult.ok(state).toJson();
    }
    if (voiceSpeakCommandNames.contains(name)) {
      final speak = voice?.speak;
      final cancel = voice?.cancelSpeech;
      if (speak == null || cancel == null) {
        return const CommandResult.fail(
          'KS could not complete this command. The feature may be unavailable.',
        ).toJson();
      }
      if (name == 'cancelSpeech') {
        final rawId = params['id'];
        final id = rawId is String && rawId.trim().isNotEmpty
            ? rawId.trim()
            : null;
        return CommandResult.ok(cancel(session.owner, id: id)).toJson();
      }
      final now = DateTime.now();
      final history = _speechTimestamps.putIfAbsent(session.id, () => [])
        ..removeWhere((t) => now.difference(t) >= const Duration(minutes: 1));
      if (history.length >= maxSpeechesPerMinute) {
        return const CommandResult.fail('speech rate limit exceeded').toJson();
      }
      final result = await speak(
        owner: session.owner,
        text: (params['text'] as String).trim(),
        assistant: params['assistant'] == '2' ? 2 : 1,
        chime: params['chime'] == true,
        overlay: params['overlay'] == true,
      );
      if (result.ok) history.add(now);
      if (_session(args) != session) {
        if (result.ok) cancel(session.owner);
        return const CommandResult.fail(
          'Plugin session is no longer active',
        ).toJson();
      }
      return result.toJson();
    }
    if (screensaverModeCommandNames.contains(name)) {
      final modes = screensaverModes;
      if (modes == null) {
        return const CommandResult.fail(
          'KS could not complete this command. The feature may be unavailable.',
        ).toJson();
      }
      if (name == 'getScreensaverMode') {
        return CommandResult.ok(modes.read()).toJson();
      }
      if (name == 'setScreensaverMode') {
        return modes.hold(session.owner, params['mode'] as String)
            ? const CommandResult.ok().toJson()
            : const CommandResult.fail('Unknown screensaver mode').toJson();
      }
      modes.release(session.owner);
      return const CommandResult.ok().toJson();
    }
    if (name == 'getVisionMatch' || name == 'getVoiceMatch') {
      final vision = name == 'getVisionMatch';
      try {
        final result = await commands
            .execute(vision ? 'visionMatchState' : 'voiceMatchState', const {})
            .timeout(const Duration(seconds: 8));
        if (_session(args) != session) {
          return const CommandResult.fail(
            'Plugin session is no longer active',
          ).toJson();
        }
        final state = !result.ok
            ? null
            : vision
            ? visionMatch(result.data)
            : voiceMatch(result.data);
        return state == null
            ? const CommandResult.fail(
                'KS could not complete this command. The feature may be unavailable.',
              ).toJson()
            : CommandResult.ok(state).toJson();
      } catch (_) {
        return const CommandResult.fail(
          'KS command failed or timed out',
        ).toJson();
      }
    }
    if (name == 'getSpeakerPicture') {
      final result = await _speakerPicture();
      return _session(args) != session
          ? const CommandResult.fail(
              'Plugin session is no longer active',
            ).toJson()
          : result.toJson();
    }
    if (name == 'getVoiceText') {
      final text = _voiceText();
      return text == null
          ? const CommandResult.fail(
              'KS could not complete this command. The feature may be unavailable.',
            ).toJson()
          : CommandResult.ok(text).toJson();
    }
    try {
      if (name == 'getCameraViews' ||
          name == 'getDashboards' ||
          name == 'getLauncherApps') {
        final scoped = commands.as('plugin:${session.id}');
        final data = await (switch (name) {
          'getCameraViews' => _cameraViews(scoped),
          'getDashboards' => _dashboards(scoped),
          _ => _launcherApps(scoped),
        }).timeout(const Duration(seconds: 8));
        if (_session(args) != session) {
          return const CommandResult.fail(
            'Plugin session is no longer active',
          ).toJson();
        }
        if (data == null) {
          return const CommandResult.fail(
            'KS could not complete this command. The feature may be unavailable.',
          ).toJson();
        }
        if (utf8.encode(jsonEncode(data)).length > 32768) {
          return const CommandResult.fail(
            'Read response is too large',
          ).toJson();
        }
        return CommandResult.ok(data).toJson();
      }
      final result = await commands
          .as('plugin:${session.id}')
          .execute(
            switch (name) {
              // The room's light (issue #1636): the Home Assistant entity
              // adaptive brightness follows, else the device sensor.
              'getLightLevel' => 'getRoomLight',
              'getHaEntityState' => 'haPluginReadEntity',
              'getVoiceState' => 'voiceStatus',
              'getIntercomState' => 'intercomSensors',
              'getSendspinPlayer' => 'sendspinPlayer',
              'getAlarmState' => 'alarmsStatus',
              'getTimers' => 'timersStatus',
              'launchApp' => 'pluginLaunchApp',
              'openKioskLink' => 'pluginOpenKioskLink',
              _ => _alarmControls[name] ?? _timerControls[name] ?? name,
            },
            name == 'screenOff'
                ? {'prompt': false}
                : _alarmControls.containsKey(name)
                ? {...params, 'source': 'plugin:${session.id}'}
                : _timerControls.containsKey(name)
                ? _timerParams(name, params)
                : Map<String, Object?>.from(params),
          )
          .timeout(const Duration(seconds: 8));
      if (_session(args) != session) {
        return const CommandResult.fail(
          'Plugin session is no longer active',
        ).toJson();
      }
      if (!result.ok) {
        // The alarm commands' reasons are fixed words, safe to pass on.
        if (_alarmControls.containsKey(name) && result.error != null) {
          return CommandResult.fail(result.error).toJson();
        }
        if (_timerControls.containsKey(name) &&
            _timerReasons.contains(result.error)) {
          return CommandResult.fail(result.error).toJson();
        }
        return const CommandResult.fail(
          'KS could not complete this command. The feature may be unavailable.',
        ).toJson();
      }
      if (isControl) {
        // Camera results contain internal state. Controls return only documented
        // scalar outcomes, with state available separately through host.read.
        return CommandResult.ok(switch (name) {
          'nextScreensaverSlide' ||
          'previousScreensaverSlide' => result.data == true,
          // haNavigate reports what happened. A page already on the view
          // counts as arrived.
          'haNavigate' =>
            result.data == 'navigated' || result.data == 'already',
          // The muted state it set. Home Assistant may still be applying it
          // on the dashboard runtime; wakeword.state follows.
          'setWakeWordMuted' => result.data == true,
          _ => null,
        }).toJson();
      }
      Object? data = result.data;
      if (name == 'getHaEntityState') {
        if (data is! Map || data['entityId'] != params['entityId']) {
          return const CommandResult.fail(
            'KS returned an unexpected entity response',
          ).toJson();
        }
        final projected = <String, Object?>{
          for (final key in [
            'entityId',
            'status',
            'state',
            'attributes',
            'lastChanged',
            'lastUpdated',
          ])
            key: data[key],
        };
        if (utf8.encode(jsonEncode(projected)).length > 32768) {
          return const CommandResult.fail(
            'Read response is too large',
          ).toJson();
        }
        return CommandResult.ok(projected).toJson();
      }
      if (name == 'getAlarmState') {
        if (data is! Map) {
          return const CommandResult.fail(
            'KS returned an unexpected read response',
          ).toJson();
        }
        return CommandResult.ok(alarmState(data)).toJson();
      }
      if (name == 'getTimers') {
        if (data is! Map) {
          return const CommandResult.fail(
            'KS returned an unexpected read response',
          ).toJson();
        }
        final state = timersState(data);
        if (utf8.encode(jsonEncode(state)).length > 32768) {
          return const CommandResult.fail(
            'Read response is too large',
          ).toJson();
        }
        return CommandResult.ok(state).toJson();
      }
      if (name == 'getActiveUser') {
        if (data is! Map) {
          return const CommandResult.fail(
            'KS returned an unexpected read response',
          ).toJson();
        }
        return CommandResult.ok(activeUserState(data)).toJson();
      }
      final fields = _fields[name];
      if (fields != null) {
        if (data is! Map) {
          return const CommandResult.fail(
            'KS returned an unexpected read response',
          ).toJson();
        }
        final companion = name == 'getVoiceState' ? _companionState() : null;
        data = {
          for (final key in fields)
            key: switch (key) {
              'companion' => companion != null,
              'state' when companion != null => companion,
              'assistant' => _activeAssistant(
                data['assistant'],
                companion: companion != null,
              ),
              'skinSelected' => _skinSelected(session),
              'overlay' => _overlay(),
              _ => data[key],
            },
        };
        if (data.entries.any((entry) {
          final value = entry.value;
          if (name == 'getDeviceInfo' &&
              (entry.key == 'abis' || entry.key == 'ipv6')) {
            return value != null &&
                !(value is List && value.every((item) => item is String));
          }
          return !_scalar(value);
        })) {
          return const CommandResult.fail(
            'KS returned an unexpected read response',
          ).toJson();
        }
      } else if (!(switch (name) {
        'getBrightness' => data == null || data is num,
        'getVolume' => data is num,
        'getScreensaverDue' => data == null || data is String,
        _ => data is bool,
      })) {
        return const CommandResult.fail(
          'KS returned an unexpected read response',
        ).toJson();
      }
      if (name == 'getDashboardState') {
        final state = data as Map;
        data = DashboardState.fromUrls(
          homeAssistantUrl: state['homeAssistantUrl'],
          startUrl: state['startUrl'],
          currentUrl: state['currentUrl'],
        );
      }
      if (utf8.encode(jsonEncode(data)).length > 32768) {
        return const CommandResult.fail('Read response is too large').toJson();
      }
      return CommandResult.ok(data).toJson();
    } catch (_) {
      return const CommandResult.fail(
        'KS command failed or timed out',
      ).toJson();
    }
  }

  /// Run one Home Assistant websocket command for a plugin. Answers
  /// `{ok: true, data: result}` or `{ok: false, error, data: {code, message}}`.
  Future<Map<String, Object?>> haCall(Map args) async {
    final session = _haSession(args);
    final message = _haMessage(args['message']);
    if (session == null || message == null) return _haRefused(session);
    final result = await ha!.call(session.owner, message);
    if (_session(args) != session) return _haRefused(null);
    return _answer(result, data: result['result']);
  }

  /// Subscribe a plugin to a Home Assistant websocket subscription under
  /// its own key. Events follow as `ha.subscription.KEY`.
  Future<Map<String, Object?>> haSubscribe(Map args) async {
    final session = _haSession(args);
    final message = _haMessage(args['message']);
    final key = args['key'];
    if (session == null || message == null || key is! String) {
      return _haRefused(session);
    }
    final result = await ha!.subscribe(session.owner, key, message);
    if (_session(args) != session) {
      ha!.unsubscribe(session.owner, key);
      return _haRefused(null);
    }
    return _answer(result);
  }

  void haUnsubscribe(Map args) {
    final session = _haSession(args);
    final key = args['key'];
    if (session == null || key is! String) return;
    ha!.unsubscribe(session.owner, key);
    session.ordered.removeWhere((e) => e.key == 'ha.subscription.$key');
    session.orderedDropped.remove('ha.subscription.$key');
  }

  _HostSession? _haSession(Map args) {
    final session = _session(args);
    return session != null && session.canHa && ha != null ? session : null;
  }

  /// A detached copy of the plugin's message, when it is one.
  static Map<String, Object?>? _haMessage(Object? message) =>
      message is Map ? Map<String, Object?>.from(message) : null;

  static Map<String, Object?> _haRefused(_HostSession? session) => _answer({
    'ok': false,
    'error': {
      'code': session == null ? 'not_allowed' : 'invalid_message',
      'message': session == null
          ? 'Home Assistant is not available through this plugin session'
          : 'The message must be a JSON object',
    },
  });

  /// A Home Assistant or Music Assistant answer as the SDK hands it over:
  /// on failure, error reads "code: message" and data keeps both.
  static Map<String, Object?> _answer(
    Map<String, Object?> result, {
    Object? data,
  }) {
    if (result['ok'] == true) return {'ok': true, 'data': data};
    final error = result['error'] is Map
        ? Map<String, Object?>.from(result['error'] as Map)
        : <String, Object?>{'code': 'unknown_error', 'message': ''};
    final message = '${error['message'] ?? ''}';
    return {
      'ok': false,
      'error': message.isEmpty
          ? '${error['code']}'
          : '${error['code']}: $message',
      'data': error,
    };
  }

  /// A subscription's event, queued in order: unlike KS's own state
  /// events, none of these may be merged into the next one.
  void _onHaEvent(String owner, String key, Map<String, Object?> payload) =>
      _queueOrdered(owner, 'ha.subscription.$key', payload, (s) => s.canHa);

  void _queueOrdered(
    String owner,
    String name,
    Map<String, Object?> payload,
    bool Function(_HostSession session) allowed,
  ) {
    for (final session in _sessions.values) {
      if (session.owner != owner || !allowed(session)) continue;
      if (session.ordered.length >= _HostSession.maxOrdered) {
        session.orderedDropped[name] = (session.orderedDropped[name] ?? 0) + 1;
      } else {
        session.ordered.add(
          MapEntry(name, {
            ...payload,
            'time': DateTime.now().toUtc().toIso8601String(),
          }),
        );
      }
      _schedule(session);
    }
  }

  /// Hands a slide step to the plugin whose screensaver is on screen: 1 is
  /// the next slide, -1 the previous. Queued in order, so quick presses each
  /// arrive. False when the plugin does not follow screensaver.slide.
  bool stepScreensaver(String pluginId, int direction) {
    final session = _sessions[pluginId];
    if (_disposed ||
        session == null ||
        !session.subscriptions.contains('screensaver.slide')) {
      return false;
    }
    _queueOrdered(session.owner, 'screensaver.slide', {
      'direction': direction < 0 ? 'previous' : 'next',
    }, (_) => true);
    return true;
  }

  /// Run one Music Assistant command for a plugin. Answers like [haCall].
  Future<Map<String, Object?>> maCall(Map args) async {
    final session = _maSession(args);
    final command = args['command'];
    final params = args['args'];
    if (session == null || command is! String || params is! Map) {
      return _maRefused(session);
    }
    final result = await ma!.call(
      session.owner,
      command,
      Map<String, Object?>.from(params),
    );
    if (_session(args) != session) return _maRefused(null);
    return _answer(result, data: result['result']);
  }

  /// Hear Music Assistant events under a key of the plugin's own. Events
  /// follow as `ma.subscription.KEY`.
  Future<Map<String, Object?>> maSubscribe(Map args) async {
    final session = _maSession(args);
    final filter = args['filter'];
    final key = args['key'];
    if (session == null || filter is! Map || key is! String) {
      return _maRefused(session);
    }
    final result = await ma!.subscribe(
      session.owner,
      key,
      Map<String, Object?>.from(filter),
    );
    if (_session(args) != session) {
      ma!.unsubscribe(session.owner, key);
      return _maRefused(null);
    }
    return _answer(result);
  }

  void maUnsubscribe(Map args) {
    final session = _maSession(args);
    final key = args['key'];
    if (session == null || key is! String) return;
    ma!.unsubscribe(session.owner, key);
    session.ordered.removeWhere((e) => e.key == 'ma.subscription.$key');
    session.orderedDropped.remove('ma.subscription.$key');
  }

  _HostSession? _maSession(Map args) {
    final session = _session(args);
    return session != null && session.canMa && ma != null ? session : null;
  }

  static Map<String, Object?> _maRefused(_HostSession? session) => _answer({
    'ok': false,
    'error': {
      'code': session == null ? 'not_allowed' : 'invalid_message',
      'message': session == null
          ? 'Music Assistant is not available through this plugin session'
          : 'The request needs a command and JSON object args',
    },
  });

  /// A Music Assistant subscription's event, queued in order like Home
  /// Assistant's.
  void _onMaEvent(String owner, String key, Map<String, Object?> payload) =>
      _queueOrdered(owner, 'ma.subscription.$key', payload, (s) => s.canMa);

  /// The kiosk's camera views by name, without servers, streams or
  /// credentials.
  static Future<List<Map<String, Object?>>?> _cameraViews(
    CommandRegistry commands,
  ) async {
    final result = await commands.execute('cameraGetConfig', const {});
    final views = result.ok && result.data is Map
        ? (result.data as Map)['views']
        : null;
    if (views is! List) return null;
    return [
      for (final view in views.whereType<Map>())
        {
          'id': '${view['id']}',
          'name': '${view['name'] ?? ''}',
          'cameraCount': (view['cameraIds'] as List?)?.length ?? 0,
        },
    ];
  }

  /// The launcher apps this kiosk lets a plugin open, for launchApp.
  static Future<List<Map<String, Object?>>?> _launcherApps(
    CommandRegistry commands,
  ) async {
    final result = await commands.execute('pluginLauncherApps', const {});
    if (!result.ok || result.data is! List) return null;
    return [
      for (final app in (result.data as List).whereType<Map>())
        {'package': '${app['package']}', 'label': '${app['label']}'},
    ];
  }

  /// Home Assistant's dashboards and their views, through the same commands
  /// the dashboard picker reads. Each view's path is what haNavigate takes.
  static Future<List<Map<String, Object?>>?> _dashboards(
    CommandRegistry commands,
  ) async {
    final listed = await commands.execute('haListDashboards', const {});
    if (!listed.ok || listed.data is! List) return null;
    final dashboards = [
      for (final d in (listed.data as List).whereType<Map>())
        if ('${d['url_path'] ?? ''}'.isNotEmpty) d,
    ];
    final views = await Future.wait([
      for (final d in dashboards)
        commands.execute('haListDashboardViews', {'url_path': d['url_path']}),
    ]);
    String? icon(Object? value) => value is String ? value : null;
    return [
      for (final (i, d) in dashboards.indexed)
        {
          'urlPath': '${d['url_path']}',
          'title': '${d['title'] ?? d['url_path']}',
          'icon': icon(d['icon']),
          'custom': d['custom'] == true,
          'builtIn': d['builtIn'] == true,
          'native': d['native'] == true,
          'views': [
            if (views[i].ok && views[i].data is List)
              for (final v in (views[i].data as List).whereType<Map>())
                if ('${v['route'] ?? ''}'.isNotEmpty)
                  {
                    'path': '${d['url_path']}/${v['route']}',
                    'title': '${v['title'] ?? v['route']}',
                    'icon': icon(v['icon']),
                    'subview': v['subview'] == true,
                  },
          ],
        },
    ];
  }

  static (String, Map<String, Object?>)? project(
    AppEvent event,
  ) => switch (event) {
    UrlChanged _ => ('browser.state', {}),
    PageChanged _ => ('browser.state', {}),
    SettingChanged e
        when e.key == defs.haUrl.key ||
            e.key == defs.startUrl.key ||
            e.key == defs.navCompassLayout.key =>
      ('browser.state', {}),
    SendspinPlayerChanged e => ('sendspin.player', e.player),
    ScreensaverStateChanged e => ('screensaver.state', {'active': e.active}),
    ScreensaverCountdownChanged e => (
      'screensaver.countdown',
      {'due': e.due?.toUtc().toIso8601String()},
    ),
    ScreensaverViewChanged e => ('screensaver.view', {'view': e.view}),
    ScreenStateChanged e => ('screen.state', {'on': e.on, 'source': e.source}),
    BrightnessChanged e => (
      'screen.brightness',
      {'level': e.level, 'panel': e.panel},
    ),
    AmbientDisplayChanged e => ('screen.ambient', {'on': e.on}),
    PowerChanged e => ('device.power', {'charging': e.charging}),
    NetworkStateChanged e => ('device.network', {'up': e.up}),
    VolumeChanged _ => ('device.volume', {}),
    SettingChanged e
        when e.key == defs.mediaVolume.key ||
            e.key == defs.assistantVolume.key ||
            e.key == defs.intercomVolume.key =>
      ('device.volume', {}),
    RoomLightChanged e => ('device.light', {'lux': e.lux, 'source': e.source}),
    NoiseLevelChanged e => (
      'audio.noise',
      {'available': e.available, 'dbfs': e.dbfs, 'held': e.held},
    ),
    MotionDetected _ => ('detection.motion', {}),
    FaceDetected _ => ('detection.face', {}),
    ProximityDetected e => ('detection.proximity', {'held': e.held}),
    PersonDetected e => ('detection.person', {'held': e.held}),
    PersonSensorChanged e => (
      'detection.presence',
      {'present': e.present, 'people': e.people},
    ),
    VoiceInteractionChanged e => (
      'voice.interaction',
      {'active': e.active, 'source': e.source.name},
    ),
    // This kiosk's own turns. A companion screen's come from
    // [_onCompanionState].
    VoiceSatelliteStateChanged e => (
      'voice.state',
      {
        'state': e.state,
        'companion': false,
        'assistant': e.announcement ? null : e.assistant,
      },
    ),
    IntercomStateChanged e => ('intercom.state', intercomSensors(e.status)),
    AlarmStateChanged e => ('alarm.state', alarmState(e.status)),
    WakeWordStateChanged e => (
      'wakeword.state',
      {'active': e.active, 'listening': e.listening, 'muted': e.muted},
    ),
    WakeWordDetected e => (
      'wakeword.detected',
      {'model': e.model, 'phrase': e.phrase},
    ),
    StopWordDetected _ => ('stopword.detected', {}),
    NavigationViewChanged e => ('navigation.view', e.toJson()),
    CameraViewStateChanged e => (
      'camera.view',
      {
        'active': e.active,
        'viewId': e.viewId,
        'viewName': e.viewName,
        'focusedCameraId': e.focusedCameraId,
      },
    ),
    _ => null,
  };

  /// Whether this session's plugin draws the overlay: the Skin setting of
  /// the assistant on screen picks it. While nothing shows, either
  /// assistant's does.
  bool _skinSelected(_HostSession session) {
    final feed = voice;
    if (feed == null) return false;
    final id = 'plugin:${session.id}';
    final view = feed.view.value;
    if (view.visible) {
      return feed.settings.get(defs.voiceSkinOf(view.assistant)) == id;
    }
    return feed.settings.get(defs.voiceSkin) == id ||
        feed.settings.get(defs.voiceSkin2) == id;
  }

  /// Sends voice.skin to each session whose answer changed. Before the
  /// overlay event of the same change, so a plugin knows it draws by the
  /// time the overlay shows.
  void _onVoiceSkin() {
    for (final session in _sessions.values) {
      if (!session.subscriptions.contains('voice.skin')) continue;
      final selected = _skinSelected(session);
      if (selected == session.skinSelectedSent) continue;
      session.skinSelectedSent = selected;
      session.pending['voice.skin'] = {
        'selected': selected,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  /// The turn's words as the overlay would show them: a line whose
  /// Conversation setting is off is empty.
  Map<String, Object?>? _voiceText() {
    final feed = voice;
    if (feed == null) return null;
    final view = feed.view.value;
    final settings = feed.settings;
    String cap(String text) =>
        text.length > maxVoiceText ? text.substring(0, maxVoiceText) : text;
    return {
      'command': settings.get(defs.voiceShowCommand) ? cap(view.command) : '',
      'answer': settings.get(defs.voiceShowAnswer) ? cap(view.answer) : '',
      'tools': settings.get(defs.voiceShowTools)
          ? [for (final tool in view.tools.take(20)) cap(tool)]
          : const <String>[],
      'streaming': view.streaming,
      'announcement': view.phase == AssistPhase.announcement,
    };
  }

  /// Whether the voice overlay shows, and how: `hidden`, `full` or
  /// `docked`. It shows for a preview and while an answer stays on screen,
  /// when the turn's state already reads idle.
  String _overlay() {
    final view = voice?.view.value;
    if (view == null || !view.visible) return 'hidden';
    return view.docked ? 'docked' : 'full';
  }

  String? _companionState() => voice?.companionState?.call();

  int? _viewAssistant() {
    final current = voice?.view.value;
    if (current == null ||
        !current.visible ||
        current.phase == AssistPhase.announcement) {
      return null;
    }
    return current.assistant == 2 ? 2 : 1;
  }

  int? _activeAssistant(Object? reported, {required bool companion}) {
    if (companion) return _viewAssistant();
    if (reported == 1 || reported == 2) return reported as int;
    return _viewAssistant();
  }

  /// voice.state on a companion screen (issue #2112), which runs no turn of
  /// its own: the state of the turn it shows. Goes out after the overlay
  /// event of the same change, the order a local turn has.
  void _onCompanionState() {
    final companion = _companionState();
    final state = companion ?? 'idle';
    final assistant = companion != null ? _viewAssistant() : null;
    if (state == _companionStateSent && assistant == _companionAssistantSent) {
      return;
    }
    _companionStateSent = state;
    _companionAssistantSent = assistant;
    for (final session in _sessions.values) {
      if (!session.subscriptions.contains('voice.state')) continue;
      session.pending['voice.state'] = {
        'state': state,
        'companion': companion != null,
        'assistant': assistant,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  void _onVoice() {
    _onVoiceLevel();
    _onVoiceSkin();
    final overlay = _overlay();
    if (overlay != _overlaySent) {
      _overlaySent = overlay;
      for (final session in _sessions.values) {
        if (!session.subscriptions.contains('voice.overlay')) continue;
        session.pending['voice.overlay'] = {
          'overlay': overlay,
          'time': DateTime.now().toUtc().toIso8601String(),
        };
        _schedule(session);
      }
    }
    _onCompanionState();
    final text = _voiceText();
    if (text == null) return;
    final value = jsonEncode(text);
    if (value == _voiceTextSent) return;
    _voiceTextSent = value;
    for (final session in _sessions.values) {
      if (!session.canVoiceText ||
          !session.subscriptions.contains('voice.text')) {
        continue;
      }
      session.pending['voice.text'] = {
        ...text,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  Map<String, Object?>? _voiceProfile() {
    final feed = voice;
    if (feed == null) return null;
    return feed.profile?.call() ?? VoiceManager.buildVoiceProfile(feed.settings);
  }

  void _onVoiceProfile() {
    final profile = _voiceProfile();
    if (profile == null) return;
    final encoded = jsonEncode(profile);
    if (encoded == _voiceProfileSent) return;
    _voiceProfileSent = encoded;
    for (final session in _sessions.values) {
      if (!session.canRead ||
          !session.subscriptions.contains('voice.profile')) {
        continue;
      }
      session.pending['voice.profile'] = {
        ...profile,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  /// The Appearance settings a skin follows: Theme, Background (null for
  /// the skin's own), Text size as a factor and Reactive activity bar.
  Map<String, Object?>? _appearance() {
    final settings = voice?.settings;
    if (settings == null) return null;
    final background = settings.get(defs.voiceBackgroundOpacity).toDouble();
    return {
      'theme': settings.get(defs.voiceTheme),
      'background': background < 0 ? null : background.clamp(0, 100) / 100,
      'textScale': settings.get(defs.voiceTextScale).toDouble() / 100,
      'reactive': settings.get(defs.voiceReactiveBar),
    };
  }

  /// The screensaver's look as plugins follow it: the view, whether the
  /// player is on screen and shares it, whether the Clock screensaver
  /// wears its Night mode colors and those colors as ARGB, null outside
  /// Night mode. The card color is the flip clock's alone. A player that
  /// fills the screen hides the face and its Night mode. Beside a shared
  /// player the face stays in sight and keeps it.
  Map<String, Object?>? _screensaverAppearance() {
    final feed = screensaver;
    if (feed == null) return null;
    final view = feed.view.value;
    final nowPlaying = feed.nowPlaying();
    final shared = nowPlaying && feed.nowPlayingShared();
    final night =
        view == 'clock' && feed.night.value && (!nowPlaying || shared);
    final s = feed.settings;
    int color(defs.SettingDef<String> def) =>
        _argb(s.get(def)) ?? _argb(def.defaultValue)!;
    return {
      'view': view,
      'night': night,
      'nowPlaying': nowPlaying,
      'nowPlayingShared': shared,
      'textColor': night ? color(defs.screensaverClockNightColor) : null,
      'backgroundColor': night
          ? color(defs.screensaverClockNightBgColor)
          : null,
      'cardColor': night && s.get(defs.screensaverClockStyle) == 'flip'
          ? color(defs.screensaverClockNightCardColor)
          : null,
      'widgetsHidden': night && s.get(defs.screensaverClockNightHideWidgets),
    };
  }

  /// An opaque ARGB color from an "r,g,b" setting, as the clock face
  /// reads it, or null for a malformed one.
  static int? _argb(String raw) {
    final parts = raw.split(',').map((p) => int.tryParse(p.trim())).toList();
    if (parts.length != 3 || parts.any((p) => p == null)) return null;
    return 0xFF000000 |
        (parts[0]! & 0xFF) << 16 |
        (parts[1]! & 0xFF) << 8 |
        (parts[2]! & 0xFF);
  }

  /// The player Now Playing shows, as plugins read it. `positionMs` is
  /// where the track was at [at], moved on while it plays.
  Map<String, Object?> nowPlayingState([DateTime? at]) {
    final media = player;
    final now = media?.nowPlaying.value;
    String? text(String key) {
      final v = now?[key];
      return v == null || '$v'.isEmpty ? null : '$v';
    }

    int? whole(String key) => (now?[key] as num?)?.round();
    final playing = now?['playing'] == true;
    var position = whole('positionMs');
    final received = whole('receivedAt');
    final duration = whole('durationMs');
    if (position != null && playing && received != null) {
      position += (at ?? DateTime.now()).millisecondsSinceEpoch - received;
      if (duration != null && duration > 0) {
        position = position.clamp(0, duration);
      }
    }
    final name = media?.playerName ?? '';
    return {
      'active': now != null,
      'playing': playing,
      'title': text('title'),
      'artist': text('artist'),
      'album': text('album'),
      'artwork': text('artworkUrl') != null,
      'positionMs': now == null ? null : position,
      'durationMs': duration != null && duration > 0 ? duration : null,
      'volume': now != null && (media?.volumeAvailable ?? false)
          ? media!.volumeLevel
          : null,
      'muted': media?.muted ?? false,
      'playerName': now == null || name.isEmpty ? null : name,
      'commands': [
        for (final c in (now?['supportedCommands'] as List? ?? const [])) '$c',
      ],
    };
  }

  /// A queue item as plugins read it.
  static Map<String, Object?> queueItem(Map row) => {
    'id': '${row['id'] ?? ''}',
    'title': '${row['title'] ?? ''}',
    'artist': '${row['artist'] ?? ''}'.isEmpty ? null : '${row['artist']}',
    'durationMs': (row['durationMs'] as num?)?.round(),
    'current': row['current'] == true,
    'artwork': row['artworkUrl'] != null,
  };

  static const _unavailable = CommandResult.fail(
    'KS could not complete this command. The feature may be unavailable.',
  );

  /// The Home Assistant picture of the person Voice Match placed last, as
  /// base64 bytes, with their id so an answer that comes after the next
  /// command can be told apart.
  Future<CommandResult> _speakerPicture() async {
    try {
      final state = await commands
          .execute('voiceMatchState', const {})
          .timeout(const Duration(seconds: 8));
      final match = state.ok ? voiceMatch(state.data) : null;
      final speaker = match?['speaker'];
      if (speaker is! Map || speaker['picture'] != true) {
        return const CommandResult.fail('There is no picture');
      }
      final loaded = await commands
          .execute('usersPersonPicture', {'person': speaker['person']})
          .timeout(const Duration(seconds: 8));
      final data = loaded.ok && loaded.data is Map
          ? (loaded.data as Map)['data']
          : null;
      if (data is! String || data.isEmpty) {
        return const CommandResult.fail('The picture could not be loaded');
      }
      if (data.length > maxArtworkBytes * 4 ~/ 3 + 4) {
        return const CommandResult.fail('The picture is too large');
      }
      return CommandResult.ok({'id': speaker['id'], 'data': data});
    } catch (_) {
      return const CommandResult.fail('KS command failed or timed out');
    }
  }

  /// The largest artwork getPlayerArtwork sends, in bytes.
  static const maxArtworkBytes = 2 * 1024 * 1024;

  Future<CommandResult> _playerCommand(String name, Map params) async {
    final media = player;
    if (media == null) return _unavailable;
    switch (name) {
      case 'getNowPlaying':
        return CommandResult.ok(nowPlayingState());
      case 'getPlayerQueue':
        final queue = await media.readQueue();
        return CommandResult.ok({
          'available': media.queueAvailable,
          'upNext': queue.upNext,
          // From the playing item on, as Now Playing lists what is next.
          'items': [
            for (final row in queue.items)
              if (row['played'] != true) queueItem(row),
          ],
        });
      case 'getPlayerArtwork':
        final id = params['id'] as String?;
        String? url;
        if (id == null) {
          url = media.nowPlaying.value?['artworkUrl'] as String?;
        } else {
          final rows = media.queue.value.isNotEmpty
              ? media.queue.value
              : (await media.readQueue()).items;
          url =
              rows.where((r) => r['id'] == id).firstOrNull?['artworkUrl']
                  as String?;
        }
        if (url == null || url.isEmpty) {
          return const CommandResult.fail('There is no artwork');
        }
        final bytes = await media.artwork(url);
        if (bytes == null || bytes.isEmpty) {
          return const CommandResult.fail('The artwork could not be loaded');
        }
        if (bytes.length > maxArtworkBytes) {
          return const CommandResult.fail('The artwork is too large');
        }
        return CommandResult.ok({'data': base64Encode(bytes)});
      case 'playQueueItem':
        return await media.playQueueItem(params['id'] as String)
            ? const CommandResult.ok()
            : const CommandResult.fail('The player did not play the item');
      case 'setPlayerVolume':
        if (media.nowPlaying.value == null || !media.volumeAvailable) {
          return const CommandResult.fail('The player takes no volume');
        }
        final percent = num.parse((params['percent'] as String).trim());
        await media.setVolume(percent.round());
        return const CommandResult.ok();
      case 'setPlayerMuted':
        if (media.nowPlaying.value == null) {
          return const CommandResult.fail('Nothing is playing');
        }
        await media.setMuted(params['muted'] == true);
        return const CommandResult.ok();
    }
    return _unavailable;
  }

  String? _nowPlayingSent;
  int? _positionSent;
  DateTime _positionSentAt = DateTime(0);
  bool _playingSent = false;

  /// What plays changed. A position report that only moves on with the
  /// time sends nothing: a seek or a skip does.
  void _onNowPlaying() {
    final at = DateTime.now();
    final state = nowPlayingState(at);
    final position = state['positionMs'] as int?;
    final sig = jsonEncode({...state, 'positionMs': null});
    final expected = _positionSent == null
        ? null
        : _positionSent! +
              (_playingSent
                  ? at.difference(_positionSentAt).inMilliseconds
                  : 0);
    final jumped =
        (position == null) != (expected == null) ||
        (position != null &&
            expected != null &&
            (position - expected).abs() > 2000);
    if (sig == _nowPlayingSent && !jumped) return;
    _nowPlayingSent = sig;
    _positionSent = position;
    _positionSentAt = at;
    _playingSent = state['playing'] == true;
    for (final session in _sessions.values) {
      if (!session.canRead || !session.subscriptions.contains('player.state')) {
        continue;
      }
      session.pending['player.state'] = {
        ...state,
        'time': at.toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  /// Where plugin [id]'s cards are on this kiosk: how many are on its
  /// native dashboards and how many are on screen, in all and for each
  /// of its card keys.
  static Map<String, Object?> cardState(String id) {
    final prefix = 'plugin:$id/';
    final now = pluginCardPresence.state.value;
    final keys = <String>{
      for (final type in dashboardPluginCards.all.map((c) => c.type))
        if (type.startsWith(prefix)) type.substring(prefix.length),
      for (final type in now.keys)
        if (type.startsWith(prefix)) type.substring(prefix.length),
    };
    var placed = 0, shown = 0;
    final cards = <String, Object?>{};
    for (final key in keys.toList()..sort()) {
      final c = now['$prefix$key'];
      placed += c?.placed ?? 0;
      shown += c?.shown ?? 0;
      cards[key] = {'placed': c?.placed ?? 0, 'shown': c?.shown ?? 0};
    }
    return {'placed': placed, 'shown': shown, 'cards': cards};
  }

  /// What plugin [id]'s cards on this kiosk's native dashboards are set
  /// to: for each of its card keys, the settings of every such card a
  /// dashboard holds, as the card's template reads them. A card set to
  /// nothing is an empty map, so a key lists as many as `placed` counts.
  static Map<String, Object?> cardSettings(String id) {
    final prefix = 'plugin:$id/';
    final kept = pluginCardPresence.cards.value;
    return {
      'cards': {
        for (final card in dashboardPluginCards.all)
          if (card.type.startsWith(prefix))
            card.type.substring(prefix.length): [
              for (final config in kept[card.type] ?? const [])
                card.ownSettings(config),
            ],
      },
    };
  }

  final _cardsSent = <String, String>{};
  final _cardSettingsSent = <String, String>{};

  /// A plugin's card was added to a dashboard, removed from one or set to
  /// something else, or a plugin's cards were read. The event names no
  /// settings: a plugin reads them again with getCardSettings.
  void _onCardSettings() {
    for (final session in _sessions.values) {
      if (!session.canRead ||
          !session.subscriptions.contains('cards.settings')) {
        continue;
      }
      final sig = jsonEncode(cardSettings(session.id));
      if (_cardSettingsSent[session.token] == sig) continue;
      _cardSettingsSent[session.token] = sig;
      session.pending['cards.settings'] = {
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  /// A plugin's cards came onto a dashboard or the screen, or left it.
  void _onCards() {
    for (final session in _sessions.values) {
      if (!session.canRead ||
          !session.subscriptions.contains('dashboard.cards')) {
        continue;
      }
      final state = cardState(session.id);
      final sig = jsonEncode(state);
      if (_cardsSent[session.token] == sig) continue;
      _cardsSent[session.token] = sig;
      session.pending['dashboard.cards'] = {
        ...state,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  /// What plugins see of the currently active user profile and role.
  static Map<String, Object?> activeUserState(Map raw) {
    final roleRaw = raw['role'];
    final roleMap = roleRaw is Map ? roleRaw : const <Object?, Object?>{};
    final permsRaw = roleMap['permissions'];
    final permsMap = permsRaw is Map ? permsRaw : const <Object?, Object?>{};
    return {
      'id': '${raw['id'] ?? 'guest'}',
      'name': '${raw['name'] ?? 'Guest'}',
      'isGuest': raw['isGuest'] == true,
      'color': '${raw['color'] ?? '107,114,128'}',
      'personEntity': '${raw['personEntity'] ?? ''}',
      'role': {
        'id': '${roleMap['id'] ?? 'guest'}',
        'name': '${roleMap['name'] ?? 'Guest'}',
        'permissions': {
          for (final e in permsMap.entries)
            if (e.key is String && e.value is bool) '${e.key}': e.value,
        },
      },
    };
  }

  static String? _cleanVersionText(String? raw, [int max = 255]) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return trimmed.length > max ? trimmed.substring(0, max) : trimmed;
  }

  /// Cached app and system image update state without filesystem paths,
  /// custom mirror URLs, installer probes or multi-release notes.
  Map<String, Object?>? _updateState() {
    final feed = updates;
    if (feed == null) return null;
    final appCurrent = _cleanVersionText(feed.appCurrentVersion());
    final appAvailable = _cleanVersionText(feed.appAvailableVersion());
    final appHasUpdate = appAvailable != null;
    final appBusy = feed.appInProgress();
    final sysSupported = feed.systemSupported();
    final sysTitle = sysSupported ? _cleanVersionText(feed.systemTitle()) : null;
    final sysCurrent = sysSupported
        ? _cleanVersionText(feed.systemCurrentVersion())
        : null;
    final sysAvailable = sysSupported
        ? _cleanVersionText(feed.systemAvailableVersion())
        : null;
    final sysBusy = sysSupported && feed.systemInProgress();
    final sysReboot = sysSupported && feed.systemRebootRequired();
    final sysManual = sysSupported && sysAvailable == null && !sysBusy
        ? _cleanVersionText(feed.systemManualVersion())
        : null;
    final sysHasUpdate = sysAvailable != null || sysManual != null;
    return {
      'available': appHasUpdate || sysHasUpdate || sysReboot,
      'app': {
        'currentVersion': appCurrent,
        'availableVersion': appAvailable,
        'available': appHasUpdate,
        'inProgress': appBusy,
      },
      'system': {
        'supported': sysSupported,
        'title': sysTitle,
        'currentVersion': sysCurrent,
        'availableVersion': sysAvailable,
        'manualVersion': sysManual,
        'available': sysHasUpdate,
        'inProgress': sysBusy,
        'rebootRequired': sysReboot,
      },
    };
  }

  void _onUpdateState() {
    final state = _updateState();
    if (state == null) return;
    final encoded = jsonEncode(state);
    if (encoded == _updateStateSent) return;
    _updateStateSent = encoded;
    for (final session in _sessions.values) {
      if (!session.canRead ||
          !session.subscriptions.contains('update.state')) {
        continue;
      }
      session.pending['update.state'] = {
        ...state,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  /// What getCalendars gives, or null without the calendars.
  Map<String, Object?>? _calendars() {
    final feed = calendar;
    if (feed == null) return null;
    final list = feed.filter == null
        ? feed.calendars.value
        : [
            for (final c in feed.calendars.value)
              if (feed.filter!(c)) c,
          ];
    return {
      'calendars': pluginCalendars(list, feed.hidden.value),
    };
  }

  String? _calendarsSent;

  /// A calendar was added, changed, turned off or hidden with its chip.
  /// The calendars carry a list, so they go around the scalar check.
  void _onCalendars() {
    final state = _calendars();
    if (state == null) return;
    final sig = jsonEncode(state);
    if (sig == _calendarsSent) return;
    _calendarsSent = sig;
    if (utf8.encode(sig).length > 30000) return;
    for (final session in _sessions.values) {
      if (!session.canRead ||
          !session.subscriptions.contains('calendars.state')) {
        continue;
      }
      session.pending['calendars.state'] = {
        ...state,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  /// What getTodoLists gives, or null without the lists.
  Map<String, Object?>? _todoLists(List<TodoList>? lists) {
    if (lists == null) return null;
    final filter = todo?.filter;
    final filtered = filter == null
        ? lists
        : [
            for (final l in lists)
              if (filter(l)) l,
          ];
    return {'lists': pluginTodoLists(filtered)};
  }

  String? _todoSent;

  /// A to-do list was added, renamed, recolored, turned off or hidden on
  /// this kiosk, or its count of open items changed.
  void _onTodo() {
    final state = _todoLists(todo?.lists.value);
    if (state == null) return;
    final sig = jsonEncode(state);
    if (sig == _todoSent) return;
    _todoSent = sig;
    if (utf8.encode(sig).length > 30000) return;
    for (final session in _sessions.values) {
      if (!session.canRead || !session.subscriptions.contains('todo.state')) {
        continue;
      }
      session.pending['todo.state'] = {
        ...state,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  String? _queueSent;

  /// The queue changed while a plugin holds it.
  void _onQueue() {
    final media = player;
    if (media == null) return;
    final rows = media.queue.value;
    final sig = jsonEncode([
      media.queueUpNext.value,
      for (final r in rows)
        if (r['played'] != true) [r['id'], r['current']],
    ]);
    if (sig == _queueSent) return;
    _queueSent = sig;
    for (final session in _sessions.values) {
      if (!session.canRead || !session.subscriptions.contains('player.queue')) {
        continue;
      }
      session.pending['player.queue'] = {
        'upNext': media.queueUpNext.value,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  void _onScreensaverAppearance() {
    final appearance = _screensaverAppearance();
    if (appearance == null) return;
    final value = jsonEncode(appearance);
    if (value == _screensaverAppearanceSent) return;
    _screensaverAppearanceSent = value;
    for (final session in _sessions.values) {
      if (!session.subscriptions.contains('screensaver.appearance')) continue;
      session.pending['screensaver.appearance'] = {
        ...appearance,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  /// The level the reactive bar follows: the voice while listening, the
  /// answer while speaking, 0 while the assistant thinks, the wake chime
  /// plays, nothing shows or Reactive activity bar is off.
  double _voiceLevel() {
    final view = voice!.view.value;
    final live =
        voice!.settings.get(defs.voiceReactiveBar) &&
        view.reactive &&
        !view.lingering &&
        const [
          AssistPhase.listening,
          AssistPhase.speaking,
          AssistPhase.announcement,
        ].contains(view.phase);
    final level = voice!.level.value;
    return live && level.isFinite
        ? (level.clamp(0.0, 1.0) * 1000).roundToDouble() / 1000
        : 0;
  }

  void _onVoiceLevel() {
    if (voice == null) return;
    final level = _voiceLevel();
    if (level == _voiceLevelSent) return;
    _voiceLevelSent = level;
    for (final session in _sessions.values) {
      if (!session.subscriptions.contains('voice.level')) continue;
      session.pending['voice.level'] = {
        'level': level,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  void _onEvent(AppEvent event) {
    if (event is NavigationViewChanged) _navigationView = event;
    if (event is SettingChanged) _onVoiceProfile();
    if (event is PluginSpeechChanged) {
      for (final session in _sessions.values) {
        if (session.owner != event.owner ||
            !session.canVoiceSpeak ||
            !session.subscriptions.contains('voice.speech')) {
          continue;
        }
        if (session.ordered.length >= _HostSession.maxOrdered) {
          session.orderedDropped['voice.speech'] =
              (session.orderedDropped['voice.speech'] ?? 0) + 1;
        } else {
          session.ordered.add(
            MapEntry('voice.speech', {
              'id': event.id,
              'assistant': event.assistant,
              'state': event.state,
              if (event.error != null) 'error': event.error,
              'time': DateTime.now().toUtc().toIso8601String(),
            }),
          );
        }
        _schedule(session);
      }
      return;
    }
    // The player's layout changes with no new view, but the screensaver
    // reapplies its view when it does. Goes on to screensaver.view below.
    if (event is ScreensaverViewChanged) _onScreensaverAppearance();
    if ((event is FullscreenViewChanged && event.view == 'nowPlaying') ||
        (event is SettingChanged &&
            (event.key == defs.screensaverClockNightColor.key ||
                event.key == defs.screensaverClockNightBgColor.key ||
                event.key == defs.screensaverClockNightCardColor.key ||
                event.key == defs.screensaverClockNightHideWidgets.key ||
                event.key == defs.screensaverClockStyle.key))) {
      _onScreensaverAppearance();
      return;
    }
    if (event is SettingChanged &&
        (event.key == defs.voiceTheme.key ||
            event.key == defs.voiceBackgroundOpacity.key ||
            event.key == defs.voiceTextScale.key ||
            event.key == defs.voiceReactiveBar.key)) {
      final appearance = _appearance();
      if (appearance == null) return;
      for (final session in _sessions.values) {
        if (!session.subscriptions.contains('voice.appearance')) continue;
        session.pending['voice.appearance'] = {
          ...appearance,
          'time': DateTime.now().toUtc().toIso8601String(),
        };
        _schedule(session);
      }
      if (event.key == defs.voiceReactiveBar.key) _onVoiceLevel();
      return;
    }
    if (event is SettingChanged &&
        (event.key == defs.voiceShowCommand.key ||
            event.key == defs.voiceShowAnswer.key ||
            event.key == defs.voiceShowTools.key)) {
      _onVoice();
      return;
    }
    if (event is SettingChanged && defs.isVoiceSkinSetting(event.key)) {
      _onVoiceSkin();
      return;
    }
    if (event is VisionMatchChanged || event is VoiceMatchChanged) {
      final vision = event is VisionMatchChanged;
      final state = event is VisionMatchChanged
          ? visionMatch(event.state)
          : voiceMatch((event as VoiceMatchChanged).state);
      if (state == null) return;
      final name = vision ? 'vision.match' : 'voice.match';
      for (final session in _sessions.values) {
        if (!(vision ? session.canVisionMatch : session.canVoiceMatch) ||
            !session.subscriptions.contains(name)) {
          continue;
        }
        session.pending[name] = {
          ...state,
          'time': DateTime.now().toUtc().toIso8601String(),
        };
        _schedule(session);
      }
      return;
    }
    // Each arrival and leave counts, so none is merged into the next.
    if (event is FaceArrivalReported) {
      final person = who(event.who);
      if (person == null) return;
      for (final session in _sessions.values) {
        if (!session.canVisionMatch ||
            !session.subscriptions.contains('vision.arrival')) {
          continue;
        }
        if (session.ordered.length >= _HostSession.maxOrdered) {
          session.orderedDropped['vision.arrival'] =
              (session.orderedDropped['vision.arrival'] ?? 0) + 1;
        } else {
          session.ordered.add(
            MapEntry('vision.arrival', {
              'event': event.type,
              'who': person,
              'time': DateTime.now().toUtc().toIso8601String(),
            }),
          );
        }
        _schedule(session);
      }
      return;
    }
    if (event is PluginHaStateChanged) {
      final name = 'ha.entity.${event.entityId}';
      for (final session in _sessions.values) {
        if (session.owner != event.owner ||
            !session.subscriptions.contains(name)) {
          continue;
        }
        if (utf8.encode(jsonEncode(event.data)).length > 30000) continue;
        session.pending[name] = {
          ...event.data,
          'time': DateTime.now().toUtc().toIso8601String(),
        };
        _schedule(session);
      }
      return;
    }
    if (event is UpdateStateChanged || event is SystemUpdateStateChanged) {
      _onUpdateState();
      return;
    }
    if (event is ActiveUserChanged || event is UsersDirectoryChanged) {
      _onCalendars();
      _onTodo();
      unawaited(_pushActiveUser());
      return;
    }
    // The timers carry a list, so they go around the scalar check below.
    if (event is TimersStateChanged) {
      final state = timersState(event.status);
      final signature = _timersSignature(state);
      if (signature == _timersSent) return;
      _timersSent = signature;
      if (utf8.encode(jsonEncode(state)).length > 30000) return;
      for (final session in _sessions.values) {
        if (!session.canRead ||
            !session.subscriptions.contains('timers.state')) {
          continue;
        }
        session.pending['timers.state'] = {
          ...state,
          'time': DateTime.now().toUtc().toIso8601String(),
        };
        _schedule(session);
      }
      return;
    }
    final projected = project(event);
    if (projected == null) return;
    if (projected.$2.values.any((value) => !_scalar(value)) ||
        utf8.encode(jsonEncode(projected.$2)).length > 32000) {
      return;
    }
    // The intercom's status also changes with the roster and each talking
    // flag. Plugins hear only what the sensors would show.
    if (projected.$1 == 'intercom.state') {
      final value = jsonEncode(projected.$2);
      if (value == _intercomSent) return;
      _intercomSent = value;
    }
    // The alarms' status also changes with every edit to the list.
    if (projected.$1 == 'alarm.state') {
      final value = jsonEncode(projected.$2);
      if (value == _alarmSent) return;
      _alarmSent = value;
    }
    for (final session in _sessions.values) {
      if (!session.subscriptions.contains(projected.$1)) continue;
      session.pending[projected.$1] = {
        ...projected.$2,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  Future<void> _pushActiveUser() async {
    if (_disposed) return;
    final result = await commands.execute('getActiveUser', const {});
    if (_disposed || !result.ok || result.data is! Map) return;
    final state = activeUserState(result.data as Map);
    final sig = jsonEncode(state);
    if (sig == _userSent) return;
    _userSent = sig;
    if (utf8.encode(sig).length > 30000) return;
    for (final session in _sessions.values) {
      if (!session.canRead || !session.subscriptions.contains('user.state')) {
        continue;
      }
      session.pending['user.state'] = {
        ...state,
        'time': DateTime.now().toUtc().toIso8601String(),
      };
      _schedule(session);
    }
  }

  void _schedule(_HostSession session) {
    if (session.closed ||
        session.sending ||
        session.timer != null ||
        (session.pending.isEmpty &&
            session.ordered.isEmpty &&
            session.orderedDropped.isEmpty)) {
      return;
    }
    // The voice level alone goes out about 30 times a second, so a skin
    // moves with the voice. Everything else is batched every 100 ms.
    final levelOnly =
        session.ordered.isEmpty &&
        session.orderedDropped.isEmpty &&
        session.pending.keys.every((k) => k == 'voice.level');
    session.timer = Timer(
      Duration(milliseconds: levelOnly ? 33 : 100),
      () async {
        session.timer = null;
        session.sending = true;
        final batch = [
          ...session.pending.entries,
          ...session.ordered,
          // Events that did not fit: the plugin hears how many it missed.
          for (final entry in session.orderedDropped.entries)
            MapEntry(entry.key, {
              'type': 'overflow',
              'dropped': entry.value,
              'time': DateTime.now().toUtc().toIso8601String(),
            }),
        ];
        session.pending.clear();
        session.ordered.clear();
        session.orderedDropped.clear();
        try {
          for (final entry in batch) {
            if (session.closed) break;
            // Unsubscribed while the batch went out. The Android side drops
            // events for ended Home Assistant and Music Assistant
            // subscriptions.
            if (!entry.key.startsWith('ha.subscription.') &&
                !entry.key.startsWith('ma.subscription.') &&
                !session.subscriptions.contains(entry.key)) {
              continue;
            }
            await sendEvent({
              'id': session.id,
              'session': session.token,
              'event': entry.key,
              'payload': entry.value,
            });
          }
        } catch (_) {
          // Stopping the host or plugin can cancel an event delivery.
        } finally {
          session.sending = false;
          _schedule(session);
        }
      },
    );
  }

  Future<void> dispose() async {
    _disposed = true;
    for (final session in _sessions.values) {
      _closeSession(session);
    }
    _sessions.clear();
    voice?.view.removeListener(_onVoice);
    voice?.level.removeListener(_onVoiceLevel);
    voice?.profileChanges?.removeListener(_onVoiceProfile);
    screensaver?.view.removeListener(_onScreensaverAppearance);
    screensaver?.night.removeListener(_onScreensaverAppearance);
    player?.nowPlaying.removeListener(_onNowPlaying);
    player?.queue.removeListener(_onQueue);
    player?.queueUpNext.removeListener(_onQueue);
    pluginCardPresence.state.removeListener(_onCards);
    pluginCardPresence.cards.removeListener(_onCardSettings);
    dashboardPluginCards.removeListener(_onCardSettings);
    calendar?.calendars.removeListener(_onCalendars);
    calendar?.hidden.removeListener(_onCalendars);
    todo?.lists.removeListener(_onTodo);
    for (final session in _sessions.values) {
      player?.releaseQueue(session);
      todo?.unfollow(session);
    }
    await _events.cancel();
  }

  static bool _scalar(Object? value) =>
      value == null ||
      value is String ||
      value is bool ||
      (value is num && value.isFinite);
}

class _HostSession {
  _HostSession(
    this.id,
    this.token,
    this.canRead,
    this.canControl, {
    this.canNoise = false,
    this.canHa = false,
    this.canMa = false,
    this.canVoiceText = false,
    this.canVisionMatch = false,
    this.canVoiceMatch = false,
    this.canVoiceSpeak = false,
    this.canScreensaverMode = false,
    this.canScreensaver = false,
  });

  /// Home Assistant and Music Assistant events waiting for a slow plugin.
  /// Past this the newest are dropped and counted.
  static const maxOrdered = 64;

  final bool canRead;
  final bool canControl;
  final bool canNoise;
  final bool canHa;
  final bool canMa;
  final bool canVoiceText;

  /// vision.match: who Vision Match sees at the kiosk.
  final bool canVisionMatch;

  /// voice.match: who Voice Match placed in the voice turn.
  final bool canVoiceMatch;

  /// voice.speak: host-managed speech in the configured assistant voice.
  final bool canVoiceSpeak;
  final bool canScreensaverMode;

  /// The plugin publishes screensavers, so it may tint the widgets over
  /// its own.
  final bool canScreensaver;
  final String id;
  final String token;
  String get owner => '$id:$token';
  final subscriptions = <String>{};

  /// The last voice.skin answer sent, null before the first.
  bool? skinSelectedSent;
  final pending = <String, Map<String, Object?>>{};
  final ordered = <MapEntry<String, Map<String, Object?>>>[];
  final orderedDropped = <String, int>{};
  Timer? timer;
  bool sending = false;
  bool closed = false;
  void close() {
    closed = true;
    timer?.cancel();
    pending.clear();
    ordered.clear();
    orderedDropped.clear();
    subscriptions.clear();
  }
}
