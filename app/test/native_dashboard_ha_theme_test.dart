import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/managers/native_dashboards/ha_theme.dart';

void main() {
  final themes = {
    'default_theme': 'default',
    'default_dark_theme': null,
    'themes': {
      'Google Home': {
        'primary-color': '#1a73e8',
        'state-light-active-color': 'var(--amber-color)',
        'modes': {
          'light': {
            'card-background-color': '#f1f3f4',
            'primary-text-color': 'rgb(32, 33, 36)',
          },
          'dark': {
            'card-background-color': 'rgba(40, 42, 46, 1)',
            'primary-text-color': '#e8eaed',
          },
        },
      },
      'Night': {
        'modes': {
          'dark': {'card-background-color': '#000'},
        },
      },
    },
  };

  test('takes the theme the profile picked, light and dark', () {
    final t = pickHaTheme(themes, {'theme': 'Google Home', 'dark': false})!;
    expect(t.name, 'Google Home');
    expect(t.light['card-background-color'], '#f1f3f4');
    expect(t.dark['primary-text-color'], '#e8eaed');
    // Variables outside the modes go to both.
    expect(t.light['primary-color'], '#1a73e8');
    expect(t.dark['primary-color'], '#1a73e8');
  });

  test('falls back to the default theme, and to none for default', () {
    expect(pickHaTheme(themes, null), isNull);
    expect(pickHaTheme(themes, {'theme': ''}), isNull);
    final byDefault = pickHaTheme({
      ...themes,
      'default_theme': 'Google Home',
    }, null)!;
    expect(byDefault.name, 'Google Home');
    // A theme with only a dark mode gives it to light too.
    final night = pickHaTheme(themes, {'theme': 'Night'})!;
    expect(night.light['card-background-color'], '#000');
  });

  test("a view's theme goes over the profile's", () {
    final t = pickHaTheme(themes, {'theme': 'Night'}, view: 'Google Home')!;
    expect(t.name, 'Google Home');
    expect(pickHaTheme(themes, {'theme': 'Night'}, view: 'default'), isNull);
  });

  test('the profile primary color goes over the theme', () {
    final t = pickHaTheme(themes, {
      'theme': 'Google Home',
      'primaryColor': '#ff0000',
    })!;
    expect(t.light['primary-color'], '#ff0000');
  });

  test('reads CSS colors and follows var() references', () {
    expect(parseCssColor('#1a73e8'), const Color(0xFF1A73E8));
    expect(parseCssColor('#fff'), const Color(0xFFFFFFFF));
    expect(parseCssColor('#00000080'), const Color(0x80000000));
    expect(parseCssColor('rgb(32, 33, 36)'), const Color(0xFF202124));
    expect(parseCssColor('rgba(0, 0, 0, 0.12)')!.a, closeTo(.12, .01));
    expect(parseCssColor('rgb(0 0 0 / 50%)')!.a, closeTo(.5, .01));
    expect(parseCssColor('url(/local/bg.jpg)'), isNull);
    final vars = {
      ...haStockVars(dark: false),
      'rgb-x': '10, 20, 30',
      'a': 'var(--b, #123456)',
      'c': 'rgba(var(--rgb-x), 0.5)',
    };
    expect(haVarColor(vars, 'a'), const Color(0xFF123456));
    expect(haVarColor(vars, 'c'), const Color.fromARGB(128, 10, 20, 30));
    expect(
      haVarColor(vars, 'state-light-active-color'),
      const Color(0xFFFFC107),
    );
  });

  test("reads the card radius, Home Assistant's 12 by default", () {
    final stock = haStockVars(dark: false);
    expect(haVarLength(stock, 'ha-card-border-radius'), 12);
    expect(
      haVarLength({
        ...stock,
        'ha-card-border-radius': '18px',
      }, 'ha-card-border-radius'),
      18,
    );
    expect(
      haVarLength({
        ...stock,
        'ha-card-border-radius': '1rem',
      }, 'ha-card-border-radius'),
      isNull,
    );
  });

  test('state colors look up the domain and state as Home Assistant does', () {
    final vars = {
      ...haStockVars(dark: false),
      'state-light-active-color': '#123456',
    };
    EntityState s(String id, String state) =>
        EntityState(entityId: id, state: state, attributes: const {});
    expect(haStateColor(s('light.a', 'on'), vars), const Color(0xFF123456));
    expect(haStateColor(s('lock.a', 'locked'), vars), const Color(0xFF4CAF50));
    expect(
      haStateColor(s('lock.a', 'unlocked'), vars),
      const Color(0xFFF44336),
    );
    expect(haStateColor(s('climate.a', 'cool'), vars), const Color(0xFF2196F3));
    expect(haStateColor(s('script.a', 'off'), vars), isNull);
  });
}
