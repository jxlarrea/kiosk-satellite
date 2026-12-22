import 'package:flutter/foundation.dart';

import '../alarms/alarm_manager.dart';
import '../alarms/alarm_model.dart';

/// The kiosk's alarms as a native dashboard's Time Alarm card sees them:
/// the list, what is going on and the controls the Alarms view has. The
/// container gives it the alarm manager's.
abstract class DashboardAlarms {
  /// Tells of a change to the alarms, a ring, a snooze, a skip, the clock
  /// format or the user on this kiosk.
  Listenable get changes;

  /// Every alarm, by time of day.
  List<Alarm> get alarms;

  /// Whether an alarm rings or is snoozed.
  AlarmStatus get status;

  /// The next ring of [alarm] after [now], one skipped left out.
  DateTime? upcoming(Alarm alarm, DateTime now);

  /// Whether alarm [id] leaves its ring at [at] out.
  bool leftOut(String id, DateTime at);

  /// The soonest skipped ring still ahead of [now], for Undo.
  ({List<String> ids, DateTime at})? skipped(DateTime now);

  /// Times as 16:00 rather than 4:00 PM, Settings > Alarms' clock.
  bool get clock24h;

  /// Whether the user on this kiosk may set, change and skip alarms rather
  /// than only see and stop them.
  bool get canManage;

  /// Sets a new alarm, on [days] or once. With an alarm at that time on
  /// those days already, that one is turned on and answered as `existed`.
  Future<({Alarm alarm, bool existed})> set(
    int hour,
    int minute,
    List<int> days,
  );

  Future<void> setEnabled(String id, bool on);

  /// Skips the next ring, and undoes the skip of the soonest skipped one.
  Future<void> skip();
  Future<void> unskip();

  /// Stops the alarm that is snoozed.
  Future<void> stop();

  /// Opens the Alarms view, on alarm [id]'s details when one is given.
  void open([String? id]);
}

/// How a Time Alarm card shows the alarms: a row each, a tile each, the
/// next one large over the ones after it, a dial of the time left until
/// it, its time on flip cards, the seven days ahead, or one row for it.
const alarmCardLayouts = [
  'list',
  'tiles',
  'next',
  'ring',
  'flip',
  'week',
  'compact',
];

/// A Time Alarm card's `layout`, list until set.
String alarmLayoutOf(Map<String, dynamic> card) {
  final layout = card['layout'];
  return alarmCardLayouts.contains(layout) ? layout as String : 'list';
}

/// The layouts that list alarms, so they take a count of them.
const alarmCardListing = {'list', 'tiles', 'next'};

/// The layouts about the next alarm, so they have a Skip button.
const alarmCardSkipping = {'next', 'ring', 'flip', 'week'};

/// The most alarms a Time Alarm card shows: its `alarms` from 1 to 12, or
/// null for all of them.
int? alarmCountOf(Map<String, dynamic> card) {
  final count = card['alarms'];
  return count is num && count >= 1 && count <= 12 ? count.toInt() : null;
}

/// Whether a List or a Tiles card shows the alarms that are off.
bool alarmShowsOff(Map<String, dynamic> card) => card['show_off'] != false;

/// Whether a Time Alarm card has a Skip button for the next ring.
bool alarmShowsSkip(Map<String, dynamic> card) => card['show_skip'] != false;

/// Whether a new alarm's time is typed on a keypad (`alarm_input: keypad`)
/// rather than set on a wheel.
bool alarmKeypad(Map<String, dynamic> card) => card['alarm_input'] == 'keypad';

/// The rings of [alarms] still to come today and on the days after it,
/// [days] in all, soonest first in each day. Alarms set to the same minute
/// are one ring, left out when all of them leave it out.
List<List<({DateTime at, bool skipped})>> alarmDays(
  List<Alarm> alarms,
  DateTime now, {
  int days = 7,
  required bool Function(String id, DateTime at) leftOut,
}) => [
  for (var d = 0; d < days; d++)
    () {
      final rings = <DateTime, bool>{};
      for (final alarm in alarms) {
        final at = DateTime(
          now.year,
          now.month,
          now.day + d,
          alarm.hour,
          alarm.minute,
        );
        if (!at.isAfter(now)) continue;
        final out = leftOut(alarm.id, at);
        final due = alarm.repeats
            ? alarm.on && alarm.days.contains(at.weekday % 7)
            // A skip turns a one time alarm off.
            : alarm.on
            ? alarm.date == dateKey(at)
            : out;
        if (!due) continue;
        rings[at] = (rings[at] ?? true) && out;
      }
      return [
        for (final at in rings.keys.toList()..sort())
          (at: at, skipped: rings[at]!),
      ];
    }(),
];
