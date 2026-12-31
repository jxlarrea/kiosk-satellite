import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'dashboard_builder.dart' show dashboardSlug;
import 'dashboard_gradient.dart';
import 'dashboard_model.dart';
import 'plugin_cards.dart';

/// Editing a native dashboard: pure operations over its document, and the
/// editor that keeps the working copy, its history and the selection while
/// the dashboard is in edit mode. Nothing here draws.

/// Where a card sits: its view, its section and its place in the section.
/// Section [headerSection] is the view's header and [footerSection] its
/// footer, the bands across its full width.
typedef CardAt = ({int view, int section, int card});

const headerSection = -1;
const footerSection = -2;

/// The dashboard's docks hold cards as sections do: the cards of dock [i]
/// are addressed as section [dockSection] of it, whatever the view.
const _firstDock = -10;
int dockSection(int dock) => _firstDock - dock;

/// The dock a section number addresses, or null for a view's own.
int? dockOfSection(int section) =>
    section <= _firstDock ? _firstDock - section : null;

/// A deep copy of [doc], so an edit never touches the stored document.
Map<String, Object?> copyDashboardDoc(Map<String, Object?> doc) =>
    (jsonDecode(jsonEncode(doc)) as Map).cast<String, Object?>();

List<Object?> _views(Map<String, Object?> doc) => doc['views'] as List;

Map<String, Object?> _view(Map<String, Object?> doc, int view) =>
    (_views(doc)[view] as Map).cast<String, Object?>();

List<Object?> _sections(Map<String, Object?> doc, int view) {
  final v = _view(doc, view);
  return (v['sections'] ??= <Object?>[]) as List;
}

List<Object?> _cards(Map<String, Object?> doc, int view, int section) {
  if (dockOfSection(section) case final dock?) {
    final d = (_docks(doc)[dock] as Map).cast<String, Object?>();
    return (d['cards'] ??= <Object?>[]) as List;
  }
  if (section < 0) {
    final v = _view(doc, view);
    final key = section == headerSection ? 'header' : 'footer';
    final band = (v[key] ??= <String, Object?>{'cards': <Object?>[]}) as Map;
    return (band['cards'] ??= <Object?>[]) as List;
  }
  final s = (_sections(doc, view)[section] as Map).cast<String, Object?>();
  return (s['cards'] ??= <Object?>[]) as List;
}

List<Object?> _docks(Map<String, Object?> doc) =>
    (doc['docks'] ??= <Object?>[]) as List;

/// The dock at [dock], as a plain map.
Map<String, Object?> dockAt(Map<String, Object?> doc, int dock) =>
    (_docks(doc)[dock] as Map).cast<String, Object?>();

/// [doc] with a new dock on [edge], last in the order, holding a
/// Navigation card. And its place.
({Map<String, Object?> doc, int dock}) addDock(
  Map<String, Object?> doc,
  String edge,
) {
  final next = copyDashboardDoc(doc);
  final docks = _docks(next)
    ..add({
      'id': 'dock${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
      'edge': edge,
      'cards': [newCard('navigation')],
    });
  return (doc: next, dock: docks.length - 1);
}

/// The edge a new dock takes: the first of left, bottom, top and right
/// that no dock stands on yet, else left.
String freeDockEdge(Map<String, Object?> doc) {
  final taken = {
    for (final d in (doc['docks'] as List?) ?? const [])
      if (d is Map) d['edge'] ?? 'left',
  };
  return const [
    'left',
    'bottom',
    'top',
    'right',
  ].firstWhere((e) => !taken.contains(e), orElse: () => 'left');
}

/// [doc] without the dock at [dock] and its cards.
Map<String, Object?> removeDock(Map<String, Object?> doc, int dock) {
  final next = copyDashboardDoc(doc);
  _docks(next).removeAt(dock);
  return next;
}

/// [doc] with the dock at [dock] one place earlier ([by] -1) or later (1)
/// in the order docks are laid out in, or null when it cannot move.
({Map<String, Object?> doc, int dock})? moveDock(
  Map<String, Object?> doc,
  int dock,
  int by,
) {
  final next = copyDashboardDoc(doc);
  final docks = _docks(next);
  final target = dock + by;
  if (target < 0 || target >= docks.length) return null;
  docks.insert(target, docks.removeAt(dock));
  return (doc: next, dock: target);
}

/// [doc] with the dock at [dock] replaced by [value].
Map<String, Object?> replaceDock(
  Map<String, Object?> doc,
  int dock,
  Map<String, Object?> value,
) {
  final next = copyDashboardDoc(doc);
  _docks(next)[dock] = copyDashboardDoc(value);
  return next;
}

/// The card at [at], as a plain map.
Map<String, Object?> cardAt(Map<String, Object?> doc, CardAt at) =>
    (_cards(doc, at.view, at.section)[at.card] as Map).cast<String, Object?>();

/// [doc] with the card at [at] replaced by [card].
Map<String, Object?> replaceCard(
  Map<String, Object?> doc,
  CardAt at,
  Map<String, Object?> card,
) {
  final next = copyDashboardDoc(doc);
  _cards(next, at.view, at.section)[at.card] = copyDashboardDoc(card);
  return next;
}

/// [doc] without the card at [at]. Its section stays, empty, as in Home
/// Assistant: sections come and go on their own.
Map<String, Object?> removeCard(Map<String, Object?> doc, CardAt at) {
  final next = copyDashboardDoc(doc);
  _cards(next, at.view, at.section).removeAt(at.card);
  return next;
}

