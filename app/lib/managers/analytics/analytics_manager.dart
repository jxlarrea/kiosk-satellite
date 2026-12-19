import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../alarms/alarm_model.dart';
import '../browser/url_filter.dart';
import '../calendar/calendar_model.dart';
import '../home_assistant/custom_pages.dart';
import '../kiosk/drawer_items.dart';
import '../navigation/compass_layout.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import '../update/update_http_client.dart';
import '../users/user_model.dart';
import '../voice/wake_catalog.dart';
import '../voice_timers/shared_timers_manager.dart';
import '../wake_word/engine.dart';
import 'analytics_scrub.dart';
import 'crash_journal.dart';
import 'usage_counters.dart';

/// Kiosk Satellite Analytics: what the three switches under Settings >
/// Device > Kiosk Satellite Analytics let leave the device, and when.
///
/// One snapshot a day carries the Basic analytics (the device) and Usage
/// (which features are on) parts, each only while its switch is on; a crash
/// the native CrashJournal recorded goes out once, on the next start, while
/// Diagnostics is on. Everything goes to one endpoint over HTTPS with
/// certificates always verified, under a random install id that exists only
/// while at least one switch is on. docs/analytics.md is the contract this
/// class implements; change one and change the other.
class AnalyticsManager extends Manager {
  AnalyticsManager(
    super.bus,
    super.commands,
    super.log,
    this._settings, {
    this.endpoint = defaultEndpoint,
    this.clientFactory = createStrictHttpClient,
    this.firstDelay = const Duration(minutes: 3),
    this.snapshotInterval = const Duration(hours: 24),
    this.tickInterval = const Duration(hours: 1),
    DateTime Function()? now,
    Random? random,
  }) : _now = now ?? DateTime.now,
       _random = random ?? Random.secure();

  static const defaultEndpoint =
      'https://analytics.kiosksatellite.com/v1/report';

  /// The wire format's version, bumped when a field changes meaning.
  static const schema = 1;

  static const _installIdKey = 'analytics_install_id';
  static const _lastSnapshotKey = 'analytics_last_snapshot';
  static const _sentCrashesKey = 'analytics_sent_crashes';

  /// The counts the snapshot being built reports, taken off once it is
  /// sent. Empty when Usage is off or nothing counted applies.
  Map<String, int> _reportedCounts = const {};

  /// How many crashes one tick reports at most: a journal that holds a
  /// history of them trickles out rather than bursting.
  static const crashesPerTick = 3;

  /// How many of the journal's newest reportable entries are ever
  /// candidates. The journal is capped in bytes and can hold more short
  /// entries than the fingerprints remembered below: a kiosk whose journal
  /// held 53 watchdog notes from one bad morning sent them, forgot the
  /// oldest fingerprints as the list rolled, and sent them all again the
  /// next day, seventy reports a day for a week. Anything older than the
  /// newest [crashCandidates] entries is history the journal keeps for the
  /// Logs screen, not a report.
  static const crashCandidates = 40;

  /// How many fingerprints to remember: comfortably more than the
  /// candidates, so a remembered entry stays remembered until it has left
  /// the candidate window.
  static const _rememberedCrashes = 200;
  static const _background = MethodChannel('kiosk_satellite/background');
  static const _brightness = MethodChannel('kiosk_satellite/brightness');

  final SettingsManager _settings;
  final String endpoint;
  final http.Client Function() clientFactory;

  /// How long after start the first snapshot may go: the app has settled,
  /// the network is up, and a device that reboots in a loop never reports.
  final Duration firstDelay;
  final Duration snapshotInterval;
  final Duration tickInterval;
  final DateTime Function() _now;
  final Random _random;

  Timer? _first;
  Timer? _ticker;
  bool _sending = false;

  @override
  String get name => 'analytics';

  bool get basicOn => _settings.get(defs.analyticsBasic);
  bool get usageOn => _settings.get(defs.analyticsUsage);
  bool get diagnosticsOn => _settings.get(defs.analyticsDiagnostics);
  bool get anyOn => basicOn || usageOn || diagnosticsOn;

  /// The random id this install reports under; empty while every switch
  /// is off, since nothing is reported then and nothing should link a
  /// later opt-in to an earlier one.
  String get installId => _settings.internal(_installIdKey);

  /// When the last snapshot went out, null before the first.
  DateTime? get lastSnapshot {
    final raw = int.tryParse(_settings.internal(_lastSnapshotKey));
    return raw == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(raw, isUtc: true);
  }

  @override
  Future<void> init() async {
    bus.on<SettingChanged>().listen((e) {
      if (e.key != defs.analyticsBasic.key &&
          e.key != defs.analyticsUsage.key &&
          e.key != defs.analyticsDiagnostics.key) {
        return;
      }
      if (!anyOn) unawaited(_forget());
    });
    if (!anyOn) await _forget();

    commands.register(
      Command(
        name: 'getAnalyticsReport',
        description:
            'The snapshot Kiosk Satellite Analytics would send right now, '
            'and when the last one went out',
        handler: (_) async {
          // The snapshot first: building it mints the id it reports under.
          final snapshot = await buildSnapshot();
          return CommandResult.ok({
            'installId': installId,
            'lastSnapshot': lastSnapshot?.toIso8601String(),
            'snapshot': snapshot,
          });
        },
      ),
    );
    commands.register(
      Command(
        name: 'sendAnalyticsNow',
        description:
            'Send the analytics snapshot without waiting for the '
            'daily schedule',
        handler: (_) async {
          final sent = await sendSnapshot(force: true);
          return sent
              ? const CommandResult.ok()
              : const CommandResult.fail('not sent');
        },
      ),
    );

    _first = Timer(firstDelay, () {
      unawaited(_tick());
      _ticker = Timer.periodic(tickInterval, (_) => unawaited(_tick()));
    });
  }

  @override
  Future<void> dispose() async {
    _first?.cancel();
    _ticker?.cancel();
  }

  Future<void> _tick() async {
    await sendCrashIfAny();
    await sendSnapshot();
  }

  /// Drop everything that identifies this install. Called when the last
  /// switch goes off, so turning one back on starts a new, unlinked id.
  Future<void> _forget() async {
    await _settings.setInternal(_installIdKey, '');
    await _settings.setInternal(_lastSnapshotKey, '');
    await _settings.setInternal(_sentCrashesKey, '');
  }

  Future<String> _ensureInstallId() async {
    final current = installId;
    if (current.isNotEmpty) return current;
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    final id = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    await _settings.setInternal(_installIdKey, id);
    return id;
  }

  /// Whether a snapshot is due: never sent, or [snapshotInterval] ago.
  bool get snapshotDue {
    final last = lastSnapshot;
    return last == null || _now().toUtc().difference(last) >= snapshotInterval;
  }

  /// Send the daily snapshot if one is due (or [force]), while Basic
  /// analytics or Usage is on. True when the server accepted it.
  Future<bool> sendSnapshot({bool force = false}) async {
    if (!basicOn && !usageOn) return false;
    if (!force && !snapshotDue) return false;
    if (_sending) return false;
    _sending = true;
    try {
      final body = await buildSnapshot();
      if (body == null) return false;
      final outcome = await _post(body);
      final ok = outcome == _Post.sent;
      if (ok) await UsageCounters.consume(_settings, _reportedCounts);
      // A snapshot the receiver refuses for what it holds would be refused
      // again in an hour: the next one waits a day too, and the counts
      // stay for it.
      if (ok || outcome == _Post.refused) {
        await _settings.setInternal(
          _lastSnapshotKey,
          '${_now().toUtc().millisecondsSinceEpoch}',
        );
      }
      return ok;
    } finally {
      _sending = false;
    }
  }

