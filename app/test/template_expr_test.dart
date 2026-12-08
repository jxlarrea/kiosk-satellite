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
    expect(v("=slice([1, 2, 3, 4, 5], 1, 3)"), [2, 3]);
    expect(v("=slice([1, 2, 3, 4, 5], 2)"), [3, 4, 5]);
    expect(v("=slice([1, 2, 3, 4, 5], -2)"), [4, 5]);
    expect(v("=slice([1, 2, 3], 0, 9)"), [1, 2, 3]);
    expect(v("=slice([1, 2, 3], 2, 1)"), isEmpty);
    expect(v("=slice('kitchen', 0, 3)"), 'kit');
    expect(v('=unknown(1)'), isNull);
  });

  test('a bad expression says why and is null', () {
    final bad = TemplateValue('=1 +');
    expect(bad.error, isNotNull);
    expect(bad.of(scope), isNull);
    expect(TemplateValue("='open").error, isNotNull);
    expect(TemplateValue('=a b').error, isNotNull);
  });
}