/// [doc] with a copy of the card at [at] right after it, and where the copy
/// is.
({Map<String, Object?> doc, CardAt at}) duplicateCard(
  Map<String, Object?> doc,
  CardAt at,
) {
  final next = copyDashboardDoc(doc);
  final cards = _cards(next, at.view, at.section);
  final copy = copyDashboardDoc((cards[at.card] as Map).cast<String, Object?>())
    ..remove('id');
  cards.insert(at.card + 1, copy);
  return (
    doc: next,
    at: (view: at.view, section: at.section, card: at.card + 1),
  );
}

/// [doc] with the card at [at] one place earlier ([by] -1) or later (1),
/// and where it went. Past the start or end of its section it moves into
/// the section before or after. Null when it cannot move further.
({Map<String, Object?> doc, CardAt at})? moveCard(
  Map<String, Object?> doc,
  CardAt at,
  int by,
) {
  final next = copyDashboardDoc(doc);
  final sections = _sections(next, at.view);
  final cards = _cards(next, at.view, at.section);
  final target = at.card + by;
  if (target >= 0 && target < cards.length) {
    final card = cards.removeAt(at.card);
    cards.insert(target, card);
    return (doc: next, at: (view: at.view, section: at.section, card: target));
  }
  // A header or footer card stays in its band.
  if (at.section < 0) return null;
  final section = at.section + by;
  if (section < 0 || section >= sections.length) return null;
  final card = cards.removeAt(at.card);
  final into = _cards(next, at.view, section);
  final place = by < 0 ? into.length : 0;
  into.insert(place, card);
  return (doc: next, at: (view: at.view, section: section, card: place));
}

/// [doc] with the card at [at] dragged into [section] of its view (a
/// section, the header or the footer), before the card that is [before]
/// there now, or at its end when [before] is null. And where it went.
({Map<String, Object?> doc, CardAt at}) placeCard(
  Map<String, Object?> doc,
  CardAt at,
  int section,
  int? before,
) {
  final next = copyDashboardDoc(doc);
  final card = _cards(next, at.view, at.section).removeAt(at.card);
  final into = _cards(next, at.view, section);
  var place = before ?? into.length;
  // The card left a place before [before] in its own section.
  if (section == at.section && before != null && before > at.card) place--;
  place = place.clamp(0, into.length);
  into.insert(place, card);
  return (doc: next, at: (view: at.view, section: section, card: place));
}

/// Where a card shown at [shown] while the card at [from] is dragged to
/// [to] stands in the document before the drag, so it keeps its widget.
CardAt cardBeforePlace(CardAt shown, CardAt from, CardAt to) {
  if (shown.section == to.section && shown.card == to.card) return from;
  var i = shown.card;
  if (shown.section == to.section && i > to.card) i--;
  if (shown.section == from.section && i >= from.card) i++;
  return (view: shown.view, section: shown.section, card: i);
}

/// [doc] with [card] at the end of [section] of [view], or in a new
/// section at the end of the view when [section] is null or the view has
/// none. And where the card went.
({Map<String, Object?> doc, CardAt at}) addCard(
  Map<String, Object?> doc,
  int view,
  int? section,
  Map<String, Object?> card,
) {
  final next = copyDashboardDoc(doc);
  final sections = _sections(next, view);
  if (section != null && section < 0) {
    final cards = _cards(next, view, section)..add(copyDashboardDoc(card));
    return (
      doc: next,
      at: (view: view, section: section, card: cards.length - 1),
    );
  }
  if (section == null || section >= sections.length) {
    sections.add({
      'cards': [copyDashboardDoc(card)],
    });
    return (doc: next, at: (view: view, section: sections.length - 1, card: 0));
  }
  final cards = _cards(next, view, section)..add(copyDashboardDoc(card));
  return (
    doc: next,
    at: (view: view, section: section, card: cards.length - 1),
  );
}

/// [doc] with an empty section at the end of [view], and its place.
({Map<String, Object?> doc, int section}) addSection(
  Map<String, Object?> doc,
  int view,
) {
  final next = copyDashboardDoc(doc);
  final sections = _sections(next, view)..add({'cards': <Object?>[]});
  return (doc: next, section: sections.length - 1);
}

/// [doc] without the section at [section] of [view], cards and all.
Map<String, Object?> removeSection(
  Map<String, Object?> doc,
  int view,
  int section,
) {
  final next = copyDashboardDoc(doc);
  _sections(next, view).removeAt(section);
  return next;
}

/// [doc] with a copy of the section at [section] right after it, and the
/// copy's place.
({Map<String, Object?> doc, int section}) duplicateSection(
  Map<String, Object?> doc,
  int view,
  int section,
) {
  final next = copyDashboardDoc(doc);
  final sections = _sections(next, view);
  final copy = copyDashboardDoc(
    (sections[section] as Map).cast<String, Object?>(),
  )..remove('id');
  sections.insert(section + 1, copy);
  return (doc: next, section: section + 1);
}

/// [doc] with the section at [section] one place earlier ([by] -1) or
/// later (1), and its new place. Null at the start or end of the view.
({Map<String, Object?> doc, int section})? moveSection(
  Map<String, Object?> doc,
  int view,
  int section,
  int by,
) {
  final next = copyDashboardDoc(doc);
  final sections = _sections(next, view);
  final target = section + by;
  if (target < 0 || target >= sections.length) return null;
  sections.insert(target, sections.removeAt(section));
  return (doc: next, section: target);
}

/// [doc] with the section at [from] taken out and put back at [to], as a
/// drag drops it on another section, and its new place. Null when it would
/// not move.
({Map<String, Object?> doc, int section})? moveSectionTo(
  Map<String, Object?> doc,
  int view,
  int from,
  int to,
) {
  final sections = (_view(doc, view)['sections'] as List?) ?? const [];
  if (from == to ||
      from < 0 ||
      to < 0 ||
      from >= sections.length ||
      to >= sections.length) {
    return null;
  }
  final next = copyDashboardDoc(doc);
  final moved = _sections(next, view);
  moved.insert(to, moved.removeAt(from));
  return (doc: next, section: to);
}

