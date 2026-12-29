import 'dart:math' as math;

/// The small expression language plugin templates bind their values with,
/// evaluated in Dart, with no scripts. A template value that starts with
/// `=` is an expression, such as
/// `=entity.state == 'on' ? skin.primary : skin.box` or
/// `=round(entity.attributes.brightness / 2.55) + '%'`.
///
/// It has literals (numbers, 'strings', "strings", true, false, null and
/// [lists]), names and paths (`entity.attributes.brightness`,
/// `item.name`, `views[0]`), arithmetic, comparisons, `&&`, `||`, `!`,
/// `?:`, `??` and calls of the functions [TemplateScope] provides. A list
/// function takes a small function of one item, written `d => d.name`:
/// `count(config.doors, d => state(d.contact) == 'on')`. It has no loops,
/// assignments or anything that runs code.
sealed class Expr {
  const Expr();

  /// The value of this expression in [scope], or null where a name or a
  /// call has none.
  Object? eval(TemplateScope scope);
}

/// What an expression reads: names by their first part, and functions.
abstract class TemplateScope {
  /// The value of the name [name], the first part of a path, or null.
  Object? name(String name);

  /// [fn] called with [args], or null for a function it does not have.
  Object? call(String fn, List<Object?> args);
}

/// A scope that hears of the expressions that do not work: those that do
/// not parse and those that threw while they were worked out. Both read as
/// null, as a name with no value does, so what draws them tells its author
/// which one it was.
abstract class TemplateFailures {
  /// [expression] as the template has it and why it has no value.
  void failed(String expression, String error);
}

/// The parse of an expression, or of a value that is none: a value that
/// does not start with `=` is itself.
class TemplateValue {
  TemplateValue._(this.expr, this.literal, this.error, [this.source]);

  factory TemplateValue(Object? raw) {
    if (raw is String && raw.startsWith('=')) {
      try {
        final expr = _Parser(raw.substring(1)).parse();
        return TemplateValue._(expr, null, null, raw);
      } on FormatException catch (e) {
        return TemplateValue._(null, null, e.message, raw);
      }
    }
    return TemplateValue._(null, raw, null);
  }

  /// [raw] parsed, from the last 512 expressions parsed this way: for
  /// values met again and again, such as those inside a drawing's data.
  static TemplateValue cached(Object? raw) {
    if (raw is! String || !raw.startsWith('=')) return TemplateValue(raw);
    final kept = _cache.remove(raw);
    if (kept != null) return _cache[raw] = kept;
    if (_cache.length >= 512) _cache.remove(_cache.keys.first);
    return _cache[raw] = TemplateValue(raw);
  }

  static final _cache = <String, TemplateValue>{};

  final Expr? expr;
  final Object? literal;

  /// Why the expression does not parse, or null.
  final String? error;

  /// The expression as written with its `=`. Null for a plain value.
  final String? source;

  bool get isExpression => expr != null;

  Object? of(TemplateScope scope) {
    final e = expr;
    if (e == null) {
      final why = error;
      if (why != null) _failed(scope, why);
      return literal;
    }
    try {
      return e.eval(scope);
    } catch (err) {
      _failed(scope, '$err');
      return null;
    }
  }

  void _failed(TemplateScope scope, String why) {
    if (scope case final TemplateFailures to) {
      to.failed(source ?? '', why.length > 200 ? why.substring(0, 200) : why);
    }
  }
}

// ── Values ─────────────────────────────────────────────────────────

/// Whole days from the date of [from] to the date of [to], counted on the
/// calendar. The time between two local midnights is an hour short across
/// a change to summer time, which would count a day less.
int calendarDaysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// [v] as a number, or null: numbers, numeric strings and booleans.
num? toNum(Object? v) => switch (v) {
  num n => n,
  bool b => b ? 1 : 0,
  String s => num.tryParse(s.trim()),
  _ => null,
};

/// Whether [v] counts as true: not null, false, 0, '' or an empty list.
bool truthy(Object? v) => switch (v) {
  null => false,
  bool b => b,
  num n => n != 0,
  String s => s.isNotEmpty && s != 'off' && s != 'false',
  List l => l.isNotEmpty,
  Map m => m.isNotEmpty,
  _ => true,
};

