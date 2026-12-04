import 'dart:ui';

import 'entity_store.dart';

/// The Home Assistant theme a native dashboard's Default theme takes its
/// colors from: the one its view picks, else the one picked in the user's
/// profile, else Home Assistant's default theme and default dark theme, as
/// its frontend picks them. Each mode's CSS variables are kept as the theme writes them, by
/// name without the leading `--`.
class HaTheme {
  const HaTheme({required this.name, required this.light, required this.dark});

  /// The theme's name, or both names when light and dark differ.
  final String name;
  final Map<String, String> light;
  final Map<String, String> dark;

  Map<String, String> vars({required bool dark}) => dark ? this.dark : light;
}

/// The theme `frontend/get_themes` ([themes]) and the profile's
/// `frontend/get_user_data` theme ([user]) make for a view whose `theme`
/// is [view], or null for Home Assistant's own default theme. The view's
/// theme wins, as in Home Assistant, then the profile's pick, then the
/// default dark theme in dark mode, then the default theme. A theme with
/// only one mode gives it to both, as the frontend forces that mode. The
/// profile's own primary and accent colors go over the theme's.
HaTheme? pickHaTheme(Map themes, Map? user, {String? view}) {
  final all = themes['themes'] is Map ? themes['themes'] as Map : const {};
  String? named(Object? v) {
    final s = v is String ? v.trim() : '';
    return s.isEmpty ? null : s;
  }

  final picked = named(view) ?? named(user?['theme']);
  if (picked == 'default') return null;
  final lightName = picked ?? named(themes['default_theme']) ?? 'default';
  final darkName =
      picked ??
      named(themes['default_dark_theme']) ??
      named(themes['default_theme']) ??
      'default';
  Map<String, String> vars(String name, String mode) {
    final theme = all[name];
    if (theme is! Map) return const {};
    final out = <String, String>{
      for (final e in theme.entries)
        if (e.key != 'modes' && e.value is! Map) '${e.key}': '${e.value}',
    };
    final modes = theme['modes'];
    if (modes is Map) {
      final other = mode == 'dark' ? 'light' : 'dark';
      final own = modes[mode] ?? modes[other];
      if (own is Map) {
        for (final e in own.entries) {
          out['${e.key}'] = '${e.value}';
        }
      }
    }
    final primary = named(user?['primaryColor']);
    final accent = named(user?['accentColor']);
    if (primary != null) out['primary-color'] = primary;
    if (accent != null) out['accent-color'] = accent;
    return out;
  }

  final light = vars(lightName, 'light');
  final dark = vars(darkName, 'dark');
  if (light.isEmpty && dark.isEmpty) return null;
  return HaTheme(
    name: lightName == darkName ? lightName : '$lightName / $darkName',
    light: light,
    dark: dark,
  );
}