/// [doc] with the section at [from] standing in [column], right above the
/// section at [before] or at the bottom of the column when [before] is
/// null, its new place, and every section's old place in the new order.
/// [columns] holds the column each section stands in on screen (null for
/// one not shown) and [count] how many there are: they are written into
/// the view first, so the other sections stay where they are.
({Map<String, Object?> doc, int section, List<int> order}) placeSection(
  Map<String, Object?> doc,
  int view,
  int from,
  int column,
  int? before, {
  required List<int?> columns,
  required int count,
}) {
  final next = _pinColumns(copyDashboardDoc(doc), view, columns, count);
  final sections = _sections(next, view);
  final order = List<int>.generate(sections.length, (i) => i);
  final moved = (sections.removeAt(from) as Map).cast<String, Object?>()
    ..['column'] = column;
  order.removeAt(from);
  var at = sections.length;
  if (before != null && before != from) {
    at = before > from ? before - 1 : before;
  } else {
    // At the bottom of the column: after its last section.
    for (var i = sections.length - 1; i >= 0; i--) {
      if ((sections[i] as Map)['column'] == column) {
        at = i + 1;
        break;
      }
    }
  }
  sections.insert(at, moved);
  order.insert(at, from);
  return (doc: next, section: at, order: order);
}

/// [doc] with an empty section at the bottom of [column] of [view], and
/// its place. [columns] and [count] pin the other sections, as for
/// [placeSection].
({Map<String, Object?> doc, int section}) addSectionTo(
  Map<String, Object?> doc,
  int view,
  int column, {
  required List<int?> columns,
  required int count,
}) {
  final next = _pinColumns(copyDashboardDoc(doc), view, columns, count);
  final sections = _sections(next, view)
    ..add({'column': column, 'cards': <Object?>[]});
  return (doc: next, section: sections.length - 1);
}

/// [doc] with [view] split into columns of [widths] (percentages, any
/// positive numbers kept as weights).
Map<String, Object?> withColumnWidths(
  Map<String, Object?> doc,
  int view,
  List<num> widths,
) {
  final next = copyDashboardDoc(doc);
  _view(next, view)['column_widths'] = [
    for (final w in widths) w == w.roundToDouble() ? w.round() : w,
  ];
  return next;
}

/// [doc] (already a copy) with each section of [view] standing in the
/// column [columns] gives it and the view set to [count] columns, so a
/// view laid out by the shortest column keeps its look once sections are
/// placed by hand.
Map<String, Object?> _pinColumns(
  Map<String, Object?> doc,
  int view,
  List<int?> columns,
  int count,
) {
  final v = _view(doc, view);
  if (v['max_columns'] != count) {
    if (count == 4) {
      v.remove('max_columns');
    } else {
      v['max_columns'] = count;
    }
  }
  final sections = _sections(doc, view);
  for (var i = 0; i < sections.length && i < columns.length; i++) {
    final c = columns[i];
    if (c != null) (sections[i] as Map)['column'] = c;
  }
  return doc;
}

/// [doc] with the section at [section] spanning [span] of the view's
/// columns (1 to 4), or one when [span] is 1, as Home Assistant leaves it
/// out then.
Map<String, Object?> withSectionSpan(
  Map<String, Object?> doc,
  int view,
  int section,
  int span,
) {
  final next = copyDashboardDoc(doc);
  final s = (_sections(next, view)[section] as Map).cast<String, Object?>();
  if (span <= 1) {
    s.remove('column_span');
  } else {
    s['column_span'] = span.clamp(1, 4);
  }
  return next;
}

/// [doc] with [key] of the section at [section] of [view] set to [value],
/// or removed when [value] is null.
Map<String, Object?> withSectionField(
  Map<String, Object?> doc,
  int view,
  int section,
  String key,
  Object? value,
) {
  final next = copyDashboardDoc(doc);
  final sections = _sections(next, view);
  sections[section] = withField(
    (sections[section] as Map).cast<String, Object?>(),
    key,
    value,
  );
  return next;
}

/// [doc] with the section at [section] of [view] replaced by [map].
Map<String, Object?> replaceSection(
  Map<String, Object?> doc,
  int view,
  int section,
  Map<String, Object?> map,
) {
  final next = copyDashboardDoc(doc);
  _sections(next, view)[section] = copyDashboardDoc(map);
  return next;
}

/// [doc] with the view at [view] replaced by [map].
Map<String, Object?> replaceView(
  Map<String, Object?> doc,
  int view,
  Map<String, Object?> map,
) {
  final next = copyDashboardDoc(doc);
  _views(next)[view] = copyDashboardDoc(map);
  return next;
}

/// [doc] with a new view after the others, named [title] and starting
/// with its name as a Heading card, as a new dashboard does. And its path,
/// made from the name and free among the dashboard's views.
({Map<String, Object?> doc, String path}) addView(
  Map<String, Object?> doc,
  String title,
) {
  final next = copyDashboardDoc(doc);
  final views = _views(next);
  final taken = {
    for (final (i, v) in views.indexed) '${(v as Map)['path'] ?? i}',
  };
  final base = dashboardSlug(title);
  var path = base.isEmpty ? 'view' : base;
  for (var i = 2; taken.contains(path); i++) {
    path = '${base.isEmpty ? 'view' : base}-$i';
  }
  views.add({
    'path': path,
    'title': title,
    'sections': [
      {
        'cards': [
          {'type': 'heading', 'heading': title},
        ],
      },
    ],
  });
  return (doc: next, path: path);
}

