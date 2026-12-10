/// The remote admin's code editor: a dashboard, one of its views or one of
/// its cards as YAML, and typed YAML made into the document to save.
///
/// The text is only ever a way in. What is saved is the document, checked
/// ([checkDashboardCode]) and brought up to date as any other save is, and
/// the editor's text is written from the stored document again each time
/// it opens. So a key renamed in a later version reads the new way the
/// next time, whoever typed the old one.
library;

import 'dashboard_editing.dart';
import 'dashboard_fields.dart';
import 'dashboard_model.dart';
import 'dashboard_yaml.dart';

/// What a code editor is open on: the dashboard, the view at [view], or
/// the card at [at], which is the one at [child] inside it when it holds
/// cards (a place in each holder on the way down).
class CodeTarget {
  const CodeTarget.dashboard()
    : scope = CodeScope.dashboard,
      view = 0,
      at = null,
      child = const [];
  const CodeTarget.view(this.view)
    : scope = CodeScope.view,
      at = null,
      child = const [];
  const CodeTarget.card(CardAt this.at, [this.child = const []])
    : scope = CodeScope.card,
      view = 0;

  final CodeScope scope;
  final int view;
  final CardAt? at;
  final List<int> child;

  /// The target a command's parameters name: `scope` (`dashboard`, `view`
  /// or `card`), `view` for a view, and `at` ({view, section, card}) with
  /// an optional `child` for a card. Null when they name none.
  static CodeTarget? of(Map<String, Object?> p) {
    switch (p['scope']) {
      case 'dashboard':
        return const CodeTarget.dashboard();
      case 'view':
        final v = p['view'];
        return v is num ? CodeTarget.view(v.toInt()) : null;
      case 'card':
        final a = p['at'];
        if (a is! Map) return null;
        final view = a['view'], section = a['section'], card = a['card'];
        if (view is! num || section is! num || card is! num) return null;
        final child = switch (p['child']) {
          final num i => [i.toInt()],
          final List list when list.every((x) => x is num) => [
            for (final x in list) (x as num).toInt(),
          ],
          null => const <int>[],
          _ => null,
        };
        if (child == null) return null;
        return CodeTarget.card((
          view: view.toInt(),
          section: section.toInt(),
          card: card.toInt(),
        ), child);
    }
    return null;
  }
}

/// The part of [doc] that [target] names, as the editor shows it: the
/// dashboard without the keys the app sets, a view or a card. Null when
/// the dashboard has no such part.
Map<String, Object?>? codePart(Map<String, Object?> doc, CodeTarget target) {
  try {
    switch (target.scope) {
      case CodeScope.dashboard:
        return {...doc}..removeWhere((k, _) => dashboardOwnKeys.contains(k));
      case CodeScope.view:
        final views = doc['views'];
        if (views is! List || target.view < 0 || target.view >= views.length) {
          return null;
        }
        final view = views[target.view];
        return view is Map ? view.cast<String, Object?>() : null;
      case CodeScope.card:
        return cardInside(cardAt(doc, target.at!), target.child);
    }
  } on RangeError {
    return null;
  } on TypeError {
    return null;
  }
}

/// The type of the card that holds the card [target] names, or null for a
/// card that stands in a section or a dock.
String? _holderOf(Map<String, Object?> doc, CodeTarget target) {
  if (target.scope != CodeScope.card || target.child.isEmpty) return null;
  final holder = cardInside(
    cardAt(doc, target.at!),
    target.child.sublist(0, target.child.length - 1),
  );
  return '${holder?['type'] ?? 'tile'}';
}

/// [doc] with [part] in the place [target] names.
Map<String, Object?> _withPart(
  Map<String, Object?> doc,
  CodeTarget target,
  Map<String, Object?> part,
) {
  switch (target.scope) {
    case CodeScope.dashboard:
      return {
        // The keys the app sets stay as they are, first as before.
        for (final key in dashboardOwnKeys)
          if (doc.containsKey(key)) key: doc[key],
        ...part,
      };
    case CodeScope.view:
      return replaceView(doc, target.view, part);
    case CodeScope.card:
      final at = target.at!;
      return replaceCard(
        doc,
        at,
        target.child.isEmpty
            ? part
            : withCardInside(cardAt(doc, at), target.child, part),
      );
  }
}

