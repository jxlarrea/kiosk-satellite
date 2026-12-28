import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show Float64List;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../l10n/generated/ui_strings.dart';
import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_energy.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_layout.dart' show measuredCardHeights;
import 'dashboard_theme.dart';
import 'scrolling_cards.dart';
import 'statistic_card.dart' show statisticRefresh;
import 'template_cards.dart' show reportCardHeight;

/// An Energy flow card's measures, which it draws by and the layout
/// guesses its height with until it has drawn.
class EnergySizes {
  const EnergySizes(this.m);

  final DashboardMetrics m;

  /// The shorter grid of a small panel, with its smaller circles.
  bool get compact => m.rowHeight < 56;
  double get _k => m.rowHeight / 56;

  double get pad => m.pad;

  /// A circle's name, over or under it.
  double get labelText => m.state * .92;
  double get label => (labelText * 1.4 + 1.5).ceilToDouble();

  /// The card's title and the room under it.
  double get title => (m.title * 1.3).ceilToDouble() + 8;

  /// The number in a circle and the small line over its icon. A circle
  /// under 70 wide takes the smaller ones.
  double value(double circle) => (circle < 70 ? 11.5 : 12.5) * m.textScale;
  double small(double circle) => (circle < 70 ? 12 : 12.5) * m.textScale;
  double icon(double circle) => circle < 70 ? 18 : 20;

  /// The List layout: home's disc and its lines, and a row.
  double get head => (48 * _k).roundToDouble();
  double get row => math.max(34 * _k, m.name * 1.38 + 8).ceilToDouble();
  static const divider = 13.0;

  /// A chip of a device with no circle, and the room over the chips.
  double get chip => math.max(28, m.state * 1.4 + 10).ceilToDouble();
  static const chipGap = 6.0;
  static const chipsTop = 12.0;

  double listHeight(EnergyFlows f) {
    final sources =
        (f.hasSolar ? 1 : 0) +
        (f.hasGrid ? 1 : 0) +
        (f.hasBattery ? 1 : 0) +
        (f.hasLowCarbon ? 1 : 0) +
        f.feeds.length;
    return head +
        8 +
        row * (sources + f.devices.length) +
        (f.devices.isEmpty ? 0 : divider);
  }
}

/// The height an Energy flow card takes. Compact is one row of the grid.
/// Flow and List are as tall as what they show: what the card measured
/// once drawn, and before that what its settings alone say.
double energyFlowCardHeight(
  DashboardCard card,
  double width,
  DashboardMetrics m,
) {
  final config = card.config;
  final layout = energyLayoutOf(config);
  if (layout == 'compact') return m.rowHeight;
  final measured = measuredCardHeights.of(card, width);
  if (measured != null) return measured;
  final z = EnergySizes(m);
  final f = energyFlows(config, (_) => null);
  final room = width - 2 * z.pad;
  final title = textOf(config['title'])?.trim().isNotEmpty ?? false;
  final head = 2 * z.pad + (title ? z.title : 0);
  if (!energyIsSetUp(config)) return head + z.row * 2;
  if (layout == 'list' || room < energyFlowLeastRoom) {
    return head + z.listHeight(f);
  }
  final diagram = energyLayout(f, room, compact: z.compact, label: z.label);
  return head +
      diagram.height +
      (diagram.rest.isEmpty ? 0 : EnergySizes.chipsTop + z.chip);
}

/// The colors of the card's lines and circles: Home Assistant's energy
/// colors, lifted where the card's text is light, or the ones the card's
/// settings name.
class EnergyColors {
  EnergyColors(DashboardTheme t, Map<String, Object?> config)
    : this._(t, config, t.text.computeLuminance() > .5);

  EnergyColors._(this._t, Map<String, Object?> config, bool lifted)
    : solar =
          _t.namedColor(energyPart(config, 'solar')['color']) ??
          Color(lifted ? 0xFFFFB74D : 0xFFF08C00),
      fromGrid =
          _t.namedColor(energyPart(config, 'grid')['color']) ??
          Color(lifted ? 0xFF6FB0E0 : 0xFF488FC2),
      toGrid =
          _t.namedColor(energyPart(config, 'grid')['return_color']) ??
          Color(lifted ? 0xFFB197EC : 0xFF8353D1),
      discharging =
          _t.namedColor(energyPart(config, 'battery')['color']) ??
          Color(lifted ? 0xFF6FCFC5 : 0xFF2FA296),
      charging =
          _t.namedColor(energyPart(config, 'battery')['charging_color']) ??
          Color(lifted ? 0xFFF48FB1 : 0xFFE2578A),
      lowCarbon =
          _t.namedColor(energyPart(config, 'low_carbon')['color']) ??
          Color(lifted ? 0xFF4CC38A : 0xFF0F9D58),
      home = _t.namedColor(energyPart(config, 'home')['color']),
      gas =
          _t.namedColor(energyPart(config, 'gas')['color']) ??
          Color(lifted ? 0xFFE57373 : 0xFF8E021B),
      water =
          _t.namedColor(energyPart(config, 'water')['color']) ??
          Color(lifted ? 0xFF4FC3F7 : 0xFF00A6D6),
      // On glass a gray of its own is lost against the card.
      device = _t.glass
          ? _t.text.withValues(alpha: .78)
          : Color(lifted ? 0xFF9AA4B2 : 0xFF7A8594),
      alert = Color(lifted ? 0xFFF28B82 : 0xFFD93025),
      idle = _t.text.withValues(alpha: _t.glass ? .26 : (lifted ? .17 : .14));

  final DashboardTheme _t;
  final Color solar;
  final Color fromGrid;
  final Color toGrid;
  final Color discharging;
  final Color charging;
  final Color lowCarbon;

  /// The color of the home's icon and number when it has one of its own.
  /// Null for an icon that follows the home's sources. Its ring is split
  /// by what feeds it either way.
  final Color? home;
  final Color gas;
  final Color water;
  final Color device;
  final Color alert;

  /// A line with no power on it, and the ring of a part with nothing to
  /// say.
  final Color idle;

  Color ofDevice(EnergyDevice d) => switch (d.part) {
    'gas' => gas,
    'water' => water,
    _ => _t.namedColor(d.config['color']) ?? device,
  };

  /// The color an [EnergyLine.color] names.
  Color of(String key, List<EnergyDevice> devices) => switch (key) {
    'solar' => solar,
    'from_grid' => fromGrid,
    'to_grid' => toGrid,
    'discharging' => discharging,
    'charging' => charging,
    'low_carbon' => lowCarbon,
    _ => switch (devices.where((d) => d.key == key).firstOrNull) {
      final EnergyDevice d => ofDevice(d),
      null => device,
    },
  };
}