/// [doc] without the view at [view], or null for a dashboard's only view.
/// A dashboard that went back to that view when idle no longer goes back
/// anywhere, rather than to a view nobody picked.
Map<String, Object?>? removeView(Map<String, Object?> doc, int view) {
  if (_views(doc).length <= 1) return null;
  final next = copyDashboardDoc(doc);
  _views(next).removeAt(view);
  return withoutLostIdleReturn(next);
}

/// [doc] without an `idle_return` that names a view the dashboard does not
/// have, as after that view was removed or the views were replaced from a
/// file. An `idle_return` set to the kiosk's default view (no `view` key)
/// stays. [doc] itself when there is nothing to drop.
Map<String, Object?> withoutLostIdleReturn(Map<String, Object?> doc) {
  final back = doc['idle_return'];
  if (back == null) return doc;
  if (back is Map && (!back.containsKey('view') || back['view'] == null)) {
    return doc;
  }
  final views = doc['views'];
  final there =
      back is Map &&
      views is List &&
      views.indexed.any(
        (v) =>
            v.$2 is Map && '${(v.$2 as Map)['path'] ?? v.$1}' == back['view'],
      );
  return there ? doc : ({...doc}..remove('idle_return'));
}

/// [doc] going back to the view at [path] (or the kiosk's default view when
/// [path] is empty) after [seconds] with no one using it (`idle_return`), or
/// staying where it is when [path] is null.
Map<String, Object?> withIdleReturn(
  Map<String, Object?> doc,
  String? path, {
  int seconds = idleReturnSeconds,
}) {
  final next = copyDashboardDoc(doc);
  if (path == null) {
    next.remove('idle_return');
  } else {
    next['idle_return'] = {
      if (path.isNotEmpty) 'view': path,
      'seconds': seconds.clamp(idleReturnLeast, idleReturnMost),
    };
  }
  return next;
}

/// [doc] with its close button shown or not when it is opened over the
/// kiosk. Only a hidden one is written (`close_button: false`), so a
/// dashboard that never changed it keeps its document.
Map<String, Object?> withCloseButton(Map<String, Object?> doc, bool shown) {
  final next = copyDashboardDoc(doc);
  if (shown) {
    next.remove('close_button');
  } else {
    next['close_button'] = false;
  }
  return next;
}

/// The `confirmation` of a cover's own buttons ([raw], see
/// [coverConfirmation]) with its `open`, `close` or `text` ([key]) set to
/// [value]. Null once neither button asks, so a cover that asks nothing
/// keeps no question either.
Map<String, Object?>? withCoverConfirmation(
  Object? raw,
  String key,
  Object? value,
) {
  final next = withField(
    raw is Map ? raw.cast<String, Object?>() : const {},
    key,
    value == false ? null : value,
  );
  return next['open'] == true || next['close'] == true ? next : null;
}

/// [doc] with its cards showing each entity's own name ([on]) or Home
/// Assistant's full one. Only the short names are written (`short_names:
/// true`), so a dashboard that never changed it keeps its document.
Map<String, Object?> withShortNames(
  Map<String, Object?> doc, {
  required bool on,
}) {
  final next = copyDashboardDoc(doc);
  if (on) {
    next['short_names'] = true;
  } else {
    next.remove('short_names');
  }
  return next;
}

/// [doc] wearing [skin] in place of the skin under Settings > Native
/// Dashboards, or that one again with null. Only a skin of its own is
/// written (`skin: wood`), so a dashboard that never changed it keeps its
/// document.
Map<String, Object?> withSkin(Map<String, Object?> doc, String? skin) {
  final next = copyDashboardDoc(doc);
  if (skin != null && skin.trim().isNotEmpty) {
    next['skin'] = skin.trim();
  } else {
    next.remove('skin');
  }
  return next;
}

/// [spacing], a dashboard's or a view's `spacing`, with [value] logical
/// pixels [between] its `cards` or its `sections`, or with the usual room
/// there again with null. Null when nothing is left to write, so a part
/// that sets no spacing keeps none in its document.
Map<String, Object?>? spacingWith(Object? spacing, String between, num? value) {
  final next = <String, Object?>{
    if (spacing case final Map old) ...old.cast<String, Object?>(),
  };
  if (value == null) {
    next.remove(between);
  } else {
    next[between] = value;
  }
  return next.isEmpty ? null : next;
}

/// [doc] with [value] logical pixels [between] the `cards` or the
/// `sections` of its views, or the usual room there again with null.
Map<String, Object?> withDashboardSpacing(
  Map<String, Object?> doc,
  String between,
  num? value,
) {
  final next = copyDashboardDoc(doc);
  final spacing = spacingWith(next['spacing'], between, value);
  if (spacing == null) {
    next.remove('spacing');
  } else {
    next['spacing'] = spacing;
  }
  return next;
}

/// [doc] with [value] as what its popups take for the look key [key], such
/// as `width`, kept as `popup_` and the key. Nothing, an empty
/// text or an empty object removes it, so a dashboard that never changed
/// it keeps its document.
Map<String, Object?> withPopupDefault(
  Map<String, Object?> doc,
  String key,
  Object? value,
) {
  final next = copyDashboardDoc(doc);
  if (value == null ||
      (value is String && value.isEmpty) ||
      (value is Map && value.isEmpty)) {
    next.remove('popup_$key');
  } else {
    next['popup_$key'] = value;
  }
  return next;
}

/// The color a dashboard's or a view's own background starts as when its
/// kind becomes Color: the one Settings > Native Dashboards starts with.
const ownBackgroundColor = '#1e3a8a';