  /// Report the crashes the native journal holds that have not been
  /// reported yet, while Diagnostics is on: each entry once, by
  /// fingerprint. Frame watchdog restarts count (a wedged UI is a failure
  /// nobody asked for); restarts a person or an automation requested do
  /// not. The
  /// journal is left alone: the device manager keeps it for the Logs
  /// screen until the journal trims it, so the remembered fingerprints
  /// are what stop a repeat. True when at least one report went out.
  Future<bool> sendCrashIfAny() async {
    if (!diagnosticsOn) return false;
    final entries = parseCrashJournal(await _readCrashJournal());
    if (entries.isEmpty) return false;
    final sent = _sentCrashes();
    final pending = <(String, CrashEntry)>[];
    var considered = 0;
    for (final e in entries.reversed) {
      if (!e.reportable) continue;
      if (++considered > crashCandidates) break;
      final fp = sha256.convert(utf8.encode(e.text)).toString();
      if (sent.contains(fp)) continue;
      pending.add((fp, e));
      if (pending.length >= crashesPerTick) break;
    }
    if (pending.isEmpty) return false;
    final app = await _appInfo();
    final android = await _androidInfo();
    var any = false;
    Future<void> remember(String fp) async {
      sent.add(fp);
      await _settings.setInternal(
        _sentCrashesKey,
        sent
            .skip(
              sent.length > _rememberedCrashes
                  ? sent.length - _rememberedCrashes
                  : 0,
            )
            .join(','),
      );
    }

    for (final (fp, e) in pending) {
      final text = stripControl(e.text);
      // An entry that was nothing but control characters, or a header with
      // its trace lost to them, says nothing: never looked at again.
      if (CrashEntry(text: text).headline.isEmpty) {
        await remember(fp);
        continue;
      }
      final body = {
        'schema': schema,
        'kind': 'crash',
        'install_id': await _ensureInstallId(),
        'sent_at': _now().toUtc().toIso8601String(),
        // The version that crashed, when the journal says; the running
        // one is only a fallback for a headerless entry.
        'app': {...app, if (e.appVersion != null) 'version': e.appVersion},
        'android': android,
        if (e.recordedAt != null) 'recorded_at': e.recordedAt,
        'cause': e.watchdog ? 'watchdog' : 'exception',
        'crash': clipDiagnostics(scrubDiagnostics(text)),
      };
      final outcome = await _post(body);
      // Offline or the server is down: the next tick tries again.
      if (outcome == _Post.failed) break;
      // Sent, or refused for what it holds, which no retry changes: either
      // way this entry is done, and the ones after it get their turn.
      if (outcome == _Post.sent) any = true;
      await remember(fp);
    }
    return any;
  }

  List<String> _sentCrashes() => [
    for (final fp in _settings.internal(_sentCrashesKey).split(','))
      if (fp.isNotEmpty) fp,
  ];

  /// The snapshot as it would go out now: the parts whose switches are on,
  /// or null when neither is.
  Future<Map<String, Object?>?> buildSnapshot() async {
    if (!basicOn && !usageOn) return null;
    _reportedCounts = const {};
    return {
      'schema': schema,
      'kind': 'snapshot',
      'install_id': await _ensureInstallId(),
      'sent_at': _now().toUtc().toIso8601String(),
      'app': await _appInfo(),
      if (basicOn) 'basic': await _basic(),
      if (usageOn) 'usage': await _usage(),
    };
  }

  /// The device's memory as the box would print it: Android reports what
  /// is left after the kernel and reserved regions take their share, so an
  /// 8 GB tablet says 7.6 GiB and a 12 GB one 11.4. Rounding up to the
  /// next size devices are sold with gives the nominal figure back
  /// without inventing one; past the ladder, the next whole gigabyte.
  /// Null when unknown.
  static double? nominalRamGb(Object? totalBytes) {
    if (totalBytes is! num || totalBytes <= 0) return null;
    final gib = totalBytes / (1024 * 1024 * 1024);
    const ladder = [0.5, 1, 1.5, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64];
    for (final size in ladder) {
      if (gib <= size) return size.toDouble();
    }
    return gib.ceilToDouble();
  }

  Future<Map<String, Object?>> _deviceInfo() async {
    try {
      final r = await commands.execute('getDeviceInfo', const {});
      final data = r.data;
      if (data is Map) return Map<String, Object?>.from(data);
    } catch (_) {}
    return const {};
  }

  Future<Map<String, Object?>> _appInfo() async {
    final d = await _deviceInfo();
    return {
      'version': d['appVersion'] ?? '',
      'build': d['buildNumber'] ?? '',
      'mode': d['buildMode'] ?? (kDebugMode ? 'debug' : 'release'),
    };
  }

  Future<Map<String, Object?>> _androidInfo() async {
    final d = await _deviceInfo();
    return {'version': d['osVersion'] ?? '', 'sdk': d['sdkInt']};
  }

  /// Basic analytics: the device, as docs/analytics.md lists it. No name,
  /// no address, no id of the hardware's own.
  Future<Map<String, Object?>> _basic() async {
    final d = await _deviceInfo();
    final now = _now();
    return {
      'manufacturer': d['manufacturer'] ?? '',
      'model': d['model'] ?? '',
      'android': d['osVersion'] ?? '',
      'sdk': d['sdkInt'],
      'abis': d['abis'] ?? const [],
      'screen': {
        'width': d['screenWidth'],
        'height': d['screenHeight'],
        'density': d['screenDensity'],
      },
      'locale': Platform.localeName,
      'timezone': now.timeZoneName,
      'utc_offset_minutes': now.timeZoneOffset.inMinutes,
      'ram_gb': nominalRamGb(d['ramTotal']),
      // The system WebView the dashboard runs in: a component that
      // updates on its own, so the version says which Chromium the
      // Home Assistant frontend meets on this device.
      'webview': d['webviewPackage'] ?? '',
      'webview_version': d['webviewVersion'] ?? '',
      ...await _brightnessScale(),
    };
  }

  /// The screen brightness range: the one in use, the maximum Android's
  /// constant reports, the one its own conversion takes for full
  /// brightness and the highest value something other than this app wrote.
  /// Some tablets report a maximum their Android does not use, and no
  /// call says which ones, so the models where these disagree are found
  /// here. Left out on a device that does not answer.
  Future<Map<String, Object?>> _brightnessScale() async {
    try {
      final r = await _brightness.invokeMethod<Map<Object?, Object?>>('range');
      if (r == null) return const {};
      return {
        'brightness_min': r['min'],
        'brightness_max': r['max'],
        'brightness_reported_max': r['reportedMax'],
        'brightness_framework_max': r['frameworkMax'],
        'brightness_seen_max': r['seenMax'],
      }..removeWhere((_, v) => v == null);
    } catch (_) {
      return const {};
    }
  }