class _LineShape {
  const _LineShape(this.points, this.radius);

  final List<(double, double)> points;
  final double radius;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _LineShape ||
        other.radius != radius ||
        other.points.length != points.length) {
      return false;
    }
    for (var i = 0; i < points.length; i++) {
      if (other.points[i] != points[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(Object.hashAll(points), radius);
}

/// A diagram line's cached [Path] and pre-measured polyline samples so dots
/// find their position in pure arithmetic without native path metric calls.
class _LineTrack {
  _LineTrack._(this.path, this._xs, this._ys, this._cum, this.length);

  static final _cache = <_LineShape, _LineTrack>{};

  static _LineTrack of(EnergyLine line) {
    final shape = _LineShape(line.points, line.radius);
    if (_cache[shape] case final hit?) return hit;
    if (_cache.length >= 128) _cache.clear();
    return _cache[shape] = _build(line);
  }

  static _LineTrack _build(EnergyLine line) {
    final p = line.points;
    final path = Path()..moveTo(p.first.$1, p.first.$2);
    final xs = <double>[p.first.$1];
    final ys = <double>[p.first.$2];
    void addPoint(double x, double y) {
      if (xs.last == x && ys.last == y) return;
      xs.add(x);
      ys.add(y);
    }

    for (var i = 1; i < p.length; i++) {
      final (x, y) = p[i];
      if (i == p.length - 1 || line.radius <= 0) {
        path.lineTo(x, y);
        addPoint(x, y);
        continue;
      }
      // Stop short of the corner, round it and go on toward the next point.
      final (px, py) = p[i - 1];
      final (nx, ny) = p[i + 1];
      final before = math.sqrt((x - px) * (x - px) + (y - py) * (y - py));
      final after = math.sqrt((nx - x) * (nx - x) + (ny - y) * (ny - y));
      final r = math.min(line.radius, math.min(before, after));
      if (r <= 0 || before == 0 || after == 0) {
        path.lineTo(x, y);
        addPoint(x, y);
        continue;
      }
      final ax = x - (x - px) / before * r;
      final ay = y - (y - py) / before * r;
      final bx = x + (nx - x) / after * r;
      final by = y + (ny - y) / after * r;
      path
        ..lineTo(ax, ay)
        ..quadraticBezierTo(x, y, bx, by);
      addPoint(ax, ay);
      const steps = 8;
      for (var s = 1; s <= steps; s++) {
        final t = s / steps;
        final u = 1 - t;
        addPoint(
          u * u * ax + 2 * u * t * x + t * t * bx,
          u * u * ay + 2 * u * t * y + t * t * by,
        );
      }
    }
    final count = xs.length;
    final fx = Float64List.fromList(xs);
    final fy = Float64List.fromList(ys);
    final cum = Float64List(count);
    var total = 0.0;
    for (var i = 1; i < count; i++) {
      final dx = fx[i] - fx[i - 1];
      final dy = fy[i] - fy[i - 1];
      total += math.sqrt(dx * dx + dy * dy);
      cum[i] = total;
    }
    return _LineTrack._(path, fx, fy, cum, total);
  }

  final Path path;
  final Float64List _xs;
  final Float64List _ys;
  final Float64List _cum;
  final double length;

  Offset at(double fraction) {
    final target = fraction.clamp(0.0, 1.0) * length;
    final last = _cum.length - 1;
    if (last <= 0) return Offset(_xs[0], _ys[0]);
    var i = 0;
    while (i < last - 1 && _cum[i + 1] < target) {
      i++;
    }
    final span = _cum[i + 1] - _cum[i];
    final u = span > 0 ? (target - _cum[i]) / span : 0.0;
    return Offset(
      _xs[i] + (_xs[i + 1] - _xs[i]) * u,
      _ys[i] + (_ys[i + 1] - _ys[i]) * u,
    );
  }
}

/// A line of the diagram as a path, its turns rounded.
Path energyLinePath(EnergyLine line) => _LineTrack.of(line).path;

/// Live power between the grid, solar, a battery, the home and devices
/// on a native dashboard: a diagram with a dot moving on each line that
/// carries power, the same numbers as rows, or one row of the grid. A
/// tap on a circle or a row opens more info for its sensor. A Kiosk
/// Satellite card, not one of Home Assistant's.
///
/// With energy sensors it shows energy in kWh the same way, and with a
/// `period` what they counted over it, such as today, from Home
/// Assistant's statistics, as Home Assistant's energy distribution card
/// does.
class EnergyFlowCard extends StatefulWidget {
  const EnergyFlowCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<EnergyFlowCard> createState() => _EnergyFlowCardState();
}

class _EnergyFlowCardState extends State<EnergyFlowCard> {
  /// What the card's meters did over its period, by Home Assistant's
  /// statistics. Null for a card with no period, which reads the states,
  /// and until Home Assistant answers.
  EnergyPeriod? _over;

  /// What [_over] was asked with.
  String _asked = '';
  Timer? _timer;

  /// Asks again soon after Home Assistant gave no answer, as when the
  /// card comes up before the connection does.
  Timer? _retry;
  int _unanswered = 0;
  bool _shown = true;
  bool _staleWhileHidden = false;
  late Listenable _watchedEntities = _buildWatchedEntities();

  DashboardCard get card => widget.card;
  CardScope get scope => widget.scope;

  Listenable _buildWatchedEntities() {
    final store = scope.manager.entities;
    return Listenable.merge([
      for (final id in energyEntityIds(card.config)) store.watch(id),
    ]);
  }

  String get _question => energyPeriodOf(card.config) == null
      ? ''
      : energyPeriodQuestion(card.config);

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    final back = shown && !_shown;
    _shown = shown;
    if (back && _staleWhileHidden) {
      _staleWhileHidden = false;
      unawaited(_load());
    }
  }

  @override
  void didUpdateWidget(EnergyFlowCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.card, widget.card) ||
        old.scope.manager != widget.scope.manager) {
      _watchedEntities = _buildWatchedEntities();
    }
    if (_question != _asked) _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _retry?.cancel();
    super.dispose();
  }

  /// Shows what was last brought for the card's period and asks again,
  /// then every five minutes, as a Statistic card does.
  void _start() {
    _timer?.cancel();
    _timer = null;
    _retry?.cancel();
    _retry = null;
    _unanswered = 0;
    _asked = _question;
    if (energyPeriodOf(card.config) == null) {
      _over = null;
      return;
    }
    _over = scope.manager.energyPeriodNow(card.config);
    unawaited(_load());
    _timer = Timer.periodic(statisticRefresh, (_) {
      if (_shown) {
        unawaited(_load());
      } else {
        _staleWhileHidden = true;
      }
    });
  }

  Future<void> _load() async {
    final asked = _question;
    final got = await scope.manager.energyPeriod(card.config);
    if (!mounted || asked != _question) return;
    _retry?.cancel();
    _retry = null;
    if (got == null) {
      // No answer keeps the numbers on screen, and the card asks again
      // after 2 seconds, then 4, up to a minute apart.
      final wait = Duration(
        seconds: math.min(60, 2 << math.min(_unanswered, 5)),
      );
      _unanswered++;
      _retry = Timer(wait, () => unawaited(_load()));
      return;
    }
    _unanswered = 0;
    setState(() => _over = got);
  }

  @override
  Widget build(BuildContext context) {
    final config = card.config;
    final store = scope.manager.entities;
    final layout = energyLayoutOf(config);
    final period = energyPeriodOf(config) != null;
    // Until Home Assistant answers, a card with meters of its own shows
    // them with no numbers. One on Home Assistant's Energy settings does
    // not know its meters yet.
    final over =
        _over ??
        (period && energySourceOf(config) == 'card'
            ? EnergyPeriod(meters: energyMetersOf(config))
            : null);
    // As tall as what it shows: it measures itself once drawn and the
    // view lays out around it. One row, or rows set on the card, is the
    // room it is given.
    final sized = layout != 'compact' && card.autoHeight;
    final body = ListenableBuilder(
      listenable: _watchedEntities,
      builder: (context, _) => _EnergyBody(
        card: card,
        scope: scope,
        flows: energyFlows(config, (id) => store[id], over: over),
        meters: over?.meters,
        waiting: period && over == null,
        layout: layout,
        sized: sized,
      ),
    );
    final clipCard =
        layout == 'compact' ||
        config['tap_action'] is Map ||
        config['hold_action'] is Map;
    return CardShell(
      scope: scope,
      clip: clipCard,
      child: sized ? reportCardHeight(card, body) : body,
    );
  }
}