/// A dashboard's or a view's `background` once its kind is [kind]: null,
/// for none of its own, with a kind that is not one of
/// [ownBackgroundKinds]. A color keeps the one [old] had or starts as
/// [ownBackgroundColor], a gradient the same with [defaultGradient], and an
/// image keeps the address [old] had.
Map<String, Object?>? backgroundOfKind(Object? old, String kind) {
  String? had(String key) => switch (old) {
    final Map m when m[key] is String => m[key] as String,
    _ => null,
  };
  return switch (kind) {
    'skin' => {'type': 'skin'},
    'color' => {'type': 'color', 'color': had('color') ?? ownBackgroundColor},
    'gradient' => {
      'type': 'gradient',
      'gradient': had('gradient') ?? defaultGradient,
    },
    'image' => {'type': 'image', 'image': ?had('image')},
    _ => null,
  };
}

/// A dashboard's or a view's `background` ([old]) with the color, the
/// gradient or the address of its kind ([key]: `color`, `gradient` or
/// `image`) set to [value], or without it when [value] is empty.
Map<String, Object?>? backgroundWith(Object? old, String key, Object? value) {
  if (old is! Map) return null;
  final text = value is String ? value.trim() : '';
  return {
    for (final e in old.entries)
      if (e.key != key) '${e.key}': e.value,
    if (text.isNotEmpty) key: text,
  };
}

/// [doc] with [background] as the dashboard's own, or with none.
Map<String, Object?> withDashboardBackground(
  Map<String, Object?> doc,
  Map<String, Object?>? background,
) {
  final next = copyDashboardDoc(doc);
  if (background == null) {
    next.remove('background');
  } else {
    next['background'] = background;
  }
  return next;
}

/// [doc] with the view at [view] one place earlier ([by] -1) or later (1),
/// or null at the start or end.
Map<String, Object?>? moveView(Map<String, Object?> doc, int view, int by) {
  final target = view + by;
  if (target < 0 || target >= _views(doc).length) return null;
  final next = copyDashboardDoc(doc);
  final views = _views(next);
  views.insert(target, views.removeAt(view));
  return next;
}

/// [doc] with its views in the order of [paths]. A view [paths] leaves out
/// keeps its place after the others. A Navigation card with buttons of its
/// own takes the new order too: its buttons for views trade places among
/// themselves, and a button for anything else, as a link, keeps its place.
Map<String, Object?> orderViews(Map<String, Object?> doc, List<String> paths) {
  final next = copyDashboardDoc(doc);
  final views = _views(next);
  final order = [
    ...paths,
    for (final v in views)
      if (v is Map && !paths.contains('${v['path'] ?? ''}'))
        '${v['path'] ?? ''}',
  ];
  List<T> sorted<T>(List<T> items, String Function(T) path) {
    int rank(T x) => order.indexOf(path(x));
    final indexed = [...items.indexed]
      ..sort((a, b) {
        final by = rank(a.$2).compareTo(rank(b.$2));
        return by != 0 ? by : a.$1.compareTo(b.$1);
      });
    return [for (final (_, x) in indexed) x];
  }

  final ordered = sorted(views, (v) => v is Map ? '${v['path'] ?? ''}' : '');
  views
    ..clear()
    ..addAll(ordered);
  void walk(Object? node) {
    if (node is List) {
      node.forEach(walk);
    } else if (node is Map) {
      final buttons = node['buttons'];
      if (node['type'] == 'navigation' && buttons is List) {
        String path(Object? b) => b is Map ? '${b['navigation_path']}' : '';
        final slots = [
          for (final (i, b) in buttons.indexed)
            if (order.contains(path(b))) i,
        ];
        final moved = sorted([for (final i in slots) buttons[i]], path);
        for (final (k, i) in slots.indexed) {
          buttons[i] = moved[k];
        }
      }
      node.values.forEach(walk);
    }
  }

  walk(next['views']);
  walk(next['docks']);
  return next;
}

/// [doc] with the view at [view] holding [key] set to [value], or without
/// it when [value] is null or empty.
Map<String, Object?> withViewField(
  Map<String, Object?> doc,
  int view,
  String key,
  Object? value,
) {
  final next = copyDashboardDoc(doc);
  final views = _views(next);
  views[view] = withField(_view(next, view), key, value);
  return next;
}

/// The card types the editor offers, in the order of its Add card picker.
const editableCardTypes = [
  'tile',
  'cover',
  'vacuum',
  'fan',
  'light',
  'thermostat',
  'button',
  'entities',
  'sensor',
  'statistic',
  'mini-graph',
  'clock-weather',
  'clock',
  'mini-media-player',
  'timers',
  'time-alarm',
  'calendar',
  'todo',
  'profile-switcher',
  'energy-flow',
  'picture-entity',
  'heading',
  'navigation',
  'glance',
  'picture',
  'badges',
  'markdown',
  'template',
  'vertical-stack',
  'horizontal-stack',
  'grid',
  'gauge',
  'separator',
  'pill',
  'popup',
  'swipe',
  'tabs',
  'map',
];

/// The entity domains a card type takes, empty for any.
List<String> cardEntityDomains(String type) => switch (type) {
  'light' => const ['light'],
  'thermostat' => const ['climate'],
  'sensor' => const ['sensor', 'binary_sensor'],
  'mini-graph' || 'statistic' => const ['sensor'],
  'gauge' => const ['sensor', 'number', 'input_number', 'counter'],
  'clock-weather' => const ['weather'],
  'picture-entity' => const ['camera'],
  'cover' => const ['cover'],
  'vacuum' => const ['vacuum'],
  'fan' => const ['fan'],
  'mini-media-player' => const ['media_player'],
  _ => const [],
};

/// Whether a card type is about one entity, and so needs one picked.
bool cardNeedsEntity(String type) => const {
  'tile',
  'light',
  'thermostat',
  'sensor',
  'statistic',
  'gauge',
  'pill',
  'clock-weather',
  'picture-entity',
  'cover',
  'vacuum',
  'fan',
}.contains(type);