  /// Usage: which features are on. Booleans, picks, counts and short
  /// catalog names only, never the values behind them (no URLs, names,
  /// entities or credentials).
  Future<Map<String, Object?>> _usage() async {
    final s = _settings;
    final drawer = DrawerItems.decode(s.get(defs.uiDrawerItems));
    final compassLayout = CompassLayout.decode(s.get(defs.navCompassLayout));
    String fleetRole() {
      if (s.get(defs.fleetLeader)) return 'leader';
      if (s.get(defs.fleetLeaderInfo).trim().isNotEmpty) return 'follower';
      return 'none';
    }

    // Gestures: how many mappings, and which trigger and action kinds
    // they use. The kinds are the editor's own vocabulary ('claps',
    // 'screensaver'), never what a mapping points at.
    var mappings = 0;
    final triggers = <String>{};
    final actions = <String>{};
    try {
      final raw = jsonDecode(s.get(defs.gestureMappings));
      if (raw is List) {
        mappings = raw.length;
        for (final m in raw) {
          if (m is! Map) continue;
          final t = m['trigger'];
          final a = m['action'];
          if (t is Map && t['type'] is String) {
            triggers.add(t['type'] as String);
          }
          if (a is Map && a['type'] is String) actions.add(a['type'] as String);
        }
      }
    } catch (_) {}

    // Screensaver widgets: which kinds sit in the corners.
    var widgetCount = 0;
    var upNextTodos = false;
    final widgets = <String>{};
    try {
      final raw = jsonDecode(s.get(defs.screensaverWidgets));
      if (raw is List) {
        widgetCount = raw.length;
        for (final w in raw) {
          if (w is Map && w['type'] is String) widgets.add(w['type'] as String);
          // An Up next widget with Show to-do items on.
          if (w is Map && w['type'] == 'calendar') {
            final config = w['config'];
            if (config is Map && config['todos'] == true) upNextTodos = true;
          }
        }
      }
    } catch (_) {}

    // Camera Streams: how much is configured, as counts. The servers,
    // sources and views themselves carry addresses and names.
    var cameraServers = 0;
    var cameraSources = 0;
    var cameraViews = 0;
    try {
      final raw = jsonDecode(s.get(defs.cameraConfig));
      if (raw is Map) {
        int count(String k) => raw[k] is List ? (raw[k] as List).length : 0;
        cameraServers = count('servers');
        cameraSources = count('cameras');
        cameraViews = count('views');
      }
    } catch (_) {}

    final plugins = await _plugins();
    final echo = await _echoCanceller();

    // What Voice Satellite is listening for and with: the wake word
    // manager's state. Names only; a model name is a catalog label, not
    // the user's audio. A native runtime picks the engine itself, so its
    // Native voice that is off reports nothing: whatever the engine last
    // loaded is not what the kiosk listens for.
    final nativeOn = s.voiceSatelliteOn;
    var wakeEngine = '';
    var wakeWord = '';
    var wakeWord2 = '';
    if (nativeOn) {
      wakeEngine =
          (voiceEngines[s.get(defs.voiceWakeWordEngine)] ??
                  WakeWordEngineType.vsWakeWord)
              .label;
      try {
        final r = await commands.execute('getWakeWordState', const {});
        final data = r.data;
        if (data is Map) {
          final models = data['models'];
          if (models is List) {
            String word(int i) => models.length > i && models[i] is Map
                ? '${(models[i] as Map)['wakeWord'] ?? ''}'
                : '';
            wakeWord = word(0);
            wakeWord2 = word(1);
          }
        }
      } catch (_) {}
    }
    final vs = _voiceSatellite();

    // The native satellite's own settings: switches and picks, and how
    // many custom wake word models the kiosk holds. The speaker the
    // answers play on and Home Assistant's Assistant picks are names, so
    // they read as kinds and a yes or no.
    var customWakeWords = 0;
    var answers = const ['assist', 'assist'];
    if (nativeOn) {
      try {
        final r = await commands.execute('customWakeModels', const {});
        final data = r.data;
        if (data is Map && data['models'] is List) {
          customWakeWords = (data['models'] as List).length;
        }
      } catch (_) {}
      try {
        final r = await commands.execute('voiceStatus', const {});
        final data = r.data;
        if (data is Map && data['answers'] is List) {
          final list = data['answers'] as List;
          if (list.length == 2) answers = [for (final a in list) '$a'];
        }
      } catch (_) {}
    }
    // What answers each wake word: Home Assistant's Assist pipeline or a
    // realtime provider. The second one only counts with a second wake
    // word to answer.
    final answering = [answers[0], if (wakeWord2.isNotEmpty) answers[1]];
    final realtime = {
      for (final a in answering)
        if (a != 'assist') a,
    };
    // How often each one answered since the last snapshot, and how often
    // arbitration settled a wake other kiosks heard too.
    final arbitration = nativeOn && s.get(defs.voiceWakeArbitration);
    final calendars = decodeCalendars(s.get(defs.calendarCalendars));
    final calendarHidden = decodeHidden(s.get(defs.calendarHidden));
    final calendarStatus = calendars.isEmpty
        ? null
        : await commands.execute('calendarStatus', const {});
    final calendarSource =
        calendarStatus != null &&
            calendarStatus.ok &&
            calendarStatus.data is Map
        ? (calendarStatus.data as Map)['source']
        : null;
    // To-do: the lists as Home Assistant has them now, for their counts.
    final todoRead = await commands.execute('todoLists', const {});
    final todoLists = [
      if (todoRead.ok && todoRead.data is Map)
        if ((todoRead.data as Map)['lists'] case final List lists)
          for (final l in lists)
            if (l is Map && l['known'] == true) l,
    ];
    final counts = UsageCounters.read(s);
    // Native dashboards: counts and the kinds of card, as the manager
    // gives them.
    final nd = await commands.execute('nativeDashboardUsage', const {});
    final nativeUsage = nd.ok && nd.data is Map
        ? (nd.data as Map).cast<String, Object?>()
        : const <String, Object?>{};
    final nativeCount = nativeUsage['dashboards'] is int
        ? nativeUsage['dashboards'] as int
        : 0;
    final pages = parseCustomPages(s.get(defs.haCustomPages));
    final rules = parseUrlFilter(s.get(defs.browserUrlFilter));
    final users = decodeUsers(s.get(defs.usersDirectory));
    final roles = decodeRoles(s.get(defs.usersRoles));
    final userPins = decodeUserSecrets(s.get(defs.usersPins));
    final userHaTokens = decodeUserSecrets(s.get(defs.usersHaTokens));
    final userMaTokens = decodeUserSecrets(s.get(defs.usersMaTokens));
    final allowedProfiles = decodeAllowedProfiles(
      s.get(defs.usersAllowedProfiles),
    );
    _reportedCounts = {
      'duraspeed_blocked': counts['duraspeed_blocked'] ?? 0,
      for (final k in pluginActivity) k: counts[k] ?? 0,
      if (users.isNotEmpty) 'users_switches': counts['users_switches'] ?? 0,
      if (pages.isNotEmpty)
        for (final k in ['custom_page_loads', 'custom_page_ha_sockets'])
          k: counts[k] ?? 0,
      if (rules.isNotEmpty)
        'url_filter_blocked': counts['url_filter_blocked'] ?? 0,
      if (calendars.isNotEmpty) 'calendar_opens': counts['calendar_opens'] ?? 0,
      if (todoLists.isNotEmpty)
        for (final k in todoActivity) k: counts[k] ?? 0,
      for (final k in libraryActivity) k: counts[k] ?? 0,
      if (nativeCount > 0)
        for (final k in nativeDashboardActivity) k: counts[k] ?? 0,
      if (nativeOn)
        for (final k in [
          'vs_turns_assist',
          'vs_turns_openai',
          'vs_turns_xai',
          'vs_turns_gemini',
          'vs_turns_vercel',
        ])
          k: counts[k] ?? 0,
      if (arbitration)
        for (final k in ['vs_arbitration_won', 'vs_arbitration_lost'])
          k: counts[k] ?? 0,
      if (nativeOn)
        for (final k in ['timers_started', 'timers_by_hand']) k: counts[k] ?? 0,
      if (s.get(defs.voiceTimersReceive))
        'timers_shared_received': counts['timers_shared_received'] ?? 0,
      if (s.companionScreen)
        'companion_sessions': counts['companion_sessions'] ?? 0,
    };
    // Timers: the switches of Settings > Timers, how many kiosks the timers
    // are shared with and roughly how often timers start, are set by hand
    // or arrive from another kiosk. Never the names of the timers or of the
    // kiosks.
    final timerDisplay = s.get(defs.timersDisplay);
    final timerShare = nativeOn && s.get(defs.voiceTimersShare);
    final timers = <String, Object?>{
      'timers_menu': drawer.shows('timers'),
      // Show timers as: view, pills or none.
      'timers_display': timerDisplay,
      if (timerDisplay == defs.timersDisplayView) ...{
        'timers_show_on_start': s.get(defs.timersShowOnStart),
        'timers_show_before_end': s.get(defs.timersShowBeforeEnd).toInt(),
        'timers_pause_screensaver': s.get(defs.timersPauseScreensaver),
      },
      'timers_view_scale': s.get(defs.timersViewScale).toInt(),
      // Seconds, 0 for Never.
      'timers_silence_after': int.tryParse(s.get(defs.timersSilenceAfter)) ?? 0,
      'timers_dismiss_after': int.tryParse(s.get(defs.timersDismissAfter)) ?? 0,
      'timers_receive': s.get(defs.voiceTimersReceive),
      if (s.get(defs.voiceTimersReceive))
        'timers_shared_received': UsageCounters.bucket(
          _reportedCounts['timers_shared_received'] ?? 0,
        ),
      if (nativeOn) ...{
        'timers_share': timerShare,
        if (timerShare)
          'timers_share_kiosks': SharedTimerTarget.parse(
            s.get(defs.voiceTimersShareWith),
          ).length,
        if (s.get(defs.voiceTimerSpeak))
          'timers_tts': s.get(defs.timersTtsEngine).trim().isEmpty
              ? 'first_available'
              : 'picked',
        for (final k in ['timers_started', 'timers_by_hand'])
          k: UsageCounters.bucket(_reportedCounts[k] ?? 0),
      },
    };
    String pick(String v) => v.trim().isEmpty ? 'default' : v;
    final nativeVoice = <String, Object?>{
      if (nativeOn) ...{
        'vs_muted': s.get(defs.voiceMute),
        'vs_theme': s.get(defs.voiceTheme),
        'vs_wake_word_sensitivity': s.get(defs.voiceWakeWordSensitivity),
        'wake_word_custom': customWakeWords,
        'vs_noise_gate': s.get(defs.voiceNoiseGate),
        'vs_stop_word': s.get(defs.voiceStopWord),
        'vs_seamless_wake': s.get(defs.voiceSeamlessWake),
        'vs_followup': s.get(defs.voiceFollowupDelayMs) > 0,
        'vs_finished_speaking': s.get(defs.voiceHaVadSensitivity),
        'vs_second_assistant': s.get(defs.voiceHaPipeline2).trim().isNotEmpty,
        'vs_tts_output': s.get(defs.voiceTtsOutput).trim().isEmpty
            ? 'device'
            : s.get(defs.voiceTtsOutputMode),
        'vs_wake_sound': s.get(defs.voiceWakeSound),
        'vs_custom_chimes': [
          s.get(defs.voiceChimeWake),
          s.get(defs.voiceChimeDone),
          s.get(defs.voiceChimeError),
          s.get(defs.voiceChimeTimer),
          s.get(defs.voiceChimeAnnounce),
        ].where((c) => c.trim().isNotEmpty).length,
        'vs_reactive_bar': s.get(defs.voiceReactiveBar),
        'vs_show_command': s.get(defs.voiceShowCommand),
        'vs_show_answer': s.get(defs.voiceShowAnswer),
        'vs_show_tools': s.get(defs.voiceShowTools),
        'vs_timer_pills': timerDisplay == defs.timersDisplayPills,
        'vs_timer_speak': s.get(defs.voiceTimerSpeak),
        'vs_overlay_mode': s.get(defs.voiceOverlayMode),
        // Which edge the docked overlay sits on, never its exact place.
        if (s.get(defs.voiceOverlayMode) == 'docked')
          'vs_dock_position': dockEdge(s.get(defs.voiceDockPosition)),
        'vs_answers_1': answers[0],
        if (wakeWord2.isNotEmpty) 'vs_answers_2': answers[1],
        if (realtime.isNotEmpty) ...{
          'vs_realtime_tools': s.get(defs.voiceRealtimeTools),
          'vs_realtime_talk_over': s.get(defs.voiceRealtimeTalkOver),
          'vs_realtime_instructions': s
              .get(defs.voiceRealtimeInstructions)
              .trim()
              .isNotEmpty,
        },
        if (realtime.contains('openai')) ...{
          'vs_realtime_openai_model': pick(
            s.get(defs.voiceRealtimeOpenAiModel),
          ),
          'vs_realtime_openai_voice': pick(
            s.get(defs.voiceRealtimeOpenAiVoice),
          ),
        },
        if (realtime.contains('xai')) ...{
          'vs_realtime_xai_model': pick(s.get(defs.voiceRealtimeXaiModel)),
          'vs_realtime_xai_voice': pick(s.get(defs.voiceRealtimeXaiVoice)),
        },
        if (realtime.contains('gemini')) ...{
          'vs_realtime_gemini_model': pick(
            s.get(defs.voiceRealtimeGeminiModel),
          ),
          'vs_realtime_gemini_voice': pick(
            s.get(defs.voiceRealtimeGeminiVoice),
          ),
        },
        if (realtime.contains('vercel')) ...{
          'vs_realtime_vercel_model': pick(
            s.get(defs.voiceRealtimeVercelModel),
          ),
          'vs_realtime_vercel_voice': pick(
            s.get(defs.voiceRealtimeVercelVoice),
          ),
        },
        'vs_wake_arbitration': arbitration,
        if (arbitration)
          'vs_wake_arbitration_window_ms': s
              .get(defs.voiceWakeArbitrationWindowMs)
              .toInt(),
        for (final e in _reportedCounts.entries)
          if (e.key.startsWith('vs_')) e.key: UsageCounters.bucket(e.value),
      },
    };

    // Alarms: how many the kiosk holds and of what kind, as counts. The
    // times, labels and tone files stay on the kiosk.
    final alarms = decodeAlarms(s.get(defs.alarmsList));

    // Ground Control: the switches, how it was found and what it runs, as
    // the last connection told it. People are a count, never their names,
    // and the address itself stays on the kiosk. Voice Match keys carry
    // their full name, so Vision Match can sit beside them.
    final groundControl = <String, Object?>{
      'gc_enabled': s.get(defs.groundControlEnabled),
    };
    if (s.get(defs.groundControlEnabled)) {
      groundControl['gc_address'] =
          s.get(defs.groundControlAddress).trim().isEmpty ? 'mdns' : 'manual';
      try {
        final r = await commands.execute('groundControlStatus', const {});
        final data = r.data;
        final version = data is Map ? '${data['version'] ?? ''}' : '';
        // Empty until the first connection that got this far.
        if (data is Map && version.isNotEmpty) {
          final model = '${data['model'] ?? ''}';
          groundControl['gc_version'] = version;
          groundControl['gc_ha_app'] = data['haApp'] == true;
          // How it is installed: the HA app, standalone Docker or Python,
          // the architecture, the CUDA image's version (empty for the CPU
          // image) and whether the speaker model runs on the GPU. Left
          // out by a Ground Control that doesn't say.
          final install = data['install'];
          if (install is Map && install['install'] is String) {
            String clip(Object? v) {
              final t = '${v ?? ''}';
              return t.length > 32 ? t.substring(0, 32) : t;
            }

            groundControl['gc_install'] = clip(install['install']);
            groundControl['gc_arch'] = clip(install['arch']);
            groundControl['gc_cuda'] = clip(install['cuda']);
            groundControl['gc_on_gpu'] = install['onGpu'] == true;
            if (install['gpu'] is String) {
              groundControl['gc_gpu'] = clip(install['gpu']);
            }
          }
          final people = data['people'];
          groundControl['gc_people'] = people is List ? people.length : 0;
          // Voice Match's speaker model, picked in Ground Control's own
          // settings: accurate or light.
          groundControl['voice_match_model'] = model.length > 64
              ? model.substring(0, 64)
              : model;
        }
      } catch (_) {}
      final voiceMatch = s.voiceSatelliteOn && s.get(defs.voiceMatchEnabled);
      groundControl['voice_match_enabled'] = voiceMatch;
      if (voiceMatch) {
        final chosen = s.get(defs.voiceMatchPolicy) == 'people';
        final picked = defs
            .decodeVoiceMatchPeople(s.get(defs.voiceMatchPeople))
            .isNotEmpty;
        groundControl['voice_match_policy'] = !chosen
            ? 'anyone'
            : (picked ? 'people' : 'enrolled');
      }
      // Vision Match: the switch, each feature it runs on Ground Control
      // and, with Face Recognition on, the settings that act on faces. A
      // feature under a switch that is off is left out. Who was chosen
      // stays on the kiosk.
      final visionMatch = s.get(defs.visionMatchEnabled);
      groundControl['vision_match_enabled'] = visionMatch;
      if (visionMatch) {
        final faces = s.get(defs.visionMatchFaceDetection);
        groundControl['vision_match_face_detection'] = faces;
        groundControl['vision_match_hand_gestures'] = s.get(
          defs.visionMatchHandGestures,
        );
        if (faces) {
          groundControl['vision_match_presence_sensors'] = s.get(
            defs.visionMatchPresenceSensors,
          );
          final recognition = s.get(defs.visionMatchFaceRecognition);
          groundControl['vision_match_face_recognition'] = recognition;
          if (recognition) {
            groundControl['vision_match_confirm_voices'] =
                voiceMatch && s.get(defs.visionMatchFaceConfirmsVoice);
            groundControl['vision_match_show_arrivals'] = s.get(
              defs.visionMatchShowArrivals,
            );
            groundControl['vision_match_show_actions'] = s.get(
              defs.visionMatchShowActions,
            );
            // anyone or people for Detect faces and Finger gestures for,
            // nobody or people for Skip the PIN for and Disable Lockdown
            // Mode for.
            groundControl['vision_match_screensaver_faces'] = s.get(
              defs.screensaverFaceWho,
            );
            groundControl['vision_match_skip_pin'] = s.get(
              defs.kioskFaceSkipPin,
            );
            final lockdownOff = s.get(defs.lockdownFaceDisable);
            groundControl['vision_match_lockdown_off'] = lockdownOff;
            groundControl['vision_match_lockdown_relock'] =
                lockdownOff == 'people' && s.get(defs.lockdownFaceRelock);
            groundControl['vision_match_finger_gestures'] = s.get(
              defs.gesturesFaceWho,
            );
            groundControl['vision_match_calendar_focus'] = s.get(
              defs.calendarFaceFocus,
            );
            groundControl['vision_match_todo_focus'] = s.get(
              defs.todoFaceFocus,
            );
            groundControl['vision_match_glance_actions'] = s.get(
              defs.screensaverGlanceFaceWho,
            );
            groundControl['vision_match_screensaver_lock'] =
                s.visible(defs.screensaverFaceLock) &&
                s.get(defs.screensaverFaceLock);
          }
        }
      }
    }

    // Who installs updates: Android itself for a device owner, the ADB
    // update helper, Shizuku, or the on-screen confirmation. Shizuku's own
    // state comes along: installed and authorized, installed and waiting,
    // or absent.
    var shizuku = '';
    try {
      final r = await commands.execute('getShizukuState', const {});
      final data = r.data;
      if (data is Map) shizuku = '${data['status'] ?? ''}';
    } catch (_) {}
    var installer = 'confirm';
    var helper = false;
    try {
      final r = await commands.execute('getUpdateInstallerStatus', const {});
      final data = r.data;
      if (data is Map) {
        helper = data['helper'] == 'ready' || data['helper'] == 'busy';
        if (data['nativeSilent'] == true) {
          installer = 'device_owner';
        } else if (helper) {
          installer = 'helper';
        } else if (data['shizukuEnabled'] == true &&
            data['shizukuReady'] == true) {
          installer = 'shizuku';
        }
      }
    } catch (_) {}

    return {
      // A plugin's screensaver counts as 'plugin', without its id.
      'screensaver': !s.get(defs.screensaverEnabled)
          ? 'off'
          : defs.isPluginScreensaver(s.get(defs.screensaverMode))
          ? 'plugin'
          : s.get(defs.screensaverMode),
      'screensaver_schedule': s.get(defs.screensaverScheduleEnabled),
      'glance': s.get(defs.screensaverGlanceEnabled),
      'widgets': widgets.toList()..sort(),
      'widget_count': widgetCount,
      if (widgets.contains('calendar')) 'up_next_todos': upNextTodos,
      'wake_on_motion': s.get(defs.screensaverDismissOnMotion),
      'wake_on_face': s.get(defs.screensaverDismissOnFace),
      'wake_on_person': s.get(defs.screensaverDismissOnPerson),
      'wake_on_proximity': s.get(defs.screensaverDismissOnProximity),
      'voice_satellite': vs.state,
      ..._companion(),
      'native_pipeline': true,
      'wake_word_engine': wakeEngine,
      'wake_word': wakeWord,
      'wake_word_2': wakeWord2,
      'vs_skin': vs.skin,
      ...nativeVoice,
      ...timers,
      ...groundControl,
      // The kiosk's own echo canceller, for everything that listens: the
      // switch, and the engine it actually ran with and why, which can
      // differ from the method picked (Automatic's verdict, or GTCRN
      // unavailable on this CPU).
      'software_echo_cancellation': s.get(defs.micSoftwareEchoCancellation),
      ...echo,
      // MediaTek's DuraSpeed refused the dashboard's renderer since the
      // last report.
      'duraspeed_blocked': (_reportedCounts['duraspeed_blocked'] ?? 0) > 0,
      'clock_vertical':
          s.get(defs.screensaverClockVertical) &&
          ['digital', 'flip'].contains(s.get(defs.screensaverClockStyle)),
      'weather_clock_vertical':
          s.get(defs.screensaverWeatherClock) &&
          s.get(defs.screensaverWeatherClockVertical),
      'clock_night_mode': s.get(defs.screensaverClockNight),
      if (s.get(defs.screensaverClockNight))
        'clock_night_hide_widgets': s.get(
          defs.screensaverClockNightHideWidgets,
        ),
      'alarms': alarms.length,
      'alarms_on': alarms.where((a) => a.on).length,
      'alarms_repeating': alarms.where((a) => a.repeats).length,
      'alarms_sunrise': alarms.where((a) => a.sunrise).length,
      'alarms_menu': drawer.shows('alarms'),
      'alarms_tone': s.get(defs.alarmsTone).trim().isEmpty
          ? 'built_in'
          : 'custom',
      // A string like before the slider, so earlier reports group with it.
      'alarms_snooze_minutes': '${s.get(defs.alarmsSnoozeMinutes).round()}',
      'alarms_silence_after_minutes': s.get(defs.alarmsSilenceAfterMinutes),
      'alarms_sunrise_on_new': s.get(defs.alarmsSunriseOnNew),
      'alarms_sunrise_minutes': s.get(defs.alarmsSunriseMinutes),
      'alarms_skip_minutes': s.get(defs.alarmsSkipMinutes),
      // Calendar: counts and picks only, never the calendars, their names
      // or the people.
      'calendars': calendars.where((c) => c.on).length,
      if (calendars.isNotEmpty) ...{
        'calendars_off': calendars.where((c) => !c.on).length,
        'calendars_hidden': calendars
            .where((c) => c.on && calendarHidden.contains(c.entity))
            .length,
        'calendar_people': calendars.where((c) => c.person.isNotEmpty).length,
        'calendar_custom_colors': calendars
            .where((c) => !calendarPalette.any((p) => p.rgb == c.color))
            .length,
        'calendar_weather': s.get(defs.calendarWeatherEntity).trim().isNotEmpty,
        'calendar_default_view': s.get(defs.calendarDefaultView),
        'calendar_week_start': s.get(defs.calendarWeekStart),
        'calendar_menu': drawer.shows('calendar'),
        'calendar_idle_close_minutes': s.get(defs.calendarIdleCloseMinutes),
        'calendar_source': calendarSource is String
            ? calendarSource
            : 'unknown',
        'calendar_opens': UsageCounters.bucket(
          _reportedCounts['calendar_opens'] ?? 0,
        ),
      },
      // To-do: counts and picks only, never the lists, their names, the
      // people or the items.
      'todo_lists': todoLists
          .where((l) => l['on'] != false && l['hidden'] != true)
          .length,
      if (todoLists.isNotEmpty) ...{
        'todo_lists_off': todoLists.where((l) => l['on'] == false).length,
        'todo_lists_hidden': todoLists
            .where((l) => l['on'] != false && l['hidden'] == true)
            .length,
        'todo_people': todoLists.where((l) => l['person'] is String).length,
        'todo_open_on': s.get(defs.todoOpenOn),
        'todo_sort': s.get(defs.todoSort),
        'todo_show_completed': s.get(defs.todoShowCompleted),
        'todo_add_again': s.get(defs.todoAddAgain),
        'todo_allow_edit': s.get(defs.todoAllowEdit),
        'todo_allow_delete': s.get(defs.todoAllowDelete),
        'todo_menu': drawer.shows('todo'),
        'todo_kiosk_allowed': s.get(defs.kioskAllowTodo),
        'todo_idle_close_minutes': s.get(defs.todoIdleCloseMinutes),
        for (final k in todoActivity)
          k: UsageCounters.bucket(_reportedCounts[k] ?? 0),
      },
      // Music Library: switches and picks, and how often it was opened,
      // played from, searched and steered since the last report. Never
      // what was searched for or played.
      'library_menu': drawer.shows('music_library'),
      'library_source': s.get(defs.librarySource).isEmpty
          ? 'auto'
          : s.get(defs.librarySource),
      'library_now_playing_button': s.get(defs.libraryNowPlayingButton),
      'library_kiosk_allowed': s.get(defs.kioskAllowMusicLibrary),
      'library_idle_close_minutes': s.get(defs.libraryIdleCloseMinutes),
      'library_grid_density': s.get(defs.libraryGridDensity),
      'library_list_view': s.get(defs.libraryListView),
      'library_navigation': s.get(defs.libraryNavigation),
      'library_text_scale': s.get(defs.libraryTextScale).round(),
      'library_square_artwork': s.get(defs.librarySquareArtwork),
      'library_provider_icons': s.get(defs.libraryProviderIcons),
      'library_source_picker': s.get(defs.librarySourcePicker),
      'library_speaker_pill': s.get(defs.librarySpeakerPill),
      'library_album_artists': s.get(defs.libraryAlbumArtists),
      for (final k in libraryActivity)
        k: UsageCounters.bucket(_reportedCounts[k] ?? 0),
      'esphome': s.get(defs.esphomeEnabled),
      'bluetooth_proxy': s.get(defs.btproxyEnabled),
      'gps_sensor': s.get(defs.locationEnabled),
      // The empty pick is the device's own Sendspin player.
      'media_player': !s.get(defs.sendspinEnabled)
          ? 'off'
          : s.get(defs.sendspinPlayerSource).isEmpty
          ? 'device'
          : s.get(defs.sendspinPlayerSource),
      'lyrics': s.get(defs.sendspinLyricsEnabled),
      'sendspin_master_volume': s.get(defs.sendspinMasterVolume),
      'dlna': s.get(defs.dlnaEnabled),
      // The receiver serves only while it is the Media Player pick.
      'airplay':
          s.get(defs.airplayEnabled) &&
          s.get(defs.sendspinPlayerSource).isEmpty &&
          s.get(defs.sendspinPlayer) == 'airplay',
      'device_camera': s.get(defs.cameraEnabled),
      'rtsp_stream': s.get(defs.cameraEnabled) && s.get(defs.cameraRtspEnabled),
      'camera_streams': cameraViews > 0,
      'camera_servers': cameraServers,
      'camera_sources': cameraSources,
      'camera_views': cameraViews,
      'gesture_mappings': mappings,
      'gesture_triggers': triggers.toList()..sort(),
      'gesture_actions': actions.toList()..sort(),
      'kiosk_mode': s.get(defs.kioskEnabled),
      'lockdown': s.get(defs.lockdownEnabled),
      'lockdown_allow_voice': s.get(defs.lockdownAllowVoice),
      // Users & Roles: counts, switches and picks only, never user names,
      // role names, ids, entities, PINs or tokens.
      'users': users.length,
      if (users.isNotEmpty) ...{
        'users_custom_roles': roles
            .where(
              (r) => !const {
                adminRoleId,
                householdRoleId,
                restrictedRoleId,
                guestRoleId,
              }.contains(r.id),
            )
            .length,
        'users_with_pin': users
            .where((u) => (userPins[u.id] ?? '').isNotEmpty)
            .length,
        'users_with_ha_person': users
            .where((u) => u.personEntity.isNotEmpty)
            .length,
        'users_with_ha_token': users
            .where((u) => (userHaTokens[u.id] ?? '').isNotEmpty)
            .length,
        'users_with_ma': users
            .where(
              (u) =>
                  u.musicAssistantUserId.isNotEmpty ||
                  (userMaTokens[u.id] ?? '').isNotEmpty,
            )
            .length,
        'users_with_gc': users
            .where((u) => u.groundControlId.isNotEmpty)
            .length,
        'users_with_dashboard': users
            .where((u) => u.dashboard.isNotEmpty)
            .length,
        'users_private_calendar_todo': users
            .where((u) => u.privateCalendarTodo)
            .length,
        'users_default':
            users.any((u) => u.id == s.get(defs.usersDefaultProfile).trim())
            ? 'user'
            : 'guest',
        'users_allowed_filtered': allowedProfiles.isNotEmpty,
        'users_show_in_drawer': s.get(defs.usersShowInDrawer),
        'users_idle_revert_minutes': s.get(defs.usersIdleRevertMinutes),
        'users_vision_switch': s.get(defs.usersVisionSwitch),
        'users_voice_switch': s.get(defs.usersVoiceSwitch),
        'users_switches': UsageCounters.bucket(
          _reportedCounts['users_switches'] ?? 0,
        ),
      },
      'app_launcher': s.get(defs.launcherEnabled),
      'home_launcher': s.get(defs.homeLauncherEnabled),
      'ha_kiosk_mode': s.get(defs.haKioskMode),
      'dashboard_carousel': s.get(defs.haDashboardCarousel),
      'dashboard_rotation': s.get(defs.haRotationEnabled),
      // Navigation: the style, and with Compass the kinds of view the
      // layout holds, joined by commas (a scalar every server takes).
      // Never the dashboard paths or camera views behind them.
      'navigation': s.get(defs.navStyle),
      'compass_views': s.get(defs.navStyle) == 'compass'
          ? ({
              for (final slot in compassLayout.slots)
                compassLayout.viewAt(slot)!.kind,
            }.toList()..sort()).join(',')
          : '',
      // Native dashboards: how many and of what, the User Interface picks
      // and roughly how often they open, are edited, are made from a
      // template and lose Home Assistant. Never a dashboard's name, path
      // or entities.
      'native_dashboards': nativeCount,
      // In use: one is the kiosk's own screen, or one was opened since
      // the last report. Having some is not the same as using them, as
      // on a fleet member that only receives the shared ones.
      'native_dashboard_in_use':
          nativeCount > 0 &&
          (_nativeDefault(compassLayout) != 'none' ||
              (_reportedCounts['native_dashboard_opens'] ?? 0) > 0),
      if (nativeCount > 0) ...{
        'native_dashboard_views': nativeUsage['views'],
        'native_dashboard_cards': nativeUsage['cards'],
        'native_dashboard_docks': nativeUsage['docks'],
        'native_dashboard_visibility': nativeUsage['visibility'],
        'native_dashboard_card_types': nativeUsage['card_types'],
        'native_dashboard_shared': nativeUsage['shared'],
        'native_dashboard_default': _nativeDefault(compassLayout),
        'native_dashboard_skin': s.get(defs.nativeDashboardsTheme),
        'native_dashboard_background': s.get(defs.nativeDashboardsBackground),
        'native_dashboard_ui_scale': s.get(defs.nativeDashboardsUiScale),
        'native_dashboard_text_scale': s.get(defs.nativeDashboardsTextScale),
        'native_dashboard_haptics': s.get(defs.nativeDashboardsHaptics),
        'native_dashboard_tap_sound': s.get(defs.nativeDashboardsTapSound),
        for (final k in nativeDashboardActivity)
          k: UsageCounters.bucket(_reportedCounts[k] ?? 0),
      },
      // Custom pages: how many, where they live and where the kiosk shows
      // them. Their names and addresses stay on the kiosk.
      'custom_pages': pages.length,
      if (pages.isNotEmpty) ...{
        'custom_pages_local': pages.where((p) => !p.external).length,
        'custom_pages_external': pages.where((p) => p.external).length,
        if (pages.any((p) => p.external))
          'custom_pages_socket': s.get(defs.haCustomPagesSocket),
        'custom_page_start': _customPageStart(pages),
        if (s.get(defs.haRotationEnabled))
          'custom_page_rotation': _rotationPaths().any(isCustomPagePath),
        for (final k in ['custom_page_loads', 'custom_page_ha_sockets'])
          k: UsageCounters.bucket(_reportedCounts[k] ?? 0),
      },
      // URL Filter: how many rules of which kind. The patterns and names
      // stay on the kiosk.
      'url_filter_rules': rules.length,
      if (rules.isNotEmpty) ...{
        'url_filter_allow_rules': rules.where((r) => r.isAllow).length,
        'url_filter_regex_rules': rules.where((r) => r.isRegex).length,
        'url_filter_scopes': {for (final r in rules) r.scope}.toList()..sort(),
        'url_filter_notice': s.get(defs.browserUrlFilterNotice),
        'url_filter_blocked': UsageCounters.bucket(
          _reportedCounts['url_filter_blocked'] ?? 0,
        ),
      },
      'secure_proxy': s.get(defs.secureProxy),
      'opt_disable_suspend': s.get(defs.disableSuspend),
      'opt_freeze_on_screensaver': s.get(defs.freezeOnScreensaver),
      'opt_ws_filter': s.get(defs.wsFilter),
      'opt_pause_dashboard_cameras': s.get(defs.pauseDashboardCameras),
      'opt_auto_reload': s.get(defs.autoReloadOnError),
      'adaptive_brightness': s.get(defs.adaptiveBrightness),
      'intercom': s.get(defs.intercomEnabled),
      'intercom_answer_mode': s.get(defs.intercomAnswerMode),
      'intercom_talk_mode': s.get(defs.intercomTalkMode),
      'intercom_announcements': s.get(defs.intercomAcceptAnnouncements),
      'announcements': s.get(defs.announcementsEnabled),
      'announcements_chime': s.get(defs.announcementsChime),
      'remote_admin': s.get(defs.remoteEnabled),
      'battery_saver': s.get(defs.batterySaverEnabled),
      'fleet_role': fleetRole(),
      'shizuku': shizuku,
      'shizuku_updates': s.get(defs.shizukuInstallUpdates),
      'update_installer': installer,
      'update_helper': helper,
      ...plugins,
      for (final k in pluginActivity)
        k: UsageCounters.bucket(_reportedCounts[k] ?? 0),
      'plugin_screensaver':
          s.get(defs.screensaverEnabled) &&
          defs.isPluginScreensaver(s.get(defs.screensaverMode)),
      'theme': s.get(defs.uiTheme),
    };
  }

