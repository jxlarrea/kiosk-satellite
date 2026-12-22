import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/locale_dates.dart';
import '../../core/manager.dart';
import '../home_assistant/ha_tts.dart';
import '../music_library/music_pick.dart';
import '../notifications/notification_sounds.dart';
import '../screensaver/screensaver_manager.dart'
    show currentScreensaverScheduleEntry;
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import '../voice/ha_socket.dart';
import 'alarm_model.dart';
import 'alarm_requests.dart';

/// Saving would make a second alarm with the same time and repeat days.
class DuplicateAlarm implements Exception {
  const DuplicateAlarm(this.existing);

  /// The alarm already set for that time.
  final Alarm existing;

  @override
  String toString() => 'an alarm is already set for ${existing.time}';
}

/// Where an alarm stands right now.
enum AlarmPhase { idle, sunrise, ringing, snoozed }

/// What the screens draw from: the phase, the alarms it is about, the
/// ring time, and where it shows.
@immutable
class AlarmStatus {
  const AlarmStatus({
    this.phase = AlarmPhase.idle,
    this.ids = const [],
    this.labels = const [],
    this.at,
    this.snoozedUntil,
    this.takeover,
    this.sunriseStart,
    this.next,
    this.skip,
  });

  final AlarmPhase phase;

  /// The alarms this sunrise, ring or snooze is for; two alarms set to the
  /// same minute ring as one.
  final List<String> ids;
  final List<String> labels;

  /// The ring time the phase is about.
  final DateTime? at;
  final DateTime? snoozedUntil;

  /// The screensaver the alarm shows on (`clock`, `weather_mood` or a
  /// plugin's `plugin:ID:KEY`), or null for the alarm's own full screen
  /// view.
  final String? takeover;
  final DateTime? sunriseStart;

  /// The next ring across every alarm, snoozes included, for the Next
  /// alarm widget and the list.
  final ({String id, DateTime at})? next;

  /// The ring the Clock and Weather Mood screensavers offer to skip: the
  /// next one, inside the Skip button window, and the alarms set to it.
  /// Null outside that window, while a ring or a snooze is going, and
  /// with the window Off.
  final ({List<String> ids, DateTime at})? skip;

  bool get active => phase != AlarmPhase.idle;

  /// The alarm's own view is up: a sunrise or a ring with no takeover.
  bool get ownView =>
      (phase == AlarmPhase.sunrise || phase == AlarmPhase.ringing) &&
      takeover == null;

  Map<String, Object?> toJson() => {
    'phase': phase.name,
    'ids': ids,
    'labels': labels,
    'at': at?.toUtc().toIso8601String(),
    'snoozedUntil': snoozedUntil?.toUtc().toIso8601String(),
    'takeover': takeover,
    'sunriseStart': sunriseStart?.toUtc().toIso8601String(),
    'next': next == null
        ? null
        : {'id': next!.id, 'at': next!.at.toUtc().toIso8601String()},
    'skip': skip == null
        ? null
        : {'ids': skip!.ids, 'at': skip!.at.toUtc().toIso8601String()},
  };

  @override
  bool operator ==(Object other) =>
      other is AlarmStatus &&
      other.phase == phase &&
      listEquals(other.ids, ids) &&
      listEquals(other.labels, labels) &&
      other.at == at &&
      other.snoozedUntil == snoozedUntil &&
      other.takeover == takeover &&
      other.sunriseStart == sunriseStart &&
      other.next?.id == next?.id &&
      other.next?.at == next?.at &&
      listEquals(other.skip?.ids, skip?.ids) &&
      other.skip?.at == skip?.at;

  @override
  int get hashCode => Object.hash(
    phase,
    Object.hashAll(ids),
    at,
    snoozedUntil,
    takeover,
    sunriseStart,
    next?.id,
    next?.at,
    skip?.at,
  );
}

/// The kiosk's own alarms (a Nest Hub style list, ring and sunrise).
///
/// The list lives in `alarms.list`; this manager works out the next ring,
/// asks the native side to wake the device for it, and runs a ring from
/// start to Stop, Snooze or Silence after. It owns what the screens show
/// through [status] and [visible]; the ring itself shows on the Clock or
/// Weather Mood screensaver when that one is chosen and lets alarms take
/// over (the `alarmTakeover` command), on a plugin screensaver published to
/// take alarms, else on the alarm's own view.
class AlarmManager extends Manager {
  AlarmManager(
    super.bus,
    super.commands,
    super.log,
    this._settings, {
    DateTime Function()? clock,
    MethodChannel? channel,
    HaSocket? haSocket,
    this._userName,
    this._tts,
  }) : _clock = clock ?? DateTime.now,
       _channel = channel ?? const MethodChannel('kiosk_satellite/alarms'),
       // ignore: prefer_initializing_formals
       _haSocket = haSocket;

  final SettingsManager _settings;
  final DateTime Function() _clock;
  final MethodChannel _channel;
  final HaSocket? _haSocket;
  final Future<String> Function()? _userName;

  /// Speaks a message in place of Home Assistant, for tests: engine,
  /// language, voice and message in, audio out.
  final Future<Uint8List?> Function(
    String engine,
    String language,
    String voice,
    String message,
  )?
  _tts;

  /// The mode a plugin holds the screensaver on, which wins over the
  /// schedule and the setting. Set by the app container.
  String? Function() screensaverModeOverride = _noOverride;
  static String? _noOverride() => null;

  /// Whether the plugin screensaver behind a mode takes alarms over: it
  /// draws the ring with its Snooze and Stop itself (issue #1794). Set by
  /// the app container.
  bool Function(String mode) screensaverTakesAlarms = _takesNoAlarms;
  static bool _takesNoAlarms(String mode) => false;

  /// The full screen alarm list is up.
  final visible = ValueNotifier<bool>(false);

  /// True while Compass shows this as the view in hand. Compass then
  /// decides when it goes (Return to center), so its own idle close stands
  /// down, and the screensaver starts over it as over a dashboard.
  final compassView = ValueNotifier<bool>(false);

  /// The alarm the list should open on, set just before [visible] by
  /// openAlarms with `alarm: next`. The alarm screen takes it and clears it.
  final focus = ValueNotifier<String?>(null);

  /// The alarms, sorted by time of day, decoded fresh on every change.
  final alarms = ValueNotifier<List<Alarm>>(const []);

  final status = ValueNotifier<AlarmStatus>(const AlarmStatus());

  final _subs = <StreamSubscription<Object?>>[];

  /// Alarms asked for by voice through Home Assistant.
  late final requests = AlarmRequests(_settings, this, clock: _clock);
  Timer? _tick;
  Timer? _precise;
  Timer? _ramp;
  Timer? _silence;

  /// The ring time each alarm last rang (or was stopped during its
  /// sunrise) for, in milliseconds, so a restart or a second check never
  /// rings the same one twice.
  final _handled = <String, int>{};

  /// The rings each alarm is skipped for, in milliseconds. Kept apart from
  /// [_handled], which holds one ring: a skip made just after a ring must
  /// not take that ring's mark away, or the check rings it a second time,
  /// and a second skip must not bring the first one's ring back.
  final _skipped = <String, Set<int>>{};

  /// The ring time, in milliseconds, whose sunrise was ended early by a
  /// touch or [endSunrise]. Its ring still comes, but its sunrise does not
  /// start again on the next check (issue #1878).
  int? _sunriseEnded;
  DateTime? _ringStarted;
  bool _held = false;
  String? _heldSource;
  bool _fullscreen = false;
  bool _brightnessHeld = false;
  bool _stopWordArmed = false;
  bool _previewing = false;
  int? _scheduledRing;
  int? _scheduledWake;

  /// The sunrise brightness climbs from here to full.
  static const _sunriseFloor = 0.02;

  @override
  String get name => 'alarms';

  AlarmStatus get _s => status.value;

  Duration get _snooze => Duration(
    minutes: _settings.get(defs.alarmsSnoozeMinutes).round().clamp(1, 60),
  );

  Duration get _silenceAfter => Duration(
    minutes: int.tryParse(_settings.get(defs.alarmsSilenceAfterMinutes)) ?? 10,
  );

  Duration get _sunriseLength => Duration(
    minutes: int.tryParse(_settings.get(defs.alarmsSunriseMinutes)) ?? 30,
  );

  /// How long before a ring the screensavers offer Skip; zero is Off.
  Duration get _skipWindow => Duration(
    minutes: int.tryParse(_settings.get(defs.alarmsSkipMinutes)) ?? 10,
  );