/// A new card of [type], before its entity is picked.
Map<String, Object?> newCard(String type) => switch (type) {
  'thermostat' => {
    'type': 'thermostat',
    'features': [
      {'type': 'climate-hvac-modes'},
    ],
  },
  'entities' ||
  'mini-graph' ||
  'glance' ||
  'map' ||
  'badges' => {'type': type, 'entities': <Object?>[]},
  // A cover card shows its buttons to begin with.
  'cover' => {'type': 'cover', 'show_buttons_control': true},
  'heading' => {'type': 'heading', 'heading': ''},
  // A Statistic card starts on today.
  'statistic' => {'type': 'statistic', 'period': statisticPeriodOf('today')},
  'vertical-stack' ||
  'horizontal-stack' ||
  'grid' ||
  'popup' ||
  'swipe' ||
  'tabs' => {'type': type, 'cards': <Object?>[]},
  _ => _pluginCard(type) ?? {'type': type},
};

/// A plugin's card of [type] at the size it asks for, or null when no
/// plugin brings that type or it asks for none. One that asks for `auto`
/// rows starts sized to its content.
Map<String, Object?>? _pluginCard(String type) {
  final card = dashboardPluginCards[type];
  if (card == null) return null;
  if (card.autoRows) {
    return withContentHeight({'type': type}, card.columns ?? 12);
  }
  if (card.columns == null && card.rows == null) return null;
  return withGrid({'type': type}, card.columns ?? 12, card.rows ?? 2);
}

/// The feature types a tile of [entity] offers in its settings, in the
/// order the tile draws them. With the entity's [attributes], a feature
/// the entity cannot do is left out: a color temperature for a light with
/// none, a position for a cover that only opens and closes,
/// oscillation for a fan that stands still.
List<String> tileFeaturesFor(
  String? entity, [
  Map<String, Object?>? attributes,
]) {
  final supported = switch (attributes?['supported_features']) {
    final int f => f,
    _ => null,
  };
  final colorModes = attributes?['supported_color_modes'];
  return switch (entity?.split('.').first) {
    'light' => [
      'light-brightness',
      if (colorModes is! List || colorModes.contains('color_temp'))
        'light-color-temp',
      'toggle',
    ],
    'cover' => [
      'cover-open-close',
      // Home Assistant's SET_POSITION.
      if (supported == null || supported & 4 != 0) 'cover-position',
    ],
    'fan' => [
      'fan-speed',
      // Home Assistant's PRESET_MODE, OSCILLATE and DIRECTION.
      if (supported == null || supported & 8 != 0) 'fan-preset-modes',
      if (supported == null || supported & 2 != 0) 'fan-oscillate',
      if (supported == null || supported & 4 != 0) 'fan-direction',
      'toggle',
    ],
    'input_select' || 'select' => const ['select-options'],
    'climate' => const ['climate-hvac-modes', 'target-temperature'],
    'lock' => const ['lock-commands'],
    'vacuum' => const ['vacuum-commands'],
    'alarm_control_panel' => const ['alarm-modes'],
    'number' || 'input_number' => const ['numeric-input'],
    'text' || 'input_text' => const ['text-input'],
    'media_player' => const ['media-player-volume-slider'],
    'switch' ||
    'input_boolean' ||
    'humidifier' ||
    'siren' ||
    'automation' => const ['toggle'],
    _ => const [],
  };
}

/// [card] with its size on the section's 12 column grid.
Map<String, Object?> withGrid(
  Map<String, Object?> card,
  int columns,
  int rows,
) => {
  ...card,
  'grid_options': {'columns': columns.clamp(1, 12), 'rows': rows.clamp(1, 12)},
};

/// [card] [columns] wide, sized to its content: its `grid_options` without
/// rows.
Map<String, Object?> withContentHeight(
  Map<String, Object?> card,
  int columns,
) => {
  ...card,
  'grid_options': {'columns': columns.clamp(1, 12)},
};

/// What Show name writes on a Tile card, a Light card or a row of an
/// Entities card: `show_name: false` to hide the name, which keeps a name
/// of its own for when it shows again, and nothing to show it. A `name`
/// of no text hides the name too (see [showsOwnName]), so it goes when the
/// name is to show.
Map<String, Object?> withNameShown(Map<String, Object?> config, bool shown) {
  final next = {...config};
  if (!shown) return next..['show_name'] = false;
  next.remove('show_name');
  if (next['name'] case final String name when name.trim().isEmpty) {
    next.remove('name');
  }
  return next;
}

/// [card] with [key] set to [value], or without it when [value] is null or
/// empty.
Map<String, Object?> withField(
  Map<String, Object?> card,
  String key,
  Object? value,
) {
  final next = {...card};
  if (value == null || value == '' || (value is List && value.isEmpty)) {
    next.remove(key);
  } else {
    next[key] = value;
  }
  return next;
}

/// The working copy of a dashboard in edit mode: what is on screen, the
/// steps to undo and redo, and the card picked. Saving is the manager's.
class DashboardEditor extends ChangeNotifier {
  DashboardEditor(Map<String, Object?> doc) : _doc = copyDashboardDoc(doc) {
    _parse();
  }

  Map<String, Object?> _doc;
  late NativeDashboard _dashboard;
  final _undo = <Map<String, Object?>>[];
  final _redo = <Map<String, Object?>>[];
  CardAt? _selected;

  /// What the last step changed, when it can take the next change into
  /// itself: typing a name is one step to undo, not one per letter.
  String? _merge;

  /// The document as edited.
  Map<String, Object?> get doc => _doc;

  /// The document as a dashboard, for drawing.
  NativeDashboard get dashboard => _dashboard;

  CardAt? get selected => _selected;

  /// The section picked, by its place in the view on screen, or null. A
  /// card and a section are never picked together.
  int? get selectedSection => _section;
  int? _section;