  /// Whether the start URL opens one of the custom [pages]: a file under
  /// Home Assistant's /local/ or a page on another server.
  bool _customPageStart(List<CustomPage> pages) {
    final start = _settings.get(defs.startUrl).trim();
    if (Uri.tryParse(start)?.path.startsWith('/local/') ?? false) return true;
    return externalPageNavPath(start, pages) != null;
  }

  /// The navigation paths the dashboard rotation cycles through.
  List<String> _rotationPaths() {
    try {
      final raw = jsonDecode(_settings.get(defs.haRotationDashboards));
      if (raw is List) return [for (final p in raw) '$p'];
    } catch (_) {}
    return const [];
  }

  /// How this kiosk does voice: 'native' (the app's own satellite, turned
  /// on), 'integration' (the Voice Satellite integration in the dashboard)
  /// Companion screens: whether this kiosk is one, whether it is paired
  /// and roughly how many sessions it showed, or how many companion
  /// screens this kiosk has. Never the names or addresses of the kiosks.
  Map<String, Object?> _companion() {
    final s = _settings;
    if (!s.get(defs.voiceEnabled)) return const {};
    if (s.companionScreen) {
      return {
        'companion_screen': true,
        'companion_paired': s.get(defs.voiceCompanionOf).isNotEmpty,
        'companion_sessions': UsageCounters.bucket(
          _reportedCounts['companion_sessions'] ?? 0,
        ),
      };
    }
    var screens = 0;
    try {
      final list = jsonDecode(s.get(defs.voiceCompanionScreens));
      if (list is List) {
        screens = list
            .where((e) => e is Map && e['status'] == 'accepted')
            .length;
      }
    } catch (_) {}
    return {'companion_screen': false, 'companion_screens': screens};
  }