class _EnergyBody extends StatelessWidget {
  const _EnergyBody({
    required this.card,
    required this.scope,
    required this.flows,
    required this.layout,
    required this.sized,
    this.meters,
    this.waiting = false,
  });

  final DashboardCard card;
  final CardScope scope;
  final EnergyFlows flows;

  /// The meters of a card with a period, which are Home Assistant's own
  /// for a card on its Energy settings.
  final EnergyMeters? meters;

  /// Home Assistant has not said yet which meters the card has.
  final bool waiting;
  final String layout;
  final bool sized;

  Map<String, Object?> get config => card.config;
  DashboardTheme get t => scope.theme;
  DashboardMetrics get m => scope.metrics;
  EnergySizes get z => EnergySizes(m);
  EnergyFlows get f => flows;

  /// The card's own tap, which then stands for a tap anywhere on it.
  bool get _ownTap => config['tap_action'] is Map;

  /// The sensor more info opens for on a tap that is about the card as a
  /// whole: the home's, else the first source's.
  String? get _mainEntity {
    for (final part in const ['home', 'grid', 'solar', 'battery']) {
      if (_entityOf(part) case final id?) return id;
    }
    return null;
  }

  /// More info for [entity] on a tap, unless the card has a tap of its
  /// own.
  VoidCallback? _open(String? entity) => _ownTap || entity == null
      ? null
      : runCardAction(scope, const {'action': 'more-info'}, entity);

  String? _entityOf(String part) {
    final p = energyPart(config, part);
    for (final key in const ['entity', 'return_entity', 'charging_entity']) {
      if (p[key] case final String id when id.isNotEmpty) return id;
    }
    // A card on Home Assistant's Energy settings: the first meter there.
    final m = meters;
    if (m == null) return null;
    return switch (part) {
      'grid' => m.fromGrid.firstOrNull ?? m.toGrid.firstOrNull,
      'solar' => m.solar.firstOrNull,
      'battery' => m.fromBattery.firstOrNull ?? m.toBattery.firstOrNull,
      'home' => m.home,
      _ => null,
    };
  }

  String _partName(UiStrings l, String part) {
    final own = textOf(energyPart(config, part)['name'])?.trim() ?? '';
    if (own.isNotEmpty) return own;
    return switch (part) {
      'grid' => l.nativeDashboardsEnergyGrid,
      'solar' => l.nativeDashboardsEnergySolar,
      'battery' => l.nativeDashboardsEnergyBattery,
      'low_carbon' => l.nativeDashboardsEnergyLowCarbon,
      _ => l.nativeDashboardsEnergyHome,
    };
  }

  String _partIcon(String part) {
    final own = textOf(energyPart(config, part)['icon'])?.trim() ?? '';
    if (part == 'grid' && f.outage) return 'mdi:transmission-tower-off';
    if (own.isNotEmpty) return own;
    return switch (part) {
      'grid' => 'mdi:transmission-tower',
      'solar' => 'mdi:solar-power',
      // The bolt is for a battery that charges now.
      'battery' => energyBatteryIcon(
        f.level,
        charging: !f.energy && f.batteryCharging,
      ),
      'low_carbon' => 'mdi:leaf',
      _ => 'mdi:home',
    };
  }

  EntityState? _state(String? id) =>
      id == null ? null : scope.manager.entities[id];

  /// A device's own name, else its sensor's. Gas and water have a name
  /// of their own.
  String _deviceName(UiStrings l, EnergyDevice d) {
    final own = textOf(d.config['name'])?.trim() ?? '';
    if (own.isNotEmpty) return own;
    return switch (d.part) {
      'gas' => l.nativeDashboardsEnergyGas,
      'water' => l.nativeDashboardsEnergyWater,
      _ => scope.nameOf(_state(d.entity)) ?? d.entity ?? '',
    };
  }

  String _deviceIcon(EnergyDevice d) {
    final own = textOf(d.config['icon'])?.trim() ?? '';
    if (own.isNotEmpty) return own;
    return switch (d.part) {
      'gas' => 'mdi:fire',
      'water' => 'mdi:water',
      _ => _state(d.entity)?.icon ?? 'mdi:flash',
    };
  }

  /// A part's or a device's detail sensor as words, empty with none.
  String _detail(Map<String, Object?> of) => switch (of['detail']) {
    final String id when id.isNotEmpty => stateText(scope, _state(id)),
    _ => '',
  };

