/// Native Dashboards: the documents Kiosk Satellite stores and draws itself,
/// with no WebView. A dashboard is one JSON document whose card and view
/// fields follow Home Assistant's Lovelace config wherever Home Assistant
/// has the concept, so a dashboard reads like the one it was imported from.
///
/// The raw map stays the source of truth: [NativeDashboard.toJson] hands
/// back exactly what was stored, fields this version does not know
/// included, so an older app never drops what a newer one wrote.
library;

import 'dashboard_conditions.dart';
import 'dashboard_energy.dart';
import 'dashboard_kiosks.dart';
import 'dashboard_popup.dart' show popupPositions;
import 'plugin_cards.dart';

/// The schema this app writes and reads. A newer schema is refused rather
/// than half drawn.
const nativeDashboardSchema = 1;

/// A dashboard's or view's path: what its `ks://dashboard` link carries.
/// The card types native dashboards draw. Others show their type name, and
/// importing from Home Assistant lists them.
const nativeCardTypes = {
  'heading',
  'button',
  'sensor',
  'entities',
  'tile',
  'light',
  'thermostat',
  'mini-graph',
  'clock-weather',
  'picture-entity',
  'cover',
  'vacuum',
  'fan',
  'navigation',
  'glance',
  'picture',
  'badges',
  'clock',
  'mini-media-player',
  'timers',
  'time-alarm',
  'calendar',
  'todo',
  'profile-switcher',
  'energy-flow',
  'markdown',
  'template',
  'gauge',
  'separator',
  'pill',
  'popup',
  'swipe',
  'tabs',
  'map',
  'statistic',
  'grid',
};

/// What a Statistic card can show of its entity over its period, as Home
/// Assistant's statistic card names them.
const statisticTypes = ['mean', 'min', 'max', 'change'];

/// The periods a Statistic card offers, as Home Assistant's own editor
/// does: each a calendar period with its offset, 0 for the one now and -1
/// for the one before.
const statisticPeriods = <String, ({String period, int offset})>{
  'today': (period: 'day', offset: 0),
  'yesterday': (period: 'day', offset: -1),
  'this_week': (period: 'week', offset: 0),
  'last_week': (period: 'week', offset: -1),
  'this_month': (period: 'month', offset: 0),
  'last_month': (period: 'month', offset: -1),
  'this_year': (period: 'year', offset: 0),
  'last_year': (period: 'year', offset: -1),
};

/// A Statistic card's `period` for one of [statisticPeriods], as Home
/// Assistant writes it: `calendar` with its `period` and, for the one
/// before, an `offset` of -1.
Map<String, Object?> statisticPeriodOf(String name) {
  final p = statisticPeriods[name] ?? statisticPeriods['today']!;
  return {
    'calendar': {'period': p.period, if (p.offset != 0) 'offset': p.offset},
  };
}

/// Which of [statisticPeriods] a Statistic card's `period` ([raw]) is:
/// `today` with none, and null for one the list does not have, such as a
/// rolling window written by hand.
String? statisticPeriodName(Object? raw) {
  if (raw == null) return 'today';
  if (raw is! Map || raw.length != 1 || raw['calendar'] is! Map) return null;
  final calendar = raw['calendar'] as Map;
  final offset = calendar['offset'] ?? 0;
  for (final e in statisticPeriods.entries) {
    if (e.value.period == calendar['period'] && e.value.offset == offset) {
      return e.key;
    }
  }
  return null;
}

/// What a Statistic card shows: its `stat_type`, else the change of an
/// entity that counts up, such as an energy meter ([stateClass] `total` or
/// `total_increasing`), and the average of any other.
String statisticTypeOf(Object? raw, {Object? stateClass}) =>
    statisticTypes.contains(raw)
    ? raw as String
    : stateClass == 'total' || stateClass == 'total_increasing'
    ? 'change'
    : 'mean';

final dashboardPathPattern = RegExp(r'^[a-z0-9][a-z0-9-]{0,63}$');

/// The most features a Tile card draws, each in a row under its name.
const maxTileFeatures = 3;

/// How long a dashboard waits before it goes back to the view its
/// What a cover's own Open or Close button asks before it runs, from the
/// `confirmation` ([raw]) of the Cover card or the Tile feature that draws
/// the buttons: `open` and `close` say which button asks, and `text` is
/// the question of both. The answer is what an action carries as its own
/// `confirmation`, or null when the button for [service] (`open_cover` or
/// `close_cover`) asks nothing. Stop never asks, so a cover on its way
/// stops at once, and neither does a slider.
Object? coverConfirmation(Object? raw, String service) {
  if (raw is! Map) return null;
  final asks = switch (service) {
    'open_cover' => raw['open'] == true,
    'close_cover' => raw['close'] == true,
    _ => false,
  };
  if (!asks) return null;
  final text = switch (raw['text']) {
    final String t => t.trim(),
    final num n => '$n',
    _ => '',
  };
  return text.isEmpty ? true : {'text': text};
}

/// `idle_return` names: the seconds a new one starts with, the least and
/// the most.
const idleReturnSeconds = 120;
const idleReturnLeast = 10;
const idleReturnMost = 86400;

class NativeDashboard {
  NativeDashboard._(this.raw, this.views, this.docks);

  /// Parses a stored or submitted dashboard. Throws [FormatException] with
  /// a short reason when the document cannot be drawn. Its cards show the
  /// entities picked for [kiosk], this kiosk unless another is named.
  factory NativeDashboard.fromJson(Map<String, Object?> json, {String? kiosk}) {
    final schema = json['schema'];
    if (schema is! int || schema < 1) {
      throw const FormatException('schema missing');
    }
    if (schema > nativeDashboardSchema) {
      throw const FormatException('schema newer than this app');
    }
    final id = json['id'];
    if (id is! String || id.isEmpty || id.length > 64) {
      throw const FormatException('id missing');
    }
    final path = json['path'];
    if (path is! String || !dashboardPathPattern.hasMatch(path)) {
      throw const FormatException(
        'path must be lowercase letters, digits and hyphens',
      );
    }
    final rawViews = json['views'];
    if (rawViews is! List || rawViews.isEmpty) {
      throw const FormatException('views missing');
    }
    final views = <DashboardView>[];
    for (final (i, v) in rawViews.indexed) {
      if (v is! Map) throw FormatException('view $i is not an object');
      views.add(
        DashboardView.fromJson(v.cast<String, Object?>(), i, kiosk: kiosk),
      );
    }
    final paths = views.map((v) => v.path).toSet();
    if (paths.length != views.length) {
      throw const FormatException('view paths repeat');
    }
    final docks = <DashboardDock>[];
    if (json['docks'] case final List list) {
      for (final (i, d) in list.indexed) {
        if (d is Map) {
          docks.add(
            DashboardDock.fromJson(d.cast<String, Object?>(), i, kiosk: kiosk),
          );
        }
      }
    }
    return NativeDashboard._(
      Map.unmodifiable(json),
      List.unmodifiable(views),
      List.unmodifiable(docks),
    );
  }

