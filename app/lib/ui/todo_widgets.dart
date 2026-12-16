import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app_container.dart';
import '../core/locale_dates.dart';
import '../l10n/generated/ui_strings.dart';
import '../managers/calendar/calendar_model.dart' show parseRgb;
import '../managers/settings/definitions.dart' as defs;
import '../managers/todo/todo_model.dart';
import 'calendar_overlay.dart' show CalendarLayout;
import 'mdi_icon.dart';
import 'resized_image.dart';

final _dateFormatCache = <(String, String), DateFormat>{};
final _twelveHourCache = <(String, bool), DateFormat>{};

/// Cached [DateFormat] for [skeleton] in the current date locale.
DateFormat todoDateFormat(String skeleton) {
  final locale = Intl.getCurrentLocale();
  final key = (locale, skeleton);
  final cached = _dateFormatCache[key];
  if (cached != null) return cached;
  if (_dateFormatCache.length >= 32) _dateFormatCache.clear();
  DateFormat built;
  try {
    built = DateFormat(skeleton);
  } catch (_) {
    built = DateFormat(skeleton, 'en_US');
  }
  return _dateFormatCache[key] = built;
}

DateFormat _cachedTwelveHour({bool short = false}) {
  final locale = Intl.getCurrentLocale();
  final key = (locale, short);
  final cached = _twelveHourCache[key];
  if (cached != null) return cached;
  if (_twelveHourCache.length >= 16) _twelveHourCache.clear();
  return _twelveHourCache[key] = twelveHourFormat(short: short);
}

/// The layout the To-do view takes: short on a panel under 600 tall like
/// the Echo Show 5, narrow on a phone and on a tablet in portrait, where
/// the rail would leave the items too little room, else roomy.
CalendarLayout todoLayout(Size size) => size.height < 600 && size.width >= 640
    ? CalendarLayout.short
    : size.width < 880
    ? CalendarLayout.narrow
    : CalendarLayout.roomy;

/// A list's color for the theme in hand: its "r,g,b" lifted a step on a
/// dark surface, as the scheme's own accents are.
Color todoColor(BuildContext context, String rgb, {bool? dark}) {
  final parsed = parseRgb(rgb);
  final theme = Theme.of(context);
  final base = parsed == null
      ? theme.colorScheme.primary
      : Color.fromARGB(255, parsed.$1, parsed.$2, parsed.$3);
  return (dark ?? theme.brightness == Brightness.dark)
      ? Color.lerp(base, Colors.white, .3)!
      : base;
}

/// A time as Android's clock reads it: 16:00, or 4:00 PM.
String todoTime(BuildContext context, DateTime t) =>
    MediaQuery.alwaysUse24HourFormatOf(context)
    ? todoDateFormat('Hm').format(t)
    : _cachedTwelveHour().format(t);

/// An item's due date in words: Today, Tomorrow, a weekday for the coming
/// week, else the date, with the time for an item due at one. An overdue
/// item says so with the day it was due. Empty for an item with no date.
String todoDueText(
  BuildContext context,
  UiStrings s,
  TodoItem item,
  DateTime now, {
  bool short = false,
}) {
  final due = item.due;
  if (due == null) return '';
  final at = item.at;
  final days = todoDaysBetween(now, due);
  String day() {
    if (days == 0) return s.todoDueToday;
    if (days == 1) return s.todoDueTomorrow;
    if (days > 1 && days < 7) {
      return todoDateFormat(short ? 'E' : 'EEEE').format(due);
    }
    if (days < 0 && days > -7) return todoDateFormat('E').format(due);
    if (due.year != now.year) return todoDateFormat('yMMMd').format(due);
    return todoDateFormat(short ? 'MMMd' : 'MMMEd').format(due);
  }

  switch (todoDue(item, now)) {
    case TodoDue.overdue:
      // Due earlier today: the time says how long ago.
      return s.todoDueOverdue(
        days == 0 && at != null ? todoTime(context, at) : day(),
      );
    case TodoDue.today:
      return at == null
          ? s.todoDueToday
          : s.todoDueTodayAt(todoTime(context, at));
    default:
      return at == null ? day() : s.todoDueDateAt(day(), todoTime(context, at));
  }
}

/// An item's due date under a heading that already names its day, as in
/// Today and Upcoming: the time for an item due at one, and the day an
/// overdue item was due. Empty when the heading says it all.
String todoDueBrief(BuildContext context, TodoItem item, DateTime now) {
  final due = item.due;
  if (due == null) return '';
  final at = item.at;
  final days = todoDaysBetween(now, due);
  if (days < 0) {
    if (days > -7) return todoDateFormat('E').format(due);
    return due.year != now.year
        ? todoDateFormat('yMMMd').format(due)
        : todoDateFormat('MMMd').format(due);
  }
  return at == null ? '' : todoTime(context, at);
}

