/// YAML for the remote admin's code editor. A dashboard is stored as JSON
/// and never as the text someone typed: the editor's YAML is written from
/// the stored document each time it opens ([writeDashboardYaml]) and what
/// is typed is read into plain JSON values ([readDashboardYaml]) and
/// checked before any of it is saved. So the layout, the quoting and the
/// order of the text are this file's to change at any time.
library;

import 'dart:convert';

import 'package:yaml/yaml.dart';

/// The most text the editor takes, in UTF-8 bytes.
const dashboardCodeMaxBytes = 512 * 1024;

/// How deep lists and objects may nest.
const dashboardCodeMaxDepth = 32;

/// The most values, lists and objects in one text.
const dashboardCodeMaxNodes = 60000;

/// One thing wrong with typed code, or worth a word: where it is in the
/// text, counted from 1, and what to say. [code] names the kind and [args]
/// carry its words, so the remote admin says it in its own language, and
/// [message] says it in English for anything else that asks. A [warning]
/// does not stop a save. One that is [kept] is about what the stored
/// dashboard already held before anything was typed, which only ever
/// warns: nobody typed it, and a newer app on another kiosk of the fleet
/// may have written it.
class CodeIssue {
  const CodeIssue(
    this.code,
    this.message, {
    this.args = const {},
    this.line,
    this.column,
    this.warning = false,
    this.kept = false,
  });

  final String code;
  final String message;
  final Map<String, String> args;
  final int? line;
  final int? column;
  final bool warning;
  final bool kept;

  /// This issue as one about what the dashboard already held.
  CodeIssue asKept() => CodeIssue(
    code,
    message,
    args: args,
    line: line,
    column: column,
    warning: true,
    kept: true,
  );

  Map<String, Object?> toJson() => {
    'code': code,
    'message': message,
    if (args.isNotEmpty) 'args': args,
    'line': ?line,
    'column': ?column,
    if (kept) 'kept': true,
  };

  @override
  String toString() => line == null ? message : 'line $line: $message';
}

/// Typed code that cannot be read at all.
class DashboardCodeException implements Exception {
  const DashboardCodeException(this.issue);
  final CodeIssue issue;

  @override
  String toString() => issue.toString();
}

/// Typed code as plain JSON values, with the place of each in the text.
class CodeRead {
  CodeRead._(this.value, this._places);

  /// Maps with string keys, lists, strings, numbers, booleans and nulls.
  final Object? value;
  final Map<String, (int, int)> _places;

  /// The line and column of the value at [pointer], or of the nearest
  /// value around it that the text has.
  (int, int) place(String pointer) {
    var at = pointer;
    while (true) {
      final found = _places[at];
      if (found != null) return found;
      final cut = at.lastIndexOf('/');
      if (cut < 0) return (1, 1);
      at = at.substring(0, cut);
    }
  }
}

/// The pointer of [key] (a map's key or a place in a list) under [parent],
/// as JSON Pointer writes it. The whole text is the empty pointer.
String codePointer(String parent, Object key) =>
    '$parent/${'$key'.replaceAll('~', '~0').replaceAll('/', '~1')}';

/// Reads [text] as one YAML document of plain JSON values. JSON is YAML
/// too, so a pasted JSON document reads the same. Throws
/// [DashboardCodeException] for text that is not YAML, is too large or
/// too deep, repeats a part with an alias, has a key that is not text or
/// a number JSON cannot hold.
CodeRead readDashboardYaml(String text) {
  if (utf8.encode(text).length > dashboardCodeMaxBytes) {
    throw const DashboardCodeException(
      CodeIssue('tooLarge', 'The code is too large.'),
    );
  }
  return _read(text, limits: true);
}