  final Map<String, Object?> raw;
  final List<DashboardView> views;

  /// The bands of cards along the screen's edges that stay in place on
  /// every view, in the order they are laid out.
  final List<DashboardDock> docks;

  /// Every entity the docks' cards and conditions read.
  Set<String> get dockEntityIds => {
    for (final dock in docks) ...[
      for (final card in dock.cards) ...card.entityIds,
      ...conditionEntities(dock.raw['visibility']),
      for (final card in dock.cards)
        ...conditionEntities(card.config['visibility']),
      for (final card in dock.cards)
        for (final list in card.innerVisibilityLists)
          ...conditionEntities(list),
    ],
  };

  /// Every entity the views' own conditions read, whichever view is on
  /// screen: they decide the view the dashboard opens on and the views a
  /// Navigation card offers.
  Set<String> get viewVisibilityEntityIds => {
    for (final view in views) ...conditionEntities(view.raw['visibility']),
  };

  /// The `visibility` lists of the docks and their cards.
  Iterable<Object?> get dockVisibilityLists sync* {
    for (final dock in docks) {
      yield dock.raw['visibility'];
      for (final card in dock.cards) {
        yield card.config['visibility'];
        yield* card.innerVisibilityLists;
      }
    }
  }

  String get id => raw['id'] as String;
  String get path => raw['path'] as String;
  String get title => _string(raw['title']) ?? path;
  String? get icon => _string(raw['icon']);

  /// `default` or `glass`, the theme its cards are drawn in.
  String get theme => switch (raw['theme']) {
    final Map t when t['id'] is String => t['id'] as String,
    final String t => t,
    _ => 'default',
  };

  /// The view with [path], or the first view.
  DashboardView view(String? path) =>
      views.firstWhere((v) => v.path == path, orElse: () => views.first);

  /// The view the dashboard goes back to when no one uses it (`null` for the
  /// view this kiosk opened the dashboard on) and after how many seconds, from
  /// its `idle_return` (`view` and `seconds`). Null when `idle_return` is off
  /// or explicitly names a view that is not one of its views, in which case
  /// the dashboard stays on the view it is on.
  ({String? view, int seconds})? get idleReturn {
    final raw = this.raw['idle_return'];
    if (raw is! Map) return null;
    final hasView = raw.containsKey('view') && raw['view'] != null;
    final view = _string(raw['view']);
    if (hasView && (view == null || !views.any((v) => v.path == view))) {
      return null;
    }
    final seconds = raw['seconds'];
    return (
      view: view,
      seconds: seconds is num && seconds.isFinite
          ? seconds.round().clamp(idleReturnLeast, idleReturnMost)
          : idleReturnSeconds,
    );
  }

  /// Whether the dashboard draws its close button when it is opened over
  /// the kiosk, from its `close_button`. Only `false` turns it off, for a
  /// dashboard with a button of its own to leave by, and back still closes
  /// it.
  bool get closeButton => raw['close_button'] != false;

  /// Whether a card with no name of its own shows its entity's own name
  /// in place of Home Assistant's full one, from the dashboard's
  /// `short_names`: "Power" for the entity Home Assistant calls "Freezer
  /// Power". Only `true` does that, so a dashboard keeps the full names
  /// until it asks for the short ones.
  bool get shortNames => raw['short_names'] == true;

  /// The skin the dashboard wears in place of the one under Settings >
  /// Native Dashboards, from its `skin`: `default`, `glass`, `notebook`,
  /// `wood` or a plugin's skin as the Skin setting stores it. Null takes
  /// the one of Settings.
  String? get skin => switch (raw['skin']) {
    final String s when s.trim().isNotEmpty => s.trim(),
    _ => null,
  };

  /// Where the dashboard's popups open, from its `popup_position`: one of
  /// [popupPositions]. With no value, or one the app does not know, a
  /// popup is a sheet against the bottom edge. A popup with a `position`
  /// of its own opens there ([DashboardCard.popupPosition]).
  String get popupPosition => switch (raw['popup_position']) {
    final String p when popupPositions.contains(p) => p,
    _ => 'bottom',
  };

  /// The room the dashboard's views keep between their cards ([between]
  /// `cards`) or between their sections (`sections`) in logical pixels,
  /// from its `spacing`. A view's own goes over it
  /// ([DashboardView.spacing]). Null keeps the usual room.
  double? spacing(String between) => ownSpacing(raw['spacing'], between);

  /// The background of this dashboard alone, from its `background`, in
  /// place of the one under Settings > Native Dashboards. A view's own
  /// goes over it ([DashboardView.background]). Null takes the one of
  /// Settings.
  ({String kind, String value})? get background =>
      ownBackground(raw['background']);

  Map<String, Object?> toJson() => raw;
}

/// What a dashboard's or a view's `background` ([raw]) draws behind the
/// cards: `skin` for the skin's own background, `color` with its `color`,
/// `gradient` with a preset's name or CSS in its `gradient`, or `image`
/// with the address in its `image`, a full URL or a path on Home Assistant
/// such as `/local/wall.jpg`. Null when there is none, or when it names a
/// kind and gives nothing for it, and the background is then the one it
/// would have without it.
({String kind, String value})? ownBackground(Object? raw) {
  if (raw is! Map) return null;
  String? text(String key) => switch (raw[key]) {
    final String t when t.trim().isNotEmpty => t.trim(),
    _ => null,
  };
  return switch (raw['type']) {
    'skin' => (kind: 'skin', value: ''),
    'color' => switch (text('color')) {
      final String c => (kind: 'color', value: c),
      _ => null,
    },
    'gradient' => switch (text('gradient')) {
      final String g => (kind: 'gradient', value: g),
      _ => null,
    },
    'image' => switch (text('image')) {
      final String i => (kind: 'image', value: i),
      _ => null,
    },
    _ => null,
  };
}

/// The kinds of background a dashboard or a view can have of its own.
const ownBackgroundKinds = ['skin', 'color', 'gradient', 'image'];

/// The least and the most a view's own `ui_scale` and `text_scale` and a
/// card's own `text_scale` can be, in percent: the range of the two
/// settings under Settings > Native Dashboards.
const ownScaleLeast = 50;
const ownScaleMost = 200;

/// A view's own `ui_scale` or `text_scale`, or a card's own `text_scale`
/// ([raw]), as a whole percent from [ownScaleLeast] to [ownScaleMost], or
/// null when it has none.
int? ownScalePercent(Object? raw) => raw is num && raw.isFinite
    ? raw.round().clamp(ownScaleLeast, ownScaleMost)
    : null;

/// The most a card's own `icon_scale` can be, in percent. It goes further
/// than a Text scale, since an icon alone on a card of several rows has
/// room for four times its size.
const ownIconScaleMost = 400;