  /// The dock picked, by its place in the dashboard's docks, or null.
  int? get selectedDock => _dock;
  int? _dock;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Whether anything changed since edit mode began.
  bool get changed => _undo.isNotEmpty;

  void _parse() => _dashboard = NativeDashboard.fromJson(_doc, kiosk: _kiosk);

  /// The kiosk whose entities the cards show, by its fleet id, or null for
  /// this one: what Preview as is set to.
  String? get kiosk => _kiosk;
  String? _kiosk;
  set kiosk(String? id) {
    if (id == _kiosk) return;
    _kiosk = id;
    _parse();
    notifyListeners();
  }

  /// Takes [next] as the document, one step the undo can go back on, with
  /// [select] picked. Changes with the same [merge] key in a row are one
  /// step.
  void apply(
    Map<String, Object?> next, {
    CardAt? select,
    int? section,
    int? dock,
    String? merge,
  }) {
    final before = _doc;
    _doc = next;
    try {
      _parse();
    } on FormatException {
      _doc = before;
      rethrow;
    }
    if (merge == null || merge != _merge || _undo.isEmpty) _undo.add(before);
    _merge = merge;
    _redo.clear();
    _selected = select;
    _section = select == null ? section : null;
    _dock = select == null && section == null ? dock : null;
    notifyListeners();
  }

  void select(CardAt? at) {
    if (_selected == at && _section == null && _dock == null) return;
    _selected = at;
    _section = null;
    _dock = null;
    _merge = null;
    notifyListeners();
  }

  /// Picks the section at [section] of the view on screen, or none.
  void selectSection(int? section) {
    if (_section == section && _selected == null && _dock == null) return;
    _section = section;
    _selected = null;
    _dock = null;
    _merge = null;
    notifyListeners();
  }

  /// Picks the dock at [dock] of the dashboard, or none.
  void selectDock(int? dock) {
    if (_dock == dock && _selected == null && _section == null) return;
    _dock = dock;
    _selected = null;
    _section = null;
    _merge = null;
    notifyListeners();
  }

  void undo() {
    if (_undo.isEmpty) return;
    _merge = null;
    _redo.add(_doc);
    _doc = _undo.removeLast();
    _parse();
    _selected = null;
    _section = null;
    _dock = null;
    notifyListeners();
  }

  void redo() {
    if (_redo.isEmpty) return;
    _merge = null;
    _undo.add(_doc);
    _doc = _redo.removeLast();
    _parse();
    _selected = null;
    _section = null;
    _dock = null;
    notifyListeners();
  }
}

/// One edit the remote admin's editor asks for by name, [op] with its
/// [args], applied to [doc] by the same functions the device's editor
/// uses. Returns the new document and where the edit landed (`at` for a
/// card, `section`, `path` for a view), or throws a [FormatException] for
/// an edit that does not apply.
({Map<String, Object?> doc, Map<String, Object?> landed}) applyDashboardOp(
  Map<String, Object?> doc,
  String op,
  Map<String, Object?> args,
) {
  int number(String key) => switch (args[key]) {
    final int n => n,
    final num n => n.toInt(),
    _ => throw FormatException('$key required'),
  };
  CardAt at() => switch (args['at']) {
    final Map m => (
      view: (m['view'] as num).toInt(),
      section: (m['section'] as num).toInt(),
      card: (m['card'] as num).toInt(),
    ),
    _ => throw const FormatException('at required'),
  };
  // The column each section stands in on screen, as the editor drew it.
  List<int?> pins() => [
    if (args['columns'] case final List list)
      for (final c in list) (c as num?)?.toInt(),
  ];
  Map<String, Object?> cardOf(Map<String, Object?> at) => {
    'view': at['view'],
    'section': at['section'],
    'card': at['card'],
  };
  Map<String, Object?> where(CardAt a) =>
      cardOf({'view': a.view, 'section': a.section, 'card': a.card});
  try {
    switch (op) {
      case 'doc':
        final next = args['doc'];
        if (next is! Map) throw const FormatException('doc required');
        return (doc: copyDashboardDoc(next.cast()), landed: const {});
      case 'card.set':
        final card = args['card'];
        if (card is! Map) throw const FormatException('card required');
        final a = at();
        return (
          doc: replaceCard(doc, a, card.cast()),
          landed: {'at': where(a)},
        );
      case 'card.remove':
        return (doc: removeCard(doc, at()), landed: const {});
      case 'card.duplicate':
        final r = duplicateCard(doc, at());
        return (doc: r.doc, landed: {'at': where(r.at)});
      case 'card.move':
        final r = moveCard(doc, at(), number('by'));
        if (r == null) throw const FormatException('cannot move further');
        return (doc: r.doc, landed: {'at': where(r.at)});
      case 'card.place':
        final r = placeCard(
          doc,
          at(),
          number('section'),
          (args['before'] as num?)?.toInt(),
        );
        return (doc: r.doc, landed: {'at': where(r.at)});
      case 'dock.add':
        final r = addDock(doc, '${args['edge'] ?? freeDockEdge(doc)}');
        return (doc: r.doc, landed: {'dock': r.dock});
      case 'dock.remove':
        final d = number('dock');
        dockAt(doc, d);
        return (doc: removeDock(doc, d), landed: const {});
      case 'dock.move':
        final r = moveDock(doc, number('dock'), number('by'));
        if (r == null) throw const FormatException('cannot move further');
        return (doc: r.doc, landed: {'dock': r.dock});
      case 'card.add':
        final type = '${args['type'] ?? ''}';
        if (!editableCardTypes.contains(type) &&
            dashboardPluginCards[type] == null) {
          throw FormatException('unknown card type $type');
        }
        final r = addCard(
          doc,
          number('view'),
          (args['section'] as num?)?.toInt(),
          newCard(type),
        );
        return (doc: r.doc, landed: {'at': where(r.at)});
      case 'section.add':
        final r = addSection(doc, number('view'));
        return (doc: r.doc, landed: {'section': r.section});
      case 'section.remove':
        return (
          doc: removeSection(doc, number('view'), number('section')),
          landed: const {},
        );
      case 'section.duplicate':
        final r = duplicateSection(doc, number('view'), number('section'));
        return (doc: r.doc, landed: {'section': r.section});
      case 'section.span':
        return (
          doc: withSectionSpan(
            doc,
            number('view'),
            number('section'),
            number('span'),
          ),
          landed: {'section': number('section')},
        );
      case 'section.set':
        return (
          doc: withSectionField(
            doc,
            number('view'),
            number('section'),
            '${args['key']}',
            args['value'],
          ),
          landed: {'section': number('section')},
        );
      case 'section.place':
        final r = placeSection(
          doc,
          number('view'),
          number('section'),
          number('column'),
          (args['before'] as num?)?.toInt(),
          columns: pins(),
          count: number('count'),
        );
        return (doc: r.doc, landed: {'section': r.section});
      case 'section.addTo':
        final r = addSectionTo(
          doc,
          number('view'),
          number('column'),
          columns: pins(),
          count: number('count'),
        );
        return (doc: r.doc, landed: {'section': r.section});
      case 'view.columns':
        final widths = args['widths'];
        if (widths is! List) throw const FormatException('widths required');
        return (
          doc: widths.isEmpty
              ? withViewField(doc, number('view'), 'column_widths', null)
              : withColumnWidths(doc, number('view'), [
                  for (final w in widths) w as num,
                ]),
          landed: const {},
        );
      case 'view.set':
        return (
          doc: withViewField(
            doc,
            number('view'),
            '${args['key']}',
            args['value'],
          ),
          landed: const {},
        );
      case 'view.add':
        final r = addView(doc, '${args['title'] ?? ''}'.trim());
        return (doc: r.doc, landed: {'path': r.path});
      case 'view.remove':
        final next = removeView(doc, number('view'));
        if (next == null) throw const FormatException('the last view stays');
        return (doc: next, landed: const {});
      case 'view.move':
        final next = moveView(doc, number('view'), number('by'));
        if (next == null) throw const FormatException('cannot move further');
        return (doc: next, landed: const {});
    }
  } on RangeError {
    throw const FormatException('no such part');
  } on TypeError {
    throw const FormatException('bad arguments');
  }
  throw FormatException('unknown edit $op');
}