/// [v] as text, numbers without a needless `.0`.
String toText(Object? v) => switch (v) {
  null => '',
  double d when d == d.roundToDouble() && d.abs() < 1e15 => '${d.toInt()}',
  _ => '$v',
};

bool _equal(Object? a, Object? b) {
  if (a is num || b is num) {
    final x = toNum(a), y = toNum(b);
    if (x != null && y != null) return x == y;
  }
  return a == b || (a != null && b != null && '$a' == '$b');
}

// ── Nodes ──────────────────────────────────────────────────────────

class _Literal extends Expr {
  const _Literal(this.value);
  final Object? value;
  @override
  Object? eval(TemplateScope scope) => value;
}

class _ListLit extends Expr {
  const _ListLit(this.items);
  final List<Expr> items;
  @override
  Object? eval(TemplateScope scope) => [for (final i in items) i.eval(scope)];
}

class _Name extends Expr {
  const _Name(this.name);
  final String name;
  @override
  Object? eval(TemplateScope scope) => scope.name(name);
}

class _Member extends Expr {
  const _Member(this.target, this.key);
  final Expr target;
  final Expr key;
  @override
  Object? eval(TemplateScope scope) {
    final t = target.eval(scope);
    final k = key.eval(scope);
    if (t is Map) return t[k] ?? t['$k'];
    if (t is List) {
      final i = toNum(k);
      if (i != null && i >= 0 && i < t.length) return t[i.toInt()];
      if (k == 'length') return t.length;
      return null;
    }
    if (t is String && k == 'length') return t.length;
    return null;
  }
}

/// What a list function does with each item: `d => state(d.lock)` as a
/// call argument. It is a value only [basicTemplateFunction] calls.
typedef TemplateFn = Object? Function(Object? item);

/// `name => body`: [body] with [param] as the item at hand, over the scope
/// the call was made in, so it reads everything the template reads.
class _Lambda extends Expr {
  const _Lambda(this.param, this.body);
  final String param;
  final Expr body;
  @override
  Object? eval(TemplateScope scope) {
    Object? fn(Object? item) => body.eval(_Bound(scope, param, item));
    return fn;
  }
}

class _Bound implements TemplateScope {
  _Bound(this.parent, this.param, this.item);
  final TemplateScope parent;
  final String param;
  final Object? item;

  @override
  Object? name(String name) => name == param ? item : parent.name(name);

  @override
  Object? call(String fn, List<Object?> args) => parent.call(fn, args);
}

class _Call extends Expr {
  const _Call(this.fn, this.args);
  final String fn;
  final List<Expr> args;
  @override
  Object? eval(TemplateScope scope) =>
      scope.call(fn, [for (final a in args) a.eval(scope)]);
}

class _Unary extends Expr {
  const _Unary(this.op, this.operand);
  final String op;
  final Expr operand;
  @override
  Object? eval(TemplateScope scope) {
    final v = operand.eval(scope);
    return switch (op) {
      '!' => !truthy(v),
      '-' => toNum(v) == null ? null : -toNum(v)!,
      _ => v,
    };
  }
}

class _Binary extends Expr {
  const _Binary(this.op, this.left, this.right);
  final String op;
  final Expr left;
  final Expr right;

  @override
  Object? eval(TemplateScope scope) {
    switch (op) {
      case '&&':
        final l = left.eval(scope);
        return truthy(l) ? right.eval(scope) : l;
      case '||':
        final l = left.eval(scope);
        return truthy(l) ? l : right.eval(scope);
      case '??':
        return left.eval(scope) ?? right.eval(scope);
    }
    final a = left.eval(scope), b = right.eval(scope);
    switch (op) {
      case '==':
        return _equal(a, b);
      case '!=':
        return !_equal(a, b);
      case '+':
        final x = toNum(a), y = toNum(b);
        // Two numbers add, and anything with a string joins as text.
        if (a is String || b is String) {
          if (x != null && y != null && a is! String && b is! String) {
            return x + y;
          }
          return toText(a) + toText(b);
        }
        return x == null || y == null ? null : x + y;
    }
    final x = toNum(a), y = toNum(b);
    if (x == null || y == null) {
      if (a is String && b is String) {
        final c = a.compareTo(b);
        return switch (op) {
          '<' => c < 0,
          '<=' => c <= 0,
          '>' => c > 0,
          '>=' => c >= 0,
          _ => null,
        };
      }
      return null;
    }
    return switch (op) {
      '-' => x - y,
      '*' => x * y,
      '/' => y == 0 ? null : x / y,
      '%' => y == 0 ? null : x % y,
      '<' => x < y,
      '<=' => x <= y,
      '>' => x > y,
      '>=' => x >= y,
      _ => null,
    };
  }
}