  ({String state, String skin}) _voiceSatellite() {
    final s = _settings;
    return s.get(defs.voiceEnabled)
        // A plugin's skin counts as 'plugin', without its id.
        ? (
            state: 'native',
            skin: defs.isPluginVoiceSkin(s.get(defs.voiceSkin))
                ? 'plugin'
                : s.get(defs.voiceSkin),
          )
        : (state: 'off', skin: '');
  }

  /// Native dashboard use counted since the last snapshot: dashboards
  /// opened, edit sessions on the kiosk and in the remote admin, dashboards
  /// made from a template, exported or imported as files and outages of
  /// Home Assistant seen on one.
  static const nativeDashboardActivity = [
    'native_dashboard_opens',
    'native_dashboard_edits_kiosk',
    'native_dashboard_edits_remote',
    'native_dashboard_from_template',
    'native_dashboard_exports',
    'native_dashboard_imports',
    'native_dashboard_unreachable',
  ];

  /// Where a native dashboard is the kiosk's own: `classic` as Classic
  /// navigation's start page, `compass` in the Compass layout, else `none`.
  String _nativeDefault(CompassLayout layout) {
    final s = _settings;
    if (s.get(defs.navStyle) == 'compass') {
      return layout.slots.any((slot) => layout.viewAt(slot)?.isNative ?? false)
          ? 'compass'
          : 'none';
    }
    return s.get(defs.startUrl).trim().startsWith('ks://dashboard/')
        ? 'classic'
        : 'none';
  }