/// The card at [path] inside [card], each step a place in a holder's
/// `cards`: a stack's card, or a card in a stack on a Tabs card's tab.
/// Null when the path leads nowhere, as after an Undo took a card away.
Map<String, Object?>? cardInside(Map<String, Object?> card, List<int> path) {
  var at = card;
  for (final i in path) {
    final list = at['cards'];
    if (list is! List || i < 0 || i >= list.length || list[i] is! Map) {
      return null;
    }
    at = (list[i] as Map).cast<String, Object?>();
  }
  return at;
}

/// Whether the page dots of the Swipe card at [at], or at [path] inside it,
/// have a heading to go in ([linkPageDots]). The cards of a dock and those
/// inside another card but a popup have none above them.
bool swipeHasHeading(Map<String, Object?> doc, CardAt at, List<int> path) {
  final List<Object?> beside;
  final int place;
  if (path.isEmpty) {
    if (dockOfSection(at.section) != null) return false;
    beside = _cards(doc, at.view, at.section);
    place = at.card;
  } else {
    final holder = cardInside(
      cardAt(doc, at),
      path.sublist(0, path.length - 1),
    );
    if (holder?['type'] != 'popup') return false;
    beside = holder!['cards'] as List;
    place = path.last;
  }
  // As if it asked for them there, whatever it is set to.
  final cards = [
    for (final (i, c) in beside.indexed)
      DashboardCard.fromJson({
        if (c is Map) ...c.cast<String, Object?>(),
        if (i == place) ...{'show_dots': true, 'dots_position': 'heading'},
      }, '$i'),
  ];
  return linkPageDots(cards)[place].dotsInHeading;
}

/// The Text scale in percent the card at [path] inside [card] takes from
/// the cards that hold it: the `text_scale` of the nearest one with its
/// own. Null when none has one, and the card takes its view's.
int? heldTextScale(Map<String, Object?> card, List<int> path) {
  for (var n = path.length - 1; n >= 0; n--) {
    final holder = cardInside(card, path.sublist(0, n));
    if (ownScalePercent(holder?['text_scale']) case final own?) return own;
  }
  return null;
}

/// The Icon scale in percent the card at [path] inside [card] takes from
/// the cards that hold it: the `icon_scale` of the nearest one with its
/// own. Null when none has one, and its icons are their usual size.
int? heldIconScale(Map<String, Object?> card, List<int> path) {
  for (var n = path.length - 1; n >= 0; n--) {
    final holder = cardInside(card, path.sublist(0, n));
    if (ownIconScalePercent(holder?['icon_scale']) case final own?) return own;
  }
  return null;
}

/// [card] with the card at [path] inside it replaced by [next].
Map<String, Object?> withCardInside(
  Map<String, Object?> card,
  List<int> path,
  Map<String, Object?> next,
) {
  if (path.isEmpty) return next;
  final list = card['cards'];
  if (list is! List || path.first >= list.length) return card;
  final i = path.first;
  final inner = (list[i] as Map).cast<String, Object?>();
  return withField(card, 'cards', [
    for (final (j, c) in list.indexed)
      j == i ? withCardInside(inner, path.sublist(1), next) : c,
  ]);
}