  String _number(double value, int decimals) => formatDecimal(value, decimals);

  /// A reading of what the card adds up: power, or energy in kWh.
  (String, String) _power(double watts, {bool? energy}) => energyPower(
    watts,
    kiloFrom: energyKiloFromOf(config),
    decimals: energyKiloDecimalsOf(config),
    energy: energy ?? f.energy,
    format: _number,
  );

  String _level(double level) => '${_number(level, 0)}%';

  /// A reading as one piece of text.
  String _words(double watts) {
    final (number, unit) = _power(watts);
    return '$number $unit';
  }

  /// What a device reads: watts or kW, kWh for an energy sensor, or its
  /// sensor's own number and unit when that is neither, as a gas meter's.
  (String, String) _devicePower(EnergyDevice d) {
    final unit = d.unit;
    if (unit == null) return _power(d.watts ?? 0, energy: d.energy);
    // Over a period, what the meter counted and not where it stands.
    if (energyPeriodOf(config) != null && d.watts != null) {
      return (_number(d.watts!, d.watts! < 10 ? 2 : 1), unit);
    }
    final s = _state(d.entity);
    if (s == null) return (_number(d.watts ?? 0, 1), unit);
    return (stateNumber(scope, s), unit);
  }

  Widget _deviceValue(EnergyDevice d, double size) {
    final (number, unit) = _devicePower(d);
    return _reading(number, unit, size);
  }

  /// A reading: its number in bold and its unit after it, with an arrow
  /// before it where power has a direction.
  Widget _value(
    double watts,
    double size, {
    IconData? arrow,
    Color? arrowColor,
    Color? color,
  }) {
    final (number, unit) = _power(watts);
    return _reading(
      number,
      unit,
      size,
      arrow: arrow,
      arrowColor: arrowColor,
      color: color,
    );
  }