class _Ternary extends Expr {
  const _Ternary(this.test, this.then, this.otherwise);
  final Expr test;
  final Expr then;
  final Expr otherwise;
  @override
  Object? eval(TemplateScope scope) =>
      truthy(test.eval(scope)) ? then.eval(scope) : otherwise.eval(scope);
}

// ── Parsing ────────────────────────────────────────────────────────

class _Token {
  const _Token(this.kind, this.text, [this.value]);
  final String kind; // num, str, name, op, end
  final String text;
  final Object? value;
}

class _Parser {
  _Parser(this.source) : _tokens = _tokenize(source);

  final String source;
  final List<_Token> _tokens;
  int _at = 0;

  static const _maxLength = 2000;
  static final _numStartRe = RegExp(r'[0-9.]');
  static final _digitRe = RegExp(r'[0-9]');
  static final _numberRe = RegExp(r'[0-9]*\.?[0-9]+([eE][-+]?[0-9]+)?');
  static final _identRe = RegExp(r'[A-Za-z_][A-Za-z0-9_]*');

  static List<_Token> _tokenize(String s) {
    if (s.length > _maxLength) {
      throw const FormatException('Expression is too long');
    }
    final out = <_Token>[];
    var i = 0;
    const two = ['==', '!=', '<=', '>=', '&&', '||', '??', '=>'];
    while (i < s.length) {
      final c = s[i];
      if (c.trim().isEmpty) {
        i++;
        continue;
      }
      if (_numStartRe.hasMatch(c) &&
          (c != '.' || (i + 1 < s.length && _digitRe.hasMatch(s[i + 1])))) {
        final m = _numberRe.matchAsPrefix(s, i)!;
        out.add(_Token('num', m[0]!, num.parse(m[0]!)));
        i = m.end;
        continue;
      }
      if (c == "'" || c == '"') {
        final b = StringBuffer();
        var j = i + 1;
        while (j < s.length && s[j] != c) {
          if (s[j] == '\\' && j + 1 < s.length) j++;
          b.write(s[j]);
          j++;
        }
        if (j >= s.length) throw const FormatException('Unclosed string');
        out.add(_Token('str', s.substring(i, j + 1), b.toString()));
        i = j + 1;
        continue;
      }
      final word = _identRe.matchAsPrefix(s, i);
      if (word != null) {
        out.add(_Token('name', word[0]!));
        i = word.end;
        continue;
      }
      if (i + 1 < s.length && two.contains(s.substring(i, i + 2))) {
        out.add(_Token('op', s.substring(i, i + 2)));
        i += 2;
        continue;
      }
      if ('+-*/%<>!?:.,()[]'.contains(c)) {
        out.add(_Token('op', c));
        i++;
        continue;
      }
      throw FormatException('Unexpected "$c"');
    }
    out.add(const _Token('end', ''));
    return out;
  }

  _Token get _peek => _tokens[_at];
  _Token _next() => _tokens[_at++];
  bool _is(String op) => _peek.kind == 'op' && _peek.text == op;
  void _expect(String op) {
    if (!_is(op)) throw FormatException('Expected "$op"');
    _at++;
  }

  Expr parse() {
    final e = _ternary();
    if (_peek.kind != 'end') {
      throw FormatException('Unexpected "${_peek.text}"');
    }
    return e;
  }