/// Home Assistant's own values for the variables a native dashboard reads,
/// from its frontend's color tokens, so a theme that sets only some of them
/// falls back as the frontend does.
Map<String, String> haStockVars({required bool dark}) => {
  'primary-color': '#009ac7',
  'accent-color': '#ff9800',
  'primary-background-color': dark ? '#111111' : '#fafafa',
  'secondary-background-color': dark ? '#282828' : '#e5e5e5',
  'card-background-color': dark ? '#1c1c1c' : '#ffffff',
  'primary-text-color': dark ? '#e1e1e1' : '#141414',
  'secondary-text-color': dark ? '#9b9b9b' : '#5e5e5e',
  'divider-color': dark ? 'rgba(225, 225, 225, 0.12)' : 'rgba(0, 0, 0, 0.12)',
  'disabled-color': dark ? '#464646' : '#bdbdbd',
  'state-icon-color': '#44739e',
  'ha-border-radius-md': '8px',
  'ha-border-radius-lg': '12px',
  'ha-border-radius-xl': '16px',
  'ha-card-border-radius': 'var(--ha-border-radius-lg)',
  'red-color': '#f44336',
  'pink-color': '#e91e63',
  'purple-color': '#926bc7',
  'deep-purple-color': '#6e41ab',
  'indigo-color': '#3f51b5',
  'blue-color': '#2196f3',
  'light-blue-color': '#03a9f4',
  'cyan-color': '#00bcd4',
  'teal-color': '#009688',
  'green-color': '#4caf50',
  'light-green-color': '#8bc34a',
  'lime-color': '#cddc39',
  'yellow-color': '#ffeb3b',
  'amber-color': '#ffc107',
  'orange-color': '#ff9800',
  'deep-orange-color': '#ff6f22',
  'brown-color': '#795548',
  'light-grey-color': '#bdbdbd',
  'grey-color': '#9e9e9e',
  'dark-grey-color': '#606060',
  'blue-grey-color': '#607d8b',
  'black-color': '#000000',
  'white-color': '#ffffff',
  'state-active-color': 'var(--amber-color)',
  'state-inactive-color': 'var(--grey-color)',
  'state-binary_sensor-active-color': 'var(--amber-color)',
  'state-climate-auto-color': 'var(--green-color)',
  'state-climate-cool-color': 'var(--blue-color)',
  'state-climate-dry-color': 'var(--orange-color)',
  'state-climate-fan_only-color': 'var(--cyan-color)',
  'state-climate-heat-color': 'var(--deep-orange-color)',
  'state-climate-heat_cool-color': 'var(--amber-color)',
  'state-cover-active-color': 'var(--blue-color)',
  'state-device_tracker-active-color': 'var(--blue-color)',
  'state-device_tracker-home-color': 'var(--green-color)',
  'state-fan-active-color': 'var(--cyan-color)',
  'state-humidifier-on-color': 'var(--blue-color)',
  'state-lawn_mower-active-color': 'var(--teal-color)',
  'state-light-active-color': 'var(--amber-color)',
  'state-lock-jammed-color': 'var(--red-color)',
  'state-lock-locked-color': 'var(--green-color)',
  'state-lock-locking-color': 'var(--orange-color)',
  'state-lock-unlocked-color': 'var(--red-color)',
  'state-lock-unlocking-color': 'var(--orange-color)',
  'state-lock-open-color': 'var(--red-color)',
  'state-lock-opening-color': 'var(--orange-color)',
  'state-media_player-active-color': 'var(--light-blue-color)',
  'state-person-active-color': 'var(--blue-color)',
  'state-person-home-color': 'var(--green-color)',
  'state-siren-active-color': 'var(--red-color)',
  'state-switch-active-color': 'var(--amber-color)',
  'state-update-active-color': 'var(--orange-color)',
  'state-vacuum-active-color': 'var(--teal-color)',
  'state-valve-active-color': 'var(--blue-color)',
};

/// The color of variable [name] in [vars], following `var(--x, fallback)`
/// references through them, or null when it is not a plain color (an
/// image or a gradient).
Color? haVarColor(Map<String, String> vars, String name) {
  final raw = vars[name];
  if (raw == null) return null;
  return parseCssColor(resolveCssVars(raw, vars));
}

/// The length of variable [name] in [vars] in logical pixels, following
/// `var()` references: `18px` or a bare `18`. Null for other units.
double? haVarLength(Map<String, String> vars, String name) {
  final raw = vars[name];
  if (raw == null) return null;
  final v = resolveCssVars(raw, vars).trim().toLowerCase();
  final m = RegExp(r'^(\d+(?:\.\d+)?)(px)?$').firstMatch(v);
  return m == null ? null : double.tryParse(m.group(1)!);
}