  Widget _reading(
    String number,
    String unit,
    double size, {
    IconData? arrow,
    Color? arrowColor,
    Color? color,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (arrow != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 1),
            child: Icon(arrow, size: size * .95, color: arrowColor),
          ),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: number),
              TextSpan(
                text: ' $unit',
                style: const TextStyle(fontWeight: FontWeight.w400),
              ),
            ],
          ),
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontSize: size,
            height: 1.2,
            fontWeight: FontWeight.w600,
            color: color ?? t.text,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  /// What the grid reads: what goes out with an arrow to the left, what
  /// comes in with one to the right, or both.
  List<Widget> _gridValues(EnergyColors c, double size) {
    if (f.outage || f.silent.contains('grid')) return const [];
    final out = _value(
      f.toGrid,
      size,
      arrow: Icons.arrow_back,
      arrowColor: c.toGrid,
    );
    final into = _value(
      f.fromGrid,
      size,
      arrow: f.fromGrid >= energyNone ? Icons.arrow_forward : null,
      arrowColor: c.fromGrid,
    );
    // What a meter counted has both ways at once.
    final both = f.energy && f.toGrid >= energyNone && f.fromGrid >= energyNone;
    if (both || energyPart(config, 'grid')['both_directions'] == true) {
      return [
        out,
        _value(
          f.fromGrid,
          size,
          arrow: Icons.arrow_forward,
          arrowColor: c.fromGrid,
        ),
      ];
    }
    return [f.exporting ? out : into];
  }

  /// What the battery reads: an arrow down as it charges, up as it
  /// discharges. A card that adds up energy shows what went in and what
  /// came out.
  List<Widget> _batteryValues(EnergyColors c, double size) {
    if (f.silent.contains('battery')) return const [];
    if (f.energy && f.charging >= energyNone && f.discharging >= energyNone) {
      return [
        _value(
          f.charging,
          size,
          arrow: Icons.arrow_downward,
          arrowColor: c.charging,
        ),
        _value(
          f.discharging,
          size,
          arrow: Icons.arrow_upward,
          arrowColor: c.discharging,
        ),
      ];
    }
    return [?_batteryValue(c, size)];
  }

  Widget? _batteryValue(EnergyColors c, double size) {
    if (f.silent.contains('battery')) return null;
    if (f.batteryCharging) {
      return _value(
        f.charging,
        size,
        arrow: Icons.arrow_downward,
        arrowColor: c.charging,
      );
    }
    return _value(
      f.discharging,
      size,
      arrow: f.discharging >= energyNone ? Icons.arrow_upward : null,
      arrowColor: c.discharging,
    );
  }

  Color _gridColor(EnergyColors c) => f.outage
      ? c.alert
      : f.exporting
      ? c.toGrid
      : c.fromGrid;

  Color _batteryColor(EnergyColors c) =>
      f.batteryCharging ? c.charging : c.discharging;

  /// The stretches of the home's ring: how much of what reaches it comes
  /// from solar, the battery and the grid, the grid's low-carbon share in
  /// its own color.
  List<(Color, double)> _homeParts(EnergyColors c) {
    final share = f.lowCarbonShare ?? 0;
    return [
      for (final (color, watts) in [
        (c.solar, f.solarToHome),
        (c.discharging, f.batteryToHome),
        (c.lowCarbon, f.gridToHome * share),
        (c.fromGrid, f.gridToHome * (1 - share)),
      ])
        if (watts >= energyNone) (color, watts),
    ];
  }

  /// A circle: its ring, its icon and what it reads, with [top] over the
  /// icon. [parts] splits the ring by share, as the home's is.
  Widget _disc({
    required double size,
    required Color color,
    required Color idle,
    required String icon,
    List<(Color, double)>? parts,
    bool dashed = false,
    bool silent = false,
    bool plain = false,
    double? iconSize,
    String top = '',
    List<Widget> values = const [],
    VoidCallback? onTap,
    double? ring,
  }) {
    final ringColor = silent ? idle : color;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _DiscPainter(
          fill: (plain ? t.text : ringColor).withValues(
            alpha: plain ? .05 : .09,
          ),
          parts: parts ?? [(ringColor, 1)],
          idle: idle,
          dashed: dashed,
          width: ring ?? energyCircleWidthOf(config),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(size * .1),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (top.isNotEmpty)
                        Text(
                          top,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: z.small(size),
                            height: 1.15,
                            color: t.muted,
                          ),
                        ),
                      MdiIcon(
                        name: icon,
                        size: iconSize ?? z.icon(size),
                        color: silent
                            ? t.muted
                            : plain
                            ? t.text
                            : color,
                        fallback: Icons.circle_outlined,
                      ),
                      if (!silent) ...values,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The color of the home's icon: that of the source that gives it the
  /// most, so the icon goes with its ring as every other circle's does.
  /// The grid counts as one source, low-carbon or not. Null while nothing
  /// reaches the home. A color of the home's own takes its place, and
  /// its number takes that one too.
  Color? _homeColor(EnergyColors c) {
    if (c.home case final own?) return own;
    (Color, double)? most;
    for (final part in [
      (c.solar, f.solarToHome),
      (c.discharging, f.batteryToHome),
      (c.fromGrid, f.gridToHome),
    ]) {
      if (part.$2 >= energyNone && (most == null || part.$2 > most.$2)) {
        most = part;
      }
    }
    return most?.$1;
  }

  /// The home's disc alone, for the list's head and the compact row.
  Widget _homeDisc(EnergyColors c, double size, {double? ring}) => _disc(
    size: size,
    color: _homeColor(c) ?? t.text,
    idle: c.idle,
    icon: _partIcon('home'),
    parts: _homeParts(c),
    plain: _homeColor(c) == null,
    iconSize: size * .46,
    ring: ring,
    onTap: _open(_entityOf('home')),
  );

  Widget? _title() {
    final title = textOf(config['title'])?.trim() ?? '';
    if (title.isEmpty) return null;
    return SizedBox(
      height: z.title,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: scope.titleText,
        ),
      ),
    );
  }

  // ── Flow ───────────────────────────────────────────────────────────

  Widget _flow(BuildContext context, double room, double? height) {
    final l = l10n(context);
    final c = EnergyColors(t, config);
    final title = _title();
    final thick = energyLineWidthOf(config);
    final lay = energyLayout(
      f,
      room,
      compact: z.compact,
      label: z.label,
      height: height == null
          ? null
          : height - 2 * z.pad - (title == null ? 0 : z.title),
      lineWidth: thick,
    );
    final d = lay.circle, r = d / 2;
    final size = z.value(d);
    final idle = energyIdleLinesOf(config);
    final all = [...f.feeds, ...f.devices];
    final lines = [
      for (final line in lay.lines)
        (line, _LineTrack.of(line), c.of(line.color, all)),
    ];
    final moving =
        config['dots'] != false && !MediaQuery.disableAnimationsOf(context);

    Widget name(EnergyNode n, String text) {
      final wide = lay.column - 4;
      return Positioned(
        left: n.x - wide / 2,
        top: n.labelAbove ? n.y - r - lay.label : n.y + r + 2,
        width: wide,
        height: lay.label - 2,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: z.labelText, height: 1.3, color: t.muted),
        ),
      );
    }

    Widget at(EnergyNode n, Widget disc) =>
        Positioned(left: n.x - r, top: n.y - r, child: disc);

    final parts = <Widget>[];
    for (final n in lay.nodes) {
      switch (n.key) {
        case 'grid':
          parts
            ..add(
              at(
                n,
                _disc(
                  size: d,
                  color: _gridColor(c),
                  idle: c.idle,
                  icon: _partIcon('grid'),
                  dashed: f.outage,
                  silent: f.silent.contains('grid'),
                  top: _detail(energyPart(config, 'grid')),
                  values: _gridValues(c, size),
                  onTap: _open(_entityOf('grid')),
                ),
              ),
            )
            ..add(name(n, _partName(l, 'grid')));
        case 'solar':
          parts
            ..add(
              at(
                n,
                _disc(
                  size: d,
                  color: c.solar,
                  idle: c.idle,
                  icon: _partIcon('solar'),
                  silent: f.silent.contains('solar'),
                  top: _detail(energyPart(config, 'solar')),
                  values: [_value(f.solar, size)],
                  onTap: _open(_entityOf('solar')),
                ),
              ),
            )
            ..add(name(n, _partName(l, 'solar')));
        case 'battery':
          final detail = _detail(energyPart(config, 'battery'));
          parts
            ..add(
              at(
                n,
                _disc(
                  size: d,
                  color: _batteryColor(c),
                  idle: c.idle,
                  icon: _partIcon('battery'),
                  silent: f.silent.contains('battery'),
                  // Its charge, or its detail sensor when it has one.
                  top: detail.isNotEmpty
                      ? detail
                      : f.level == null
                      ? ''
                      : _level(f.level!),
                  values: _batteryValues(c, size),
                  onTap: _open(_entityOf('battery')),
                ),
              ),
            )
            ..add(name(n, _partName(l, 'battery')));
        case 'low_carbon':
          parts
            ..add(
              at(
                n,
                _disc(
                  size: d,
                  color: c.lowCarbon,
                  idle: c.idle,
                  icon: _partIcon('low_carbon'),
                  silent: f.silent.contains('low_carbon'),
                  values: [_value(f.lowCarbon, size)],
                  onTap: _open(_entityOf('low_carbon')),
                ),
              ),
            )
            ..add(name(n, _partName(l, 'low_carbon')));
        case 'home':
          parts
            ..add(
              at(
                n,
                _disc(
                  size: d,
                  color: _homeColor(c) ?? t.text,
                  idle: c.idle,
                  icon: _partIcon('home'),
                  parts: _homeParts(c),
                  plain: _homeColor(c) == null,
                  silent: f.silent.contains('home'),
                  top: _detail(energyPart(config, 'home')),
                  values: [_value(f.home, size, color: c.home)],
                  onTap: _open(_entityOf('home')),
                ),
              ),
            )
            ..add(name(n, _partName(l, 'home')));
        default:
          final device = all.where((e) => e.key == n.key).firstOrNull;
          if (device == null) continue;
          parts
            ..add(
              at(
                n,
                _disc(
                  size: d,
                  color: c.ofDevice(device),
                  idle: c.idle,
                  icon: _deviceIcon(device),
                  silent: device.watts == null,
                  top: _detail(device.config),
                  values: [_deviceValue(device, size)],
                  onTap: _open(device.entity),
                ),
              ),
            )
            ..add(name(n, _deviceName(l, device)));
      }
    }

    // The pace of a dot: by its line's watts against the card's fastest
    // power, or by its line's share of the energy on every line.
    final num maxPower = f.energy ? f.onLines : energyMaxPowerOf(config);
    final diagram = SizedBox(
      width: lay.width,
      height: lay.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _LinesPainter(
                  [
                    for (final (line, track, color) in lines)
                      (track.path, line.live || idle == 'show' ? color : null),
                  ],
                  idle: c.idle,
                  hideIdle: idle == 'hide',
                  width: thick,
                ),
              ),
            ),
          ),
          if (moving)
            Positioned.fill(
              child: _FlowDots(
                dots: [
                  for (final (line, track, color) in lines)
                    if (line.live)
                      (
                        line.key,
                        track,
                        color,
                        // A reading in a unit of its own moves its dot at
                        // a steady middle pace.
                        line.on == null ? line.watts : maxPower / 2,
                      ),
                ],
                maxPower: maxPower,
                // A dot stands out from its line, however thick.
                radius: math.max(3.5, thick * 1.4),
              ),
            ),
          if (parts.isNotEmpty)
            Positioned.fill(
              child: RepaintBoundary(
                child: Stack(clipBehavior: Clip.none, children: parts),
              ),
            ),
        ],
      ),
    );
    final rest = lay.rest.isEmpty ? null : _chips(l, c, lay.rest);
    return Padding(
      padding: EdgeInsets.all(z.pad),
      child: Column(
        mainAxisSize: height == null ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?title,
          // With rows set on the card the diagram fills them, and is
          // drawn smaller where they are too few.
          if (height == null)
            Center(child: diagram)
          else
            Expanded(
              child: Center(
                child: FittedBox(fit: BoxFit.scaleDown, child: diagram),
              ),
            ),
          ?rest,
        ],
      ),
    );
  }

  /// The devices the diagram has no column for, as chips under it.
  Widget _chips(
    UiStrings l,
    EnergyColors c,
    List<EnergyDevice> devices,
  ) => Padding(
    padding: const EdgeInsets.only(top: EnergySizes.chipsTop),
    child: Wrap(
      spacing: EnergySizes.chipGap,
      runSpacing: EnergySizes.chipGap,
      children: [
        for (final d in devices)
          Material(
            color: t.box,
            borderRadius: BorderRadius.circular(z.chip / 2),
            child: InkWell(
              borderRadius: BorderRadius.circular(z.chip / 2),
              onTap: _open(d.entity),
              child: Container(
                height: z.chip,
                padding: const EdgeInsetsDirectional.only(start: 8, end: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MdiIcon(
                      name: _deviceIcon(d),
                      size: 16,
                      color: d.watts == null ? t.muted : c.ofDevice(d),
                      fallback: Icons.circle_outlined,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        _deviceName(l, d),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: m.state, color: t.text),
                      ),
                    ),
                    if (d.watts != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        switch (_devicePower(d)) {
                          (final number, final unit) => '$number $unit',
                        },
                        style: TextStyle(
                          fontSize: m.state,
                          fontWeight: FontWeight.w600,
                          color: t.text,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );

  // ── List ───────────────────────────────────────────────────────────

  Widget _list(BuildContext context) {
    final l = l10n(context);
    final c = EnergyColors(t, config);
    final size = m.name * .93;
    final (number, unit) = _power(f.home);

    Widget row({
      required String icon,
      required Color color,
      required String name,
      String note = '',
      bool silent = false,
      Widget? value,
      String? entity,
    }) => SizedBox(
      height: z.row,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: _open(entity),
        child: Row(
          children: [
            MdiIcon(
              name: icon,
              size: 20,
              color: silent ? t.muted : color,
              fallback: Icons.circle_outlined,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: name),
                    if (note.isNotEmpty)
                      TextSpan(
                        text: '  $note',
                        style: TextStyle(fontSize: m.state, color: t.muted),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: m.name, color: t.text),
              ),
            ),
            if (!silent && value != null) ...[const SizedBox(width: 8), value],
          ],
        ),
      ),
    );

    final battery = _detail(energyPart(config, 'battery'));
    return Padding(
      padding: EdgeInsets.all(z.pad),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?_title(),
            SizedBox(
              height: z.head,
              child: Row(
                children: [
                  _homeDisc(c, z.head),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _partName(l, 'home'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: scope.secondaryText.copyWith(height: 1.2),
                        ),
                        if (!f.silent.contains('home'))
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: number),
                                TextSpan(
                                  text: ' $unit',
                                  style: TextStyle(
                                    fontSize: m.name * 1.05,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              fontSize: m.title * 1.1,
                              height: 1.15,
                              fontWeight: FontWeight.w500,
                              color: c.home ?? t.text,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (f.hasSolar)
              row(
                icon: _partIcon('solar'),
                color: c.solar,
                name: _partName(l, 'solar'),
                note: _detail(energyPart(config, 'solar')),
                silent: f.silent.contains('solar'),
                value: _value(f.solar, size),
                entity: _entityOf('solar'),
              ),
            if (f.hasGrid)
              row(
                icon: _partIcon('grid'),
                color: _gridColor(c),
                name: _partName(l, 'grid'),
                note: _detail(energyPart(config, 'grid')),
                silent: f.silent.contains('grid'),
                value: switch (_gridValues(c, size)) {
                  [] => null,
                  [final one] => one,
                  final both => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [both.first, const SizedBox(width: 8), both.last],
                  ),
                },
                entity: _entityOf('grid'),
              ),
            if (f.hasBattery)
              row(
                icon: _partIcon('battery'),
                color: _batteryColor(c),
                name: _partName(l, 'battery'),
                note: [
                  if (f.level != null) _level(f.level!),
                  if (battery.isNotEmpty) battery,
                ].join(' · '),
                silent: f.silent.contains('battery'),
                value: switch (_batteryValues(c, size)) {
                  [] => null,
                  [final one] => one,
                  final both => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [both.first, const SizedBox(width: 8), both.last],
                  ),
                },
                entity: _entityOf('battery'),
              ),
            if (f.hasLowCarbon)
              row(
                icon: _partIcon('low_carbon'),
                color: c.lowCarbon,
                name: _partName(l, 'low_carbon'),
                silent: f.silent.contains('low_carbon'),
                value: _value(f.lowCarbon, size),
                entity: _entityOf('low_carbon'),
              ),
            for (final d in f.feeds)
              row(
                icon: _deviceIcon(d),
                color: c.ofDevice(d),
                name: _deviceName(l, d),
                note: _detail(d.config),
                silent: d.watts == null,
                value: _deviceValue(d, size),
                entity: d.entity,
              ),
            if (f.devices.isNotEmpty)
              SizedBox(
                height: EnergySizes.divider,
                child: Center(
                  child: Container(
                    height: 1,
                    color: t.text.withValues(alpha: .1),
                  ),
                ),
              ),
            for (final d in f.devices)
              row(
                icon: _deviceIcon(d),
                color: c.ofDevice(d),
                name: _deviceName(l, d),
                note: _detail(d.config),
                silent: d.watts == null,
                value: _deviceValue(d, size),
                entity: d.entity,
              ),
          ],
        ),
      ),
    );
  }

  // ── Compact ────────────────────────────────────────────────────────

  Widget _compact(BuildContext context, double width) {
    final l = l10n(context);
    final c = EnergyColors(t, config);
    final (number, unit) = _power(f.home);
    final text = TextStyle(
      fontSize: m.state,
      fontWeight: FontWeight.w500,
      color: t.text,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    // A source beside the home: its icon and what it reads. Its width is
    // a guess from its text, good enough to tell what fits.
    (double, Widget) mini(
      String icon,
      Color color,
      String words, {
      IconData? arrow,
    }) => (
      16 + 3 + (arrow == null ? 0 : 11) + words.length * m.state * .6,
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MdiIcon(
            name: icon,
            size: 16,
            color: color,
            fallback: Icons.circle_outlined,
          ),
          if (arrow != null) Icon(arrow, size: 12, color: color),
          const SizedBox(width: 3),
          Text(words, maxLines: 1, softWrap: false, style: text),
        ],
      ),
    );

    final minis = [
      if (f.hasSolar && !f.silent.contains('solar'))
        mini(_partIcon('solar'), c.solar, _words(f.solar)),
      if (f.hasGrid && f.outage)
        mini(_partIcon('grid'), c.alert, '')
      else if (f.hasGrid && !f.silent.contains('grid'))
        mini(
          _partIcon('grid'),
          _gridColor(c),
          _words(f.exporting ? f.toGrid : f.fromGrid),
          arrow: f.exporting
              ? Icons.arrow_back
              : f.fromGrid >= energyNone
              ? Icons.arrow_forward
              : null,
        ),
      if (f.hasBattery && f.level != null)
        mini(_partIcon('battery'), _batteryColor(c), _level(f.level!)),
    ];
    // The disc keeps the card's inset, as a tile's, and the numbers at
    // the other end the room words keep.
    final disc = m.disc;
    final start = m.inset, end = m.pad;
    // Home's name and number keep this much, and the sources take what
    // is left, the first ones first.
    var room = width - start - end - disc - 10 - 64 * m.textScale;
    final fit = <Widget>[];
    for (final (wide, widget) in minis) {
      if (wide + 12 > room) break;
      room -= wide + 12;
      fit
        ..add(const SizedBox(width: 12))
        ..add(widget);
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(start: start, end: end),
      child: Row(
        children: [
          // A small disc's ring is no thicker than 3.
          IgnorePointer(
            child: _homeDisc(
              c,
              disc,
              ring: math.min(energyCircleWidthOf(config), 3),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _partName(l, 'home'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: scope.bodyText,
                ),
                if (!f.silent.contains('home'))
                  Text(
                    '$number $unit',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: scope.secondaryText,
                  ),
              ],
            ),
          ),
          ...fit,
        ],
      ),
    );
  }

  /// With no grid, solar or battery sensor yet the card says what it
  /// needs.
  Widget _setUp(BuildContext context) => Padding(
    padding: EdgeInsets.all(z.pad),
    child: Row(
      children: [
        MdiIcon(
          name: 'mdi:transmission-tower',
          size: 20,
          color: t.muted,
          fallback: Icons.circle_outlined,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            energySourceOf(config) == 'energy'
                ? l10n(context).nativeDashboardsEnergyNoSources
                : l10n(context).nativeDashboardsEnergySetup,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: scope.secondaryText,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final room = box.maxWidth - 2 * z.pad;
      final Widget body;
      if (waiting) {
        // As tall as the line it may yet have to show.
        body = SizedBox(height: layout == 'compact' ? null : z.row * 2);
      } else if (!(meters?.any ?? energyIsSetUp(config))) {
        body = _setUp(context);
      } else if (layout == 'compact') {
        body = _compact(context, box.maxWidth);
      } else if (layout == 'list' || room < energyFlowLeastRoom) {
        // Rows set on the card can be fewer than the list is tall.
        body = sized
            ? _list(context)
            : ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  minHeight: 0,
                  maxHeight: double.infinity,
                  child: _list(context),
                ),
              );
      } else {
        // Rows set on the card give it a height to fill. Where a holder
        // gives none, the diagram is as tall as what it shows.
        body = _flow(
          context,
          room,
          sized || !box.maxHeight.isFinite ? null : box.maxHeight,
        );
      }
      // A tap of the card's own is a tap anywhere on it. The compact row
      // opens more info for the home's sensor, else its first source's.
      final tap = _ownTap
          ? (config['tap_action'] as Map).cast<String, Object?>()
          : layout == 'compact'
          ? const <String, Object?>{'action': 'more-info'}
          : null;
      final hold = switch (config['hold_action']) {
        final Map m => m.cast<String, Object?>(),
        _ => null,
      };
      // The card's words take the dashboard's own text style, and its
      // circles and rows their ink, from the material here.
      if (tap == null && hold == null) {
        return Material(type: MaterialType.transparency, child: body);
      }
      return Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: tap == null || (!_ownTap && _mainEntity == null)
              ? null
              : runCardAction(scope, tap, _mainEntity),
          onLongPress: runCardAction(scope, hold, _mainEntity),
          child: body,
        ),
      );
    },
  );
}