  /// Music Library use counted since the last snapshot: opens, plays by
  /// source and Play next or Add to queue, tapped or asked for by voice,
  /// typed searches, queue edits from any player and requests through the
  /// music voice blueprint.
  /// What the To-do counters cover since the last report: the view opened,
  /// items checked off and items added on the kiosk's screen. Changes made
  /// by voice or in Home Assistant are not counted.
  static const todoActivity = ['todo_opens', 'todo_checks', 'todo_adds'];

  static const libraryActivity = [
    'library_opens',
    'library_plays_ma',
    'library_plays_ha',
    'library_plays_sonos',
    'library_queue_adds',
    'library_searches',
    'queue_edits',
    'library_voice_requests',
  ];

  /// The echo canceller the capture last ran ('gtcrn' or 'aec3', 'none'
  /// before any capture ran it since the app started) and why, read from
  /// the canceller itself rather than the setting.
  Future<Map<String, Object?>> _echoCanceller() async {
    try {
      final r = await commands.execute('getEchoCancellerState', const {});
      final data = r.data;
      if (r.ok && data is Map) {
        final engine = '${data['engine'] ?? ''}';
        return {
          'echo_canceller': engine.isEmpty ? 'none' : engine,
          if (engine.isNotEmpty) 'echo_canceller_why': '${data['why'] ?? ''}',
        };
      }
    } catch (_) {}
    return const {};
  }