  Expr _ternary() {
    final test = _binary(0);
    if (_is('?')) {
      _at++;
      final then = _ternary();
      _expect(':');
      return _Ternary(test, then, _ternary());
    }
    return test;
  }

  static const _levels = [
    ['??'],
    ['||'],
    ['&&'],
    ['==', '!='],
    ['<', '<=', '>', '>='],
    ['+', '-'],
    ['*', '/', '%'],
  ];

  Expr _binary(int level) {
    if (level == _levels.length) return _unary();
    var left = _binary(level + 1);
    while (_peek.kind == 'op' && _levels[level].contains(_peek.text)) {
      final op = _next().text;
      left = _Binary(op, left, _binary(level + 1));
    }
    return left;
  }

  Expr _unary() {
    if (_is('!') || _is('-')) {
      final op = _next().text;
      return _Unary(op, _unary());
    }
    return _postfix(_primary());
  }

  Expr _postfix(Expr e) {
    while (true) {
      if (_is('.')) {
        _at++;
        final t = _next();
        if (t.kind != 'name') throw const FormatException('Expected a name');
        e = _Member(e, _Literal(t.text));
      } else if (_is('[')) {
        _at++;
        final key = _ternary();
        _expect(']');
        e = _Member(e, key);
      } else {
        return e;
      }
    }
  }

  /// A call's argument: an expression, or `name => expression` for the
  /// list functions.
  Expr _argument() {
    final t = _peek, after = _tokens[_at + 1];
    if (t.kind == 'name' && after.kind == 'op' && after.text == '=>') {
      _at += 2;
      return _Lambda(t.text, _ternary());
    }
    return _ternary();
  }

  Expr _primary() {
    final t = _next();
    switch (t.kind) {
      case 'num' || 'str':
        return _Literal(t.value);
      case 'name':
        switch (t.text) {
          case 'true':
            return const _Literal(true);
          case 'false':
            return const _Literal(false);
          case 'null':
            return const _Literal(null);
        }
        if (_is('(')) {
          _at++;
          final args = <Expr>[];
          if (!_is(')')) {
            args.add(_argument());
            while (_is(',')) {
              _at++;
              args.add(_argument());
            }
          }
          _expect(')');
          return _Call(t.text, args);
        }
        return _Name(t.text);
      case 'op' when t.text == '(':
        final e = _ternary();
        _expect(')');
        return e;
      case 'op' when t.text == '[':
        final items = <Expr>[];
        if (!_is(']')) {
          items.add(_ternary());
          while (_is(',')) {
            _at++;
            items.add(_ternary());
          }
        }
        _expect(']');
        return _ListLit(items);
    }
    // An expression that stops short, such as `=item +`, has nothing to name.
    if (t.kind == 'end') throw const FormatException('Ends too soon');
    throw FormatException('Unexpected "${t.text}"');
  }
}