/// A circle's fill and its ring: one color, one stretch for each share
/// of [parts], or dashes for a grid that is out.
class _DiscPainter extends CustomPainter {
  const _DiscPainter({
    required this.fill,
    required this.parts,
    required this.idle,
    required this.dashed,
    required this.width,
  });

  final Color fill;
  final List<(Color, double)> parts;
  final Color idle;
  final bool dashed;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(center, r, Paint()..color = fill);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final ring = Rect.fromCircle(center: center, radius: r - width / 2);
    final around = 2 * math.pi * (r - width / 2);
    if (parts.isEmpty) {
      canvas.drawCircle(center, r - width / 2, stroke..color = idle);
      return;
    }
    if (dashed) {
      // Dashes about 5 long, as many as go around evenly.
      final count = math.max(8, (around / 9).round());
      final sweep = 2 * math.pi / count;
      stroke.color = parts.first.$1;
      for (var i = 0; i < count; i++) {
        canvas.drawArc(ring, i * sweep, sweep * .55, false, stroke);
      }
      return;
    }
    if (parts.length == 1) {
      canvas.drawCircle(center, r - width / 2, stroke..color = parts.first.$1);
      return;
    }
    // One stretch after the other from the top, with nothing between.
    final total = parts.fold(0.0, (sum, p) => sum + p.$2);
    var from = -math.pi / 2;
    for (final (color, share) in parts) {
      final sweep = share / total * 2 * math.pi;
      canvas.drawArc(ring, from, sweep, false, stroke..color = color);
      from += sweep;
    }
  }

  @override
  bool shouldRepaint(_DiscPainter old) {
    if (fill != old.fill ||
        idle != old.idle ||
        dashed != old.dashed ||
        width != old.width ||
        parts.length != old.parts.length) {
      return true;
    }
    for (var i = 0; i < parts.length; i++) {
      if (parts[i] != old.parts[i]) return true;
    }
    return false;
  }
}