/// A card's own `icon_scale` ([raw]) as a whole percent from
/// [ownScaleLeast] to [ownIconScaleMost], or null when it has none.
int? ownIconScalePercent(Object? raw) => raw is num && raw.isFinite
    ? raw.round().clamp(ownScaleLeast, ownIconScaleMost)
    : null;

/// A Mini graph's `lower_bound` or `upper_bound` ([raw]), as
/// mini-graph-card reads it: a number fixes that end of the value scale
/// and `~` before one makes it soft, so a reading past it widens the
/// scale. Null when it has none or it reads as neither.
({double value, bool soft})? graphBound(Object? raw) {
  if (raw is num) {
    return raw.isFinite ? (value: raw.toDouble(), soft: false) : null;
  }
  if (raw is! String) return null;
  final text = raw.trim();
  final soft = text.startsWith('~');
  final value = double.tryParse((soft ? text.substring(1) : text).trim());
  return value != null && value.isFinite ? (value: value, soft: soft) : null;
}

/// A Mini graph bound as its config keeps it: a whole number or a
/// number, or for a soft one `~` and the number.
Object graphBoundValue(double value, {required bool soft}) {
  final num n = value == value.roundToDouble() ? value.round() : value;
  return soft ? '~$n' : n;
}

/// The seconds a light takes to reach what a native dashboard sets, on a
/// card with no `transition` of its own (#2123), and the most a card may
/// ask for, which is Home Assistant's own limit.
const lightTransitionDefault = 2;
const lightTransitionMost = 6553;

/// The most seconds the Transition row of a card's settings takes, as
/// Home Assistant's own field does.
const lightTransitionRowMost = 300;

/// The services of a light that take a `transition`.
const lightTransitionServices = {'turn_on', 'turn_off', 'toggle'};

/// The seconds a card's lights take to change, from its `transition`
/// ([value]), or null for a card that has none of its own.
num? lightTransitionOf(Object? value) =>
    value is num && value.isFinite && value >= 0
    ? (value > lightTransitionMost ? lightTransitionMost : value)
    : null;

/// [data] of a call to a light with the seconds the light takes to change:
/// [transition], the card's own, else [lightTransitionDefault]. Data that
/// names its own keeps it. A transition of 0 adds none, so the light
/// changes as it does by itself.
Map<String, Object?> withLightTransition(
  Map<String, Object?> data,
  num? transition,
) {
  if (data.containsKey('transition')) return data;
  final seconds = transition ?? lightTransitionDefault;
  return seconds > 0 ? {...data, 'transition': seconds} : data;
}

/// The least and the most seconds a Markdown or Template card's own
/// `refresh_interval` can be. Home Assistant renders a template that
/// reads the time once a minute by itself.
const templateRefreshLeast = 1;
const templateRefreshMost = 60;

/// The seconds between renders of the templates of a Markdown or Template
/// card ([config]) that read the time, from its `refresh_interval`, or 0
/// when it leaves them to Home Assistant.
int templateRefreshSeconds(Map config) {
  final raw = config['refresh_interval'];
  return raw is num && raw.isFinite && raw >= templateRefreshLeast
      ? raw.round().clamp(templateRefreshLeast, templateRefreshMost)
      : 0;
}

class DashboardView {
  DashboardView._(this.raw, this.path, this.sections, this.header, this.footer);

  factory DashboardView.fromJson(
    Map<String, Object?> json,
    int index, {
    String? kiosk,
  }) {
    final path = _string(json['path']) ?? '$index';
    if (!dashboardPathPattern.hasMatch(path)) {
      throw FormatException(
        'view path "$path" must be lowercase letters, digits and hyphens',
      );
    }
    final sections = <DashboardSection>[];
    final rawSections = json['sections'];
    if (rawSections is List) {
      for (final (i, s) in rawSections.indexed) {
        if (s is! Map) {
          throw FormatException('section $i of view $path is not an object');
        }
        sections.add(
          DashboardSection.fromJson(
            s.cast<String, Object?>(),
            '$path/$i',
            kiosk: kiosk,
          ),
        );
      }
    }
    DashboardSection? band(String key) => json[key] is Map
        ? DashboardSection.fromJson(
            (json[key] as Map).cast<String, Object?>(),
            '$path/$key',
            kiosk: kiosk,
          )
        : null;
    return DashboardView._(
      json,
      path,
      List.unmodifiable(sections),
      band('header'),
      band('footer'),
    );
  }

  final Map<String, Object?> raw;
  final String path;
  final List<DashboardSection> sections;

  /// The cards across the whole width above the columns and below them,
  /// the view's `header` and `footer`, each holding `cards` as a section
  /// does. Null when the view has none.
  final DashboardSection? header;
  final DashboardSection? footer;

  String get title => _string(raw['title']) ?? path;
  String? get icon => _string(raw['icon']);

  /// The background of this view alone, from its `background`, in place
  /// of its dashboard's. Null takes the dashboard's.
  ({String kind, String value})? get background =>
      ownBackground(raw['background']);

  /// The UI scale and the Text scale of this view alone as fractions, from
  /// its `ui_scale` and `text_scale` in percent, in place of the ones
  /// under Settings > Native Dashboards while the view is on screen. Null
  /// takes the one of Settings.
  double? get uiScale => switch (ownScalePercent(raw['ui_scale'])) {
    final int percent => percent / 100,
    null => null,
  };
  double? get textScale => switch (ownScalePercent(raw['text_scale'])) {
    final int percent => percent / 100,
    null => null,
  };

  /// The room the view keeps from the screen's edge on [side] (`top`,
  /// `left`, `bottom` or `right`) in logical pixels, from its `margins`.
  /// Null keeps the dashboard's usual room.
  double? margin(String side) => switch (raw['margins']) {
    final Map m => switch (m[side]) {
      // No more than leaves room for the cards on the smallest screen.
      final num v when v.isFinite && v >= 0 => v.toDouble().clamp(
        0,
        viewMarginMost.toDouble(),
      ),
      _ => null,
    },
    _ => null,
  };

  /// The room the view keeps between its cards ([between] `cards`) or
  /// between its sections (`sections`) in logical pixels, from its
  /// `spacing`. Null takes its dashboard's ([NativeDashboard.spacing]). A
  /// section's own room between cards goes over the view's
  /// ([DashboardSection.cardSpacing]).
  double? spacing(String between) => ownSpacing(raw['spacing'], between);

  /// Sections side by side at most. Home Assistant's default is 4.
  int get maxColumns => switch (raw['max_columns']) {
    final int n when n >= 1 && n <= 4 => n,
    _ => 4,
  };