/// The functions every template has, apart from those that read the kiosk
/// (states, dates in the app's language): math and text. Null for one it
/// does not know.
Object? basicTemplateFunction(String fn, List<Object?> a) {
  num? n(int i) => i < a.length ? toNum(a[i]) : null;
  switch (fn) {
    case 'round':
      final x = n(0);
      if (x == null) return null;
      final digits = (n(1) ?? 0).toInt().clamp(0, 6);
      if (digits == 0) return x.round();
      final f = math.pow(10, digits);
      return (x * f).round() / f;
    case 'floor':
      return n(0)?.floor();
    case 'ceil':
      return n(0)?.ceil();
    case 'abs':
      return n(0)?.abs();
    case 'min':
      final xs = [for (final v in a) ?toNum(v)];
      return xs.isEmpty ? null : xs.reduce(math.min);
    case 'max':
      final xs = [for (final v in a) ?toNum(v)];
      return xs.isEmpty ? null : xs.reduce(math.max);
    case 'clamp':
      final x = n(0), lo = n(1), hi = n(2);
      if (x == null || lo == null || hi == null || lo > hi) return null;
      return x.clamp(lo, hi);
    // Angles in degrees, as the arcs and turns of drawings take them.
    case 'sin' || 'cos' || 'tan':
      final x = n(0);
      if (x == null) return null;
      final r = x * math.pi / 180;
      return switch (fn) {
        'sin' => math.sin(r),
        'cos' => math.cos(r),
        _ => math.tan(r),
      };
    case 'atan2':
      final y = n(0), x = n(1);
      if (y == null || x == null) return null;
      return math.atan2(y, x) * 180 / math.pi;
    case 'sqrt':
      final x = n(0);
      return x == null || x < 0 ? null : math.sqrt(x);
    case 'pow':
      final x = n(0), y = n(1);
      if (x == null || y == null) return null;
      final r = math.pow(x, y);
      return r.isFinite ? r : null;
    case 'num':
      return n(0);
    case 'str':
      return a.isEmpty ? '' : toText(a[0]);
    case 'lower':
      return a.isEmpty ? '' : toText(a[0]).toLowerCase();
    case 'upper':
      return a.isEmpty ? '' : toText(a[0]).toUpperCase();
    case 'trim':
      return a.isEmpty ? '' : toText(a[0]).trim();
    case 'replace':
      final s = a.isEmpty ? '' : toText(a[0]);
      final find = a.length > 1 ? toText(a[1]) : '';
      final to = a.length > 2 ? toText(a[2]) : '';
      return find.isEmpty ? s : s.replaceAll(find, to);
    case 'split':
      if (a.isEmpty || a[0] == null) return const <String>[];
      final s = toText(a[0]);
      if (s.isEmpty) return const <String>[];
      final sep = a.length > 1 && a[1] != null ? toText(a[1]) : ' ';
      return s.split(sep);
    case 'len':
      final v = a.isEmpty ? null : a[0];
      return v is List
          ? v.length
          : v is Map
          ? v.length
          : toText(v).length;
    case 'contains':
      final v = a.isEmpty ? null : a[0];
      final x = a.length > 1 ? a[1] : null;
      if (v is List) return v.any((e) => _equal(e, x));
      if (v is Map) return v.containsKey(x);
      return toText(v).contains(toText(x));
    case 'slice':
      // Part of a list or text, from start up to end, as JavaScript's
      // slice: a negative place counts from the end.
      final v = a.isEmpty ? null : a[0];
      final length = v is List ? v.length : toText(v).length;
      int at(int i, int fallback) {
        final x = n(i)?.toInt();
        if (x == null) return fallback;
        return (x < 0 ? length + x : x).clamp(0, length);
      }
      final start = at(1, 0);
      final end = math.max(start, at(2, length));
      return v is List
          ? v.sublist(start, end)
          : toText(v).substring(start, end);
    case 'join':
      final v = a.isEmpty ? null : a[0];
      final sep = a.length > 1 ? toText(a[1]) : ', ';
      return v is List ? v.map(toText).join(sep) : toText(v);
    case 'reverse':
      return a.isNotEmpty && a[0] is List
          ? (a[0] as List).reversed.toList()
          : const [];
    case 'sort':
      final list = a.isNotEmpty && a[0] is List ? a[0] as List : const [];
      if (list.length < 2) return [...list];
      final f = a.length > 1 && a[1] is TemplateFn ? a[1] as TemplateFn : null;
      final desc =
          (a.length > 1 && a[1] == 'desc') ||
          (a.length > 2 && (a[2] == 'desc' || a[2] == true));
      final rows = [
        for (final (i, item) in list.indexed)
          (index: i, item: item, key: _SortKey.of(f == null ? item : f(item))),
      ];
      rows.sort((x, y) {
        if (x.key.isMissing != y.key.isMissing) {
          return x.key.isMissing ? 1 : -1;
        }
        final c = x.key.compareTo(y.key);
        if (c != 0) return desc ? -c : c;
        return x.index.compareTo(y.index);
      });
      return [for (final r in rows) r.item];
    // The list functions: each takes a list and a function of one item,
    // `d => ...`. Without the function they go by the items themselves.
    case 'filter' || 'map' || 'count' || 'any' || 'all' || 'find' || 'sum':
      final list = a.isNotEmpty && a[0] is List ? a[0] as List : const [];
      final f = a.length > 1 && a[1] is TemplateFn ? a[1] as TemplateFn : null;
      Object? of(Object? item) => f == null ? item : f(item);
      return switch (fn) {
        'filter' => [
          for (final item in list)
            if (truthy(of(item))) item,
        ],
        'map' => [for (final item in list) of(item)],
        'count' => list.where((item) => truthy(of(item))).length,
        'any' => list.any((item) => truthy(of(item))),
        'all' => list.every((item) => truthy(of(item))),
        'find' => () {
          for (final item in list) {
            if (truthy(of(item))) return item;
          }
          return null;
        }(),
        _ => list.fold<num>(0, (total, item) => total + (toNum(of(item)) ?? 0)),
      };
    case 'fixed':
      // A number with [digits] decimals, as text: fixed(21.456, 1) is 21.5.
      final x = n(0);
      return x?.toStringAsFixed((n(1) ?? 0).toInt().clamp(0, 6));
    case 'pad':
      return toText(a.isEmpty ? null : a[0]).padLeft((n(1) ?? 2).toInt(), '0');
    case 'encode':
      // Text as one part of a link: encode('a/b c') is a%2Fb%20c.
      return Uri.encodeComponent(toText(a.isEmpty ? null : a[0]));
  }
  return null;
}