/// The diagram's lines: the ones with no power first, so a dimmed branch
/// never covers the stretch it shares with a live one.
class _LinesPainter extends CustomPainter {
  const _LinesPainter(
    this.lines, {
    required this.idle,
    required this.hideIdle,
    required this.width,
  });

  /// Each line's path and its color, or null for one with no power.
  final List<(Path, Color?)> lines;
  final Color idle;
  final bool hideIdle;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    if (!hideIdle) {
      paint.color = idle;
      for (final (path, color) in lines) {
        if (color == null) canvas.drawPath(path, paint);
      }
    }
    for (final (path, color) in lines) {
      if (color != null) canvas.drawPath(path, paint..color = color);
    }
  }

  @override
  bool shouldRepaint(_LinesPainter old) {
    if (idle != old.idle ||
        hideIdle != old.hideIdle ||
        width != old.width ||
        lines.length != old.lines.length) {
      return true;
    }
    for (var i = 0; i < lines.length; i++) {
      if (!identical(lines[i].$1, old.lines[i].$1) ||
          lines[i].$2 != old.lines[i].$2) {
        return true;
      }
    }
    return false;
  }
}

/// How many cards have their dots moving now. Tests read it.
@visibleForTesting
int energyDotsMoving = 0;

/// The one VSync clock every card's dots move by, so several cards on a
/// view share one frame callback and step by the exact display timestamp.
/// It runs only while a card listens.
class _DotsClock {
  static final instance = _DotsClock();

