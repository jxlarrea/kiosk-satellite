/// What Settings > Media Player > Music Library > Show lists and folders
/// stores: a source's key to the ids it leaves out of the library.
/// Entries at the root of Browse go by their own id and lists by
/// `category:<key>` (LibrarySource.hiddenCategoryId), for example
/// {"ha": ["media-source://radio_browser"], "sonos": ["category:favorites"]}.
library;

import 'dart:convert';

/// The stored value as sets, empty for anything it cannot read.
Map<String, Set<String>> decodeLibraryHidden(String value) {
  try {
    final decoded = json.decode(value);
    if (decoded is! Map) return {};
    return {
      for (final e in decoded.entries)
        if (e.value is List)
          '${e.key}': {
            for (final id in e.value as List)
              if (id is String && id.isNotEmpty) id,
          },
    }..removeWhere((_, ids) => ids.isEmpty);
  } catch (_) {
    return {};
  }
}

/// [hidden] as stored: sources in name order, each one's ids sorted, and
/// sources with nothing hidden left out.
String encodeLibraryHidden(Map<String, Iterable<String>> hidden) {
  final keys = [
    for (final e in hidden.entries)
      if (e.value.isNotEmpty) e.key,
  ]..sort();
  return json.encode({
    for (final k in keys) k: (hidden[k]!.toSet().toList()..sort()),
  });
}

/// Null for a value [decodeLibraryHidden] reads whole, else what is wrong.
String? validateLibraryHidden(Object? value) {
  try {
    final decoded = json.decode(value as String);
    if (decoded is Map &&
        decoded.values.every(
          (ids) => ids is List && ids.every((id) => id is String),
        )) {
      return null;
    }
  } catch (_) {}
  return 'Expected a JSON object of source keys to lists of ids.';
}

Object normalizeLibraryHidden(Object value) =>
    value is String ? encodeLibraryHidden(decodeLibraryHidden(value)) : value;
