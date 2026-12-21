/// How a popup of a native dashboard opens: where on the screen, how
/// large, what stays free around it, what its sheet and the page behind it
/// look like and how it closes.
///
/// Each part comes from the Popup card's own key, else from its
/// dashboard's key of the same name with `popup_` in front, else it is the
/// app's own. A popup a plugin card brings has no Popup card, so it takes
/// its dashboard's.
library;

import 'dart:math' as math;

import 'dashboard_model.dart';

/// Where a popup can open. `bottom` and `top` are sheets against that
/// edge. The others stand free of the edges.
const popupPositions = [
  'bottom',
  'center',
  'top',
  'left',
  'right',
  'top-left',
  'top-right',
  'bottom-left',
  'bottom-right',
];

/// The sides of a popup's `margins`.
const popupMarginSides = ['top', 'left', 'bottom', 'right'];

/// The most a side of a popup's `margins` takes, in logical pixels.
const popupMarginMost = 2000;

/// The most a popup's `radius` takes, in logical pixels.
const popupRadiusMost = 64;

/// The most a popup's `backdrop.blur` takes, in logical pixels.
const popupBlurMost = 40;

/// The width of a popup with none of its own, in logical pixels.
const popupWidth = 760.0;

/// The most of the screen's height a popup takes with no `max_height`.
const popupMaxHeight = .88;

/// The keys of a popup's look a dashboard also takes, with `popup_` in
/// front, for all its popups.
const popupDefaultKeys = [
  'position',
  'width',
  'height',
  'max_height',
  'margins',
  'radius',
  'background_color',
  'backdrop',
  'close_button',
  'close_on_backdrop',
];

/// A length a popup's key gives: logical pixels, or a percent of the
/// screen's side.
class PopupLength {
  const PopupLength.pixels(this.value) : percent = false;
  const PopupLength.percent(this.value) : percent = true;

  final double value;
  final bool percent;

  /// The length on a screen whose side is [side] long.
  double of(double side) => percent ? side * value / 100 : value;

  static final _text = RegExp(r'^(\d+(?:\.\d+)?)\s*(%|px)?$');

  /// A number of pixels, or a text such as `860`, `860px` or `70%`. Null
  /// for anything else and for nothing at all.
  static PopupLength? parse(Object? raw) {
    if (raw is num) {
      return raw.isFinite && raw > 0
          ? PopupLength.pixels(raw.toDouble())
          : null;
    }
    if (raw is! String) return null;
    final match = _text.firstMatch(raw.trim());
    if (match == null) return null;
    final n = double.parse(match[1]!);
    if (n <= 0) return null;
    return match[2] == '%'
        ? PopupLength.percent(math.min(n, 100))
        : PopupLength.pixels(n);
  }

  /// As a key holds it: a whole number of pixels as a number, a percent
  /// as text.
  Object get stored => percent
      ? '${_plain(value)}%'
      : value == value.roundToDouble()
      ? value.round()
      : value;

  /// As a settings field shows it.
  String get shown => percent ? '${_plain(value)}%' : _plain(value);

  static String _plain(double v) =>
      v == v.roundToDouble() ? '${v.round()}' : '$v';

  @override
  bool operator ==(Object other) =>
      other is PopupLength && other.value == value && other.percent == percent;

  @override
  int get hashCode => Object.hash(value, percent);
}

/// What a popup's `height` holds: `content` for as tall as its cards,
/// `full` for its maximum height, else a [PopupLength]. Null for anything
/// else.
Object? popupHeight(Object? raw) => switch (raw) {
  'content' || 'full' => raw,
  _ => PopupLength.parse(raw),
};

String? _position(Object? raw) =>
    raw is String && popupPositions.contains(raw) ? raw : null;

double? _number(Object? raw, num most) => raw is num && raw.isFinite && raw >= 0
    ? math.min(raw.toDouble(), most.toDouble())
    : null;

/// A popup's look, worked out for one popup on its dashboard.
class PopupLook {
  const PopupLook({
    this.position = 'bottom',
    this.atTap = false,
    this.width,
    this.height,
    this.full = false,
    this.maxHeight,
    this.margins = const {},
    this.radius,
    this.background,
    this.dim,
    this.blur = 0,
    this.header = true,
    this.closeButton,
    this.closeOnBackdrop = true,
  });

  /// The look of [card] on [dashboard].
  factory PopupLook.of(DashboardCard card, NativeDashboard? dashboard) {
    final own = card.config, all = dashboard?.raw ?? const <String, Object?>{};
    // The card's own value when it reads as one, else the dashboard's.
    T? pick<T>(String key, T? Function(Object? raw) read) =>
        read(own[key]) ?? read(all['popup_$key']);
    Object? part(Object? map, String key) => map is Map ? map[key] : null;
    final height = pick('height', popupHeight);
    return PopupLook(
      position: pick('position', _position) ?? 'bottom',
      atTap: own['anchor'] == 'tap',
      width: pick('width', PopupLength.parse),
      height: height is PopupLength ? height : null,
      full: height == 'full',
      maxHeight: pick('max_height', PopupLength.parse),
      margins: {
        for (final side in popupMarginSides)
          side: ?pick(
            'margins',
            (m) => _number(part(m, side), popupMarginMost),
          ),
      },
      radius: pick('radius', (r) => _number(r, popupRadiusMost)),
      background: pick(
        'background_color',
        (c) => c is String && c.trim().isNotEmpty ? c.trim() : null,
      ),
      dim: pick('backdrop', (b) => _number(part(b, 'dim'), 1)),
      blur:
          pick('backdrop', (b) => _number(part(b, 'blur'), popupBlurMost)) ?? 0,
      header: own['show_header'] != false,
      closeButton: pick('close_button', (b) => b is bool ? b : null),
      closeOnBackdrop:
          pick('close_on_backdrop', (b) => b is bool ? b : null) ?? true,
    );
  }

  /// One of [popupPositions].
  final String position;

  /// It opens next to the card that was touched to open it, when one was.
  final bool atTap;

  /// Null for the app's own width.
  final PopupLength? width;

  /// Null for as tall as its cards, or its maximum height when [full].
  final PopupLength? height;
  final bool full;

  /// Null for the app's own share of the screen.
  final PopupLength? maxHeight;

  /// The room kept free on each side it names, in logical pixels. A side
  /// it leaves out keeps the room its position gives it.
  final Map<String, double> margins;

  /// The corners of its sheet, or null for the skin's.
  final double? radius;

  /// The color of its sheet as the key names it, or null for the skin's.
  final String? background;

  /// How dark the page behind it goes, 0 to 1, or null for the skin's.
  final double? dim;

  /// How much the page behind it blurs, in logical pixels.
  final double blur;

  /// Whether it shows its header.
  final bool header;

  /// Whether its header has a close button, or null for one wherever it
  /// has no handle to drag it away by.
  final bool? closeButton;

  /// Whether a touch outside it closes it.
  final bool closeOnBackdrop;

  /// A sheet against the bottom edge, dragged down by its handle to close.
  bool get dragged => position == 'bottom';
}

/// The keys of [dashboard] that set its popups' look, for telling whether
/// two dashboards draw a popup alike.
String popupDefaultsKey(NativeDashboard dashboard) => [
  for (final key in popupDefaultKeys) '${dashboard.raw['popup_$key']}',
].join('\n');