  final _listeners = <ValueChanged<double>>[];
  int? _frameId;
  Duration? _last;

  void addListener(ValueChanged<double> listener) {
    _listeners.add(listener);
    _schedule();
  }

  void removeListener(ValueChanged<double> listener) {
    _listeners.remove(listener);
    if (_listeners.isEmpty) {
      final id = _frameId;
      if (id != null) {
        SchedulerBinding.instance.cancelFrameCallbackWithId(id);
        _frameId = null;
      }
      _last = null;
    }
  }

  void _schedule() {
    if (_frameId != null || _listeners.isEmpty) return;
    _frameId = SchedulerBinding.instance.scheduleFrameCallback(_onFrame);
  }

  static const _minFrameGap = Duration(microseconds: 10500);

  void _onFrame(Duration timeStamp) {
    _frameId = null;
    if (_listeners.isEmpty) {
      _last = null;
      return;
    }
    final previous = _last;
    if (previous == null) {
      _last = timeStamp;
    } else {
      final elapsed = timeStamp - previous;
      if (elapsed >= _minFrameGap) {
        _last = timeStamp;
        final dt = (elapsed.inMicroseconds / 1e6).clamp(0.0, 0.1);
        for (final listener in List.of(_listeners)) {
          listener(dt);
        }
      }
    }
    _schedule();
  }
}

/// The dots moving along the lines that carry power, each at the pace of
/// its line's watts. Only this layer is drawn again as they move. They
/// step on the display's VSync timestamps and stop while the card is off
/// screen or with no line carrying power.
class _FlowDots extends StatefulWidget {
  const _FlowDots({
    required this.dots,
    required this.maxPower,
    required this.radius,
  });

  /// A line's key, its pre-measured track, its color and the watts on it.
  final List<(String, _LineTrack, Color, double)> dots;
  final num maxPower;
  final double radius;

  @override
  State<_FlowDots> createState() => _FlowDotsState();
}

class _FlowDotsState extends State<_FlowDots> with ViewportSightMixin {
  bool _listening = false;
  final _beat = ValueNotifier<int>(0);

  /// How far along its line each dot is, 0 to 1, by the line's key, so a
  /// dot keeps its place as readings change.
  final _along = <String, double>{};
  var _runs = <(String, _LineTrack, Color, double)>[];

  @override
  void onSightChanged() => _sync();

  @override
  void didUpdateWidget(_FlowDots old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _stop();
    _beat.dispose();
    super.dispose();
  }

  void _stop() {
    if (!_listening) return;
    _DotsClock.instance.removeListener(_tick);
    _listening = false;
    energyDotsMoving--;
  }

  void _sync() {
    _runs = [
      for (final (key, track, color, watts) in widget.dots)
        if (track.length > 0)
          (
            key,
            track,
            color,
            energyDotSeconds(watts, track.length, widget.maxPower),
          ),
    ];
    _along.removeWhere((key, _) => !_runs.any((r) => r.$1 == key));
    for (final (i, run) in _runs.indexed) {
      // Each starts somewhere else along its line, so they do not all
      // leave together.
      _along.putIfAbsent(run.$1, () => (i * .37) % 1);
    }
    if (_runs.isEmpty || !cardInSight) {
      _stop();
    } else if (!_listening) {
      _listening = true;
      energyDotsMoving++;
      _DotsClock.instance.addListener(_tick);
    }
  }

  void _tick(double seconds) {
    for (final (key, _, _, pace) in _runs) {
      _along[key] = ((_along[key] ?? 0) + seconds / pace) % 1;
    }
    _beat.value++;
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _DotsPainter(_runs, _along, _beat, widget.radius),
    ),
  );
}

class _DotsPainter extends CustomPainter {
  _DotsPainter(this.runs, this.along, Listenable beat, this.radius)
    : super(repaint: beat);

  final List<(String, _LineTrack, Color, double)> runs;
  final Map<String, double> along;
  final double radius;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = _paint;
    for (final (key, track, color, _) in runs) {
      canvas.drawCircle(
        track.at(along[key] ?? 0),
        radius,
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) {
    if (radius != old.radius || runs.length != old.runs.length) return true;
    for (var i = 0; i < runs.length; i++) {
      final a = runs[i], b = old.runs[i];
      if (a.$1 != b.$1 ||
          !identical(a.$2, b.$2) ||
          a.$3 != b.$3 ||
          a.$4 != b.$4) {
        return true;
      }
    }
    return false;
  }
}