/// [value] with each `var(--x)` and `var(--x, fallback)` replaced by what
/// [vars] holds for it, nested ones too.
String resolveCssVars(String value, Map<String, String> vars, [int depth = 0]) {
  if (depth > 12) return value;
  final at = value.indexOf('var(');
  if (at < 0) return value;
  var level = 0, end = -1;
  for (var i = at + 3; i < value.length; i++) {
    if (value[i] == '(') level++;
    if (value[i] == ')') {
      level--;
      if (level == 0) {
        end = i;
        break;
      }
    }
  }
  if (end < 0) return value;
  final inner = value.substring(at + 4, end);
  final comma = inner.indexOf(',');
  final key = (comma < 0 ? inner : inner.substring(0, comma))
      .trim()
      .replaceFirst(RegExp('^--'), '');
  final fallback = comma < 0 ? null : inner.substring(comma + 1).trim();
  final found = vars[key] ?? fallback ?? '';
  final replaced =
      value.substring(0, at) +
      resolveCssVars(found, vars, depth + 1) +
      value.substring(end + 1);
  return resolveCssVars(replaced, vars, depth + 1);
}

/// A CSS color: `#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa`, `rgb()` and
/// `rgba()` with commas or spaces, a bare `r, g, b` triple as Home
/// Assistant's `--rgb-*` variables hold, and a few names. Null for anything
/// else.
Color? parseCssColor(String value) {
  final v = value.trim().toLowerCase();
  if (v.isEmpty) return null;
  const names = {
    'transparent': Color(0x00000000),
    'white': Color(0xFFFFFFFF),
    'black': Color(0xFF000000),
    'red': Color(0xFFFF0000),
    'green': Color(0xFF008000),
    'blue': Color(0xFF0000FF),
    'gray': Color(0xFF808080),
    'grey': Color(0xFF808080),
  };
  if (names.containsKey(v)) return names[v];
  if (v.startsWith('#')) {
    var hex = v.substring(1);
    if (hex.length == 3 || hex.length == 4) {
      hex = hex.split('').map((c) => '$c$c').join();
    }
    if (hex.length == 6) hex = '${hex}ff';
    if (hex.length != 8) return null;
    final n = int.tryParse(hex, radix: 16);
    if (n == null) return null;
    // CSS writes alpha last, Flutter first.
    return Color(((n & 0xFF) << 24) | (n >> 8));
  }
  final fn = RegExp(r'^rgba?\((.*)\)$').firstMatch(v);
  final body = fn?.group(1) ?? (RegExp(r'^[\d.\s,]+$').hasMatch(v) ? v : null);
  if (body == null) return null;
  final parts = body
      .replaceAll('/', ' ')
      .split(RegExp(r'[\s,]+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.length < 3) return null;
  double channel(String p) => p.endsWith('%')
      ? (double.tryParse(p.substring(0, p.length - 1)) ?? 0) * 2.55
      : double.tryParse(p) ?? 0;
  final alpha = parts.length > 3
      ? (parts[3].endsWith('%')
            ? (double.tryParse(parts[3].substring(0, parts[3].length - 1)) ??
                      100) /
                  100
            : double.tryParse(parts[3]) ?? 1)
      : 1.0;
  return Color.fromARGB(
    (alpha.clamp(0, 1) * 255).round(),
    channel(parts[0]).round().clamp(0, 255),
    channel(parts[1]).round().clamp(0, 255),
    channel(parts[2]).round().clamp(0, 255),
  );
}

/// The color Home Assistant gives [s]'s state, from the
/// `--state-<domain>-<state>-color`, `--state-<domain>-active-color` and
/// `--state-active-color` variables in [vars], as its frontend looks them
/// up. Null for a domain it leaves to the state icon color.
Color? haStateColor(EntityState? s, Map<String, String> vars) {
  if (s == null) return null;
  final domain = s.domain, state = s.state;
  return haVarColor(vars, 'state-$domain-$state-color') ??
      haVarColor(vars, 'state-$domain-active-color') ??
      (const {
            'light',
            'switch',
            'input_boolean',
            'fan',
            'cover',
            'climate',
            'lock',
            'media_player',
            'vacuum',
            'valve',
            'humidifier',
            'siren',
            'binary_sensor',
          }.contains(domain)
          ? haVarColor(vars, 'state-active-color')
          : null);
}
