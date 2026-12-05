import 'dart:ui' show Size;

import 'dashboard_model.dart';

/// Builds native dashboard documents: a new, blank one and a copy of
/// another. Pure functions over plain maps, so the rules are tested on
/// their own.

/// A dashboard path from [title]: lower case letters, digits and dashes,
/// as `ks://dashboard/<path>` links take them. Empty for a title with
/// nothing usable.
String dashboardSlug(String title) {
  final slug = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return slug.length > 64
      ? slug.substring(0, 64).replaceAll(RegExp(r'-+$'), '')
      : slug;
}

/// [wanted] when no stored dashboard has it, else the first free
/// `wanted-2`, `wanted-3`. [taken] holds the paths in use.
String uniqueDashboardPath(String wanted, Set<String> taken) {
  final base = dashboardPathPattern.hasMatch(wanted) ? wanted : 'dashboard';
  if (!taken.contains(base)) return base;
  for (var i = 2; ; i++) {
    final next = '$base-$i';
    if (!taken.contains(next)) return next;
  }
}

/// A dashboard with one view, whose only card is a Heading with its name:
/// the title is a card like any other, to keep, change or remove.
Map<String, Object?> blankDashboard({
  required String title,
  required String path,
}) => {
  'schema': 1,
  'id': path,
  'path': path,
  'title': title,
  'views': [
    {
      'path': 'main',
      'title': title,
      'sections': [
        {
          'cards': [
            {'type': 'heading', 'heading': title},
          ],
        },
      ],
    },
  ],
};

/// A copy of [doc] under a new [path] and [title].
Map<String, Object?> duplicateDashboard(
  Map<String, Object?> doc, {
  required String path,
  required String title,
}) => {...doc, 'id': path, 'path': path, 'title': title};

/// [doc] with the logical [screen] it was made on as `created_size`, the
/// size the remote editor opens it at. Unchanged without a screen.
Map<String, Object?> createdOn(Map<String, Object?> doc, Size? screen) =>
    screen == null || screen.isEmpty
    ? doc
    : {
        ...doc,
        'created_size': {
          'width': screen.width.round(),
          'height': screen.height.round(),
        },
      };