class _SortPart {
  const _SortPart.digits(this.digits) : text = null;
  const _SortPart.text(this.text) : digits = null;

  /// Digits with leading zeros stripped so numbers of any length compare by
  /// value without integer overflow.
  final String? digits;

  /// Lowercased run of non-digit characters.
  final String? text;

  int compareTo(_SortPart other) {
    final da = digits, db = other.digits;
    if (da != null && db != null) {
      final len = da.length.compareTo(db.length);
      return len != 0 ? len : da.compareTo(db);
    }
    if (da != null) return -1;
    if (db != null) return 1;
    return text!.compareTo(other.text!);
  }
}

/// Natural sort key for [basicTemplateFunction]'s `sort`: numbers and numeric
/// strings compare numerically, non-numeric values compare naturally by
/// case-insensitive text and digit runs and null or NaN values sort last.
class _SortKey {
  const _SortKey._(this.kind, this.number, this.raw, this.parts);

  factory _SortKey.of(Object? v) {
    if (v == null) return _missing;
    final n = toNum(v);
    if (n != null) {
      final d = n.toDouble();
      if (d.isNaN) return _missing;
      return _SortKey._(0, d == 0 ? 0.0 : d, '', const []);
    }
    final raw = toText(v);
    final parts = <_SortPart>[];
    var i = 0;
    while (i < raw.length) {
      final code = raw.codeUnitAt(i);
      if (code >= 0x30 && code <= 0x39) {
        var j = i + 1;
        while (j < raw.length) {
          final c = raw.codeUnitAt(j);
          if (c < 0x30 || c > 0x39) break;
          j++;
        }
        var nz = i;
        while (nz < j && raw.codeUnitAt(nz) == 0x30) {
          nz++;
        }
        parts.add(_SortPart.digits(raw.substring(nz, j)));
        i = j;
      } else {
        var j = i + 1;
        while (j < raw.length) {
          final c = raw.codeUnitAt(j);
          if (c >= 0x30 && c <= 0x39) break;
          j++;
        }
        parts.add(_SortPart.text(raw.substring(i, j).toLowerCase()));
        i = j;
      }
    }
    return _SortKey._(1, 0, raw, parts);
  }

  static const _missing = _SortKey._(2, 0, '', []);

  final int kind;
  final double number;
  final String raw;
  final List<_SortPart> parts;

  bool get isMissing => kind == 2;

  int compareTo(_SortKey other) {
    final k = kind.compareTo(other.kind);
    if (k != 0) return k;
    if (kind == 0) return number.compareTo(other.number);
    if (kind == 2) return 0;
    final len = math.min(parts.length, other.parts.length);
    for (var i = 0; i < len; i++) {
      final c = parts[i].compareTo(other.parts[i]);
      if (c != 0) return c;
    }
    final pLen = parts.length.compareTo(other.parts.length);
    if (pLen != 0) return pLen;
    return raw.compareTo(other.raw);
  }
}