CodeRead _read(String text, {required bool limits}) {
  final YamlNode root;
  try {
    root = loadYamlNode(text);
  } on YamlException catch (e) {
    final start = e.span?.start;
    throw DashboardCodeException(
      CodeIssue(
        'syntax',
        _sentence(e.message),
        args: {'detail': _sentence(e.message)},
        line: start == null ? null : start.line + 1,
        column: start == null ? null : start.column + 1,
      ),
    );
  }
  final places = <String, (int, int)>{};
  // An alias reads as the very node its anchor named, so a node met twice
  // is one.
  final met = Set<YamlNode>.identity();
  var count = 0;

  Never fail(String code, String message, YamlNode node) =>
      throw DashboardCodeException(
        CodeIssue(
          code,
          message,
          line: node.span.start.line + 1,
          column: node.span.start.column + 1,
        ),
      );

  (int, int) placeOf(YamlNode node) =>
      (node.span.start.line + 1, node.span.start.column + 1);

  // [used] is where the text names the node, when a key does: an alias
  // is the node of its anchor, which stands somewhere else.
  Object? plain(YamlNode node, String at, int depth, [(int, int)? used]) {
    if (limits) {
      if (depth > dashboardCodeMaxDepth) {
        fail('tooDeep', 'This is nested too deep.', node);
      }
      if (++count > dashboardCodeMaxNodes) {
        fail('tooLarge', 'The code is too large.', node);
      }
    }
    if (!met.add(node)) {
      throw DashboardCodeException(
        CodeIssue(
          'alias',
          'Anchors and aliases (& and *) are not supported. '
              'Write the part out where it is used.',
          line: used?.$1,
          column: used?.$2,
        ),
      );
    }
    if (node is YamlMap) {
      final out = <String, Object?>{};
      for (final MapEntry(:key, :value) in node.nodes.entries) {
        final name = key is YamlScalar ? key.value : null;
        if (name is! String) {
          fail(
            'keyNotText',
            'A key must be text. Put it in quotes.',
            key is YamlNode ? key : node,
          );
        }
        final child = codePointer(at, name);
        // An entry is found by its key, which is the line to look at.
        final here = places[child] = placeOf(key as YamlNode);
        out[name] = plain(value, child, depth + 1, here);
      }
      return out;
    }
    if (node is YamlList) {
      final out = <Object?>[];
      for (final (i, item) in node.nodes.indexed) {
        final child = codePointer(at, i);
        places[child] = placeOf(item);
        out.add(plain(item, child, depth + 1));
      }
      return out;
    }
    final value = (node as YamlScalar).value;
    if (value == null || value is String || value is bool || value is int) {
      return value;
    }
    if (value is double) {
      if (!value.isFinite) {
        fail('badNumber', 'This number is not supported.', node);
      }
      return value;
    }
    fail('badNumber', 'This value is not supported.', node);
  }

  places[''] = placeOf(root);
  return CodeRead._(plain(root, '', 0), places);
}

String _sentence(String message) {
  final text = message.trim();
  if (text.isEmpty) return 'This is not valid YAML.';
  final first = text[0].toUpperCase() + text.substring(1);
  return RegExp(r'[.!?]$').hasMatch(first) ? first : '$first.';
}

/// [value] (plain JSON values) as YAML in block style: one key to a line,
/// lists with a dash, text of several lines as a `|` block. What it writes
/// reads back as [value] exactly, and it checks that before it answers.
String writeDashboardYaml(Object? value) {
  final out = StringBuffer();
  if (value is Map && value.isNotEmpty) {
    _writeMap(out, value, 0);
  } else if (value is List && value.isNotEmpty) {
    _writeList(out, value, 0);
  } else {
    out
      ..write(_scalar(value, 0))
      ..writeln();
  }
  final text = out.toString();
  try {
    if (_same(_read(text, limits: false).value, value)) return text;
  } on DashboardCodeException {
    // The plain form below.
  }
  // JSON is YAML too, and reads back as it was written.
  return '${const JsonEncoder.withIndent('  ').convert(value)}\n';
}

void _writeMap(StringBuffer out, Map<Object?, Object?> map, int indent) {
  var first = true;
  for (final MapEntry(:key, :value) in map.entries) {
    _writeEntry(out, '$key', value, indent, pad: !first || indent > 0);
    first = false;
  }
}

/// One `key: value` of a map whose keys stand at [indent]. [pad] is off
/// for an entry that follows a list's dash on its line.
void _writeEntry(
  StringBuffer out,
  String key,
  Object? value,
  int indent, {
  bool pad = true,
}) {
  if (pad) out.write(' ' * indent);
  out
    ..write(_plainSafe(key) ? key : _quoted(key))
    ..write(':');
  if (value is Map && value.isNotEmpty) {
    out.writeln();
    _writeMap(out, value, indent + 2);
  } else if (value is List && value.isNotEmpty) {
    out.writeln();
    _writeList(out, value, indent + 2);
  } else {
    out
      ..write(' ')
      ..write(_scalar(value, indent))
      ..writeln();
  }
}

