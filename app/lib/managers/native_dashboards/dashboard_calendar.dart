import 'package:flutter/foundation.dart';

import '../calendar/calendar_model.dart';

/// The kiosk's calendars as a native dashboard's Calendar card sees them:
/// the ones Settings > Calendar lists, their events and their people's
/// pictures. The container gives it the calendar manager's.
abstract class DashboardCalendar {
  /// Tells of a change to the calendars, their events, the ones hidden on
  /// this kiosk or the pictures.
  Listenable get changes;

  /// The calendars that are on, in the order of Settings.
  List<CalendarSource> get calendars;

  /// The calendars hidden with their chips in the Calendar view.
  Set<String> get hidden;

  /// Every calendar's events in the spans being watched, an event on
  /// several calendars once.
  List<CalendarEvent> get events;

  /// Times as 16:00 rather than 4:00 PM, Settings > Calendar's clock.
  bool get clock24h;

  /// Where the picture of [entity]'s person is and what to send for it,
  /// or null for a calendar with no person or no picture.
  ({String url, Map<String, String> headers})? picture(String entity);

  /// [holder] draws the days from [from] up to [to].
  void watch(Object holder, DateTime from, DateTime to);

  /// [holder] stopped drawing.
  void unwatch(Object holder);
}

/// How a Calendar card lays its events out: days with the date beside
/// them, the next event large over the ones after it, a strip of seven
/// days over today's events, or one row for the next event.
const calendarCardLayouts = ['agenda', 'up-next', 'week', 'compact'];

/// The Calendar view's views a Calendar card can open on.
const calendarCardViews = ['day', 'week', 'month', 'schedule'];

/// A Calendar card's `layout`, agenda until set.
String calendarLayoutOf(Map<String, dynamic> card) {
  final layout = card['layout'];
  return calendarCardLayouts.contains(layout) ? layout as String : 'agenda';
}

/// How many days an Agenda lists, today counting as one: the card's
/// `days` from 1 to 7, else 3.
int calendarDaysOf(Map<String, dynamic> card) {
  final days = card['days'];
  return days is num && days >= 1 && days <= 7 ? days.toInt() : 3;
}

/// The days the other layouts look ahead, today counting as one.
const calendarLookAhead = 7;

/// How many events a layout lists until the card sets its own: an
/// Agenda's rows, Up next's large event with two after it, and the rows
/// under a week strip. Compact always shows one.
int calendarDefaultEvents(String layout) => switch (layout) {
  'agenda' => 6,
  'compact' => 1,
  _ => 3,
};

/// The most events a Calendar card lists: its `events` from 1 to 12, else
/// its layout's own count.
int calendarEventsOf(Map<String, dynamic> card) {
  final layout = calendarLayoutOf(card);
  if (layout == 'compact') return 1;
  final events = card['events'];
  return events is num && events >= 1 && events <= 12
      ? events.toInt()
      : calendarDefaultEvents(layout);
}

/// Whether a Calendar card says where an event is, after its time.
bool calendarShowsLocation(Map<String, dynamic> card) =>
    card['show_location'] != false;

/// The calendars a Calendar card keeps to, or null for all of them.
List<String>? calendarPickOf(Map<String, dynamic> card) {
  final pick = card['calendars'];
  if (pick is! List) return null;
  final ids = [
    for (final id in pick)
      if (id is String && id.startsWith('calendar.')) id,
  ];
  return ids.isEmpty ? null : ids;
}

/// The link a tap on a Calendar card opens: the Calendar view, on the
/// card's `calendar_view` when it names one.
String calendarCardLink(Map<String, dynamic> card) {
  final view = card['calendar_view'];
  return calendarCardViews.contains(view)
      ? 'ks://calendar/$view'
      : 'ks://calendar';
}

/// The events a card shows of [events]: those of the calendars in [pick],
/// or with no pick those not in [hidden], as the Calendar view shows
/// them. An event on several calendars keeps the ones that show.
List<CalendarEvent> calendarCardEvents(
  List<CalendarEvent> events, {
  List<String>? pick,
  Set<String> hidden = const {},
}) {
  bool shows(String id) =>
      pick != null ? pick.contains(id) : !hidden.contains(id);
  return [
    for (final e in events)
      if (e.calendars.where(shows).toList() case final left
          when left.isNotEmpty)
        left.length == e.calendars.length ? e : e.withCalendars(left),
  ];
}

/// Whether [e] is on at [now]: a timed event that started and has not
/// ended. An all-day event is never on, it is that day's.
bool calendarEventIsOn(CalendarEvent e, DateTime now) =>
    !e.allDay && !e.start.isAfter(now) && e.end.isAfter(now);

/// The events of [day] an Agenda lists at [now]. Today has what is not
/// over yet, the all-day ones first. A later day has the events that
/// start on it, so one that runs over several days is listed once.
List<CalendarEvent> calendarDayEvents(
  List<CalendarEvent> events,
  DateTime day,
  DateTime now,
) {
  final today = dateOnly(now);
  final date = dateOnly(day);
  return [
    for (final e in eventsOn(events, date))
      if (date == today
          ? e.allDay || e.end.isAfter(now)
          : !e.start.isBefore(date))
        e,
  ]..sort(compareEvents);
}

/// What is coming from [now] over [days] days, in the order it comes:
/// today's timed events that are not over, then today's all-day ones,
/// then each later day's with its all-day ones first.
List<CalendarEvent> calendarComing(
  List<CalendarEvent> events,
  DateTime now, {
  int days = calendarLookAhead,
}) {
  final today = dateOnly(now);
  final first = calendarDayEvents(events, today, now);
  return [
    for (final e in first)
      if (!e.allDay) e,
    for (final e in first)
      if (e.allDay) e,
    for (var i = 1; i < days; i++)
      ...calendarDayEvents(events, addDays(today, i), now),
  ];
}

/// An Agenda's days from [now]: each of the [days] days with something to
/// list, and today even with nothing. [limit] cuts the events listed, and
/// [more] counts the ones left out.
({List<({DateTime day, List<CalendarEvent> events})> days, int more})
calendarAgenda(
  List<CalendarEvent> events,
  DateTime now, {
  required int days,
  required int limit,
}) {
  final today = dateOnly(now);
  final out = <({DateTime day, List<CalendarEvent> events})>[];
  var left = limit, more = 0;
  for (var i = 0; i < days; i++) {
    final day = addDays(today, i);
    final list = calendarDayEvents(events, day, now);
    final take = list.length < left ? list.length : left;
    more += list.length - take;
    left -= take;
    if (take > 0 || i == 0) out.add((day: day, events: list.sublist(0, take)));
  }
  return (days: out, more: more);
}

/// The calendars with something on [day], in the order of each event's
/// own, for a week strip's dots.
List<String> calendarsOn(List<CalendarEvent> events, DateTime day) {
  final seen = <String>[];
  for (final e in eventsOn(events, day)) {
    for (final id in e.calendars) {
      if (!seen.contains(id)) seen.add(id);
    }
  }
  return seen;
}
