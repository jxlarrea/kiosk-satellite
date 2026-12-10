import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_builder.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_yaml.dart';

void main() {
  Object? read(String text) => readDashboardYaml(text).value;

  CodeIssue refused(String text) {
    try {
      readDashboardYaml(text);
    } on DashboardCodeException catch (e) {
      return e.issue;
    }
    fail('read without an error');
  }

  group('reading', () {
    test('plain JSON values, with a block of several lines', () {
      expect(
        read('''
type: markdown
content: |
  # Hello
  {{ states('sun.sun') }}
columns: 4
ratio: 1.5
shown: true
nothing:
list:
  - light.desk
  - entity: light.lamp
    name: Lamp
'''),
        {
          'type': 'markdown',
          'content': "# Hello\n{{ states('sun.sun') }}\n",
          'columns': 4,
          'ratio': 1.5,
          'shown': true,
          'nothing': null,
          'list': [
            'light.desk',
            {'entity': 'light.lamp', 'name': 'Lamp'},
          ],
        },
      );
    });

    test('on, off, yes and no stay text', () {
      expect(read('a: on\nb: off\nc: yes\nd: no\ne: "on"'), {
        'a': 'on',
        'b': 'off',
        'c': 'yes',
        'd': 'no',
        'e': 'on',
      });
    });

    test('JSON reads as it is', () {
      const doc = {
        'type': 'tile',
        'entity': 'light.desk',
        'features': [
          {'type': 'light-brightness'},
        ],
        'n': 1.0,
      };
      expect(read(jsonEncode(doc)), doc);
      expect(read(const JsonEncoder.withIndent('  ').convert(doc)), doc);
    });

    test('says the line of what is not YAML', () {
      final issue = refused('type: tile\nentity: [light.desk\nname: Desk\n');
      expect(issue.line, isNotNull);
      expect(issue.message, isNotEmpty);
    });

    test('says where each value is', () {
      final r = readDashboardYaml(
        'type: tile\nfeatures:\n  - type: light-brightness\n    style: slider\n',
      );
      expect(r.place('/type'), (1, 1));
      expect(r.place('/features'), (2, 1));
      expect(r.place('/features/0'), (3, 5));
      expect(r.place('/features/0/style'), (4, 5));
      // What the text does not have is found by what holds it.
      expect(r.place('/features/0/missing'), (3, 5));
      expect(r.place('/nowhere/at/all'), (1, 1));
    });

    test('refuses an alias, and takes an anchor nothing repeats', () {
      final issue = refused('a: &x\n  type: tile\nb: *x\n');
      expect(issue.message, contains('aliases'));
      expect(issue.line, 3);
      expect(refused('- &x 1\n- *x\n').message, contains('aliases'));
      expect(read('a: &x 1\nb: 2'), {'a': 1, 'b': 2});
      // The same value written twice is no alias.
      expect(read('a: tile\nb: tile\nc: 1\nd: 1\ne:\nf:\n'), {
        'a': 'tile',
        'b': 'tile',
        'c': 1,
        'd': 1,
        'e': null,
        'f': null,
      });
    });

    test('refuses keys that are not text, a key twice and two documents', () {
      expect(refused('1: a').message, contains('key'));
      expect(refused('true: a').message, contains('key'));
      expect(refused('a: 1\na: 2').line, 2);
      expect(refused('a: 1\n---\nb: 2').message, isNotEmpty);
    });

    test('refuses numbers JSON cannot hold', () {
      expect(refused('a: .inf').message, contains('number'));
      expect(refused('a: .nan').message, contains('number'));
    });

    test('refuses what is too large, too deep or too many', () {
      expect(
        refused('a: "${'x' * dashboardCodeMaxBytes}"').message,
        contains('too large'),
      );
      final deep = StringBuffer();
      for (var i = 0; i <= dashboardCodeMaxDepth + 1; i++) {
        deep.writeln('${'  ' * i}a:');
      }
      expect(refused('${deep}x: 1').message, contains('deep'));
      final many = List.filled(dashboardCodeMaxNodes + 1, '- 1').join('\n');
      expect(refused(many).message, contains('too large'));
    });
  });

  group('writing', () {
    void roundTrips(Object? value) {
      final text = writeDashboardYaml(value);
      final back = read(text);
      expect(
        sameJson(back, value),
        isTrue,
        reason: 'wrote\n$text\nread ${jsonEncode(back)}',
      );
    }

    test('a card reads as people write YAML', () {
      expect(
        writeDashboardYaml({
          'type': 'tile',
          'entity': 'light.desk',
          'name': 'Desk lamp',
          'icon': 'mdi:lamp',
          'vertical': false,
          'features': [
            {'type': 'light-brightness'},
          ],
          'grid_options': {'columns': 6, 'rows': 'auto'},
          'tap_action': {'action': 'navigate', 'navigation_path': '#lights'},
          'entities': ['light.a', 'light.b'],
          'empty': <Object?>[],
          'none': <String, Object?>{},
        }),
        '''
type: tile
entity: light.desk
name: Desk lamp
icon: mdi:lamp
vertical: false
features:
  - type: light-brightness
grid_options:
  columns: 6
  rows: auto
tap_action:
  action: navigate
  navigation_path: "#lights"
entities:
  - light.a
  - light.b
empty: []
none: {}
''',
      );
    });

    test('text of several lines is a block', () {
      expect(
        writeDashboardYaml({
          'type': 'markdown',
          'content': "# Hi\n\n{{ states('sun.sun') }}",
        }),
        "type: markdown\ncontent: |-\n  # Hi\n\n  {{ states('sun.sun') }}\n",
      );
      expect(
        writeDashboardYaml([
          {'content': 'a\nb\n'},
        ]),
        '- content: |\n    a\n    b\n',
      );
    });

    test('text that would read as something else is quoted', () {
      final text = writeDashboardYaml({
        'a': 'on',
        'b': 'true',
        'c': '123',
        'd': 'null',
        'e': '',
        'f': '#fff',
        'g': '{{ x }}',
        'h': 'a: b',
        'i': ' lead',
        'j': '1.5',
        'k': 'No',
        'l': '- item',
        'on': 1,
        '12': 2,
      });
      for (final quoted in [
        'a: "on"',
        'b: "true"',
        'c: "123"',
        'd: "null"',
        'e: ""',
        'f: "#fff"',
        'g: "{{ x }}"',
        'h: "a: b"',
        'i: " lead"',
        'j: "1.5"',
        'k: "No"',
        'l: "- item"',
        '"on": 1',
        '"12": 2',
      ]) {
        expect(text, contains('$quoted\n'));
      }
    });

    test('whatever the value, it reads back the same', () {
      for (final value in <Object?>[
        null,
        true,
        0,
        -3,
        2.5,
        1.0,
        1e21,
        '',
        'plain',
        'a\nb',
        'a\n',
        'a\n\n\n',
        '\n',
        '\n\na',
        ' a\nb',
        'a\n  \nb',
        'a \nb ',
        'a\tb\n\tc',
        'a\r\nb',
        'tab\there',
        'q"uo\'te\\',
        'é ü 日本語 🙂',
        'line\u2028sep',
        '\u0001ctl',
        '~',
        '*x',
        '&x',
        '!tag',
        '%x',
        '@x',
        '`x',
        '? x',
        'x:',
        'x #y',
        'x: y',
        '[a]',
        '{a}',
        'a, b',
        '0x1f',
        '+1',
        '.5',
        '1e3',
        '-',
        '---',
        '...',
        'NULL',
        'True',
        'OFF',
        <Object?>[],
        <String, Object?>{},
        [
          <Object?>[],
          [
            1,
            [2, 'a\nb'],
          ],
          {
            'k': [
              {
                'a': 'x\ny\n',
                'b': {'c': <Object?>[]},
              },
            ],
          },
        ],
        {
          'weird key: here': 1,
          '': 2,
          'a/b~c': 3,
          'multi\nline': 4,
          'nested': {
            'list': [
              {'x': null, 'y': 'z'},
              'plain',
              3,
            ],
          },
        },
      ]) {
        roundTrips(value);
        roundTrips({'key': value});
        roundTrips([value, value]);
        roundTrips({
          'deep': [
            {'k': value, 'after': 1},
          ],
        });
      }
    });

    test('a new card of every type reads back the same', () {
      for (final type in {...nativeCardTypes, 'vertical-stack'}) {
        roundTrips(newCard(type));
      }
      roundTrips(blankDashboard(title: 'Home', path: 'home'));
    });
  });
}