  /// Each column's share of the view's width, [maxColumns] of them adding
  /// up to 1: the view's `column_widths` (any positive numbers, as weights),
  /// equal shares when it has none. A list of another length is padded with
  /// its average or cut.
  List<double> get columnWidths {
    final n = maxColumns;
    final raw = this.raw['column_widths'];
    final given = [
      if (raw is List)
        for (final w in raw)
          if (w is num && w > 0) w.toDouble(),
    ];
    if (given.isEmpty) return List.filled(n, 1 / n);
    final mean = given.reduce((a, b) => a + b) / given.length;
    final weights = [
      for (var i = 0; i < n; i++) i < given.length ? given[i] : mean,
    ];
    final sum = weights.reduce((a, b) => a + b);
    return [for (final w in weights) w / sum];
  }

  /// Every entity the view's cards read, and those their visibility
  /// conditions read, for the state subscription.
  Set<String> get entityIds => {
    for (final section in [?header, ...sections, ?footer])
      for (final card in section.cards) ...card.entityIds,
    for (final list in visibilityLists) ...conditionEntities(list),
  };

  /// The `visibility` lists of the view's sections and cards.
  Iterable<Object?> get visibilityLists sync* {
    for (final section in [?header, ...sections, ?footer]) {
      yield section.raw['visibility'];
      for (final card in section.cards) {
        yield card.config['visibility'];
        yield* card.innerVisibilityLists;
      }
    }
  }
}

/// The edges a dock can stand on.
const dockEdges = ['left', 'right', 'top', 'bottom'];

/// A band of cards along one edge of the screen that stays in place on
/// every view of its dashboard: its `edge`, its `size` across the edge in
/// logical pixels, its `cards`, side by side along the edge, and its
/// `alignment`, where they stand when they leave room.
class DashboardDock {
  DashboardDock._(this.raw, this.id, this.cards);

  factory DashboardDock.fromJson(
    Map<String, Object?> json,
    int index, {
    String? kiosk,
  }) {
    final id = _string(json['id']) ?? 'dock$index';
    final cards = <DashboardCard>[
      if (json['cards'] case final List list)
        for (final (i, c) in list.indexed)
          if (c is Map)
            DashboardCard.fromJson(
              c.cast<String, Object?>(),
              '$id/$i',
              kiosk: kiosk,
            ),
    ];
    return DashboardDock._(json, id, List.unmodifiable(cards));
  }

  final Map<String, Object?> raw;
  final String id;
  final List<DashboardCard> cards;

  /// `left`, `right`, `top` or `bottom`. Left unless it says otherwise.
  String get edge => switch (raw['edge']) {
    final String e when dockEdges.contains(e) => e,
    _ => 'left',
  };

  bool get vertical => edge == 'left' || edge == 'right';

  /// A flat bar: its cards fill it edge to edge, with no room around them
  /// and no rounded corners.
  bool get flat => raw['style'] == 'flat';

  /// Its own size across its edge, or null for the usual one.
  double? get size => switch (raw['size']) {
    // Thick enough to hold a card and its gaps, thin enough for a screen.
    final num v when v.isFinite && v > 0 => v.toDouble().clamp(
      dockSizeLeast.toDouble(),
      dockSizeMost.toDouble(),
    ),
    _ => null,
  };

  /// Where its cards stand along it when they leave room: `start` (the
  /// left of a bar, the top of a rail), `center` or `end`. At the start
  /// unless it says otherwise.
  String get alignment => switch (raw['alignment']) {
    'center' => 'center',
    'end' => 'end',
    _ => 'start',
  };

  /// The room the dock keeps between its cards and its own edge on [side]
  /// (`top`, `left`, `bottom` or `right` of the screen) in logical pixels,
  /// from its `margins`. Null keeps the usual room. A flat dock keeps
  /// none.
  double? margin(String side) => switch (raw['margins']) {
    final Map m => switch (m[side]) {
      final num v when v.isFinite && v >= 0 => v.toDouble().clamp(
        0,
        dockMarginMost.toDouble(),
      ),
      _ => null,
    },
    _ => null,
  };

  /// The room the dock keeps between its cards in logical pixels, from the
  /// `cards` of its `spacing`. Null keeps the usual room. A flat dock
  /// keeps none.
  double? get cardSpacing => ownSpacing(raw['spacing'], 'cards');
}

class DashboardSection {
  DashboardSection._(this.raw, this.id, this.cards);

  factory DashboardSection.fromJson(
    Map<String, Object?> json,
    String fallbackId, {
    String? kiosk,
  }) {
    final cards = <DashboardCard>[];
    final rawCards = json['cards'];
    if (rawCards is List) {
      for (final (i, c) in rawCards.indexed) {
        if (c is Map) {
          cards.add(
            DashboardCard.fromJson(
              c.cast<String, Object?>(),
              '$fallbackId/$i',
              kiosk: kiosk,
            ),
          );
        }
      }
    }
    return DashboardSection._(
      json,
      _string(json['id']) ?? fallbackId,
      List.unmodifiable(cards),
    );
  }

  final Map<String, Object?> raw;
  final String id;
  final List<DashboardCard> cards;

  /// Columns of the view this section takes, 1 to 4 as in Home
  /// Assistant. The layout caps it at the columns that fit.
  /// The column the section stands in, from 0, or null to flow into the
  /// shortest one.
  int? get column => switch (raw['column']) {
    final int n when n >= 0 => n,
    _ => null,
  };

  int get columnSpan => switch (raw['column_span']) {
    final int n when n >= 1 && n <= 4 => n,
    _ => 1,
  };

  /// The room the section keeps between its cards in logical pixels, from
  /// the `cards` of its `spacing`. Null takes its view's
  /// ([DashboardView.spacing]). The room between sections is the view's
  /// alone.
  double? get cardSpacing => ownSpacing(raw['spacing'], 'cards');
}

class DashboardCard {
  DashboardCard._(
    this.config,
    this.id, {
    this.ruled,
    this.baseBackground,
    this.dotsOf,
    this.dotsInHeading = false,
  });

  factory DashboardCard.fromJson(
    Map<String, Object?> json,
    String fallbackId, {
    String? kiosk,
  }) => DashboardCard._(
    Map.unmodifiable(cardForKiosk(json, kiosk)),
    _string(json['id']) ?? fallbackId,
  );

  /// The card's settings as this kiosk draws them: an entity picked per
  /// kiosk is this kiosk's ([cardForKiosk]). The stored ones, with every
  /// kiosk's picks, are in the document alone.
  final Map<String, Object?> config;
  final String id;

  /// The colors and the icon the card's color rules give it now, once they
  /// were checked: [withRuled] made this card. Null on a card as it is
  /// stored.
  final RuledColors? ruled;

  /// The card's own `background_color` before [withRuled] applied a ruled
  /// one, so a flashing background knows what surface lies beneath it.
  final Object? baseBackground;

  /// On a heading, the Swipe card whose page dots stand at its right end.
  /// Set by [linkPageDots], null on a card as it is stored.
  final DashboardCard? dotsOf;

  /// On a Swipe card, whether its page dots stand in the heading above it
  /// and not under its cards. Set by [linkPageDots].
  final bool dotsInHeading;

