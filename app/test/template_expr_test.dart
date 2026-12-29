import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/native_dashboard/template_expr.dart';

class _Scope implements TemplateScope {
  _Scope(this.names);
  final Map<String, Object?> names;
  @override
  Object? name(String name) => names[name];
  @override
  Object? call(String fn, List<Object?> args) =>
      basicTemplateFunction(fn, args);
}

/// A scope that keeps what it is told failed. Its `broken` function
/// throws.
class _Told extends _Scope implements TemplateFailures {
  _Told() : super({'x': 1});
  final failures = <String, String>{};
  @override
  void failed(String expression, String error) => failures[expression] = error;
  @override
  Object? call(String fn, List<Object?> args) =>
      fn == 'broken' ? throw StateError('no such thing') : super.call(fn, args);
}

void main() {
  final scope = _Scope({
    'entity': {
      'state': 'on',
      'attributes': {'brightness': 204, 'friendly_name': 'Cove'},
    },
    'config': {'step': 0.5, 'label': 'Lights'},
    'items': [
      {'name': 'Home'},
      {'name': 'Away'},
    ],
  });
  Object? v(String source) => TemplateValue(source).of(scope);

  test('a value without = is itself', () {
    expect(v('on'), 'on');
    expect(TemplateValue(12).of(scope), 12);
    expect(TemplateValue('x').isExpression, isFalse);
  });

  test('paths, arithmetic and text', () {
    expect(v('=entity.state'), 'on');
    expect(v('=round(entity.attributes.brightness / 2.55)'), 80);
    expect(v("=round(entity.attributes.brightness / 2.55) + '%'"), '80%');
    expect(v('=config.step * 2 + 1'), 2);
    expect(v("=config.label + ' on'"), 'Lights on');
    expect(v('=items[1].name'), 'Away');
    expect(v('=items.length'), 2);
    expect(v('=entity.attributes.missing.deeper'), isNull);
    expect(v('=(1 + 2) * 3'), 9);
    expect(v('=-entity.attributes.brightness'), -204);
    expect(v('=10 % 4'), 2);
    expect(v('=1 / 0'), isNull);
  });

  test('comparisons, logic and choices', () {
    expect(v("=entity.state == 'on' ? 'lit' : 'dark'"), 'lit');
    expect(v("=entity.state != 'on'"), isFalse);
    expect(v('=entity.attributes.brightness > 100 && config.step < 1'), isTrue);
    expect(v('=!entity.attributes.missing'), isTrue);
    expect(v("=entity.attributes.missing ?? 'none'"), 'none');
    // Numbers compare as numbers whatever their type.
    expect(v("='204' == entity.attributes.brightness"), isTrue);
    expect(v('=2 < 10'), isTrue);
    expect(v("='a' < 'b'"), isTrue);
  });

  test('functions', () {
    expect(v('=clamp(150, 0, 100)'), 100);
    expect(v('=round(2.345, 2)'), 2.35);
    expect(v('=max(3, 9, 4)'), 9);
    expect(v("=fixed(21.456, 1)"), '21.5');
    expect(v("=upper('ab')"), 'AB');
    expect(v("=contains(['a', 'b'], 'b')"), isTrue);
    expect(v("=join(['a', 'b'], '-')"), 'a-b');
    expect(v("=pad(7, 2)"), '07');
    // Text as one part of a link.
    expect(v("=encode('a/b c?#')"), 'a%2Fb%20c%3F%23');
    expect(
      v("='ks://plugin/x/add/' + encode('Milk & eggs')"),
      'ks://plugin/x/add/Milk%20%26%20eggs',
    );
    expect(v('=encode(null)'), '');
    expect(v("=slice([1, 2, 3, 4, 5], 1, 3)"), [2, 3]);
    expect(v("=slice([1, 2, 3, 4, 5], 2)"), [3, 4, 5]);
    expect(v("=slice([1, 2, 3, 4, 5], -2)"), [4, 5]);
    expect(v("=slice([1, 2, 3], 0, 9)"), [1, 2, 3]);
    expect(v("=slice([1, 2, 3], 2, 1)"), isEmpty);
    expect(v("=slice('kitchen', 0, 3)"), 'kit');
    expect(v("=trim('  pt-PT  ')"), 'pt-PT');
    // Plain text replacement and splitting (literal substrings, no regex).
    expect(v("=replace(fixed(13.6, 1), '.', ',')"), '13,6');
    expect(v("=replace(13.6, '.', ',')"), '13,6');
    expect(v("=replace('living_room_ac', '_', ' ')"), 'living room ac');
    expect(v(r"=replace('a+b$c', '+', '-')"), r'a-b$c');
    expect(v("=replace('abc', '', 'x')"), 'abc');
    expect(v("=replace(null, '.', ',')"), '');
    expect(v("=split('13,6', ',')"), ['13', '6']);
    expect(v("=split('sensor.living_room_temp', '.')[1]"), 'living_room_temp');
    expect(v("=split('ab', '')"), ['a', 'b']);
    expect(v("=split('one two three')"), ['one', 'two', 'three']);
    expect(v("=split('', ',')"), isEmpty);
    expect(v("=split(null, ',')"), isEmpty);
    expect(v("=reverse([1, 2, 3])"), [3, 2, 1]);
    expect(v('=reverse(null)'), isEmpty);
    expect(v('=unknown(1)'), isNull);
  });

  test('sort orders numbers, natural text, maps and missing keys stably', () {
    final original = [30, 5, 100, -2, 12.5];
    final rooms = _Scope({
      'nums': original,
      'str_nums': ['21.5', '9.8', '100', '-1.2'],
      'names': ['room_10', 'Room_2', 'room_1', 'Bedroom', 'attic'],
      'rooms': [
        {'id': 'r10', 'name': 'Office', 'temp': '22.4'},
        {'id': 'r2', 'name': 'Bedroom', 'temp': '19.1'},
        {'id': 'r1', 'name': 'Attic', 'temp': 'unavailable'},
        {'id': 'r3', 'name': 'Kitchen', 'temp': '19.1'},
        {'id': 'r4', 'name': 'Garage', 'temp': null},
      ],
    });
    Object? r(String source) => TemplateValue(source).of(rooms);

    // Numeric sorting does not mutate the input list.
    expect(r('=sort(nums)'), [-2, 5, 12.5, 30, 100]);
    expect(original, [30, 5, 100, -2, 12.5]);
    expect(r("=sort(nums, 'desc')"), [100, 30, 12.5, 5, -2]);
    expect(r('=sort(str_nums)'), ['-1.2', '9.8', '21.5', '100']);

    // Natural case-insensitive alphanumeric sorting for strings.
    expect(r('=sort(names)'), [
      'attic',
      'Bedroom',
      'room_1',
      'Room_2',
      'room_10',
    ]);

    // Map sorting by key: natural IDs and numeric states with ties preserved
    // in original order and non-numeric or null readings placed after numbers.
    expect(r('=map(sort(rooms, x => x.id), x => x.id)'), [
      'r1',
      'r2',
      'r3',
      'r4',
      'r10',
    ]);
    expect(r('=map(sort(rooms, x => x.temp), x => x.name)'), [
      'Bedroom',
      'Kitchen',
      'Office',
      'Attic',
      'Garage',
    ]);
    // Descending keeps null keys at the end and preserves original order on ties.
    expect(r("=map(sort(rooms, x => num(x.temp), 'desc'), x => x.name)"), [
      'Office',
      'Bedroom',
      'Kitchen',
      'Attic',
      'Garage',
    ]);
    expect(r('=sort(missing, x => x.id)'), isEmpty);
  });

  test('list functions take a function of one item', () {
    final doors = _Scope({
      'doors': [
        {'label': 'Front', 'contact': 'on', 'lock': 'unlocked', 'watts': 2},
        {'label': 'Garage', 'contact': 'off', 'lock': 'unlocked', 'watts': 3.5},
        {'label': 'Porch', 'contact': 'off', 'lock': 'locked'},
      ],
      'limit': 'on',
      'd': 'outer',
    });
    Object? d(String source) => TemplateValue(source).of(doors);
    expect(d("=count(doors, d => d.contact == 'on')"), 1);
    expect(d("=len(filter(doors, d => d.lock == 'unlocked'))"), 2);
    expect(d("=map(filter(doors, d => d.lock == 'unlocked'), d => d.label)"), [
      'Front',
      'Garage',
    ]);
    expect(
      d("=join(map(doors, d => d.label + ' ' + d.lock), ', ')"),
      'Front unlocked, Garage unlocked, Porch locked',
    );
    expect(d("=any(doors, d => d.contact == 'on')"), isTrue);
    expect(d("=all(doors, d => d.contact == 'on')"), isFalse);
    expect(d("=find(doors, d => d.lock == 'locked').label"), 'Porch');
    expect(d("=find(doors, d => d.lock == 'jammed')"), isNull);
    expect(d('=sum(doors, d => d.watts)'), 5.5);
    // The function reads what the template reads, and its item only
    // inside it: `d` outside is the template's own.
    expect(d('=count(doors, d => d.contact == limit)'), 1);
    expect(d('=d'), 'outer');
    expect(d('=count(doors, x => x.contact == d)'), 0);
    // One inside another, each with its own item.
    expect(
      d(
        '=count(doors, a => any(doors, b => b.label != a.label && b.lock == a.lock))',
      ),
      2,
    );
    // In a choice and after a comma, as any argument.
    expect(
      d("=any(doors, d => d.contact == 'on') ? 'open' : 'closed'"),
      'open',
    );
    expect(d("=slice(map(doors, d => d.label), 0, 2)"), ['Front', 'Garage']);
    // Without a function they go by the items themselves.
    expect(d('=count([1, 0, 2, null])'), 2);
    expect(d('=sum([1, 2, "3"])'), 6);
    expect(d('=filter([0, 1, "", "a"])'), [1, 'a']);
    // What is no list is an empty one.
    expect(d('=count(missing, d => d.x)'), 0);
    expect(d('=filter(missing, d => d.x)'), isEmpty);
    expect(d('=all(missing, d => d.x)'), isTrue);
    expect(d('=find(missing, d => d.x)'), isNull);
    // A function is an argument only, and => needs a name before it.
    expect(TemplateValue('=d => d.x').error, isNotNull);
    expect(TemplateValue('=count(doors, 1 => 2)').error, isNotNull);
    expect(TemplateValue('=count(doors, (d) => d.x)').error, isNotNull);
  });

  test('a bad expression says why and is null', () {
    final bad = TemplateValue('=1 +');
    expect(bad.error, isNotNull);
    expect(bad.of(scope), isNull);
    expect(TemplateValue("='open").error, isNotNull);
    expect(TemplateValue('=a b').error, isNotNull);
  });

  test('a scope that asks hears which expression failed and why', () {
    final told = _Told();
    // One that does not parse: the language has lists and no maps.
    expect(TemplateValue('=x ?? {}').of(told), isNull);
    expect(told.failures, {'=x ?? {}': 'Unexpected "{"'});
    // One that threw while it was worked out, inside a list function too.
    expect(TemplateValue('=broken()').of(told), isNull);
    expect(told.failures['=broken()'], contains('no such thing'));
    expect(TemplateValue('=count([1], d => broken())').of(told), isNull);
    expect(told.failures, hasLength(3));
    // Null for a name with no value is no failure. Neither is a value
    // that is no expression.
    expect(TemplateValue('=missing.name').of(told), isNull);
    expect(TemplateValue('=x + 1').of(told), 2);
    expect(TemplateValue('{').of(told), '{');
    expect(told.failures, hasLength(3));
    // A scope that does not ask still reads null.
    expect(TemplateValue('=x ?? {}').of(scope), isNull);
  });

  test('calendarDaysBetween counts dates, not hours', () {
    // The times of day do not matter.
    expect(
      calendarDaysBetween(
        DateTime(2026, 12, 15, 23, 30),
        DateTime(2026, 12, 16, 0, 15),
      ),
      1,
    );
    expect(
      calendarDaysBetween(
        DateTime(2026, 12, 16, 0, 15),
        DateTime(2026, 12, 15, 23, 30),
      ),
      -1,
    );
    expect(
      calendarDaysBetween(
        DateTime(2026, 12, 15, 8),
        DateTime(2026, 12, 15, 22),
      ),
      0,
    );
    expect(
      calendarDaysBetween(DateTime(2026, 12, 31), DateTime(2027, 1, 1)),
      1,
    );
    // Every day of a year against the days around it. In a time zone with
    // summer time one local day has 23 hours and another 25, so run this
    // with TZ=America/Chicago to cover both. The difference of two local
    // midnights gave a day less across the short one.
    for (var day = 1; day <= 365; day++) {
      final from = DateTime(2027, 1, day, 9);
      for (final span in [-7, -2, -1, 0, 1, 2, 7]) {
        final to = DateTime(2027, 1, day + span, 18);
        expect(calendarDaysBetween(from, to), span, reason: '$from to $to');
      }
    }
  });
}