  @override
  Future<void> init() async {
    _readAlarms();
    _restore();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'alarmFired') unawaited(_check());
      if (call.method == 'ringEnded') _previewing = false;
      return null;
    });
    _registerCommands();
    // Setting an alarm is not idle time: the screensaver waits while the
    // list is up.
    visible.addListener(_syncHold);
    compassView.addListener(_syncHold);
    _subs
      ..add(
        bus.on<SettingChanged>().listen((e) {
          if (e.key == defs.alarmsList.key) {
            _readAlarms();
            unawaited(_check());
          } else if (e.key == defs.alarmsSunriseMinutes.key ||
              e.key == defs.alarmsSilenceAfterMinutes.key ||
              e.key == defs.alarmsSkipMinutes.key) {
            unawaited(_check());
          } else if (e.key == defs.alarmsStopWord.key &&
              _s.phase == AlarmPhase.ringing) {
            unawaited(_armStopWord(true));
          }
        }),
      )
      ..add(
        bus.on<StopWordDetected>().listen((_) {
          if (_s.phase != AlarmPhase.ringing) return;
          // Under Ignore a timer or an answer can still have it listening.
          switch (_settings.get(defs.alarmsStopWord)) {
            case 'ignore':
              break;
            case 'snooze':
              unawaited(snooze(source: 'stop word'));
            default:
              unawaited(stop(source: 'stop word'));
          }
        }),
      )
      ..add(
        // A touch that dismisses a takeover screensaver during the sunrise
        // gives the kiosk back: the glow ends, the ring still comes.
        bus.on<ScreensaverStateChanged>().listen((e) {
          // An abandoned list gives way to the screensaver, as the app
          // launcher does. A Compass view stays under it.
          if (e.active && !compassView.value) visible.value = false;
          if (e.active || _s.takeover == null) return;
          if (_s.phase == AlarmPhase.sunrise) {
            unawaited(endSunrise(source: 'touch'));
          } else if (_s.phase == AlarmPhase.ringing) {
            // Home or back took the screensaver away mid ring: the ring
            // carries on over the alarm's own view.
            status.value = _copy(takeover: () => null);
            unawaited(_hold(native: false));
            _publish();
          }
        }),
      )
      ..add(
        // The schedule, a plugin or a setting put another screensaver up
        // under a sunrise or a ring.
        bus.on<ScreensaverViewChanged>().listen(
          (_) => unawaited(screensaversChanged()),
        ),
      );
    _tick = Timer.periodic(const Duration(seconds: 15), (_) => _check());
    await _check();
  }

  @override
  Future<void> dispose() async {
    _tick?.cancel();
    _precise?.cancel();
    _ramp?.cancel();
    _silence?.cancel();
    for (final sub in _subs) {
      await sub.cancel();
    }
    visible.dispose();
    compassView.dispose();
    focus.dispose();
    alarms.dispose();
    status.dispose();
  }

  bool _listHeld = false;

  void _syncHold() {
    final held = visible.value && !compassView.value;
    if (held == _listHeld) return;
    _listHeld = held;
    unawaited(
      commands.execute('holdScreensaver', {
        'holder': 'alarms',
        'held': _listHeld,
      }),
    );
  }

  // ── The list ──────────────────────────────────────────────────────────

  void _readAlarms() {
    final before = {for (final a in alarms.value) a.id: a};
    alarms.value = sortAlarms(decodeAlarms(_settings.get(defs.alarmsList)));
    // Every change to the list, from any surface, goes to Home Assistant;
    // the first read at start is not a change.
    if (!_listRead) {
      _listRead = true;
      return;
    }
    _gone = {
      for (final a in before.values)
        if (!alarms.value.any((b) => b.id == a.id)) a.id: a,
    };
    for (final alarm in alarms.value) {
      final old = before[alarm.id];
      if (old == null) {
        _alarmEvent('created', [alarm.id]);
      } else if (jsonEncode(old.toJson()) != jsonEncode(alarm.toJson())) {
        _alarmEvent('updated', [alarm.id]);
      }
    }
    if (_gone.isNotEmpty) _alarmEvent('deleted', _gone.keys.toList());
  }

  bool _listRead = false;

  /// The alarms the last change took out of the list, so a ring stopped
  /// by their deletion can still say which alarm it was.
  Map<String, Alarm> _gone = const {};

  /// Puts an alarm change on Home Assistant's bus as
  /// `esphome.kiosk_satellite_alarm`, one event per alarm (issue #765).
  void _alarmEvent(
    String event,
    List<String> ids, [
    Map<String, Object?> extra = const {},
  ]) {
    for (final id in ids) {
      final alarm =
          alarms.value.where((a) => a.id == id).firstOrNull ?? _gone[id];
      bus.publish(
        HaEventRequested('kiosk_satellite_alarm', {
          'event_type': event,
          'alarm_id': id,
          'label': alarm?.label ?? '',
          'time': alarm?.time ?? '',
          'days': [for (final d in alarm?.days ?? const <int>[]) _dayNames[d]],
          'enabled': alarm?.on ?? false,
          ...extra,
        }),
      );
    }
  }

  /// Weekdays as Home Assistant's time condition names them, 0 = Sunday.
  static const _dayNames = ['sun', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat'];

  Future<void> _write(List<Alarm> list) async {
    await _settings.set(defs.alarmsList, encodeAlarms(list));
    _readAlarms();
    _publish();
  }

  /// Another alarm with the same time and the same repeat days, the Nest
  /// Hub's "you already have an alarm set for 7 AM". Two one time alarms
  /// at the same time are the same alarm too, since both ring at the next
  /// time the clock reads it.
  Alarm? duplicateOf(Alarm alarm) {
    final days = alarm.days.toSet();
    for (final other in alarms.value) {
      if (other.id == alarm.id) continue;
      if (other.hour != alarm.hour || other.minute != alarm.minute) continue;
      final otherDays = other.days.toSet();
      if (otherDays.length == days.length && otherDays.containsAll(days)) {
        return other;
      }
    }
    return null;
  }

  /// Saves [alarm] (new when its id is unknown) and returns it as stored.
  /// A one time alarm that is on rings at the next time its clock reads
  /// its time. Throws [DuplicateAlarm] when another alarm already rings at
  /// that time on those days, unless [allowDuplicate] (a switch flipped on
  /// an alarm that already exists).
  Future<Alarm> save(Alarm alarm, {bool allowDuplicate = false}) async {
    if (!allowDuplicate) {
      final other = duplicateOf(alarm);
      if (other != null) throw DuplicateAlarm(other);
    }
    final now = _clock();
    final stored = alarm.on && !alarm.repeats
        ? alarm.copyWith(date: () => onceDate(alarm.hour, alarm.minute, now))
        : alarm.repeats
        ? alarm.copyWith(date: () => null)
        : alarm;
    final list = [...alarms.value];
    final i = list.indexWhere((a) => a.id == stored.id);
    if (i >= 0) {
      list[i] = stored;
    } else {
      list.add(stored);
    }
    // A changed alarm starts afresh from now: a time already behind it is
    // not rung late, so switching an alarm on two minutes after its time
    // waits for the next one. A stale mark from before would swallow the
    // next ring if the new time lands on the old one, so it goes too.
    final behind = lastRing(stored, now);
    if (behind != null) {
      _handled[stored.id] = behind.millisecondsSinceEpoch;
    } else {
      _handled.remove(stored.id);
    }
    _skipped.remove(stored.id);
    await _write(list);
    log.info(name, 'saved ${stored.time} (${stored.id})');
    return stored;
  }

  Future<bool> delete(String id) async {
    final list = [...alarms.value]..removeWhere((a) => a.id == id);
    if (list.length == alarms.value.length) return false;
    _handled.remove(id);
    _skipped.remove(id);
    await _write(list);
    if (_s.ids.contains(id)) await stop(source: 'delete', keepMusic: false);
    log.info(name, 'deleted $id');
    return true;
  }

  Future<bool> setEnabled(String id, bool on) async {
    final alarm = alarms.value.where((a) => a.id == id).firstOrNull;
    if (alarm == null) return false;
    await save(alarm.copyWith(on: on), allowDuplicate: true);
    if (!on && _s.ids.contains(id)) {
      await stop(source: 'turned off', keepMusic: false);
    }
    return true;
  }

  // ── The clock ─────────────────────────────────────────────────────────

  /// One pass of [_check], for tests that move the clock by hand.
  @visibleForTesting
  Future<void> check() => _check();

  /// Everything time driven, in one place: silence a long ring, end a
  /// snooze, ring what is due, start a sunrise, and put the next wake in.
  /// Safe to run any time; the tick, the native wake and every change run
  /// it.
  Future<void> _check() async {
    final now = _clock();
    final phase = _s.phase;
    if (phase == AlarmPhase.ringing) {
      final started = _ringStarted;
      if (started != null && !now.isBefore(started.add(_silenceAfter))) {
        await _finish(
          'silenced after ${_silenceAfter.inMinutes} minutes',
          event: 'silenced',
        );
      }
    } else if (phase == AlarmPhase.snoozed) {
      final until = _s.snoozedUntil;
      if (until != null && !now.isBefore(until)) {
        await _ring(_s.ids, _s.at ?? now, snoozed: true);
      }
    }
    // A skipped ring a day behind is long past its Silence after window.
    final stale = now.millisecondsSinceEpoch - Duration.millisecondsPerDay;
    _skipped.removeWhere((_, rings) {
      rings.removeWhere((at) => at < stale);
      return rings.isEmpty;
    });
    if (_s.phase != AlarmPhase.ringing) {
      final due = <Alarm>[];
      DateTime? dueAt;
      for (final alarm in alarms.value) {
        final at = lastRing(alarm, now);
        if (at == null) continue;
        if (!now.isBefore(at.add(_grace))) continue;
        if (_done(alarm.id, at)) continue;
        if (dueAt == null || at.isAfter(dueAt)) {
          due
            ..clear()
            ..add(alarm);
          dueAt = at;
        } else if (at == dueAt) {
          due.add(alarm);
        }
      }
      if (due.isNotEmpty) {
        await _ring([for (final a in due) a.id], dueAt!);
      } else if (_s.phase == AlarmPhase.idle) {
        await _maybeSunrise(now);
      }
    }
    _publish();
    await _schedule(now);
  }

  /// The next ring of [alarm] that is still to come: one skipped, or
  /// stopped during its sunrise, gives way to the one after.
  DateTime? upcoming(Alarm alarm, DateTime now) {
    var at = nextRing(alarm, now);
    while (at != null && _done(alarm.id, at)) {
      at = nextRing(alarm, at);
    }
    return at;
  }

  /// Whether alarm [id] leaves its coming ring at [at] out: a skip or a
  /// stopped sunrise took it.
  bool leavesOut(String id, DateTime at) => _done(id, at);

  /// Whether the ring of alarm [id] at [at] is dealt with: it rang, its
  /// sunrise was stopped or it was skipped.
  bool _done(String id, DateTime at) {
    final ms = at.millisecondsSinceEpoch;
    return _handled[id] == ms || (_skipped[id]?.contains(ms) ?? false);
  }

  ({Alarm alarm, DateTime at})? _nextOf(Iterable<Alarm> list, DateTime now) {
    ({Alarm alarm, DateTime at})? best;
    for (final alarm in list) {
      final at = upcoming(alarm, now);
      if (at != null && (best == null || at.isBefore(best.at))) {
        best = (alarm: alarm, at: at);
      }
    }
    return best;
  }

  /// How late a ring still counts: a device asleep through the whole
  /// Silence after window skips the alarm rather than ring it late.
  Duration get _grace => _silenceAfter;

  Future<void> _maybeSunrise(DateTime now) async {
    final next = _nextOf([
      for (final a in alarms.value)
        if (a.sunrise) a,
    ], now);
    if (next == null) return;
    final start = next.at.subtract(_sunriseLength);
    if (now.isBefore(start)) return;
    if (_done(next.alarm.id, next.at)) return;
    if (_sunriseEnded == next.at.millisecondsSinceEpoch) return;
    // Every alarm set to that same minute rides the same sunrise.
    final ids = [
      for (final a in alarms.value)
        if (upcoming(a, now) == next.at) a.id,
    ];
    await _startSunrise(ids, next.at, start);
  }

  /// The native wake for the next ring (and a sunrise before it), and a
  /// Dart timer for the same moment so a live process does not wait for
  /// its tick.
  Future<void> _schedule(DateTime now) async {
    final next = _s.next;
    int? ringAt = next?.at.millisecondsSinceEpoch;
    int? wakeAt;
    if (_s.phase == AlarmPhase.idle) {
      final sunrise = _nextOf([
        for (final a in alarms.value)
          if (a.sunrise) a,
      ], now);
      // A sunrise ended early has no start left to wake for, and its past
      // start would arm the check again and again.
      if (sunrise != null &&
          _sunriseEnded != sunrise.at.millisecondsSinceEpoch) {
        wakeAt = sunrise.at.subtract(_sunriseLength).millisecondsSinceEpoch;
      }
    }
    // Skip shows on time rather than on the next tick. Only the Dart timer
    // waits for it: the screensaver that shows it is already up.
    int? skipAt;
    final window = _skipWindow;
    if (_s.phase == AlarmPhase.idle && window > Duration.zero) {
      final ring = _nextOf(alarms.value, now);
      final at = ring?.at.subtract(window);
      if (at != null && at.isAfter(now)) skipAt = at.millisecondsSinceEpoch;
    }
    if (_s.phase == AlarmPhase.ringing) {
      final silenceAt = _ringStarted?.add(_silenceAfter);
      _arm(silenceAt, now);
    } else {
      final soonest = [
        ?ringAt,
        ?wakeAt,
        ?skipAt,
      ].fold<int?>(null, (a, b) => a == null || b < a ? b : a);
      _arm(
        soonest == null ? null : DateTime.fromMillisecondsSinceEpoch(soonest),
        now,
      );
    }
    if (ringAt == _scheduledRing && wakeAt == _scheduledWake) return;
    _scheduledRing = ringAt;
    _scheduledWake = wakeAt;
    try {
      await _channel.invokeMethod('schedule', {
        'ringAt': ringAt,
        'wakeAt': wakeAt,
      });
    } on MissingPluginException {
      // Not Android (tests): the Dart timers carry it.
    } catch (e) {
      log.warn(name, 'could not schedule the next alarm: $e');
    }
  }

  void _arm(DateTime? at, DateTime now) {
    _precise?.cancel();
    _precise = null;
    if (at == null) return;
    final wait = at.difference(now);
    // The tick covers anything further out; a long Timer only drifts.
    if (wait > const Duration(minutes: 1)) return;
    _precise = Timer(
      wait.isNegative ? Duration.zero : wait + const Duration(milliseconds: 50),
      () => _check(),
    );
  }

  // ── Sunrise ───────────────────────────────────────────────────────────

  /// How often the brightness moves during a sunrise of [length]: about 60
  /// steps over the whole sunrise, so a 1 minute one climbs every second
  /// instead of in seven jumps. Never slower than every 10 seconds, the
  /// pace of a sunrise of 10 minutes or more.
  @visibleForTesting
  static Duration sunriseStep(Duration length) =>
      Duration(seconds: (length.inSeconds ~/ 60).clamp(1, 10));

  Future<void> _startSunrise(
    List<String> ids,
    DateTime at,
    DateTime start,
  ) async {
    final takeover = _takeoverMode();
    log.info(
      name,
      'sunrise started, ringing at ${_hm(at)} (${_describe(ids)})'
      '${takeover == null ? '' : ' on the $takeover screensaver'}',
    );
    status.value = AlarmStatus(
      phase: AlarmPhase.sunrise,
      ids: ids,
      labels: _labels(ids),
      at: at,
      takeover: takeover,
      sunriseStart: start,
      next: _s.next,
    );
    _alarmEvent('sunrise', ids);
    // The takeover is read again from here on: the screensaver can change
    // under these waits and hand the alarm back to its own view.
    await _comeForward();
    await _hold(native: _s.takeover != null);
    await _setFullscreen(true);
    if (_s.takeover != null && !await _takeover('sunrise')) {
      status.value = _copy(takeover: () => null);
      await _hold(native: false);
    }
    _startRamp();
    _persist();
    _publish();
  }

  void _startRamp() {
    _ramp?.cancel();
    Future<void> step() async {
      final s = _s;
      final start = s.sunriseStart;
      final at = s.at;
      if (start == null || at == null) return;
      final span = at.difference(start).inMilliseconds;
      final done = _clock().difference(start).inMilliseconds;
      final t = span <= 0 ? 1.0 : (done / span).clamp(0.0, 1.0);
      await _brightness(_sunriseFloor + (1 - _sunriseFloor) * t);
    }

    unawaited(step());
    final start = _s.sunriseStart;
    final at = _s.at;
    final length = start == null || at == null
        ? _sunriseLength
        : at.difference(start);
    _ramp = Timer.periodic(sunriseStep(length), (_) {
      if (_s.phase != AlarmPhase.sunrise) {
        _ramp?.cancel();
        return;
      }
      unawaited(step());
    });
  }

  /// End the sunrise going and keep its ring: the glow and the brightness
  /// hand back and the alarm rings at its time. A touch that dismisses a
  /// takeover screensaver does this, and plugins can (issue #1878).
  Future<bool> endSunrise({String source = 'button'}) async {
    final s = _s;
    if (s.phase != AlarmPhase.sunrise || s.at == null) return false;
    log.info(name, 'sunrise ended ($source); the alarm still rings');
    _sunriseEnded = s.at!.millisecondsSinceEpoch;
    _ramp?.cancel();
    await _brightness(null);
    await _release();
    status.value = AlarmStatus(next: _s.next);
    _persist();
    _publish();
    await _schedule(_clock());
    return true;
  }

  // ── Ringing ───────────────────────────────────────────────────────────

  Future<void> _ring(
    List<String> ids,
    DateTime at, {
    bool snoozed = false,
  }) async {
    final known = [
      for (final id in ids)
        if (alarms.value.any((a) => a.id == id)) id,
    ];
    if (known.isEmpty) {
      await _finish('its alarm is gone');
      return;
    }
    final fromSunrise =
        _s.phase == AlarmPhase.sunrise && listEquals(_s.ids, known);
    final takeover = fromSunrise ? _s.takeover : _takeoverMode();
    for (final id in known) {
      _handled[id] = at.millisecondsSinceEpoch;
    }
    await _spend(known);
    _ringStarted = _clock();
    log.info(
      name,
      '${snoozed ? 'ringing again' : 'ringing'}: ${_describe(known)}'
      '${takeover == null ? '' : ' on the $takeover screensaver'}',
    );
    status.value = AlarmStatus(
      phase: AlarmPhase.ringing,
      ids: known,
      labels: _labels(known),
      at: at,
      takeover: takeover,
      next: _s.next,
    );
    _alarmEvent('ringing', known);
    visible.value = false;
    // The takeover is read again from here on: the screensaver can change
    // under these waits and hand the alarm back to its own view.
    await _comeForward();
    await _hold(native: _s.takeover != null);
    await _setFullscreen(true);
    if (_s.takeover != null && !await _takeover('ringing')) {
      status.value = _copy(takeover: () => null);
      await _hold(native: false);
    }
    // A sunrise leaves the panel at full; a plain ring keeps the level the
    // kiosk had.
    if (!fromSunrise) {
      _ramp?.cancel();
    } else {
      _ramp?.cancel();
      await _brightness(1);
    }
    final alarm = alarms.value.firstWhere((a) => a.id == known.first);
    final gen = ++_ringGen;
    if (alarm.musicWith(defaultMusic) case final music?) {
      // The music can take a few seconds to start on its speaker; the
      // screen and the stop word work meanwhile, and the tone rings if it
      // does not start.
      _previewing = false;
      await _armStopWord(true);
      _persist();
      _publish();
      unawaited(_ringMusic(alarm, music, at, gen));
      return;
    }
    await _ringTone(alarm, at, gen);
    _previewing = false;
    await _armStopWord(true);
    _persist();
    _publish();
  }

  /// The Alarm music default, null for none.
  MusicPick? get defaultMusic {
    final raw = _settings.get(defs.alarmsMusic).trim();
    if (raw.isEmpty) return null;
    try {
      return MusicPick.fromJson(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  /// Whether the alarm's music plays, or is starting: a quiet stops it.
  bool _music = false;

  /// The alarm whose music is playing now, so Stop can read its Keep
  /// playing choice.
  String? _musicAlarmId;

  /// True when the last quiet left the music playing, so a late
  /// musicPickStart return never stops it afterwards.
  bool _musicKept = false;

  /// The ring whose music started last. A start that finishes after a
  /// newer ring began its own leaves that one alone.
  int _musicGen = -1;

  /// Whether [alarm] leaves its music playing when stopped.
  bool keepsMusicPlaying(Alarm alarm) =>
      alarm.keepMusic ?? _settings.get(defs.alarmsKeepMusic);

  bool get _shouldKeepMusic {
    if (!_music || _s.phase != AlarmPhase.ringing) return false;
    final id = _musicAlarmId;
    final alarm = id == null
        ? null
        : alarms.value.where((a) => a.id == id).firstOrNull;
    return alarm != null && keepsMusicPlaying(alarm);
  }

  /// Play the alarm's music on its speaker at the alarm volume, repeating
  /// until stopped. The alarm's tone rings when it cannot play.
  Future<void> _ringMusic(
    Alarm alarm,
    MusicPick music,
    DateTime at,
    int gen,
  ) async {
    _music = true;
    _musicAlarmId = alarm.id;
    _musicKept = false;
    _musicGen = gen;
    final result = await commands.execute('musicPickStart', {
      'pick': music.toJson(),
      'owner': 'alarm',
      'volume': (_settings.get(defs.alarmsVolume) * 100).round(),
      'repeat': true,
      // The music eases in the way the tone does.
      'easeMs': easesIn(alarm) ? _easeMs : 0,
    });
    if (gen != _ringGen || _s.phase != AlarmPhase.ringing) {
      // Stopped or snoozed while the music started. A newer ring that
      // started its own music keeps it, and a stop that kept it leaves it
      // playing.
      if (result.ok && _musicGen == gen && !_musicKept) {
        await commands.execute('musicPickStop', const {'owner': 'alarm'});
      }
      return;
    }
    if (result.ok) {
      log.info(
        name,
        'ringing with music: ${music.item?.title ?? music.random?.name}',
      );
      return;
    }
    _music = false;
    _musicAlarmId = null;
    log.warn(
      name,
      'the alarm music did not play (${result.error}), ringing the tone',
    );
    await _ringTone(alarm, at, gen);
  }

  /// Ring [alarm]'s tone on this device, with its phrase between the
  /// rings.
  Future<void> _ringTone(Alarm alarm, DateTime at, int gen) async {
    final path = await _tonePath(alarm.tone);
    if (gen != _ringGen) return;
    var rang = false;
    try {
      rang =
          await _channel.invokeMethod<bool>('ring', {
            'path': path,
            'volume': _settings.get(defs.alarmsVolume).toDouble(),
            'loop': true,
            'easeMs': easesIn(alarm) ? _easeMs : 0,
          }) ??
          false;
    } on MissingPluginException {
      rang = true;
    } catch (e) {
      log.warn(name, 'ring failed: $e');
    }
    if (!rang) log.warn(name, 'the alarm tone did not play ($path)');
    final speaker = [
      for (final id in _s.ids) ...alarms.value.where((a) => a.id == id),
    ].where((a) => a.speak).firstOrNull;
    if (rang && speaker != null) unawaited(_speakRing(speaker, at, gen));
  }

  // ── Speech and ease in ────────────────────────────────────────────────

  /// Bumped by every ring and every quiet, so a phrase that comes back
  /// from Home Assistant after Stop or Snooze is dropped.
  int _ringGen = 0;

  /// Made phrases on disk by their words and voice, so a snooze's second
  /// ring does not ask Home Assistant again.
  final _phrases = <String, String>{};

  /// Whether [alarm] starts quiet and grows to the alarm volume.
  bool easesIn(Alarm alarm) => alarm.ease ?? _settings.get(defs.alarmsEaseIn);

  int get _easeMs =>
      (_settings.get(defs.alarmsEaseInSeconds).toDouble() * 1000).round();

  /// The phrase [alarm] fills in: its own or the default.
  String _template(Alarm alarm) =>
      alarm.phrase.isEmpty ? _settings.get(defs.alarmsPhrase) : alarm.phrase;

  /// What [alarm] says ringing at [at], in the device's language. [userName]
  /// fills {name}.
  String phraseFor(Alarm alarm, DateTime at, {String userName = ''}) =>
      fillAlarmPhrase(
        _template(alarm),
        label: alarm.label,
        name: userName,
        time: _spokenTime(at),
        hour: _spokenHour(at),
        minute: '${at.minute}',
        date: _safeFormat((l) => DateFormat.yMMMMd(l), at),
        day: _safeFormat((l) => DateFormat.EEEE(l), at),
        dayOfMonth: '${at.day}',
        month: _safeFormat((l) => DateFormat.MMMM(l), at),
        year: '${at.year}',
      );

  /// [phraseFor] with the Home Assistant user's name, asked for only when
  /// the phrase uses it.
  Future<String> spokenPhrase(Alarm alarm, DateTime at) async => phraseFor(
    alarm,
    at,
    userName: _template(alarm).contains('{name}') ? await _askUserName() : '',
  );

  /// Who the kiosk's token belongs to, or blank when Home Assistant does
  /// not say in time: the phrase then goes without the name.
  Future<String> _askUserName() async {
    try {
      return await (_userName ?? _haUserName)().timeout(
        const Duration(seconds: 5),
      );
    } catch (e) {
      log.warn(name, 'no Home Assistant user name for the phrase: $e');
      return '';
    }
  }

  /// A socket for this one question, so a kiosk that never says {name}
  /// holds no connection for it.
  Future<String> _haUserName() async {
    final shared = _haSocket;
    if (shared != null) {
      final user = await shared.request({'type': 'auth/current_user'});
      return user is Map ? '${user['name'] ?? ''}' : '';
    }
    final socket = HaSocket(
      baseUrl: () => _settings.get(defs.haUrl),
      token: () => _settings.get(defs.haToken),
    );
    try {
      final user = await socket.request({'type': 'auth/current_user'});
      return user is Map ? '${user['name'] ?? ''}' : '';
    } finally {
      await socket.close();
    }
  }

  bool get _use24h => _settings.get(defs.alarmsClock24h);

  /// The time on the clock Settings > Alarms > 24-hour clock picks: 19:00,
  /// or 7:00 PM.
  String _spokenTime(DateTime at) {
    String out;
    try {
      out = (_use24h ? DateFormat.Hm() : twelveHourFormat()).format(at);
    } catch (_) {
      out = DateFormat(_use24h ? 'HH:mm' : 'h:mm a', 'en_US').format(at);
    }
    return _plainSpaces(out);
  }

  /// The hour the way {time} reads it, so 7 at 19:00 on an AM/PM clock.
  String _spokenHour(DateTime at) {
    if (_use24h) return '${at.hour}';
    final hour = at.hour % 12;
    return '${hour == 0 ? 12 : hour}';
  }

  /// Plain spaces: intl puts a narrow no-break one before AM, which a
  /// text to speech engine may read out or trip on.
  static String _safeFormat(DateFormat Function(String?) make, DateTime t) {
    String out;
    try {
      out = make(null).format(t);
    } catch (_) {
      out = make('en_US').format(t);
    }
    return _plainSpaces(out);
  }

  static String _plainSpaces(String s) =>
      s.replaceAll(RegExp('[\u00a0\u202f]'), ' ');

  /// Has Home Assistant say the phrase and hands the audio to the ring,
  /// which plays it after every second pass of the tone. The tone rings
  /// from the first second either way: a slow or missing Home Assistant
  /// only costs the words.
  Future<void> _speakRing(Alarm alarm, DateTime at, int gen) async {
    final text = await spokenPhrase(alarm, at);
    if (text.isEmpty) return;
    final path = await _phraseFile(text);
    if (path == null) return;
    if (gen != _ringGen || _s.phase != AlarmPhase.ringing) return;
    log.info(name, 'speaking "$text" between the rings');
    try {
      await _channel.invokeMethod('speech', {'path': path});
    } on MissingPluginException {
      // Tests.
    } catch (e) {
      log.warn(name, 'could not add the phrase: $e');
    }
  }

  /// How long after a ring, snooze or sunrise ends [say] still speaks, so
  /// a confirmation like "Alarm off" lands after Stop.
  static const sayGrace = Duration(seconds: 30);

  /// The longest text [say] takes.
  static const sayMaxLength = 250;

  /// When the last ring, snooze or sunrise ended, for [sayGrace].
  DateTime? _endedAt;

  /// The quietest [say] plays in percent, the same floor as the alarm
  /// volume.
  static const sayMinPercent = 5;

  /// Say [text] once in the Alarms voice, for a plugin that confirms a
  /// snooze or a stop (issue #1585). Only around an alarm: during a sunrise
  /// or a snooze, and up to [sayGrace] after one ends. A ringing alarm
  /// refuses it: the ring would drown the words. It plays at the alarm
  /// volume, or at [percent] when that is quieter, so a "Snooze 2" can be
  /// soft. Null when it plays, else why not.
  Future<String?> say(
    String text, {
    num? percent,
    String source = 'command',
  }) async {
    final words = text.trim();
    if (words.isEmpty || words.length > sayMaxLength) {
      return 'the text must be 1 to $sayMaxLength characters';
    }
    if (percent != null && (percent < sayMinPercent || percent > 100)) {
      return 'the percent must be $sayMinPercent to 100';
    }
    String? refused() {
      if (_s.phase == AlarmPhase.ringing) return 'an alarm is ringing';
      final ended = _endedAt;
      if (!_s.active &&
          (ended == null || _clock().difference(ended) > sayGrace)) {
        return 'no alarm is going';
      }
      return null;
    }

    final early = refused();
    if (early != null) return early;
    final path = await _phraseFile(words);
    if (path == null) return 'Home Assistant did not speak the text';
    // A snooze can end while Home Assistant speaks.
    final late = refused();
    if (late != null) return late;
    final alarm = _settings.get(defs.alarmsVolume).toDouble();
    final level = percent == null ? alarm : math.min(alarm, percent / 100);
    log.info(name, 'saying "$words" at ${(level * 100).round()}% ($source)');
    try {
      final played =
          await _channel.invokeMethod<bool>('ring', {
            'path': path,
            'volume': level,
            'loop': false,
          }) ??
          false;
      _previewing = false;
      return played ? null : 'the text did not play';
    } on MissingPluginException {
      return null;
    } catch (e) {
      log.warn(name, 'could not say the text: $e');
      return 'the text did not play';
    }
  }

  /// Has Home Assistant speak [text] in the Alarms voice and keeps the
  /// audio on disk, or null when it could not.
  Future<String?> _phraseFile(String text) async {
    final engine = _settings.get(defs.alarmsTtsEngine).trim();
    // A language or voice only goes with an engine picked by name.
    final language = engine.isEmpty
        ? ''
        : _settings.get(defs.alarmsTtsLanguage).trim();
    final voice = engine.isEmpty
        ? ''
        : _settings.get(defs.alarmsTtsVoice).trim();
    // Kept per voice too: a new voice must not ring with the old one.
    final key = '$engine|$language|$voice|$text';
    var path = _phrases[key];
    if (path == null || !File(path).existsSync()) {
      final tts = _tts;
      final audio = tts != null
          ? await tts(engine, language, voice, text)
          : await haSpeak(
              base: _settings.get(defs.haUrl),
              token: _settings.get(defs.haToken),
              engine: engine,
              language: language,
              voice: voice,
              message: text,
            );
      if (audio == null) {
        log.warn(name, 'Home Assistant did not speak "$text"');
        return null;
      }
      try {
        final dir = await getTemporaryDirectory();
        final file = File(
          '${dir.path}/ks_alarm_phrase_${key.hashCode.toUnsigned(32)}',
        );
        await file.writeAsBytes(audio, flush: true);
        path = file.path;
        _phrases[key] = path;
      } catch (e) {
        log.warn(name, 'could not keep the phrase: $e');
        return null;
      }
    }
    return path;
  }

  /// A one time alarm is spent once it rings, or once its sunrise is
  /// stopped: it stays in the list, off.
  Future<void> _spend(List<String> ids) async {
    final spent = [
      for (final a in alarms.value)
        if (ids.contains(a.id) && !a.repeats && a.on) a.id,
    ];
    if (spent.isEmpty) return;
    await _settings.set(
      defs.alarmsList,
      encodeAlarms([
        for (final a in alarms.value)
          spent.contains(a.id) ? a.copyWith(on: false, date: () => null) : a,
      ]),
    );
    _readAlarms();
  }

  /// Snooze the ring for the snooze length.
  Future<bool> snooze({String source = 'button'}) async {
    if (_s.phase != AlarmPhase.ringing) return false;
    final until = _clock().add(_snooze);
    log.info(name, 'snoozed until ${_hm(until)} ($source)');
    await _quiet();
    status.value = AlarmStatus(
      phase: AlarmPhase.snoozed,
      ids: _s.ids,
      labels: _s.labels,
      at: _s.at,
      snoozedUntil: until,
      next: _s.next,
    );
    _alarmEvent('snoozed', _s.ids, {
      'snoozed_until': until.toUtc().toIso8601String(),
    });
    _persist();
    _publish();
    await _schedule(_clock());
    return true;
  }

  /// Stop whatever the alarm is doing: a ring, a snooze or a sunrise. A
  /// sunrise stopped ends that alarm for its ring too.
  Future<bool> stop({String source = 'button', bool keepMusic = true}) async {
    final s = _s;
    if (!s.active) return false;
    if (s.phase == AlarmPhase.sunrise && s.at != null) {
      for (final id in s.ids) {
        _handled[id] = s.at!.millisecondsSinceEpoch;
      }
      await _spend(s.ids);
    }
    await _finish(
      'stopped ($source)',
      event: 'stopped',
      keepMusic: keepMusic && _shouldKeepMusic,
    );
    return true;
  }

  /// Skip the next ring, and every alarm set to the same minute: a
  /// repeating alarm rings again on its next day, a one time alarm turns
  /// off. A sunrise going for that ring ends too. Nothing to skip while a
  /// ring or a snooze is going, which Stop ends instead.
  Future<bool> skip({String source = 'button'}) async {
    final now = _clock();
    final List<String> ids;
    final DateTime at;
    if (_s.phase == AlarmPhase.sunrise && _s.at != null) {
      ids = _s.ids;
      at = _s.at!;
    } else if (_s.phase == AlarmPhase.idle) {
      final next = _nextOf(alarms.value, now);
      if (next == null) return false;
      ids = _ringingAt(next.at, now);
      at = next.at;
    } else {
      return false;
    }
    for (final id in ids) {
      (_skipped[id] ??= {}).add(at.millisecondsSinceEpoch);
    }
    await _spend(ids);
    if (_s.phase == AlarmPhase.sunrise) {
      await _finish('skipped ($source)', event: 'skipped');
      return true;
    }
    log.info(name, '${_describe(ids)}: skipped the ${_hm(at)} ring ($source)');
    _alarmEvent('skipped', ids);
    _persist();
    _publish();
    await _schedule(_clock());
    return true;
  }

  /// Skip the next ring of the alarm [id] and of no other, one set to the
  /// same minute included (issue #1726). A repeating alarm rings again on
  /// its next day, a one time alarm turns off. An alarm whose next ring is
  /// already skipped stays as it is, so asking twice skips one ring.
  /// Returns why it did not happen, or null once the ring is skipped.
  Future<String?> skipAlarm(String id, {String source = 'command'}) async {
    final now = _clock();
    final alarm = alarms.value.where((a) => a.id == id).firstOrNull;
    if (alarm == null) return 'no such alarm';
    final s = _s;
    final going = s.ids.contains(id);
    if (going &&
        (s.phase == AlarmPhase.ringing || s.phase == AlarmPhase.snoozed)) {
      return 'that alarm is ringing or snoozed, stop it instead';
    }
    final at = upcoming(alarm, now);
    if (at == null) return 'that alarm is off';
    if (_skippedRing(alarm, now) != null) return null;
    (_skipped[id] ??= {}).add(at.millisecondsSinceEpoch);
    final label = _describe([id]);
    final inSunrise = going && s.phase == AlarmPhase.sunrise && s.at == at;
    final rest = [
      for (final other in s.ids)
        if (other != id) other,
    ];
    if (inSunrise && rest.isEmpty) {
      await _spend([id]);
      await _finish('skipped ($source)', event: 'skipped');
      return null;
    }
    await _spend([id]);
    log.info(name, '$label: skipped the ${_hm(at)} ring ($source)');
    _alarmEvent('skipped', [id]);
    if (inSunrise) {
      // The sunrise carries on for the alarms left on it, as long as one
      // of them asks for a sunrise. Their ring comes at its time either
      // way.
      final keeps = alarms.value.any((a) => rest.contains(a.id) && a.sunrise);
      if (keeps) {
        status.value = AlarmStatus(
          phase: AlarmPhase.sunrise,
          ids: rest,
          labels: _labels(rest),
          at: s.at,
          takeover: s.takeover,
          sunriseStart: s.sunriseStart,
          next: s.next,
        );
      } else {
        await _quiet();
        status.value = AlarmStatus(next: s.next);
      }
    }
    _persist();
    _publish();
    await _schedule(_clock());
    return null;
  }

  /// The soonest ring a skip took out that is still ahead, with every
  /// alarm skipped at that minute, or null. A one time alarm counts too:
  /// the skip turned it off and [unskip] turns it back on. Any other
  /// change to an alarm drops its skip.
  ({List<String> ids, DateTime at})? skippedNext([DateTime? at]) {
    final now = (at ?? _clock()).millisecondsSinceEpoch;
    int? soonest;
    final ids = <String>[];
    for (final alarm in alarms.value) {
      if (alarm.repeats && !alarm.on) continue;
      for (final ring in _skipped[alarm.id] ?? const <int>{}) {
        if (ring <= now || (soonest != null && ring > soonest)) continue;
        if (ring != soonest) ids.clear();
        soonest = ring;
        ids.add(alarm.id);
      }
    }
    if (soonest == null) return null;
    return (ids: ids, at: DateTime.fromMillisecondsSinceEpoch(soonest));
  }

  /// Undo the skip of the soonest skipped ring, for every alarm skipped at
  /// that minute: it rings after all, and a one time alarm the skip turned
  /// off is on again. Other skipped rings stay skipped. False when no
  /// skipped ring is ahead.
  Future<bool> unskip({String source = 'button'}) async {
    final skipped = skippedNext();
    if (skipped == null) return false;
    final (:ids, :at) = skipped;
    for (final id in ids) {
      final rings = _skipped[id];
      rings?.remove(at.millisecondsSinceEpoch);
      if (rings != null && rings.isEmpty) _skipped.remove(id);
    }
    // The one time alarms the skip spent, on for that ring again.
    bool spent(Alarm a) => ids.contains(a.id) && !a.repeats && !a.on;
    if (alarms.value.any(spent)) {
      await _settings.set(
        defs.alarmsList,
        encodeAlarms([
          for (final a in alarms.value)
            spent(a) ? a.copyWith(on: true, date: () => dateKey(at)) : a,
        ]),
      );
      _readAlarms();
    }
    log.info(name, '${_describe(ids)}: the ${_hm(at)} ring is back ($source)');
    _alarmEvent('unskipped', ids);
    _persist();
    _publish();
    await _schedule(_clock());
    return true;
  }

  /// The soonest ring of [alarm] that a skip took out and that is still
  /// ahead, or null.
  DateTime? _skippedRing(Alarm alarm, DateTime now) {
    if (!alarm.on) return null;
    final ahead = [
      for (final at in _skipped[alarm.id] ?? const <int>{})
        if (at > now.millisecondsSinceEpoch) at,
    ];
    if (ahead.isEmpty) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      ahead.reduce((a, b) => a < b ? a : b),
    );
  }

  /// One alarm as the status lists it: its next ring, and the skipped
  /// ring before it while that one is still ahead.
  Map<String, Object?> alarmJson(Alarm alarm, [DateTime? at]) {
    final now = at ?? _clock();
    return {
      ...alarm.toJson(),
      'next': upcoming(alarm, now)?.toUtc().toIso8601String(),
      'skipped': ?_skippedRing(alarm, now)?.toUtc().toIso8601String(),
    };
  }

  /// The alarms whose next ring is [at].
  List<String> _ringingAt(DateTime at, DateTime now) => [
    for (final a in alarms.value)
      if (upcoming(a, now) == at) a.id,
  ];

  /// The ring Skip is offered for right now, see [AlarmStatus.skip].
  ({List<String> ids, DateTime at})? _skippable(DateTime now) {
    final window = _skipWindow;
    if (window <= Duration.zero) return null;
    final s = _s;
    if (s.phase == AlarmPhase.sunrise && s.at != null) {
      return s.at!.difference(now) <= window ? (ids: s.ids, at: s.at!) : null;
    }
    if (s.phase != AlarmPhase.idle) return null;
    final next = _nextOf(alarms.value, now);
    if (next == null || next.at.difference(now) > window) return null;
    return (ids: _ringingAt(next.at, now), at: next.at);
  }

  Future<void> _finish(
    String why, {
    String? event,
    bool keepMusic = false,
  }) async {
    if (_s.active) {
      _endedAt = _clock();
      log.info(name, '${_describe(_s.ids)}: $why');
      if (event != null) _alarmEvent(event, _s.ids);
    }
    await _quiet(keepMusic: keepMusic);
    status.value = AlarmStatus(next: _s.next);
    _persist();
    _publish();
    await _schedule(_clock());
  }

  /// Everything a ring holds, let go: the tone, the stop word, the
  /// brightness, the screen and the screensaver.
  Future<void> _quiet({bool keepMusic = false}) async {
    _ringGen++;
    _ramp?.cancel();
    _silence?.cancel();
    _ringStarted = null;
    try {
      await _channel.invokeMethod('stop');
    } on MissingPluginException {
      // Tests.
    } catch (_) {}
    if (_music) {
      _music = false;
      _musicAlarmId = null;
      _musicKept = keepMusic;
      // Release the alarm hold before ending the player lend when the music
      // stays playing, so Sendspin never ducks it for the instant between
      // mediaReturn and _release.
      if (keepMusic) await _unhold();
      await commands.execute('musicPickStop', {
        'owner': 'alarm',
        if (keepMusic) 'keepPlaying': true,
      });
    }
    await _armStopWord(false);
    await _brightness(null);
    await _release();
  }

  Future<void> _release() async {
    if (_s.takeover != null) await _takeover(null);
    await _setFullscreen(false);
    await _unhold();
  }

  // ── Where it shows ────────────────────────────────────────────────────

  /// The screensaver a ring or a sunrise shows on, or null for the alarm's
  /// own view: Clock or Weather Mood, chosen, scheduled or held by a plugin
  /// now, with its Let alarms take over switch on, or a plugin screensaver
  /// published to take alarms.
  String? _takeoverMode() {
    if (!_settings.get(defs.screensaverEnabled)) return null;
    final entry = currentScreensaverScheduleEntry(_settings, now: _clock());
    final mode =
        screensaverModeOverride() ??
        (entry?['mode'] as String?) ??
        _settings.get(defs.screensaverMode);
    return switch (mode) {
      'clock' when _settings.get(defs.screensaverClockAlarmTakeover) => 'clock',
      'weather_mood' when _settings.get(defs.screensaverWeatherAlarmTakeover) =>
        'weather_mood',
      final String plugin
          when defs.isPluginScreensaver(plugin) &&
              screensaverTakesAlarms(plugin) =>
        plugin,
      _ => null,
    };
  }

  /// The screensaver in force changed: the schedule moved on, a plugin
  /// took or dropped the mode, the mode was set or a plugin screensaver
  /// went. A sunrise or a ring showing on one that no longer shows stays on
  /// the screensaver when the one in its place takes alarms. Otherwise it
  /// moves to the alarm's own view: nothing would draw its Snooze and Stop
  /// (issue #1961).
  Future<void> screensaversChanged() async {
    final was = _s.takeover;
    if (was == null) return;
    final mode = _takeoverMode();
    if (mode == was) return;
    if (mode != null) {
      // The session carries on and the new face draws the buttons.
      log.info(name, 'the alarm moves to the $mode screensaver');
      status.value = _copy(takeover: () => mode);
      _publish();
      return;
    }
    log.info(name, 'the $was screensaver is gone, showing the alarm itself');
    await _takeover(null);
    if (_s.takeover != was) return;
    status.value = _copy(takeover: () => null);
    await _hold(native: false);
    _publish();
  }

  Future<bool> _takeover(String? phase) async {
    final r = await commands.execute('alarmTakeover', {'phase': phase});
    if (!r.ok && phase != null) {
      log.info(name, 'the screensaver could not take over (${r.error})');
    }
    return r.ok;
  }

  Future<void> _comeForward() async {
    final r = await commands.execute('bringToFront', const {});
    if (!r.ok) await commands.execute('screenOn', const {});
  }

  /// The screensaver's idle clock, the music and the assistant stand
  /// still while an alarm is on screen. The alarm's own view dismisses the
  /// screensaver (a command source); a takeover keeps it (native).
  Future<void> _hold({required bool native}) async {
    final source = native
        ? InteractionSource.native
        : InteractionSource.command;
    if (_held && _heldSource == source.name) return;
    if (_held) await _unhold();
    _held = true;
    _heldSource = source.name;
    bus.publish(
      VoiceInteractionChanged(active: true, reason: 'alarm', source: source),
    );
  }

  Future<void> _unhold() async {
    if (!_held) return;
    _held = false;
    final source = _heldSource == InteractionSource.native.name
        ? InteractionSource.native
        : InteractionSource.command;
    _heldSource = null;
    bus.publish(
      VoiceInteractionChanged(active: false, reason: 'alarm', source: source),
    );
  }

  Future<void> _setFullscreen(bool shown) async {
    if (_fullscreen == shown) return;
    _fullscreen = shown;
    bus.publish(FullscreenViewChanged(view: 'alarm', shown: shown));
  }

  Future<void> _brightness(double? level) async {
    if (level == null && !_brightnessHeld) return;
    _brightnessHeld = level != null;
    await commands.execute('alarmBrightness', {'level': level});
  }

  /// Listen for the stop word while a ring wants it. Never under Ignore.
  Future<void> _armStopWord(bool wanted) async {
    final armed = wanted && _settings.get(defs.alarmsStopWord) != 'ignore';
    if (_stopWordArmed == armed) return;
    _stopWordArmed = armed;
    await commands.execute('setStopWordArmed', {
      'armed': armed,
      'holder': 'alarm',
    });
  }

  // ── Tones ─────────────────────────────────────────────────────────────

  final _bundled = <String, String>{};

  /// The file a tone plays from: a sound in the sounds folder, else the
  /// built-in alarm (Default follows the Alarm tone setting).
  Future<String> _tonePath(String tone) async {
    final pick = tone.isEmpty ? _settings.get(defs.alarmsTone) : tone;
    if (pick.isNotEmpty && pick != 'builtin') {
      final path = await NotificationSounds.resolve(pick);
      if (path != null) return path;
      log.warn(name, 'alarm tone $pick is missing, ringing the built-in one');
    }
    return _asset('assets/sounds/alarm.ogg');
  }

  Future<String> _asset(String asset) async {
    final hit = _bundled[asset];
    if (hit != null && File(hit).existsSync()) return hit;
    try {
      final data = await rootBundle.load(asset);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/ks_${asset.split('/').last}');
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      _bundled[asset] = file.path;
      return file.path;
    } catch (e) {
      log.warn(name, 'could not unpack $asset: $e');
      return '';
    }
  }

  Future<bool> _preview(String tone) async {
    if (_s.phase == AlarmPhase.ringing) return false;
    final path = await _tonePath(tone);
    try {
      _previewing =
          await _channel.invokeMethod<bool>('ring', {
            'path': path,
            'volume': _settings.get(defs.alarmsVolume).toDouble(),
            'loop': false,
          }) ??
          false;
    } on MissingPluginException {
      _previewing = true;
    }
    return _previewing;
  }

  Future<void> _stopPreview() async {
    if (!_previewing || _s.phase == AlarmPhase.ringing) return;
    _previewing = false;
    try {
      await _channel.invokeMethod('stop');
    } on MissingPluginException {
      // Tests.
    }
  }

  // ── State ─────────────────────────────────────────────────────────────

  AlarmStatus _copy({String? Function()? takeover}) => AlarmStatus(
    phase: _s.phase,
    ids: _s.ids,
    labels: _s.labels,
    at: _s.at,
    snoozedUntil: _s.snoozedUntil,
    takeover: takeover != null ? takeover() : _s.takeover,
    sunriseStart: _s.sunriseStart,
    next: _s.next,
    skip: _s.skip,
  );

  List<String> _labels(List<String> ids) => [
    for (final id in ids)
      alarms.value.where((a) => a.id == id).firstOrNull?.label ?? '',
  ];

  ({String id, DateTime at})? _next(DateTime now) {
    final ring = _nextOf(alarms.value, now);
    final s = _s;
    final until = s.phase == AlarmPhase.snoozed ? s.snoozedUntil : null;
    if (until != null &&
        s.ids.isNotEmpty &&
        (ring == null || until.isBefore(ring.at))) {
      return (id: s.ids.first, at: until);
    }
    return ring == null ? null : (id: ring.alarm.id, at: ring.at);
  }

  Map<String, Object?> get statusJson {
    final now = _clock();
    return {
      ..._s.toJson(),
      'alarms': [for (final a in alarms.value) alarmJson(a, now)],
      'visible': visible.value,
    };
  }

  void _publish() {
    final now = _clock();
    final next = _next(now);
    final s = _s;
    final updated = AlarmStatus(
      phase: s.phase,
      ids: s.ids,
      labels: _labels(s.ids).any((l) => l.isNotEmpty)
          ? _labels(s.ids)
          : s.labels,
      at: s.at,
      snoozedUntil: s.snoozedUntil,
      takeover: s.takeover,
      sunriseStart: s.sunriseStart,
      next: next,
      skip: _skippable(now),
    );
    status.value = updated;
    bus.publish(AlarmStateChanged(statusJson));
  }

  void _persist() {
    final s = _s;
    unawaited(
      _settings.set(
        defs.alarmsRuntime,
        jsonEncode({
          'handled': _handled,
          'sunriseEnded': ?_sunriseEnded,
          if (_skipped.isNotEmpty)
            'skipped': {
              for (final e in _skipped.entries) e.key: e.value.toList(),
            },
          if (s.phase == AlarmPhase.ringing && s.at != null)
            'ring': {
              'ids': s.ids,
              'at': s.at!.millisecondsSinceEpoch,
              'started': _ringStarted?.millisecondsSinceEpoch,
            },
          if (s.phase == AlarmPhase.snoozed && s.snoozedUntil != null)
            'snooze': {
              'ids': s.ids,
              'at': s.at?.millisecondsSinceEpoch,
              'until': s.snoozedUntil!.millisecondsSinceEpoch,
            },
        }),
      ),
    );
  }

  /// Back from a restart: the handled marks, the skipped rings, a sunrise
  /// ended early and a snooze in progress. A ring that was going when the
  /// app died rings again from the start if it is still inside its Silence
  /// after window.
  void _restore() {
    try {
      final raw = jsonDecode(_settings.get(defs.alarmsRuntime));
      if (raw is! Map) return;
      final handled = raw['handled'];
      if (handled is Map) {
        for (final e in handled.entries) {
          if (e.value is num) _handled['${e.key}'] = (e.value as num).toInt();
        }
      }
      final ended = raw['sunriseEnded'];
      if (ended is num) _sunriseEnded = ended.toInt();
      final skipped = raw['skipped'];
      if (skipped is Map) {
        for (final e in skipped.entries) {
          final rings = e.value;
          if (rings is! List) continue;
          _skipped['${e.key}'] = {
            for (final at in rings)
              if (at is num) at.toInt(),
          };
        }
      }
      final now = _clock();
      final snooze = raw['snooze'];
      if (snooze is Map && snooze['until'] is num) {
        final until = DateTime.fromMillisecondsSinceEpoch(
          (snooze['until'] as num).toInt(),
        );
        if (now.isBefore(until.add(_grace))) {
          final ids = [for (final id in snooze['ids'] as List? ?? []) '$id'];
          status.value = AlarmStatus(
            phase: AlarmPhase.snoozed,
            ids: ids,
            labels: _labels(ids),
            at: snooze['at'] is num
                ? DateTime.fromMillisecondsSinceEpoch(
                    (snooze['at'] as num).toInt(),
                  )
                : null,
            snoozedUntil: until,
          );
        }
      }
      final ring = raw['ring'];
      if (ring is Map && ring['started'] is num) {
        final started = DateTime.fromMillisecondsSinceEpoch(
          (ring['started'] as num).toInt(),
        );
        if (now.isBefore(started.add(_silenceAfter))) {
          // Due again: the next check rings it with a fresh start.
          final ids = [for (final id in ring['ids'] as List? ?? []) '$id'];
          status.value = AlarmStatus(
            phase: AlarmPhase.snoozed,
            ids: ids,
            labels: _labels(ids),
            at: ring['at'] is num
                ? DateTime.fromMillisecondsSinceEpoch(
                    (ring['at'] as num).toInt(),
                  )
                : null,
            snoozedUntil: now,
          );
        }
      }
    } catch (e) {
      log.warn(name, 'could not read the alarm state: $e');
    }
  }

  String _describe(List<String> ids) => ids
      .map((id) {
        final a = alarms.value.where((a) => a.id == id).firstOrNull;
        if (a == null) return id;
        return a.label.isEmpty ? a.time : '${a.time} ${a.label}';
      })
      .join(', ');

  static String _hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  // ── Commands ──────────────────────────────────────────────────────────

  void _registerCommands() {
    commands
      ..register(
        Command(
          name: 'alarmsStatus',
          description:
              'Every alarm with its next ring, and what is going on: '
              '{phase: idle|sunrise|ringing|snoozed, ids, labels, at, '
              'snoozedUntil, takeover, next, skip: {ids, at} while the '
              'screensavers offer Skip, alarms: [...]}. Each alarm carries '
              'next, its next ring, and skipped, the skipped ring before '
              'it.',
          quiet: true,
          handler: (_) async => CommandResult.ok(statusJson),
        ),
      )
      ..register(
        Command(
          name: 'alarmsVoiceRequest',
          description:
              'What the Kiosk Satellite alarms script asks for, answered in '
              'the shape the script hands back to the LLM.',
          params: const {
            'action': 'set, list, turn_off, turn_on or delete',
            'time': 'HH:MM, 24 hour',
            'days': 'Repeat days: mon to sun, weekdays, weekends or daily',
            'label': 'The alarm\'s name',
          },
          // The voice requests manager logs each one with its outcome.
          quiet: true,
          handler: (p) async => CommandResult.ok(await requests.handle(p)),
        ),
      )
      ..register(
        Command(
          name: 'alarmSave',
          description:
              'Add or change an alarm. An alarm without a known id is new. '
              'Fails with "duplicate" when another alarm already rings at '
              'that time on the same days.',
          params: const {
            'alarm':
                '{id?, time: "HH:mm", days: [0..6, 0 = Sunday], label, '
                'tone: "" (default) | "builtin" | a sounds folder file, '
                'sunrise, ease?: true | false (absent follows '
                'alarms.ease_in), speak, phrase: "" (alarms.phrase) | '
                'text with {label}, {time} and {day}, on, music?: the '
                'music picker\'s pick, rung instead of the tone, '
                'keepMusic?: true | false (absent follows '
                'alarms.keep_music)}',
          },
          handler: (p) async {
            final raw = p['alarm'];
            final alarm = Alarm.fromJson(raw);
            if (alarm == null) {
              return const CommandResult.fail('an alarm needs a time as HH:mm');
            }
            final toneError = alarm.tone == 'builtin'
                ? null
                : defs.validateNotificationSound(alarm.tone);
            if (toneError != null) return CommandResult.fail(toneError);
            try {
              final saved = await save(alarm);
              return CommandResult.ok(saved.toJson());
            } on DuplicateAlarm {
              // A code rather than words: each surface says it in its own
              // language, with the time in its own format.
              return const CommandResult.fail('duplicate');
            }
          },
        ),
      )
      ..register(
        Command(
          name: 'alarmDelete',
          description: 'Remove an alarm.',
          params: const {'id': 'The alarm id'},
          handler: (p) async => await delete('${p['id'] ?? ''}')
              ? const CommandResult.ok()
              : const CommandResult.fail('no such alarm'),
        ),
      )
      ..register(
        Command(
          name: 'alarmSetEnabled',
          description: 'Turn an alarm on or off.',
          params: const {'id': 'The alarm id', 'on': 'true or false'},
          handler: (p) async =>
              await setEnabled('${p['id'] ?? ''}', p['on'] == true)
              ? const CommandResult.ok()
              : const CommandResult.fail('no such alarm'),
        ),
      )
      ..register(
        Command(
          name: 'alarmStop',
          description:
              'Stop the ringing, snoozed or sunrise alarm. A sunrise stopped '
              'skips its ring.',
          handler: (p) async =>
              await stop(source: '${p['source'] ?? 'command'}')
              ? const CommandResult.ok()
              : const CommandResult.fail('no alarm is going'),
        ),
      )
      ..register(
        Command(
          name: 'alarmSkip',
          description:
              'Skip the next ring, and every alarm set to the same minute: '
              'a repeating alarm rings again on its next day, a one time '
              'alarm turns off. Ends a sunrise going for that ring. Fails '
              'while an alarm rings or is snoozed. With an id, skips the '
              'next ring of that alarm only and answers with the alarm as '
              'alarmsStatus lists it.',
          params: const {'id': 'An alarm id, to skip that alarm only'},
          handler: (p) async {
            final source = '${p['source'] ?? 'command'}';
            final id = '${p['id'] ?? ''}'.trim();
            if (id.isEmpty) {
              return await skip(source: source)
                  ? const CommandResult.ok()
                  : const CommandResult.fail('no alarm to skip');
            }
            final error = await skipAlarm(id, source: source);
            if (error != null) return CommandResult.fail(error);
            final alarm = alarms.value.where((a) => a.id == id).firstOrNull;
            return CommandResult.ok(alarm == null ? null : alarmJson(alarm));
          },
        ),
      )
      ..register(
        Command(
          name: 'alarmUnskip',
          description:
              'Undo a skip: the soonest skipped ring rings after all, for '
              'every alarm skipped at that minute, and a one time alarm the '
              'skip turned off is on again. Fails when no skipped ring is '
              'ahead.',
          handler: (p) async =>
              await unskip(source: '${p['source'] ?? 'command'}')
              ? const CommandResult.ok()
              : const CommandResult.fail('no skipped alarm'),
        ),
      )
      ..register(
        Command(
          name: 'alarmSnooze',
          description: 'Snooze the ringing alarm for the snooze length.',
          handler: (p) async =>
              await snooze(source: '${p['source'] ?? 'command'}')
              ? const CommandResult.ok()
              : const CommandResult.fail('no alarm is ringing'),
        ),
      )
      ..register(
        Command(
          name: 'alarmEndSunrise',
          description:
              'End the sunrise going and keep its ring: the screen goes back '
              'to its brightness and the alarm rings at its time.',
          handler: (p) async =>
              await endSunrise(source: '${p['source'] ?? 'command'}')
              ? const CommandResult.ok()
              : const CommandResult.fail('no sunrise is going'),
        ),
      )
      ..register(
        Command(
          name: 'alarmSay',
          description:
              'Say a text once in the Alarms voice at the alarm volume, or '
              'at a quieter volume. Works during a sunrise or a snooze and '
              'up to 30 seconds after one ends, never while an alarm rings.',
          params: const {
            'text': 'Up to 250 characters',
            'percent': 'Optional, 5-100, never above the alarm volume',
          },
          handler: (p) async {
            final raw = p['percent'];
            final percent = raw is num
                ? raw
                : raw is String
                ? num.tryParse(raw.trim())
                : null;
            if (raw != null && percent == null) {
              return const CommandResult.fail('percent must be a number');
            }
            final error = await say(
              '${p['text'] ?? ''}',
              percent: percent,
              source: '${p['source'] ?? 'command'}',
            );
            return error == null
                ? const CommandResult.ok()
                : CommandResult.fail(error);
          },
        ),
      )
      ..register(
        Command(
          name: 'openAlarms',
          description:
              'Open the full screen alarm list on the kiosk. With alarm '
              'next it opens the alarm that rings next, snoozes included, '
              'or the list when none is set.',
          params: const {'alarm': 'next, to open the next alarm (optional)'},
          handler: (p) async {
            final alarm = p['alarm'];
            if (alarm != null && alarm != 'next') {
              return const CommandResult.fail('alarm must be next');
            }
            await commands.execute('screenOn', const {});
            await commands.execute('bringToFront', const {});
            await commands.execute('stopScreensaver', const {});
            if (alarm == 'next') focus.value = _s.next?.id;
            visible.value = true;
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'hideAlarms',
          description: 'Close the alarm list.',
          handler: (_) async {
            visible.value = false;
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'previewAlarmTone',
          description:
              'Play a tone once at the alarm volume on the alarm stream.',
          params: const {
            'tone': '"" (default), "builtin" or a sounds folder file',
          },
          handler: (p) async => await _preview('${p['tone'] ?? ''}')
              ? const CommandResult.ok()
              : const CommandResult.fail('the tone did not play'),
        ),
      )
      ..register(
        Command(
          name: 'stopAlarmTonePreview',
          description: 'Stop a tone preview.',
          handler: (_) async {
            await _stopPreview();
            return const CommandResult.ok();
          },
        ),
      );
  }
}