  /// Whether a Swipe card asks for its page dots in the heading above it,
  /// from its `dots_position`.
  bool get wantsDotsInHeading =>
      type == 'swipe' &&
      config['show_dots'] != false &&
      config['dots_position'] == 'heading';

  /// The card's `color_rules`: the colors and the icon it wears while
  /// their conditions are met, in place of its own.
  late final List<Map<String, Object?>> colorRules = colorRulesOf(
    config['color_rules'],
  );

  /// Whether the color rules are about each entity of the card's list, as
  /// on an Entities, a Glance or a Badges card, and color its rows. On
  /// another card they are about its own entity and color the card.
  bool get rulesColorRows => rowRuledCardTypes.contains(type);

  /// This card with its color rules checked: applying [colors] as its
  /// `color`, `background_color` and `icon` where they give one. A card
  /// whose rules color its rows keeps its own.
  DashboardCard withRuled(RuledColors colors) => DashboardCard._(
    rulesColorRows
        ? config
        : Map.unmodifiable({
            ...config,
            'color': ?colors.color,
            'background_color': ?colors.background,
            'icon': ?colors.icon,
          }),
    id,
    ruled: colors,
    baseBackground: ruled != null ? baseBackground : config['background_color'],
    dotsOf: dotsOf,
    dotsInHeading: dotsInHeading,
  );

  /// Whether the card's icon color comes from a color rule, so it shows
  /// whatever the entity's state: a rule that turns a closed window green
  /// shows the green while the window is closed.
  bool get holdsColor => !rulesColorRows && ruled?.color != null;

  String get type => _string(config['type']) ?? 'tile';

  /// Home Assistant's vertical-stack or horizontal-stack: cards one above
  /// the other or side by side, as one card.
  bool get isStack => type == 'vertical-stack' || type == 'horizontal-stack';

  /// A popup: its cards show in a sheet over the dashboard when a
  /// `navigate` action goes to `#` and its [popupHash]. It takes no room
  /// in its section.
  bool get isPopup => type == 'popup';

  /// What opens a popup, without the `#`: its `hash`, else its name.
  String get popupHash {
    final own = _string(config['hash'])?.trim() ?? name ?? '';
    return own.startsWith('#') ? own.substring(1) : own;
  }

  /// Where a popup opens, from its own `position`: one of
  /// [popupPositions], and null with none, when it opens where its
  /// dashboard's popups do ([NativeDashboard.popupPosition]).
  String? get popupPosition => switch (config['position']) {
    final String p when popupPositions.contains(p) => p,
    _ => null,
  };

  /// Whether the card holds cards of its own under `cards`: a stack, a
  /// popup, a Swipe or a Tabs card.
  bool get holds => holderCardTypes.contains(type);

  /// The cards a stack, a popup, a Swipe or a Tabs card holds, in order.
  /// None for another card. A card that may not go inside this one
  /// ([fitsInside]) is left out.
  late final List<DashboardCard> stackCards = [
    if (holds)
      if (config['cards'] case final List list)
        for (final (i, c) in list.indexed)
          if (c is Map && fitsInside(type, '${c['type'] ?? 'tile'}'))
            DashboardCard.fromJson(c.cast<String, Object?>(), '$id-$i'),
  ];

  /// A stack drawn as one card, its cards inside one frame with no gaps
  /// between them.
  bool get framed => isStack && config['frame'] == true;

  /// Whether the card's cards scroll inside it where they are taller than
  /// it, from its `scroll`. Only with a height of its own: a card as tall
  /// as its cards has nothing to scroll, and a popup scrolls on its own.
  bool get scrolls =>
      holds && !isPopup && config['scroll'] == true && !autoHeight;

  /// Whether a Grid card's cells are as tall as they are wide, from its
  /// `square`. Only `true` makes them so. Home Assistant's own grid card
  /// is square unless it says otherwise, and a grid here is not, since
  /// most cards are made wider than tall.
  bool get gridSquare => type == 'grid' && config['square'] == true;

  /// How many cards a Grid card puts side by side, from its `columns`.
  int get gridColumns => switch (config['columns']) {
    final int n when n >= 1 && n <= gridColumnsMost => n,
    _ => gridColumnsDefault,
  };
  String? get entity => _string(config['entity']);
  String? get name => _string(config['name'])?.trim();

  /// The Text scale of this card alone as a fraction, from its
  /// `text_scale` in percent, in place of its view's and of the one under
  /// Settings > Native Dashboards. The cards a stack, a Swipe or a Tabs
  /// card holds take it too, unless they have their own. Null takes the
  /// scale of what the card is in.
  double? get textScale => switch (ownScalePercent(config['text_scale'])) {
    final int percent => percent / 100,
    null => null,
  };

  /// The Icon scale of this card alone as a fraction, from its
  /// `icon_scale` in percent: how large it draws the icon of its entity,
  /// or of each of its entities. The cards a stack, a Swipe or a Tabs
  /// card holds take it too, unless they have their own. Null takes the
  /// scale of the card it is in, or the usual size.
  double? get iconScale => switch (ownIconScalePercent(config['icon_scale'])) {
    final int percent => percent / 100,
    null => null,
  };

  /// The card types that take an `icon_scale`: the ones that draw an
  /// entity's icon at a size of its own, and the ones that hold cards and
  /// pass theirs on.
  static const iconScaleTypes = {
    'button',
    'tile',
    'template',
    'glance',
    'entities',
    'badges',
    'vertical-stack',
    'horizontal-stack',
    'grid',
    'swipe',
    'tabs',
  };
  String? get icon => _string(config['icon']);

  /// The card's features, as Home Assistant's `features` list of
  /// `{type: …}` objects. Feature types this app does not draw are kept and
  /// skipped.
  List<String> get features => [
    if (config['features'] case final List list)
      for (final f in list)
        if (f is Map && f['type'] is String) f['type'] as String,
  ];

  /// Whether the tile has its text in a Text input field, so the state
  /// under its name would only repeat it.
  bool get showsTextField =>
      const {'input_text', 'text'}.contains(entity?.split('.').first) &&
      config['features'] is List &&
      (config['features'] as List)
          .take(maxTileFeatures)
          .any((f) => f is Map && f['type'] == 'text-input');

  /// Whether a tile shows its first feature beside its name, as Home
  /// Assistant's `features_position: inline`, rather than in rows under
  /// it. A vertical tile keeps them under it, as in Home Assistant.
  bool get featuresInline =>
      config['features_position'] == 'inline' &&
      config['vertical'] != true &&
      !squareTile &&
      features.isNotEmpty;

  /// Whether a Tile or a Button card stands in a square of the grid: its
  /// icon at the top left, a corner of its own at the top right and its
  /// name and state at the bottom.
  bool get squareTile =>
      (type == 'tile' || type == 'button') && config['layout'] == 'square';