  /// The plugin installs, updates, removals and failed installs people
  /// asked for, counted since the last snapshot (PluginManager.onActivity).
  static const pluginActivity = [
    'plugin_installs_directory',
    'plugin_installs_github',
    'plugin_installs_zip',
    'plugin_updates',
    'plugin_removals',
    'plugin_install_failures',
  ];

  /// What is installed, where it came from and how it is doing. A plugin
  /// is named, by id and version, only when it comes from Community
  /// Plugins: those names are public. Every other plugin, a ZIP or a
  /// private repository, only adds to the counts.
  Future<Map<String, Object?>> _plugins() async {
    var enabled = false;
    var list = <Map>[];
    try {
      final r = await commands.execute('getPluginState', const {});
      final data = r.data;
      if (data is Map) {
        enabled = data['enabled'] == true;
        if (data['plugins'] is List) {
          list = (data['plugins'] as List).whereType<Map>().toList();
        }
      }
    } catch (_) {}
    bool fromRepository(Map p) {
      final source = p['source'];
      return source is Map && source['repository'] is String;
    }

    // Community Plugins' own view of what is installed: listed, from the
    // same repository and whether a newer release waits. Only read when a
    // plugin came from a repository, and null when the list cannot be read.
    Map<String, Map>? listed;
    if (list.any((p) => p['fleetManaged'] != true && fromRepository(p))) {
      try {
        final r = await commands.execute('getPluginDirectory', const {});
        final data = r.data;
        if (r.ok && data is Map && data['plugins'] is List) {
          listed = {
            for (final e in (data['plugins'] as List).whereType<Map>())
              if (e['installed'] == true && e['sameSource'] == true)
                '${e['id']}': e,
          };
        }
      } catch (_) {}
    }
    final sources = {
      'directory': 0,
      'github': 0,
      'zip': 0,
      'fleet': 0,
      'unknown': 0,
    };
    final ids = <String>[];
    final versions = <String>[];
    var updates = 0;
    for (final p in list) {
      final id = '${p['id']}';
      final String kind;
      if (p['fleetManaged'] == true) {
        kind = 'fleet';
      } else if (!fromRepository(p)) {
        kind = 'zip';
      } else if (listed == null) {
        kind = 'unknown';
      } else if (listed.containsKey(id)) {
        kind = 'directory';
      } else {
        kind = 'github';
      }
      sources[kind] = sources[kind]! + 1;
      if (kind != 'directory') continue;
      ids.add(id);
      final pair = '$id@${p['version'] ?? ''}';
      if (pair.length <= 64) versions.add(pair);
      if (listed![id]!['updateAvailable'] == true) updates++;
    }
    bool hasError(Map p) =>
        '${p['error'] ?? ''}'.isNotEmpty || p['statusError'] == true;
    final on = list.where((p) => p['enabled'] == true).toList();
    var menuActions = 0;
    var haActions = 0;
    for (final p in list) {
      final options = p['actionOptions'];
      if (options is! Map) continue;
      for (final o in options.values.whereType<Map>()) {
        if (o['drawer'] == true) menuActions++;
        if (o['homeAssistant'] == true) haActions++;
      }
    }
    return {
      'plugins_enabled': enabled,
      'plugins': list.length,
      'plugin_ids': ids..sort(),
      if (list.isNotEmpty) ...{
        'plugin_versions': versions..sort(),
        'plugins_update_available': updates,
        for (final e in sources.entries)
          e.key == 'unknown'
                  ? 'plugins_source_unknown'
                  : 'plugins_from_${e.key}':
              e.value,
        'plugins_on': on.length,
        'plugins_running': list.where((p) => p['running'] == true).length,
        'plugins_errors': list.where(hasError).length,
        // Switched on with plugins running, yet not running, and no error
        // to say why.
        'plugins_stalled': enabled
            ? on.where((p) => p['running'] != true && !hasError(p)).length
            : 0,
        'plugin_capabilities': {
          for (final p in on)
            for (final c in (p['capabilities'] as List? ?? const []))
              if (c is String && c.isNotEmpty && c.length <= 64) c,
        }.toList()..sort(),
        'plugin_menu_actions': menuActions,
        'plugin_ha_actions': haActions,
      },
    };
  }

