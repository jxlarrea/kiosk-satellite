import 'dart:ui' show Size;

import 'dashboard_model.dart';

/// Builds native dashboard documents: a new, blank one and a copy of
/// another. Pure functions over plain maps, so the rules are tested on
/// their own.

/// Letters with marks and Cyrillic letters as Latin ones, so a name such
/// as Salón, Küche or Гостиная makes a path that still reads as it: salon,
/// kueche, gostinaya. Other scripts have no such spelling and fall back to
/// the caller's default path.
const _latin = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'å': 'a', 'ā': 'a', 'ą': 'a',
  'ä': 'ae', 'æ': 'ae', 'ç': 'c', 'ć': 'c', 'č': 'c', 'ď': 'd', 'đ': 'd',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ę': 'e', 'ě': 'e',
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', 'ł': 'l', 'ľ': 'l',
  'ñ': 'n', 'ń': 'n', 'ň': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o',
  'ō': 'o', 'ő': 'o', 'ö': 'oe', 'ø': 'oe', 'œ': 'oe', 'ř': 'r', 'ś': 's',
  'š': 's', 'ş': 's', 'ß': 'ss', 'ť': 't', 'ù': 'u', 'ú': 'u', 'û': 'u',
  'ū': 'u', 'ů': 'u', 'ű': 'u', 'ü': 'ue', 'ý': 'y', 'ÿ': 'y', 'ź': 'z',
  'ż': 'z', 'ž': 'z',
  // Russian and Ukrainian.
  'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'ґ': 'g', 'д': 'd', 'е': 'e',
  'ё': 'e', 'є': 'ye', 'ж': 'zh', 'з': 'z', 'и': 'i', 'і': 'i', 'ї': 'yi',
  'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm', 'н': 'n', 'о': 'o', 'п': 'p',
  'р': 'r', 'с': 's', 'т': 't', 'у': 'u', 'ф': 'f', 'х': 'kh', 'ц': 'ts',
  'ч': 'ch', 'ш': 'sh', 'щ': 'shch', 'ъ': '', 'ы': 'y', 'ь': '', 'э': 'e',
  'ю': 'yu', 'я': 'ya',
};

/// A dashboard or view path from [title]: lower case letters, digits and
/// dashes, as `ks://dashboard/<path>` links take them. Empty for a title
/// with nothing usable, such as one in Chinese.
String dashboardSlug(String title) {
  final latin = StringBuffer();
  for (final ch in title.toLowerCase().runes) {
    final c = String.fromCharCode(ch);
    latin.write(_latin[c] ?? c);
  }
  final slug = latin
      .toString()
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