  /// Whether the card lies on the page with no card behind it, from its
  /// `show_background`. The types that draw no card, or are all picture,
  /// have nothing to turn off, and a Badges card's own `show_background`
  /// is about its badges.
  bool get bare =>
      config['show_background'] == false && cardHasBackground(type);

  /// The card's size on its section's 12 column grid: `grid_options` when
  /// set, else the size Home Assistant gives the type.
  /// Whether the card's height comes from its content, as Home Assistant's
  /// `grid_options` `rows: auto`: the default for a Button, a Mini graph
  /// and a Clock and weather card, unless the card sets its rows. A
  /// Navigation card with no `grid_options` fills its dock, and fits its
  /// buttons once `grid_options` has no fixed rows.
  bool get autoHeight {
    final options = config['grid_options'];
    final rows = options is Map ? options['rows'] : null;
    if (rows == 'auto') return true;
    if (rows is int) return false;
    if (type == 'navigation') return options is Map;
    return canFitContent;
  }

  /// Whether this card can size its height to its content: one of
  /// [fitsContent], or a vertical or square Tile or a vertical Template
  /// card.
  bool get canFitContent =>
      fitsContent(type) ||
      (type == 'tile' && (config['vertical'] == true || squareTile)) ||
      (type == 'template' && config['layout'] == 'vertical');

  /// Whether a card of [type] can be as tall as its content: one of
  /// [contentHeightTypes], or a plugin's card whose manifest sets its
  /// rows to `auto`.
  static bool fitsContent(String type) =>
      contentHeightTypes.contains(type) ||
      (dashboardPluginCards[type]?.autoRows ?? false);

  /// The card types sized to their content unless they set their rows.
  static const contentHeightTypes = {
    'separator',
    'swipe',
    'tabs',
    'vertical-stack',
    'horizontal-stack',
    'grid',
    'button',
    'mini-graph',
    'clock-weather',
    'picture-entity',
    'cover',
    'vacuum',
    'fan',
    'navigation',
    'glance',
    'picture',
    'badges',
    'light',
    'entities',
    'clock',
    'mini-media-player',
    'timers',
    'time-alarm',
    'calendar',
    'todo',
    'profile-switcher',
    'energy-flow',
    'markdown',
  };

  ({int columns, int rows}) get grid {
    final (columns, rows) = _defaultGrid;
    final options = config['grid_options'];
    int pick(Object? v, int fallback, int max) =>
        v is int && v >= 1 && v <= max ? v : fallback;
    if (options is Map) {
      return (
        columns: pick(options['columns'], columns, 12),
        rows: pick(options['rows'], rows, 12),
      );
    }
    return (columns: columns, rows: rows);
  }

  (int, int) get _defaultGrid => switch (type) {
    'heading' => (12, 1),
    // A stack across the section, as tall as its cards.
    'vertical-stack' || 'horizontal-stack' || 'grid' => (12, 2),
    'button' => (3, 2),
    'sensor' || 'statistic' => (6, 2),
    // A line across the section, as tall as it draws.
    'separator' => (12, 1),
    // A pill, one row.
    'pill' => (6, 1),
    // Only its place in the editor: a dashboard never draws it there.
    'popup' => (12, 1),
    // Their pages and tabs across the section, as tall as the tallest.
    'swipe' || 'tabs' => (12, 2),
    // Half a section, as Home Assistant's gauge, and a bar as tall as a
    // sensor's card.
    'gauge' => (6, config['gauge_style'] == 'bar' ? 2 : 3),
    // A map across the section, as Home Assistant's.
    'map' => (12, 4),
    'entities' => (12, 1 + _entityRows.length),
    // A light's card across the section, sized to its rows, and a
    // thermostat's ring with a row under it for each feature, such as its
    // HVAC modes.
    'light' => (
      12,
      config['show_slider'] != false
          ? 4
          : switch (config['scenes']) {
              final List list when list.isNotEmpty => 2,
              _ => 1,
            },
    ),
    // A compact one is a row with its features under it.
    'thermostat' => (
      12,
      (config['layout'] == 'compact' ? 1 : 4) + features.length.clamp(0, 5),
    ),
    // A graph under the states, and the time over the days ahead.
    'mini-graph' => (12, 3),
    'clock-weather' => (12, 4),
    // Home Assistant's Clock card takes half a section.
    'clock' => (6, 2),
    // The kiosk's player across the section.
    'mini-media-player' => (12, 3),
    // The kiosk's timers across the section, as tall as the timers it
    // lists.
    'timers' => (12, 2),
    // The kiosk's alarms across the section, as tall as the alarms it
    // lists, or one row for the next alarm alone.
    'time-alarm' => (12, config['layout'] == 'compact' ? 1 : 3),
    // The kiosk's calendars across the section, as tall as the events
    // they list, or one row for the next event alone.
    'calendar' => (12, config['layout'] == 'compact' ? 1 : 3),
    // Home Assistant's to-do lists across the section, as tall as what
    // they list, one row for Compact and half the section for a Count.
    'todo' => switch (config['layout']) {
      'compact' => (12, 1),
      'count' => (6, 2),
      _ => (12, 3),
    },
    // Live power across the section, as tall as its diagram or its rows,
    // or one row for the home alone.
    'energy-flow' => (12, config['layout'] == 'compact' ? 1 : 6),
    // A picture across the section, as Home Assistant's.
    'picture-entity' => (12, 4),
    'cover' => (6, 2),
    // A compact one is a row across the section, its buttons beside its
    // name.
    'vacuum' => (config['layout'] == 'compact' ? 12 : 6, 2),
    // A fan with its controls beside or under its name across the section,
    // half of it when its icon or its ring stands over them.
    'fan' => switch (config['layout']) {
      'compact' => (12, 1),
      'vertical' => (6, 3),
      'ring' => (6, 5),
      _ => (12, 2),
    },
    // A bar of buttons across a section.
    'navigation' => (12, 2),
    'profile-switcher' => config['layout'] == 'chips' ? (12, 2) : (6, 1),
    // Entities side by side, a picture across the section, and a row of
    // badges as tall as its chips.
    'glance' => (12, 2),
    'picture' => (12, 4),
    'badges' => (12, 1),
    // Text across the section, as tall as it is.
    'markdown' => (12, 2),
    // Mushroom's template card is a tile's size, its icon over its lines
    // when vertical.
    'template' => (6, config['layout'] == 'vertical' ? 2 : 1),
    // A tile is one row, plus one for each feature row it shows, none
    // when its feature sits beside the name. A vertical tile takes a
    // second row for its icon over its name.
    _ => (
      6,
      featuresInline
          ? 1
          : (config['vertical'] == true || squareTile ? 2 : 1) +
                features.length.clamp(0, maxTileFeatures),
    ),
  };

  /// The rows of an Entities card: plain ids or `{entity: …}` objects.
  List<Map<String, Object?>> get entityRows => _entityRows;