void _writeList(StringBuffer out, List<Object?> list, int indent) {
  for (final item in list) {
    out
      ..write(' ' * indent)
      ..write('-');
    if (item is Map && item.isNotEmpty) {
      // The first key shares the dash's line, the rest line up under it.
      out.write(' ');
      var first = true;
      for (final MapEntry(:key, :value) in item.entries) {
        _writeEntry(out, '$key', value, indent + 2, pad: !first);
        first = false;
      }
    } else if (item is List && item.isNotEmpty) {
      out.writeln();
      _writeList(out, item, indent + 2);
    } else {
      out
        ..write(' ')
        ..write(_scalar(item, indent))
        ..writeln();
    }
  }
}

/// A value that is not a filled map or list, as it stands after `key: ` or
/// `- ` at [indent].
String _scalar(Object? value, int indent) => switch (value) {
  null => 'null',
  final bool b => '$b',
  final int n => '$n',
  final double n => n.isFinite ? '$n' : 'null',
  final String s => _text(s, indent),
  final Map<Object?, Object?> m when m.isEmpty => '{}',
  final List<Object?> l when l.isEmpty => '[]',
  _ => _quoted('$value'),
};

String _text(String s, int indent) {
  if (_plainSafe(s)) return s;
  if (s.contains('\n')) {
    final block = _block(s, indent + 2);
    if (block != null) return block;
  }
  return _quoted(s);
}

/// Words YAML, or Home Assistant's older YAML, reads as something other
/// than text.
const _reserved = {'null', 'true', 'false', 'yes', 'no', 'on', 'off', 'y', 'n'};

final _plainText = RegExp(
  r'^[A-Za-z_/\u00A1-\u2027\u202A-\uD7FF]'
  r'[^\u0000-\u001F\u007F-\u00A0\u2028\u2029\uFEFF{}\[\]]*$',
);

/// Whether [s] reads back as the same text with no quotes around it.
bool _plainSafe(String s) =>
    s.isNotEmpty &&
    _plainText.hasMatch(s) &&
    !s.endsWith(' ') &&
    !s.endsWith(':') &&
    !s.contains(': ') &&
    !s.contains(' #') &&
    !_reserved.contains(s.toLowerCase());

final _escaped = RegExp(r'[\u007F-\u009F\u2028\u2029\uFEFF]');

/// [s] in double quotes, as JSON writes it, which YAML reads the same.
String _quoted(String s) => jsonEncode(s).replaceAllMapped(
  _escaped,
  (m) => '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
);

final _blockUnsafe = RegExp(
  r'[\u0000-\u0008\u000B-\u001F\u007F-\u009F\u2028\u2029\uFEFF]',
);

/// Text of several lines as a `|` block whose lines stand at [indent], or
/// null when it would not read back the same.
String? _block(String s, int indent) {
  if (_blockUnsafe.hasMatch(s) || s.startsWith(' ') || s.startsWith('\n')) {
    return null;
  }
  var ends = 0;
  while (ends < s.length && s[s.length - 1 - ends] == '\n') {
    ends++;
  }
  if (ends == s.length) return null;
  // No line break at the end, one, or several kept as they are.
  final mark = ends == 0
      ? '|-'
      : ends == 1
      ? '|'
      : '|+';
  final body = ends == 0 ? s : s.substring(0, s.length - 1);
  String at(String pad) {
    final out = StringBuffer(mark);
    for (final line in body.split('\n')) {
      out.write('\n');
      if (line.isNotEmpty) {
        out
          ..write(pad)
          ..write(line);
      }
    }
    return out.toString();
  }

  // Read on its own first: a line of spaces or a tab can read differently.
  try {
    final back = _read('k: ${at('  ')}\n', limits: false);
    if (back.value case {'k': final String again} when again == s) {
      return at(' ' * indent);
    }
  } on DashboardCodeException {
    // Quoted instead.
  }
  return null;
}

bool _same(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_same(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_same(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is num && b is num) return a == b && (a is int) == (b is int);
  return a == b;
}

/// Whether two plain JSON values are the same, a whole number never equal
/// to one with decimals.
bool sameJson(Object? a, Object? b) => _same(a, b);