  /// The native journal's text, or nothing where there is no journal (a
  /// platform without the bridge answers with an exception).
  Future<String> _readCrashJournal() async {
    try {
      return await _background.invokeMethod<String>('getLastCrash') ?? '';
    } catch (_) {
      return '';
    }
  }

  /// How a report fared: taken, refused for what it holds (a 4xx other
  /// than a timeout or a rate limit), or not delivered.
  Future<_Post> _post(Map<String, Object?> body) async {
    final client = clientFactory();
    try {
      final res = await client
          .post(
            Uri.parse(endpoint),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
      final code = res.statusCode;
      if (code >= 200 && code < 300) {
        log.debug(name, 'sent ${body['kind']} ($code)');
        return _Post.sent;
      }
      log.debug(name, '${body['kind']} refused: HTTP $code');
      return code >= 400 && code < 500 && code != 408 && code != 429
          ? _Post.refused
          : _Post.failed;
    } catch (e) {
      // Offline, DNS-blocked, or the server is down: all fine, and none of
      // them worth more than a debug line. The next tick tries again.
      log.debug(name, '${body['kind']} not sent: $e');
      return _Post.failed;
    } finally {
      client.close();
    }
  }
}

/// The docked overlay's place, an 'x,y' fraction of the screen, as the
/// edge or corner it is nearest to.
@visibleForTesting
String dockEdge(String position) {
  final parts = position.split(',');
  final x = parts.isNotEmpty ? double.tryParse(parts[0].trim()) : null;
  final y = parts.length > 1 ? double.tryParse(parts[1].trim()) : null;
  if (x == null || y == null) return 'bottom';
  String axis(double v, String low, String high) =>
      v <= 1 / 3 ? low : (v >= 2 / 3 ? high : '');
  final v = axis(y, 'top', 'bottom');
  final h = axis(x, 'left', 'right');
  if (v.isEmpty && h.isEmpty) return 'center';
  return [v, h].where((e) => e.isNotEmpty).join('_');
}

enum _Post { sent, refused, failed }