  late final List<Map<String, Object?>> _entityRows = [
    if (config['entities'] case final List list)
      for (final row in list)
        if (row is String)
          {'entity': row}
        else if (row is Map && row['entity'] is String)
          row.cast<String, Object?>(),
  ];

  /// The `visibility` lists inside the card: those of the cards it holds
  /// and theirs, and a Badges card's badges'. What they read changes what
  /// the card shows.
  Iterable<Object?> get innerVisibilityLists sync* {
    if (type == 'badges') {
      for (final row in _entityRows) {
        yield row['visibility'];
      }
    }
    for (final c in stackCards) {
      yield c.config['visibility'];
      yield* c.innerVisibilityLists;
    }
  }

  /// The rows of a Badges card that show: each whose visibility
  /// conditions [shows] meets, or all of them with no [shows], as in the
  /// editor.
  List<Map<String, Object?>> shownBadges(
    bool Function(Object? visibility)? shows,
  ) => [
    for (final row in _entityRows)
      if (shows == null || shows(row['visibility'])) row,
  ];

  /// Whether the card takes room where [shows] decides what shows: its own
  /// conditions are met and, on a Badges card with badges, a badge shows.
  bool showsWith(bool Function(Object? visibility)? shows) {
    if (shows == null) return true;
    if (!shows(config['visibility'])) return false;
    return type != 'badges' ||
        _entityRows.isEmpty ||
        shownBadges(shows).isNotEmpty;
  }

  /// Every entity the card reads.
  Set<String> get entityIds => {
    ?entity,
    ?_string(config['image_entity']),
    ?_string(config['toggle_entity']),
    // A Vacuum card's battery sensor.
    if (type == 'vacuum') ?_string(config['battery_entity']),
    // A Fan card's light.
    if (type == 'fan') ?_string(config['light_entity']),
    // A Clock and weather card's temperature now, and the sun, which
    // tells day from night for its weather now.
    if (type == 'clock-weather') ...[
      ?_string(config['temperature_sensor']),
      'sun.sun',
    ],
    if (config['scenes'] case final List list)
      for (final row in list)
        if (row is String)
          row
        else if (row is Map && row['entity'] is String)
          row['entity'] as String,
    for (final row in _entityRows) row['entity'] as String,
    // A Tile card's corner, and the readings under its name.
    ?_string(config['corner_entity']),
    for (final row in listOf(config['state_entities']))
      if (row is String)
        row
      else if (row is Map && row['entity'] is String)
        row['entity'] as String,
    // The entity a color dot follows, on a Tile or a Heading card.
    ?_string(config['dot_entity']),
    // What a Mini graph shades its graph for.
    ?_string(config['shade_entity']),
    // What the badges of a Navigation card's buttons count.
    if (type == 'navigation')
      for (final b in listOf(config['buttons']))
        if (b is Map) ...badgeEntities(b['badge_entities']),
    // A Map card with nothing to show centers on home.
    if (type == 'map') 'zone.home',
    // An Energy flow card's sensors, each in its part's own settings.
    if (type == 'energy-flow') ...energyEntityIds(config),
    for (final c in stackCards) ...c.entityIds,
    // A Pill card's sub-buttons.
    if (config['sub_button'] case final List list)
      for (final b in list)
        if (b is Map && b['entity'] is String) b['entity'] as String,
    // What its color rules read besides its own entity.
    for (final rule in colorRules) ...conditionEntities(rule['conditions']),
    // And a badge's own color rules.
    if (type == 'badges')
      for (final row in _entityRows)
        for (final rule in colorRulesOf(row['color_rules']))
          ...conditionEntities(rule['conditions']),
  };
}

String? _string(Object? v) => v is String && v.isNotEmpty ? v : null;

/// [v] when it is text, else null: a value of a document may be of any
/// kind, whatever its key should hold.
String? textOf(Object? v) => v is String ? v : null;

/// [v] when it is a list, else an empty one.
List<Object?> listOf(Object? v) => v is List ? v : const [];

/// [v] when it is an object, else an empty one.
Map<String, Object?> mapOf(Object? v) =>
    v is Map ? v.cast<String, Object?>() : const {};

/// How far back a graph or a map's trail reads at most, in hours: a year.
const maxHistoryHours = 24 * 366;

/// The room a view keeps from the screen's edge at most, and a dock's
/// least and most size, in logical pixels.
const viewMarginMost = 400;

/// The room a dashboard or a view sets between its cards or between its
/// sections at most, in logical pixels.
const spacingMost = 64;

/// What [raw], a dashboard's or a view's `spacing`, sets [between] its
/// `cards` or its `sections` in logical pixels, from 0 to [spacingMost],
/// or null when it sets nothing there.
double? ownSpacing(Object? raw, String between) => switch (raw) {
  final Map m => switch (m[between]) {
    final num v when v.isFinite && v >= 0 => v.toDouble().clamp(
      0,
      spacingMost.toDouble(),
    ),
    _ => null,
  },
  _ => null,
};
const dockSizeLeast = 24;
const dockSizeMost = 640;

/// The room a dock keeps between its cards and one of its edges at most,
/// in logical pixels.
const dockMarginMost = 64;

/// Whether a badge of a Badges card shows its state: its own `show_state`,
/// else the card's, on unless turned off.
bool badgeShowsState(
  Map<String, Object?> card, [
  Map<String, Object?> badge = const {},
]) => switch (badge['show_state']) {
  final bool own => own,
  _ => card['show_state'] != false,
};

/// Whether a badge of a Badges card shows its name: its own `show_name`,
/// else the card's. While neither is set, the name shows in the place of
/// a hidden state, as badges saved before `show_name: false` was read
/// were drawn.
bool badgeShowsName(
  Map<String, Object?> card, [
  Map<String, Object?> badge = const {},
]) => switch ((badge['show_name'], card['show_name'])) {
  (final bool own, _) => own,
  (_, final bool all) => all,
  _ => !badgeShowsState(card, badge),
};

/// Whether a Tile card, a Light card or a row of an Entities card shows
/// its name: not with `show_name` off, and not with a `name` of no text,
/// which Home Assistant's cards draw as no name where they have no such
/// switch.
bool showsOwnName(Map<String, Object?> config) =>
    config['show_name'] != false &&
    switch (config['name']) {
      final String name => name.trim().isNotEmpty,
      _ => true,
    };

/// Whether a badge of a Badges card shows its icon or picture: its own
/// `show_icon`, else the card's, on unless turned off.
bool badgeShowsIcon(
  Map<String, Object?> card, [
  Map<String, Object?> badge = const {},
]) => switch (badge['show_icon']) {
  final bool own => own,
  _ => card['show_icon'] != false,
};

/// The card types with no card of their own to leave out: words and lines
/// on the page, a picture from edge to edge, and the cards that only hold
/// others. A Markdown card has Home Assistant's `text_only`, and a Badges
/// card draws chips.
const _noBackgroundTypes = {
  'heading',
  'separator',
  'markdown',
  'badges',
  'picture',
  'map',
  ...holderCardTypes,
};