/// The round mark of a list: its person's picture or initial on the
/// list's color, or its icon on a tint of it.
class TodoDisc extends StatelessWidget {
  const TodoDisc({
    super.key,
    required this.container,
    required this.list,
    this.size = 36,
    this.dark,
    this.alpha = 1,
    this.pictureUrl,
  });

  final AppContainer container;
  final TodoList list;
  final double size;

  /// Overrides the theme's brightness, for a card on a skin of its own.
  final bool? dark;

  /// Scales the disc's ink and image opacity without a saveLayer when 1.
  final double alpha;

  /// Optional pre-read picture URL when the caller already listens to
  /// [TodoManager.pictures].
  final String? pictureUrl;

  @override
  Widget build(BuildContext context) {
    final baseColor = todoColor(context, list.color, dark: dark);
    final color = alpha < 1
        ? baseColor.withValues(alpha: baseColor.a * alpha)
        : baseColor;
    final isDark = dark ?? Theme.of(context).brightness == Brightness.dark;
    if (list.person.isEmpty) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: baseColor.withValues(alpha: .2 * alpha),
        ),
        child: MdiIcon(
          name: list.icon.isEmpty ? todoDefaultIcon : list.icon,
          size: size * .56,
          color: color,
          fallback: Icons.checklist_rounded,
        ),
      );
    }
    final initialInk = isDark ? const Color(0xFF1A1B1E) : Colors.white;
    final initial = Text(
      list.initial,
      style: TextStyle(
        fontSize: size * .42,
        fontWeight: FontWeight.w600,
        height: 1,
        color: alpha < 1 ? initialInk.withValues(alpha: alpha) : initialInk,
      ),
    );
    final px = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    Widget discFor(String? picture) => Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      child: picture == null
          ? initial
          : ClipOval(
              child: Image(
                image: SizedImage.network(
                  picture,
                  headers: {
                    'Authorization':
                        'Bearer ${container.settings.get(defs.haToken)}',
                  },
                  width: px,
                  height: px,
                ),
                width: size,
                height: size,
                fit: BoxFit.cover,
                opacity: alpha < 1 ? AlwaysStoppedAnimation(alpha) : null,
                errorBuilder: (_, _, _) => Center(child: initial),
              ),
            ),
    );
    if (pictureUrl != null) return discFor(pictureUrl);
    return ValueListenableBuilder<Map<String, String>>(
      valueListenable: container.todo.pictures,
      builder: (context, pictures, _) => discFor(pictures[list.person]),
    );
  }
}

/// The view's checkbox: a rounded box that fills with a tick, in a 48
/// target.
class TodoCheckbox extends StatelessWidget {
  const TodoCheckbox({
    super.key,
    required this.done,
    required this.label,
    this.onChanged,
    this.target = 48,
    this.box = 26,
  });

  final bool done;
  final String label;
  final ValueChanged<bool>? onChanged;
  final double target;
  final double box;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: label,
      checked: done,
      button: true,
      enabled: onChanged != null,
      child: InkResponse(
        onTap: onChanged == null ? null : () => onChanged!(!done),
        radius: target / 2,
        child: SizedBox(
          width: target,
          height: target,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: box,
              height: box,
              decoration: BoxDecoration(
                color: done ? scheme.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(box * .3),
                border: Border.all(
                  color: done ? scheme.primary : scheme.outline,
                  width: 2,
                ),
              ),
              child: done
                  ? Icon(
                      Icons.check_rounded,
                      size: box * .72,
                      color: scheme.onPrimary,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// A due date as the view draws it: a pill in ochre for today and in rust
/// for overdue, plain muted text for a later day.
class TodoDueLabel extends StatelessWidget {
  const TodoDueLabel({super.key, required this.text, required this.kind});

  final String text;
  final TodoDue kind;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pill = kind == TodoDue.today || kind == TodoDue.overdue;
    final style = TextStyle(
      fontSize: 13.5,
      height: 1.2,
      fontWeight: pill ? FontWeight.w500 : FontWeight.w400,
      color: kind == TodoDue.overdue
          ? scheme.onErrorContainer
          : kind == TodoDue.today
          ? scheme.onTertiaryContainer
          : scheme.onSurfaceVariant,
    );
    final label = Text(text, style: style, maxLines: 1, softWrap: false);
    if (!pill) return label;
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: kind == TodoDue.overdue
            ? scheme.errorContainer
            : scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(13),
      ),
      child: label,
    );
  }
}

/// The color of a due date written as plain text, under a name or on a
/// card: rust for overdue, ochre for today.
Color todoDueInk(ColorScheme scheme, TodoDue kind) => switch (kind) {
  TodoDue.overdue => scheme.error,
  TodoDue.today => scheme.tertiary,
  _ => scheme.onSurfaceVariant,
};