/// The YAML the editor opens with for [target], or null when [doc] has no
/// such part.
String? dashboardCodeOf(Map<String, Object?> doc, CodeTarget target) {
  final part = codePart(doc, target);
  return part == null ? null : writeDashboardYaml(part);
}

/// Typed code, checked: what stops a save, what is only worth a word, and
/// the whole document with the code in its place when nothing stops it.
typedef CodeDraft = ({
  List<CodeIssue> errors,
  List<CodeIssue> warnings,
  Map<String, Object?>? doc,
});

/// Checks [yaml] typed for [target] of the stored document [doc] and
/// makes the document it would save. [upToDate] brings a document up to
/// date as every save does. [looseTypes] are the card types a plugin skin
/// draws, and [entities] every entity of Home Assistant, when known.
///
/// The code is checked as part of the whole dashboard: what it goes to
/// must be there, and what the rest of the dashboard goes to must still
/// be there with the code in its place.
CodeDraft draftDashboardCode(
  Map<String, Object?> doc,
  CodeTarget target,
  String yaml, {
  Map<String, Object?> Function(Map<String, Object?> doc)? upToDate,
  Set<String> looseTypes = const {},
  Set<String>? entities,
}) {
  final CodeRead read;
  try {
    read = readDashboardYaml(yaml);
  } on DashboardCodeException catch (e) {
    return (errors: [e.issue], warnings: const [], doc: null);
  }
  final scope = target.scope;
  final before = codePart(doc, target);
  final views = doc['views'];
  CodeIssue said(
    String code,
    String message,
    String pointer, {
    Map<String, String> args = const {},
    bool warning = false,
  }) {
    final place = pointer.isEmpty ? null : read.place(pointer);
    return CodeIssue(
      code,
      message,
      args: args,
      line: place?.$1,
      column: place?.$2,
      warning: warning,
    );
  }

  CodeDraft answer(List<CodeIssue> issues, [Map<String, Object?>? next]) {
    final errors = [
      for (final i in issues)
        if (!i.warning) i,
    ];
    return (
      errors: errors,
      warnings: [
        for (final i in issues)
          if (i.warning) i,
      ],
      doc: errors.isEmpty ? next : null,
    );
  }

  final typed = read.value;
  if (typed is! Map || before == null) {
    return answer(
      checkDashboardCode(
        scope,
        typed,
        read: read,
        before: before,
        context: CodeContext(looseTypes: looseTypes, entities: entities),
      ),
    );
  }
  final issues = <CodeIssue>[];
  final whole = scope == CodeScope.dashboard;
  final part = typed.cast<String, Object?>();
  if (whole) {
    // The keys the app sets are not the code's to give.
    for (final key in dashboardOwnKeys) {
      if (!part.containsKey(key)) continue;
      issues.add(
        said(
          'readOnlyKey',
          '"$key" is set by the app. Remove it.',
          codePointer('', key),
          args: {'key': key},
        ),
      );
    }
  }
  Map<String, Object?> merged, next;
  try {
    merged = _withPart(
      doc,
      target,
      {...part}..removeWhere((k, _) => whole && dashboardOwnKeys.contains(k)),
    );
    // Brought up to date first, as every save is: code kept from an older
    // version is checked as this version reads it.
    next = upToDate == null ? merged : upToDate(merged);
  } on TypeError {
    return answer([
      ...issues,
      said('model', 'This is not a dashboard the kiosk can draw.', ''),
    ]);
  }
  // The dashboard around the code: with it in place, and as it was.
  CodeContext around(Map<String, Object?> all, Object? inside) => CodeContext(
    viewPaths: dashboardViewPaths(all),
    popupHashes: dashboardPopupHashes(all),
    otherIds: _less(dashboardIds(all), dashboardIds(inside)).toSet(),
    entities: entities,
    looseTypes: looseTypes,
  );
  final now = codePart(next, target);
  issues.addAll(
    checkDashboardCode(
      scope,
      now,
      read: read,
      before: before,
      holder: _holderOf(doc, target),
      context: around(merged, part),
      beforeContext: around(doc, before),
      viewIndex: scope == CodeScope.view ? target.view : null,
      otherViewPaths: {
        if (scope == CodeScope.view && views is List)
          for (final (i, v) in views.indexed)
            if (i != target.view)
              v is Map && v['path'] is String ? '${v['path']}' : '$i',
      },
    ),
  );
  final paths = dashboardViewPaths(merged);
  final hashes = dashboardPopupHashes(merged);
  bool there(String link) => link.startsWith('#')
      ? hashes.contains(link.substring(1))
      : paths.contains(link);
  // A return to a view the dashboard does not have would be dropped by
  // the save with nothing said. Typed, it is a mistake to say.
  final back = part['idle_return'];
  final lostReturn =
      whole &&
      back is Map &&
      back['view'] is String &&
      !paths.contains(back['view']);
  if (lostReturn) {
    issues.add(
      said(
        'unknownView',
        'No view has the path "${back['view']}".',
        '/idle_return/view',
        args: {'path': '${back['view']}'},
      ),
    );
  }
  if (!whole) {
    // What the rest of the dashboard goes to and the code takes away: a
    // view whose path was typed anew, or a popup's hash. Said once each.
    final outside = _less(dashboardLinks(merged), dashboardLinks(part));
    final lostBefore = [
      for (final l in _less(dashboardLinks(doc), dashboardLinks(before)))
        if (!(l.startsWith('#')
            ? dashboardPopupHashes(doc).contains(l.substring(1))
            : dashboardViewPaths(doc).contains(l)))
          l,
    ];
    final lost = _less([
      for (final l in outside)
        if (!there(l)) l,
    ], lostBefore).toSet();
    for (final link in lost) {
      issues.add(
        said(
          'stillUsed',
          'Other parts of the dashboard go to "$link", which this change '
              'takes away. Change them in the dashboard code first.',
          scope == CodeScope.view ? '/path' : '/hash',
          args: {'target': link},
        ),
      );
    }
  }
  // A view gone, or its path typed anew: what goes to it from outside the
  // dashboard is not the code's to follow.
  for (final gone in dashboardViewPaths(doc).difference(paths)) {
    issues.add(
      said(
        'linksStop',
        'Links to the view "$gone" stop working.',
        scope == CodeScope.view ? '/path' : '',
        args: {'path': gone},
        warning: true,
      ),
    );
  }
  issues.addAll([
    for (final (pointer, key) in _dropped(part, now, ''))
      if (!(whole &&
          pointer == codePointer('', key) &&
          (dashboardOwnKeys.contains(key) || key == 'idle_return')))
        said(
          'retiredKey',
          '"$key" is not used any more and is left out.',
          pointer,
          args: {'key': key},
          warning: true,
        ),
  ]);
  if (issues.any((i) => !i.warning)) return answer(issues);
  try {
    NativeDashboard.fromJson(next);
  } on FormatException catch (e) {
    final detail = _sentence(e.message);
    issues.add(said('model', detail, '', args: {'detail': detail}));
  } on TypeError {
    issues.add(
      said('model', 'This is not a dashboard the kiosk can draw.', ''),
    );
  }
  return answer(issues, next);
}

/// [all] without one of each of [some].
List<String> _less(List<String> all, List<String> some) {
  final left = [...all];
  for (final s in some) {
    left.remove(s);
  }
  return left;
}

/// The keys [typed] has that [kept] lost when the document was brought up
/// to date, each with where it stands in the code.
Iterable<(String, String)> _dropped(
  Object? typed,
  Object? kept,
  String at,
) sync* {
  if (typed is Map && kept is Map) {
    for (final MapEntry(:key, :value) in typed.entries) {
      final here = codePointer(at, '$key');
      if (!kept.containsKey(key)) {
        yield (here, '$key');
      } else {
        yield* _dropped(value, kept[key], here);
      }
    }
  } else if (typed is List && kept is List && typed.length == kept.length) {
    for (final (i, item) in typed.indexed) {
      yield* _dropped(item, kept[i], codePointer(at, i));
    }
  }
}

String _sentence(String message) {
  final text = message.trim();
  if (text.isEmpty) return 'This is not a dashboard the kiosk can draw.';
  final first = text[0].toUpperCase() + text.substring(1);
  return RegExp(r'[.!?]$').hasMatch(first) ? first : '$first.';
}