/// Whether a card of [type] draws a card behind what it shows, which its
/// `show_background` can leave out.
bool cardHasBackground(String type) => !_noBackgroundTypes.contains(type);

/// The entities a Navigation button's badge counts, from its
/// `badge_entities`: a list of ids, or one id alone.
List<String> badgeEntities(Object? raw) => raw == null
    ? const []
    : [
        for (final id in raw is String ? [raw] : listOf(raw))
          if (id is String && id.isNotEmpty) id,
      ];

/// Whether a Badges card draws each badge as a chip, on unless
/// `show_background` is off. Off, a badge is its icon and its text on the
/// page, as Home Assistant's heading badges are.
bool badgesShowBackground(Map<String, Object?> card) =>
    card['show_background'] != false;

/// The linked copy of each card [linkPageDots] made and the card it was
/// linked to, so the same cards give the same copies each time.
final _dotLinks = Expando<(DashboardCard, DashboardCard)>();

DashboardCard _linkedDots(
  DashboardCard card,
  DashboardCard other,
  DashboardCard Function() make,
) {
  final kept = _dotLinks[card];
  if (kept != null && identical(kept.$1, other)) return kept.$2;
  final made = make();
  _dotLinks[card] = (other, made);
  return made;
}

/// [cards] of one section or popup, in order, with the page dots of its
/// Swipe cards linked to its headings. The dots of a Swipe card that asks
/// for them there ([DashboardCard.wantsDotsInHeading]) go in the closest
/// heading before it. A heading takes the dots of one Swipe card, the
/// first. A Swipe card with no heading left keeps its dots under its cards.
List<DashboardCard> linkPageDots(List<DashboardCard> cards) {
  if (!cards.any((c) => c.wantsDotsInHeading)) return cards;
  final out = [...cards];
  int? heading;
  for (final (i, card) in cards.indexed) {
    if (card.type == 'heading') {
      heading = i;
    } else if (heading != null && card.wantsDotsInHeading) {
      final at = heading;
      out[at] = _linkedDots(
        cards[at],
        card,
        () => DashboardCard._(cards[at].config, cards[at].id, dotsOf: card),
      );
      out[i] = _linkedDots(
        card,
        cards[at],
        () => DashboardCard._(card.config, card.id, dotsInHeading: true),
      );
      heading = null;
    }
  }
  return out;
}

/// The card types whose color rules color each entity of their list.
const rowRuledCardTypes = {'entities', 'glance', 'badges'};

/// The cards whose color rules can give an icon: the ones that draw their
/// entity's icon, and the ones that draw one for each entity of a list.
const ruledIconCardTypes = {
  'tile',
  'button',
  'cover',
  'fan',
  'vacuum',
  'pill',
  'light',
  'statistic',
  'thermostat',
  'mini-graph',
  ...rowRuledCardTypes,
};

/// Whether [card] draws an icon its color rules can give. A Thermostat
/// card draws one in its compact layout alone: its dial has none.
bool cardDrawsRuledIcon(Map<String, Object?> card) =>
    switch (card['type'] ?? 'tile') {
      'thermostat' => card['layout'] == 'compact',
      final type => ruledIconCardTypes.contains(type),
    };

/// The card types that hold cards of their own under `cards`.
const holderCardTypes = {
  'vertical-stack',
  'horizontal-stack',
  'grid',
  'popup',
  'swipe',
  'tabs',
};

/// The columns a Grid card has with no `columns` of its own, as Home
/// Assistant's grid card, and the most it takes.
const gridColumnsDefault = 3;
const gridColumnsMost = 6;

/// Whether a card of [type] may go inside a card of [holder]. A stack
/// holds plain cards only, as its cards stand side by side or one under
/// the other, and so does a grid, whose cards stand in rows. A popup, a
/// Swipe or a Tabs card holds any card but a popup, so a tab or a page
/// can be a stack or a grid of several.
bool fitsInside(String holder, String type) => switch (holder) {
  'vertical-stack' ||
  'horizontal-stack' ||
  'grid' => !holderCardTypes.contains(type),
  _ => type != 'popup',
};

/// What a tap on a card runs when it sets no `tap_action`: `toggle`, `run`
/// (a script or scene), `press` (a button), `more-info`, `calendar` (the
/// Calendar view), `todo` (the To-do view), `now-playing` (the Now Playing
/// view), `fullscreen` (a Camera card's camera over the whole screen), or
/// null for nothing. Light and Thermostat cards open more info, as their
/// controls are on the card. The cards run it and the editor names it, so
/// the two never part.
String? defaultTapKind(String type, String? entity) {
  // A badge opens its entity's more info, as in Home Assistant.
  if (type == 'badges') return 'more-info';
  // A Calendar card opens the Calendar view.
  if (type == 'calendar') return 'calendar';
  // A To-do card opens the To-do view.
  if (type == 'todo') return 'todo';
  // A Mini media player opens Now Playing for the kiosk's own player. With
  // a Home Assistant media player it opens its more info, as below.
  if (type == 'mini-media-player' && (entity == null || entity.isEmpty)) {
    return 'now-playing';
  }
  // A Camera card opens its camera full screen, a kiosk camera too.
  if (type == 'picture-entity') return 'fullscreen';
  // An Energy flow card opens more info for the sensor of what is tapped.
  if (type == 'energy-flow') return 'more-info';
  // A plugin's card with a popup of its own opens it.
  if (dashboardPluginCards[type]?.popup != null) return 'popup';
  if (entity == null || entity.isEmpty) return null;
  // A picture with an entity opens its more info, as Home Assistant's
  // Picture entity card.
  if (type == 'picture') return 'more-info';
  if (type == 'markdown') return null;
  if (type == 'template') return 'more-info';
  // A Cover card's own buttons move it, and a Fan or a Vacuum card's run
  // it: a tap opens its more info.
  if (const {'light', 'thermostat', 'cover', 'fan', 'vacuum'}.contains(type)) {
    return 'more-info';
  }
  switch (entity.split('.').first) {
    // A text or a number is typed into a dialog.
    case 'input_text' || 'text' || 'input_number' || 'number'
        when const {'tile', 'button', 'pill'}.contains(type):
      return 'edit';
    case 'script' || 'scene':
      return 'run';
    case 'button' || 'input_button':
      return 'press';
    case 'light' ||
        'switch' ||
        'input_boolean' ||
        'fan' ||
        'cover' ||
        'lock' ||
        'automation':
      return 'toggle';
  }
  return 'more-info';
}

/// What a hold on a card runs when it sets no `hold_action`: more info, as
/// in Home Assistant, or null for nothing, as on a badge.
String? defaultHoldKind(String type, String? entity) =>
    type == 'badges' || entity == null || entity.isEmpty ? null : 'more-info';
