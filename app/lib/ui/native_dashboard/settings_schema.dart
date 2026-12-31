import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import '../../core/locale_dates.dart' show patternDate;
import '../../l10n/messages.dart';
import '../../managers/camera/kiosk_cameras.dart';
import '../../managers/native_dashboards/dashboard_alarms.dart';
import '../../managers/native_dashboards/dashboard_calendar.dart';
import '../../managers/native_dashboards/dashboard_todo.dart';
import '../../managers/native_dashboards/dashboard_users.dart';
import '../profile_switcher.dart' show usersMsg;
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_editing.dart';
import '../../managers/native_dashboards/dashboard_energy.dart';
import '../../managers/native_dashboards/dashboard_gradient.dart';
import '../../managers/native_dashboards/dashboard_kiosks.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/dashboard_popup.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../../managers/native_dashboards/plugin_cards.dart';
import '../../managers/settings/definitions.dart' as defs;
import '../entity_picker.dart';
import 'clock_card.dart'
    show
        clockCardDate,
        clockCardDateFormat,
        clockCardFont,
        clockCardTime,
        clockCardTimeFormat,
        clockDatePatternDefault,
        clockTimePatternDefault;
import 'cover_card.dart';
import 'fan_card.dart';
import 'vacuum_card.dart';
import 'dashboard_editor.dart' show cardTypeName;
import 'dashboard_layout.dart';
import 'dashboard_skins.dart';
import 'dashboard_theme.dart';
import 'energy_flow_settings.dart';
import 'media_cover.dart';
import 'gauge_card.dart' show gaugeSegments, gaugeStyle;
import 'gradient_field.dart' show gradientChoices, gradientInfo;
import 'graph_cards.dart'
    show graphAllValues, graphBand, graphValueBeside, graphValueCanGoBeside;
import 'holder_cards.dart' show tabLabel;
import 'tile_features.dart' show alarmModesOf;
import 'timers_card.dart';

/// The settings of a card, a section or a view, described once: the groups
/// of rows the kiosk's settings panels draw and the remote admin's editor
/// draws from the same description. Each row says what kind of control it
/// is, its title, its value and choices, and how a new value changes the
/// part, so what a setting means lives here alone.
class SettingGroup {
  const SettingGroup(this.key, this.title, this.rows);

  final String key;
  final String title;
  final List<SettingRow> rows;

  Map<String, Object?> toJson() => {
    'key': key,
    'title': title,
    'rows': [for (final r in rows) r.toJson()],
  };
}

/// One setting. [kind] is the control: `text`, `entity`, `choice`
/// (segments), `select` (a dropdown), `switch`, `step` (a stepper), `icon`,
/// `color` (Default or a color), `chips` (several on or off), `entities`
/// (a list of entities, with line colors when [colors]), `list` (rows of a
/// plugin card's own fields, described by [list]), `visibility`
/// (conditions), `color_rules` (colors and an icon, each with the
/// conditions it shows under: [options] are the colors a rule can give,
/// with `icon` where it can give an icon, [shown] the entity a condition
/// that names none is about and [placeholder] what its Entity field says
/// then), `columns` (column widths in percent), `gradient` (a ready-made
/// gradient's name or a CSS gradient, the ready-made ones in their [dark]
/// look or not) or `note` (a line of text). [apply] takes the new value and
/// gives the part with it.
class SettingRow {
  const SettingRow({
    required this.id,
    required this.kind,
    required this.title,
    this.value,
    this.options = const [],
    this.min,
    this.max,
    this.step = 1,
    this.shown,
    this.placeholder,
    this.domains,
    this.allowClear = false,
    this.tag,
    this.merge = false,
    this.colors = false,
    this.parent,
    this.rowIcons = true,
    this.rowNames = false,
    this.opens = false,
    this.apply,
    this.applyDoc,
    this.holder,
    this.list,
    this.pinned,
    this.dark = false,
    this.kiosks,
  });

  final String id;
  final String kind;
  final String title;
  final Object? value;
  final List<(String, String)> options;
  final int? min;
  final int? max;
  final int step;

  /// A `step` row's least and most, 0 to 100 unless it says.
  int get least => min ?? 0;
  int get most => (max ?? 100) < least ? least : max ?? 100;

  /// [value] as this row takes it. A `step` row's number is typed on the
  /// kiosk or sent by the remote admin, so it is made a whole one from
  /// [least] to [most] here, and anything but a number gives the row's own.
  Object? cleaned(Object? value) {
    if (kind != 'step') return value;
    final n = value is num && value.isFinite ? value.round() : this.value;
    return n is int ? n.clamp(least, most) : least;
  }

  /// The value as shown, when not the value itself.
  final String? shown;
  final String? placeholder;

  /// The entity domains an `entity` or `entities` row offers.
  final List<String>? domains;
  final bool allowClear;

  /// `vision` for a setting that needs Ground Control's Vision Match.
  final String? tag;

  /// Typing: the edits fold into one undo step.
  final bool merge;

  /// An `entities` row whose entities each take a line color.
  final bool colors;

  /// The id of the row this one belongs to, such as a feature's switch for
  /// its Style and Modes: the editors draw them together, in one box.
  final String? parent;

  /// An `entities` row whose entities each take an icon of their own, as a
  /// Glance card's do and a Mini graph's lines do not.
  final bool rowIcons;

  /// An `entities` row whose entities each take a Show name switch, as an
  /// Entities card's rows do.
  final bool rowNames;

  /// An `entities` row whose entities open settings of their own, as a
  /// Badges card's badges do, in place of the dialog that names them.
  final bool opens;
  final Map<String, Object?> Function(Object? value)? apply;

  /// A `cards` row's card type: what may go inside it ([fitsInside]).
  final String? holder;

  /// A `list` row's fields and how its rows read, as a plugin's own list
  /// setting describes them: the editors draw it with the list editor of
  /// the plugin settings.
  final Map<String, Object?>? list;

  /// An `entity` row's choice besides the entities, which its picker lists
  /// first and its empty value stands for: This kiosk's player on a Mini
  /// media player card. Its id is empty.
  final PickItem? pinned;

  /// Whether a `gradient` row shows the ready-made gradients in their dark
  /// look ([gradientsDark]).
  final bool dark;

  /// An `entity` row that takes the Per kiosk switch: what each kiosk
  /// picked. Its [apply] takes a [KioskPick] besides one entity
  /// ([perKiosk]).
  final KioskEntities? kiosks;

  /// This row with [apply] in place of its own, such as a badge's setting
  /// that gives the Badges card with the badge changed.
  SettingRow withApply(Map<String, Object?> Function(Object? value) apply) =>
      SettingRow(
        id: id,
        kind: kind,
        title: title,
        value: value,
        options: options,
        min: min,
        max: max,
        step: step,
        shown: shown,
        placeholder: placeholder,
        domains: domains,
        allowClear: allowClear,
        tag: tag,
        merge: merge,
        colors: colors,
        parent: parent,
        rowIcons: rowIcons,
        rowNames: rowNames,
        opens: opens,
        apply: apply,
        holder: holder,
        list: list,
        pinned: pinned,
        dark: dark,
        kiosks: kiosks,
      );

  /// This `entity` row with the Per kiosk switch. [part] is what holds its
  /// entity under [key], and [apply] gives that part with another one: a
  /// card, a badge or a part of a card. [hides] for a card that is hidden
  /// on the kiosks nothing is picked for.
  SettingRow perKiosk(
    Map<String, Object?> part, {
    String? key,
    bool hides = false,
  }) {
    final of = key ?? id;
    final own = kioskEntitiesOf(part, of);
    final set = apply!;
    return SettingRow(
      id: id,
      kind: kind,
      title: title,
      value: value,
      shown: shown,
      placeholder: placeholder,
      domains: domains,
      allowClear: allowClear,
      parent: parent,
      pinned: pinned,
      kiosks: KioskEntities(
        picks: own?.picks,
        others: own?.others,
        hides: hides,
      ),
      // A plain entity, as an older page sends it, leaves the picks.
      apply: (v) => switch (KioskPick.of(v)) {
        null => set(v),
        final pick => pick.applyTo(part, of, set: set, pinned: pinned != null),
      },
    );
  }

  /// For a setting of the whole dashboard, as every row of Dashboard
  /// settings is: the dashboard document with the value set, in place of
  /// [apply]'s part.
  final Map<String, Object?> Function(Map<String, Object?> doc, Object? value)?
  applyDoc;

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind,
    'title': title,
    'value': value,
    if (options.isNotEmpty)
      'options': [
        for (final (v, label) in options) [v, label],
      ],
    // A step row's bounds always go, so the browser holds a typed number
    // to the same ones.
    'min': ?(kind == 'step' ? least : min),
    'max': ?(kind == 'step' ? most : max),
    if (step != 1) 'step': step,
    'shown': ?shown,
    'placeholder': ?placeholder,
    'domains': ?domains,
    if (allowClear) 'allowClear': true,
    'tag': ?tag,
    if (merge) 'merge': true,
    if (colors) 'colors': true,
    'parent': ?parent,
    if (!rowIcons) 'rowIcons': false,
    if (rowNames) 'rowNames': true,
    if (opens) 'opens': true,
    'holder': ?holder,
    'list': ?list,
    if (pinned case final p?)
      'pinned': {'name': p.name, 'sub': ?p.sub, 'icon': ?p.icon},
    if (kiosks case final k?)
      'kiosks': {
        'picks': ?k.picks,
        'others': ?k.others,
        if (k.hides) 'hides': true,
      },
    // A named color resolves on the kiosk, so the browser gets its RGB.
    if (kind == 'color')
      if (settingColor(value) case final c?) 'rgb': _rgbText(c),
    // The browser draws the ready-made gradients and has no reader of CSS.
    if (kind == 'gradient')
      'gradient': gradientInfo(options, '$value', dark: dark),
    // The same for each named color of a list of colors by value, such as
    // a Gauge's green, amber and red, so its swatches show them.
    if (kind == 'thresholds')
      if (_namedRgbs(value) case final rgbs when rgbs.isNotEmpty) 'rgbs': rgbs,
    // And for the colors of a card's color rules.
    if (kind == 'color_rules')
      if (_namedRgbs(value, const ['color', 'background_color']) case final rgbs
          when rgbs.isNotEmpty)
        'rgbs': rgbs,
  };
}

/// What the kiosks picked for an `entity` row: [picks] by fleet id, null
/// while the row has one entity for every kiosk, and [others], what the
/// kiosks with no pick show, null for nothing. [hides] when a kiosk with
/// nothing hides the card.
class KioskEntities {
  const KioskEntities({this.picks, this.others, this.hides = false});

  final Map<String, String>? picks;
  final String? others;
  final bool hides;
}

String _rgbText(Color c) =>
    '${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()}';

/// The RGB of each color [list]'s entries name under [keys] rather than
/// give as hex.
Map<String, String> _namedRgbs(
  Object? list, [
  List<String> keys = const ['color'],
]) => {
  if (list is List)
    for (final e in list)
      if (e is Map)
        for (final key in keys)
          if (e[key] case final String name when !name.startsWith('#'))
            if (settingColor(name) case final c?) name: _rgbText(c),
};

/// A `color` row's value as a color to draw: a named Home Assistant color,
/// `#rrggbb` or `#rrggbbaa` with its opacity, null for Default.
Color? settingColor(Object? value) {
  if (value is! String || value.isEmpty || value == 'state') return null;
  if (value.startsWith('#')) return hexCardColor(value);
  return namedCardColors[value];
}

/// The attribute listing the modes of a climate's or a fan's mode feature,
/// and the one holding the current mode (null for the HVAC mode, the
/// entity's state).
const climateModeLists = <String, (String, String?)>{
  'climate-hvac-modes': ('hvac_modes', null),
  'climate-fan-modes': ('fan_modes', 'fan_mode'),
  'climate-swing-modes': ('swing_modes', 'swing_mode'),
  'climate-swing-horizontal-modes': (
    'swing_horizontal_modes',
    'swing_horizontal_mode',
  ),
  'climate-preset-modes': ('preset_modes', 'preset_mode'),
  'fan-preset-modes': ('preset_modes', 'preset_mode'),
};

/// The features a card's entity offers. With the entity's [attributes], a
/// tile leaves out what the entity cannot do, unless the card already has
/// the feature, which then stays to be turned off.
List<String> offeredFeatures(
  Map<String, Object?> card, [
  Map<String, Object?>? attributes,
]) => switch (card['type']) {
  'tile' => () {
    final entity = textOf(card['entity']);
    final can = tileFeaturesFor(entity, attributes).toSet();
    final on = {
      for (final f in listOf(card['features']))
        if (f is Map) f['type'],
    };
    return [
      for (final f in tileFeaturesFor(entity))
        if (can.contains(f) || on.contains(f)) f,
    ];
  }(),
  'thermostat' => const [
    'climate-hvac-modes',
    'climate-fan-modes',
    'climate-swing-modes',
    'climate-swing-horizontal-modes',
    'climate-preset-modes',
  ],
  _ => const <String>[],
};

/// [card] with its entity [id], keeping only the features a tile's new
/// entity offers.
Map<String, Object?> withCardEntity(Map<String, Object?> card, String? id) {
  var next = withField(card, 'entity', id);
  if (card['type'] == 'tile') {
    final offered = tileFeaturesFor(id);
    next = withField(next, 'features', [
      for (final f in listOf(card['features']))
        if (f is Map && offered.contains(f['type'])) f,
    ]);
  }
  return next;
}

/// The settings of [card], as the card settings panel groups them.
/// [h24] is the device's own clock format, for a Clock and weather card
/// that sets none. [textScale] is the Text scale the card has with none
/// of its own, in percent: its view's, or that of a card that holds it.
/// A scale of the card's own starts from it. [iconScale] is the same for
/// its Icon scale: that of a card that holds it, or 100.
List<SettingGroup> cardSettings(
  BuildContext context,
  Map<String, Object?> card, {
  required bool h24,
  int textScale = 100,
  int iconScale = 100,
  List<DashboardView> views = const [],
  NativeDashboardManager? manager,
  // The type of the card this one is inside, such as `tabs` for a tab's
  // card, which then names its tab.
  String? holder,
  // Whether a heading above a Swipe card can take its page dots
  // ([swipeHasHeading]).
  bool hasHeading = true,
}) {
  final l = l10n(context);
  final type = '${card['type'] ?? 'tile'}';
  final parsed = DashboardCard.fromJson(card, '');
  Map<String, Object?> set(String key, Object? value) =>
      withField(card, key, value);
  // The names of a list's entities, for the editors to show over their ids.
  List<(String, String)> entityNames(Object? rows) => [
    for (final r in (rows is List ? rows : const []))
      for (final id in {
        if ((r is Map ? r['entity'] : r) case final String id) id,
        if (r is Map)
          ...?kioskEntitiesOf(
            r.cast<String, Object?>(),
            'entity',
          )?.picks.values,
      })
        (id, manager?.entities[id]?.friendlyName ?? id),
  ];
  // A field Home Assistant renders as a template: several lines, in a
  // typewriter face, one undo step while typed.
  SettingRow template(String key, String title, {String? placeholder}) =>
      SettingRow(
        id: key,
        kind: 'template',
        title: title,
        value: '${card[key] ?? ''}',
        placeholder: placeholder,
        merge: true,
        apply: (v) {
          final text = '${v ?? ''}';
          return set(key, text.trim().isEmpty ? null : text);
        },
      );
  // How often Home Assistant renders a card's templates that read the
  // time again. Auto leaves it to Home Assistant, which does once a
  // minute. A number of seconds written by hand stays in the list.
  SettingRow refreshInterval() {
    final seconds = templateRefreshSeconds(card);
    return SettingRow(
      id: 'refresh_interval',
      kind: 'select',
      title: l.nativeDashboardsRefreshInterval,
      value: '$seconds',
      options: [
        ('0', l.nativeDashboardsAuto),
        for (final n in {
          1,
          5,
          10,
          30,
          if (seconds > 0) seconds,
        }.toList()..sort())
          ('$n', '$n s'),
      ],
      apply: (v) {
        final n = int.tryParse('${v ?? ''}') ?? 0;
        return set('refresh_interval', n > 0 ? n : null);
      },
    );
  }

  // A cover's own Open and Close buttons asking before they run: a switch
  // for each and, once one is on, the question of both. [raw] is the
  // `confirmation` of what draws the buttons and [store] puts a new one
  // there. Stop has no switch: a cover on its way must stop at once.
  List<SettingRow> coverConfirm(
    Object? raw,
    Map<String, Object?> Function(Object?) store, {
    required String parent,
    String suffix = '',
  }) {
    final ask = raw is Map ? raw : const {};
    final open = ask['open'] == true, close = ask['close'] == true;
    return [
      for (final (key, title, on) in [
        ('open', l.nativeDashboardsConfirmOpen, open),
        ('close', l.nativeDashboardsConfirmClose, close),
      ])
        SettingRow(
          id: 'confirm_$key$suffix',
          parent: parent,
          kind: 'switch',
          title: title,
          value: on,
          apply: (v) => store(withCoverConfirmation(raw, key, v == true)),
        ),
      if (open || close)
        SettingRow(
          id: 'confirm_text$suffix',
          parent: parent,
          kind: 'text',
          title: l.nativeDashboardsConfirmQuestion,
          value: switch (ask['text']) {
            final String t => t,
            final num n => '$n',
            _ => '',
          },
          placeholder: l.nativeDashboardsConfirmDefault,
          merge: true,
          apply: (v) =>
              store(withCoverConfirmation(raw, 'text', '${v ?? ''}'.trim())),
        ),
    ];
  }

  SettingRow toggle(
    String key,
    String title, {
    required bool on,
    required Object? Function(bool) store,
    String? parent,
  }) => SettingRow(
    id: key,
    kind: 'switch',
    title: title,
    value: on,
    parent: parent,
    apply: (v) => set(key, store(v == true)),
  );
  // What the state of a Tile's or a Button's light shows while it is on
  // (#2118), for a light that dims. One Home Assistant cannot reach does
  // not say what it supports, so it gets every choice.
  List<SettingRow> lightState({required String parent}) {
    final id = textOf(card['entity']) ?? '';
    if (!id.startsWith('light.')) return const [];
    final s = manager?.entities[id];
    final known = s != null && !s.unavailable;
    final value = switch (card['state_content']) {
      'state' || 'color_temp_kelvin' => card['state_content'] as String,
      _ => 'brightness',
    };
    if (known && !lightHasBrightness(s) && value == 'brightness') {
      return const [];
    }
    return [
      SettingRow(
        id: 'light_state',
        parent: parent,
        kind: 'select',
        title: l.nativeDashboardsLightState,
        value: value,
        options: [
          ('brightness', l.screensaverBrightness),
          ('state', l.nativeDashboardsLightStateOnOff),
          if (!known ||
              lightColorModes(s).contains('color_temp') ||
              value == 'color_temp_kelvin')
            ('color_temp_kelvin', l.nativeDashboardsLightStateColorTemp),
        ],
        apply: (v) => set('state_content', v == 'brightness' ? null : v),
      ),
    ];
  }

  // The seconds a card's light takes to change (#2123): 2 unless the card
  // says, and Off for a light that changes as it does by itself. A
  // fraction of a second written in code shows as it is.
  SettingRow lightTransition() {
    final seconds =
        lightTransitionOf(card['transition']) ?? lightTransitionDefault;
    return SettingRow(
      id: 'transition',
      kind: 'step',
      title: l.settingScreensaverMediaTransitionTitle,
      value: seconds.round(),
      shown: seconds == 0
          ? l.screensaverOff
          : '${seconds == seconds.roundToDouble() ? seconds.round() : seconds} s',
      min: 0,
      max: lightTransitionRowMost,
      apply: (v) => set('transition', v == lightTransitionDefault ? null : v),
    );
  }

  // A Digital clock's own way to write its time or date.
  SettingRow pattern(
    String key,
    String title, {
    required String placeholder,
    required String parent,
  }) => SettingRow(
    id: key,
    kind: 'text',
    title: title,
    value: card[key] is String ? card[key] as String : '',
    placeholder: placeholder,
    parent: parent,
    merge: true,
    apply: (v) {
      final text = '${v ?? ''}'.trim();
      return set(key, text.isEmpty ? null : text);
    },
  );
  // The [letters] a pattern takes and what each writes at [at], such as
  // "EEE = Wed", in the language of dates. Written in one go, since some
  // letters on their own ask for the locale's own format.
  SettingRow letters(
    String key,
    List<String> letters,
    DateTime at, {
    required String parent,
  }) {
    final written = (patternDate(letters.join('|'), at) ?? '').split('|');
    return SettingRow(
      id: '${key}_note',
      kind: 'note',
      parent: parent,
      title: [
        for (final (i, letter) in letters.indexed)
          if (i < written.length) '$letter = ${written[i]}',
      ].join(' · '),
    );
  }

  // Show name on a Tile and a Light card, which Home Assistant's have no
  // switch for: it hides the name as an emptied Name field does there. Off
  // too for a card that came with `name: ""`.
  final showName = SettingRow(
    id: 'show_name',
    kind: 'switch',
    title: l.nativeDashboardsShowName,
    value: showsOwnName(card),
    apply: (v) => withNameShown(card, v == true),
  );
  int number(String key, int fallback) =>
      card[key] is int ? card[key] as int : fallback;
  // A number typed in, such as a Gauge's Min and Max. What does not read
  // as a number leaves the default.
  SettingRow numberField(String key, String title, {String? placeholder}) =>
      SettingRow(
        id: key,
        kind: 'text',
        title: title,
        value: switch (card[key]) {
          final num n when n == n.roundToDouble() => '${n.round()}',
          final num n => '$n',
          _ => '',
        },
        placeholder: placeholder,
        merge: true,
        apply: (v) => set(key, num.tryParse('${v ?? ''}'.trim())),
      );
  // Entities whose states a card shows in one line, each with a name of its
  // own before its state if it has one, and the entity that colors the dot
  // in front of them.
  List<SettingRow> readings(String key, {required String parent}) => [
    SettingRow(
      id: key,
      parent: parent,
      kind: 'entities',
      title: l.settingScreensaverGlanceEntitiesTitle,
      value: [
        for (final row in listOf(card[key]))
          if (row is Map) row.cast<String, Object?>() else {'entity': '$row'},
      ],
      rowIcons: false,
      options: entityNames(card[key]),
      apply: (v) => set(key, v is List && v.isNotEmpty ? v : null),
    ),
    SettingRow(
      id: 'dot_entity',
      parent: parent,
      kind: 'entity',
      title: l.nativeDashboardsDotEntity,
      value: textOf(card['dot_entity']),
      placeholder: l.fleetNone,
      allowClear: true,
      apply: (v) => set('dot_entity', v),
    ).perKiosk(card),
  ];
  final kioskCameras = manager?.cameras?.list ?? const [];
  final kioskCamera = card['camera'] is String;
  // The camera picked, as this kiosk knows it: another kiosk of the fleet
  // may have picked it under its own id.
  final pickedId = kioskCamera
      ? pickedCamera(manager?.cameras, card['camera'], card['camera_source'])
      : null;

  final stack = type == 'vertical-stack' || type == 'horizontal-stack';
  // A popup holds cards as a stack does, and shows them in a sheet.
  final popup = type == 'popup';
  final swipe = type == 'swipe';
  final tabs = type == 'tabs';
  final holds = holderCardTypes.contains(type);
  // Where a popup opens, how large it is, what it looks like and how it
  // closes: its own, over what Dashboard settings give every popup.
  final popupLook = popupLookRows(
    context,
    popup ? card : const {},
    inherit: l.nativeDashboardsPopupPositionDashboard,
    part: set,
  );
  final general = <SettingRow>[
    // Home Assistant's two stacks are one card here: its Layout picks
    // which, and a frame draws its cards as one.
    if (stack) ...[
      SettingRow(
        id: 'stack_layout',
        kind: 'choice',
        title: l.nativeDashboardsLayout,
        value: type == 'horizontal-stack' ? 'horizontal' : 'vertical',
        options: [
          ('vertical', l.nativeDashboardsVertical),
          ('horizontal', l.nativeDashboardsHorizontal),
        ],
        apply: (v) => set(
          'type',
          v == 'horizontal' ? 'horizontal-stack' : 'vertical-stack',
        ),
      ),
      SettingRow(
        id: 'frame',
        kind: 'switch',
        title: l.nativeDashboardsStackFrame,
        value: card['frame'] == true,
        apply: (v) => set('frame', v == true ? true : null),
      ),
    ],
    if (type == 'heading') ...[
      SettingRow(
        id: 'heading',
        kind: 'text',
        title: l.nativeDashboardsHeading,
        value: '${card['heading'] ?? ''}',
        merge: true,
        apply: (v) => set('heading', '${v ?? ''}'),
      ),
      // Home Assistant's icon, before the heading.
      SettingRow(
        id: 'icon',
        kind: 'icon',
        title: l.intercomCallButtonIcon,
        value: textOf(card['icon']),
        apply: (v) => set('icon', v),
      ),
      // Home Assistant's heading_style: a title, or a smaller subtitle in
      // the secondary text color.
      SettingRow(
        id: 'heading_style',
        kind: 'choice',
        title: l.nativeDashboardsHeadingStyle,
        value: card['heading_style'] == 'subtitle' ? 'subtitle' : 'title',
        options: [
          ('title', l.nativeDashboardsHeadingStyleTitle),
          ('subtitle', l.nativeDashboardsHeadingStyleSubtitle),
        ],
        apply: (v) => set('heading_style', v == 'subtitle' ? v : null),
      ),
      SettingRow(
        id: 'alignment',
        kind: 'choice',
        title: l.nativeDashboardsAlignment,
        value: switch (card['alignment']) {
          'center' => 'center',
          'end' => 'end',
          _ => 'start',
        },
        options: [
          ('start', l.nativeDashboardsAlignLeft),
          ('center', l.nativeDashboardsAlignCenter),
          ('end', l.nativeDashboardsAlignRight),
        ],
        apply: (v) => set('alignment', v == 'start' ? null : v),
      ),
      // What stands at its right end: the states of its entities, or how
      // many of them are on.
      SettingRow(
        id: 'info',
        kind: 'select',
        title: l.nativeDashboardsHeadingEnd,
        value: switch (card['info']) {
          'entities' => 'entities',
          'count' => 'count',
          _ => 'none',
        },
        options: [
          ('none', l.fleetNone),
          ('entities', l.nativeDashboardsStates),
          ('count', l.nativeDashboardsHowManyOn),
        ],
        apply: (v) => set('info', v == 'none' ? null : v),
      ),
      if (card['info'] == 'entities' || card['info'] == 'count')
        ...readings('entities', parent: 'info'),
    ],
    // The list a To-do card shows, for the layouts that draw one: what the
    // card is about, as the entity of any other card is.
    if (type == 'todo' && todoCardOneList.contains(todoLayoutOf(card)))
      if (manager?.todo?.lists case final lists? when lists.isNotEmpty)
        SettingRow(
          id: 'entity',
          kind: 'select',
          title: l.todoCardList,
          value: todoEntityOf(card) ?? '',
          options: [
            if (todoEntityOf(card) == null) ('', l.todoNone),
            for (final list in lists) (list.entity, list.name),
          ],
          apply: (v) => set('entity', v == '' ? null : v),
        ),
    if (type == 'glance' ||
        type == 'clock' ||
        type == 'map' ||
        type == 'timers' ||
        (type == 'time-alarm' && alarmLayoutOf(card) != 'compact') ||
        // One row for the next event has no room for a title.
        (type == 'calendar' && calendarLayoutOf(card) != 'compact') ||
        type == 'todo' ||
        (type == 'energy-flow' && energyLayoutOf(card) != 'compact'))
      SettingRow(
        id: 'title',
        kind: 'text',
        title: l.nativeDashboardsHeadingStyleTitle,
        value: '${card['title'] ?? ''}',
        merge: true,
        apply: (v) => set('title', '${v ?? ''}'.trim()),
      ),
    // Home Assistant's Markdown card: a title over Markdown whose Jinja
    // templates Home Assistant renders.
    if (type == 'markdown') ...[
      SettingRow(
        id: 'title',
        kind: 'text',
        title: l.nativeDashboardsHeadingStyleTitle,
        value: '${card['title'] ?? ''}',
        merge: true,
        apply: (v) => set('title', '${v ?? ''}'.trim()),
      ),
      template(
        'content',
        l.nativeDashboardsContent,
        placeholder: '## {{ now().strftime("%A") }}',
      ),
      refreshInterval(),
    ],
    if (type == 'picture') ...[
      SettingRow(
        id: 'image',
        kind: 'text',
        title: l.screensaverModeUrl,
        value: '${card['image'] ?? ''}',
        placeholder: '/local/picture.jpg',
        merge: true,
        apply: (v) => set('image', '${v ?? ''}'.trim()),
      ),
      // An entity's own picture in place of the link, such as a person's.
      SettingRow(
        id: 'image_entity',
        kind: 'entity',
        title: l.nativeDashboardsImageEntity,
        value: textOf(card['image_entity']),
        domains: const ['image', 'person', 'camera'],
        placeholder: l.entityPickerChoose,
        allowClear: true,
        apply: (v) => set('image_entity', v),
      ).perKiosk(card),
      // The entity whose name and state show across the picture's foot, as
      // on Home Assistant's Picture entity card.
      SettingRow(
        id: 'entity',
        kind: 'entity',
        title: l.settingScreensaverCelestialEntityTitle,
        value: textOf(card['entity']),
        placeholder: l.entityPickerChoose,
        allowClear: true,
        apply: (v) => withCardEntity(card, v as String?),
      ).perKiosk(card, hides: hidesWithoutEntity(card)),
      if (textOf(card['entity']) != null)
        SettingRow(
          id: 'name',
          kind: 'text',
          title: l.calendarEditName,
          value: '${card['name'] ?? ''}',
          placeholder: l.nativeDashboardsFromEntity,
          merge: true,
          apply: (v) => set('name', '${v ?? ''}'.trim()),
        ),
    ],
    // The Mini media player card shows this kiosk's player, the one Now
    // Playing shows, or the Home Assistant media player picked here. The
    // kiosk's player leads the picker, so going back is a pick too.
    if (type == 'mini-media-player') ...[
      SettingRow(
        id: 'entity',
        kind: 'entity',
        title: l.settingSendspinPlayerTitle,
        value: textOf(card['entity']),
        domains: const ['media_player'],
        pinned: PickItem(
          id: '',
          name: l.nativeDashboardsKioskPlayer,
          sub: l.nativeDashboardsKioskPlayerHint,
          icon: 'mdi:tablet-cellphone',
        ),
        apply: (v) => set('entity', v as String?),
      ).perKiosk(card, hides: hidesWithoutEntity(card)),
      if (textOf(card['entity']) == null)
        SettingRow(
          id: 'player_note',
          kind: 'note',
          title: l.nativeDashboardsKioskPlayerHint,
        ),
    ],
    // A camera card plays one of the kiosk's own cameras, from Settings >
    // Cameras, or a Home Assistant camera entity.
    if (type == 'picture-entity' && (kioskCameras.isNotEmpty || kioskCamera))
      SettingRow(
        id: 'camera',
        kind: 'select',
        title: l.nativeDashboardsCamera,
        value: kioskCamera ? pickedId ?? card['camera'] : '',
        options: [
          for (final c in kioskCameras) (c.id, c.name),
          // A camera removed from Settings stays picked until another is.
          if (kioskCamera && pickedId == null)
            ('${card['camera']}', '${card['camera']}'),
          ('', l.cameraStreamsHaCamera),
        ],
        apply: (v) => v == ''
            ? withField(set('camera', null), 'camera_source', null)
            // A kiosk camera plays live, and has no entity of its own.
            // What it plays finds it on the other kiosks of a fleet.
            : withField(
                withField(
                  withField(set('camera', v), 'camera_view', 'live'),
                  'entity',
                  null,
                ),
                'camera_source',
                manager?.cameras?.sourceOf('$v'),
              ),
      ),
    if (!const {
          'heading',
          'entities',
          'mini-graph',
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
          'vertical-stack',
          'horizontal-stack',
          'grid',
          'separator',
          'swipe',
          'tabs',
          'map',
        }.contains(type) &&
        !(type == 'picture-entity' && kioskCamera) &&
        !isPluginCardType(type))
      SettingRow(
        id: 'entity',
        kind: 'entity',
        title: l.settingScreensaverCelestialEntityTitle,
        value: textOf(card['entity']),
        domains: cardEntityDomains(type),
        placeholder: l.entityPickerChoose,
        // A popup's header and a Pill card's Name type need none.
        allowClear: popup || type == 'pill',
        apply: (v) => withCardEntity(card, v as String?),
      ).perKiosk(card, hides: hidesWithoutEntity(card)),
    if (!const {
          'heading',
          'entities',
          'clock-weather',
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
          'energy-flow',
          'markdown',
          'template',
          'vertical-stack',
          'horizontal-stack',
          'grid',
          'separator',
          'swipe',
          'tabs',
          'map',
        }.contains(type) &&
        !isPluginCardType(type))
      SettingRow(
        id: 'name',
        kind: 'text',
        title: l.calendarEditName,
        value: '${card['name'] ?? ''}',
        placeholder: l.nativeDashboardsFromEntity,
        merge: true,
        apply: (v) => set('name', '${v ?? ''}'.trim()),
      ),
    // What a Statistic card shows of its entity, and over which period,
    // as Home Assistant's statistic card.
    if (type == 'statistic') ...[
      SettingRow(
        id: 'stat_type',
        kind: 'choice',
        title: l.nativeDashboardsStatistic,
        value: statisticTypeOf(
          card['stat_type'],
          stateClass: manager
              ?.entities[textOf(card['entity']) ?? '']
              ?.attributes['state_class'],
        ),
        options: [
          ('mean', l.nativeDashboardsGraphAverageShown),
          ('min', l.nativeDashboardsGraphMin),
          ('max', l.nativeDashboardsGraphMax),
          ('change', l.nativeDashboardsStatisticChange),
        ],
        apply: (v) => set('stat_type', v),
      ),
      SettingRow(
        id: 'period',
        kind: 'select',
        title: l.nativeDashboardsStatisticPeriod,
        // A period written by hand, such as a rolling window, is Custom
        // until one of the list is picked.
        value: statisticPeriodName(card['period']) ?? 'custom',
        options: [
          ('today', l.calendarToday),
          ('yesterday', l.nativeDashboardsPeriodYesterday),
          ('this_week', l.nativeDashboardsPeriodThisWeek),
          ('last_week', l.nativeDashboardsPeriodLastWeek),
          ('this_month', l.nativeDashboardsPeriodThisMonth),
          ('last_month', l.nativeDashboardsPeriodLastMonth),
          ('this_year', l.nativeDashboardsPeriodThisYear),
          ('last_year', l.nativeDashboardsPeriodLastYear),
          if (statisticPeriodName(card['period']) == null)
            ('custom', l.calendarColorCustom),
        ],
        apply: (v) =>
            v == 'custom' ? card : set('period', statisticPeriodOf('$v')),
      ),
      SettingRow(
        id: 'unit',
        kind: 'text',
        title: l.nativeDashboardsUnit,
        value: '${card['unit'] ?? ''}',
        placeholder: l.nativeDashboardsFromEntity,
        merge: true,
        apply: (v) => set('unit', '${v ?? ''}'.trim()),
      ),
    ],
    // Mushroom's template card: its lines are templates, about the
    // entity picked above them.
    if (type == 'template') ...[
      template(
        'primary',
        l.nativeDashboardsPrimaryInfo,
        placeholder: "{{ states('sensor.temperature') }} °C",
      ),
      template('secondary', l.nativeDashboardsSecondaryInfo),
      refreshInterval(),
    ],
    // A popup's icon in its header, the name a link opens it by and how
    // long it stays open on its own.
    if (popup) ...[
      SettingRow(
        id: 'icon',
        kind: 'icon',
        title: l.intercomCallButtonIcon,
        value: textOf(card['icon']),
        placeholder: l.nativeDashboardsFromEntity,
        apply: (v) => set('icon', v),
      ),
      SettingRow(
        id: 'hash',
        kind: 'text',
        title: l.nativeDashboardsLink,
        value: '#${DashboardCard.fromJson(card, '').popupHash}',
        placeholder: '#kitchen',
        merge: true,
        apply: (v) {
          var text = '${v ?? ''}'.trim();
          if (text.startsWith('#')) text = text.substring(1);
          return set('hash', text.replaceAll(RegExp(r'\s+'), '-'));
        },
      ),
      SettingRow(
        id: 'auto_close',
        kind: 'step',
        title: l.nativeDashboardsCloseAfter,
        value: card['auto_close'] is num
            ? ((card['auto_close'] as num) / 1000).round()
            : 0,
        shown: card['auto_close'] is num && (card['auto_close'] as num) > 0
            ? '${((card['auto_close'] as num) / 1000).round()} s'
            : l.calendarIdleNever,
        min: 0,
        max: 600,
        step: 10,
        // Kept in milliseconds.
        apply: (v) =>
            set('auto_close', v is num && v > 0 ? v.round() * 1000 : null),
      ),
      // Its own place on the screen. With none it opens where Dashboard
      // settings put the dashboard's popups.
      ...popupLook.place,
      // Next to the card touched to open it, as a menu opens next to its
      // button. Its position is where it opens when nothing was touched.
      SettingRow(
        id: 'anchor',
        kind: 'switch',
        title: l.nativeDashboardsPopupAtTap,
        value: card['anchor'] == 'tap',
        apply: (v) => set('anchor', v == true ? 'tap' : null),
      ),
    ],
    // A Swipe card turns its pages on its own every few seconds when
    // asked, shows a dot for each page under them or in the heading above
    // it, and goes round from
    // its last page to its first when it loops.
    if (swipe) ...[
      SettingRow(
        id: 'autoplay',
        kind: 'step',
        title: l.nativeDashboardsAutoAdvance,
        value: card['autoplay'] is num ? (card['autoplay'] as num).round() : 0,
        shown: card['autoplay'] is num && (card['autoplay'] as num) > 0
            ? '${(card['autoplay'] as num).round()} s'
            : l.screensaverOff,
        min: 0,
        max: 60,
        apply: (v) => set('autoplay', v is num && v > 0 ? v.round() : null),
      ),
      SettingRow(
        id: 'dots_position',
        kind: 'select',
        title: l.nativeDashboardsPageDots,
        value: card['show_dots'] == false
            ? 'off'
            : parsed.wantsDotsInHeading
            ? 'heading'
            : 'below',
        options: [
          ('below', l.nativeDashboardsPageDotsBelow),
          ('heading', l.nativeDashboardsPageDotsHeading),
          ('off', l.screensaverOff),
        ],
        apply: (v) => withField(
          set('show_dots', v == 'off' ? false : null),
          'dots_position',
          v == 'heading' ? v : null,
        ),
      ),
      if (parsed.wantsDotsInHeading && !hasHeading)
        SettingRow(
          id: 'dots_position_note',
          kind: 'note',
          title: l.nativeDashboardsPageDotsNoHeading,
        ),
      toggle(
        'loop',
        l.nativeDashboardsLoopPages,
        on: card['loop'] == true,
        store: (v) => v ? true : null,
      ),
    ],
    // How many of a Grid card's cards stand side by side.
    if (type == 'grid')
      SettingRow(
        // Not `columns`, which is the row of the card's own width.
        id: 'grid_columns',
        kind: 'step',
        title: l.nativeDashboardsColumns,
        value: DashboardCard.fromJson(card, '').gridColumns,
        min: 1,
        max: gridColumnsMost,
        // Three is Home Assistant's default, left out.
        apply: (v) => set('columns', v == gridColumnsDefault ? null : v),
      ),
    // Each cell as tall as it is wide.
    if (type == 'grid')
      toggle(
        'square',
        l.nativeDashboardsGridSquare,
        on: card['square'] == true,
        store: (v) => v ? true : null,
      ),
    // Where a Tabs card's row of tabs stands when it leaves room.
    if (tabs)
      SettingRow(
        id: 'alignment',
        kind: 'choice',
        title: l.nativeDashboardsAlignment,
        value: switch (card['alignment']) {
          'center' => 'center',
          'end' => 'end',
          _ => 'start',
        },
        options: [
          ('start', l.nativeDashboardsAlignLeft),
          ('center', l.nativeDashboardsAlignCenter),
          ('end', l.nativeDashboardsAlignRight),
        ],
        apply: (v) => set('alignment', v == 'start' ? null : v),
      ),
    // A Tabs card opens on its first tab unless another is picked.
    if (tabs && card['cards'] is List && (card['cards'] as List).length > 1)
      SettingRow(
        id: 'default_tab',
        kind: 'select',
        title: l.nativeDashboardsDefaultTab,
        value: '${card['default_tab'] is int ? card['default_tab'] : 0}',
        options: [
          for (final (i, c) in (card['cards'] as List).indexed)
            if (c is Map) ('$i', tabLabel(c.cast<String, Object?>(), i)),
        ],
        apply: (v) {
          final i = int.tryParse('$v') ?? 0;
          return set('default_tab', i == 0 ? null : i);
        },
      ),
  ];

  final appearance = <SettingRow>[
    if (type == 'separator')
      ...() {
        final space = card['separator_style'] == 'space';
        final vertical = card['orientation'] == 'vertical';
        num at(String key, num fallback) =>
            card[key] is num ? card[key] as num : fallback;
        return [
          SettingRow(
            id: 'separator_style',
            kind: 'choice',
            title: l.nativeDashboardsHeadingStyle,
            value: space ? 'space' : 'line',
            options: [
              ('line', l.nativeDashboardsSeparatorLine),
              ('space', l.nativeDashboardsSeparatorSpace),
            ],
            apply: (v) => set('separator_style', v == 'space' ? 'space' : null),
          ),
          if (space)
            SettingRow(
              id: 'height',
              kind: 'step',
              title: l.nativeDashboardsHeight,
              value: at('height', 24).round(),
              shown: '${at('height', 24).round()} px',
              min: 4,
              max: 200,
              step: 4,
              apply: (v) => set('height', v == 24 ? null : v),
            )
          else ...[
            // Across the section, or down the middle of the card, as
            // between two cards of a horizontal stack.
            SettingRow(
              id: 'orientation',
              kind: 'choice',
              title: l.nativeDashboardsLayout,
              value: vertical ? 'vertical' : 'horizontal',
              options: [
                ('horizontal', l.nativeDashboardsHorizontal),
                ('vertical', l.nativeDashboardsVertical),
              ],
              apply: (v) =>
                  set('orientation', v == 'vertical' ? 'vertical' : null),
            ),
            if (!vertical) ...[
              SettingRow(
                id: 'name',
                kind: 'text',
                title: l.calendarEditName,
                value: '${card['name'] ?? ''}',
                merge: true,
                apply: (v) => set('name', '${v ?? ''}'.trim()),
              ),
              SettingRow(
                id: 'icon',
                kind: 'icon',
                title: l.intercomCallButtonIcon,
                value: textOf(card['icon']),
                apply: (v) => set('icon', v),
              ),
              if ('${card['name'] ?? ''}'.trim().isNotEmpty ||
                  card['icon'] is String)
                SettingRow(
                  id: 'alignment',
                  kind: 'choice',
                  title: l.nativeDashboardsAlignment,
                  value: switch (card['alignment']) {
                    'center' => 'center',
                    'end' => 'end',
                    _ => 'start',
                  },
                  options: [
                    ('start', l.nativeDashboardsAlignLeft),
                    ('center', l.nativeDashboardsAlignCenter),
                    ('end', l.nativeDashboardsAlignRight),
                  ],
                  apply: (v) => set('alignment', v == 'start' ? null : v),
                ),
            ],
            SettingRow(
              id: 'line_style',
              kind: 'choice',
              title: l.nativeDashboardsLineStyle,
              value: switch (card['line_style']) {
                'dashed' => 'dashed',
                'dotted' => 'dotted',
                _ => 'solid',
              },
              options: [
                ('solid', l.nativeDashboardsLineSolid),
                ('dashed', l.nativeDashboardsLineDashed),
                ('dotted', l.nativeDashboardsLineDotted),
              ],
              apply: (v) => set('line_style', v == 'solid' ? null : v),
            ),
            SettingRow(
              id: 'thickness',
              kind: 'step',
              title: l.nativeDashboardsThickness,
              value: at('thickness', 1).round(),
              shown: '${at('thickness', 1).round()} px',
              min: 1,
              max: 8,
              apply: (v) => set('thickness', v == 1 ? null : v),
            ),
            SettingRow(
              id: 'color',
              kind: 'color',
              title: l.nativeDashboardsLineColor,
              value: textOf(card['color']),
              apply: (v) => set('color', v),
            ),
            SettingRow(
              id: 'spacing',
              kind: 'step',
              title: l.nativeDashboardsSpacing,
              value: at('spacing', 8).round(),
              shown: '${at('spacing', 8).round()} px',
              min: 0,
              max: 64,
              step: 2,
              apply: (v) => set('spacing', v == 8 ? null : v),
            ),
          ],
        ];
      }()
    else if (type == 'pill')
      ...() {
        final kind = card['button_type'] is String
            ? '${card['button_type']}'
            : 'switch';
        final slider = kind == 'slider';
        // The entity's domain decides what a slider sets: a number of any
        // other kind takes its range from Min and Max, and so does a media
        // player's volume, in percent.
        final domain = '${card['entity'] ?? ''}'.split('.').first;
        final ranged = !const {'light', 'cover', 'fan'}.contains(domain);
        final volume = domain == 'media_player';
        return [
          SettingRow(
            id: 'button_type',
            kind: 'choice',
            title: l.cameraStreamsType,
            value: const ['switch', 'slider', 'state', 'name'].contains(kind)
                ? kind
                : 'switch',
            options: [
              ('switch', l.nativeDashboardsPillSwitch),
              ('slider', l.nativeDashboardsPillSlider),
              ('state', l.nativeDashboardsInfoState),
              ('name', l.calendarEditName),
            ],
            apply: (v) => set('button_type', v == 'switch' ? null : v),
          ),
          SettingRow(
            id: 'icon',
            kind: 'icon',
            title: l.intercomCallButtonIcon,
            value: textOf(card['icon']),
            placeholder: l.nativeDashboardsFromEntity,
            apply: (v) => set('icon', v),
          ),
          SettingRow(
            id: 'color',
            kind: 'color',
            title: l.calendarEditColor,
            value: textOf(card['color']),
            apply: (v) => set('color', v),
          ),
          // Its show_name, show_icon, show_state and
          // show_last_changed.
          SettingRow(
            id: 'pill_show',
            kind: 'chips',
            title: l.nativeDashboardsShow,
            value: [
              if (card['show_name'] != false) 'name',
              if (card['show_icon'] != false) 'icon',
              if ((card['show_state'] ?? (kind != 'name')) == true) 'state',
              if (card['show_last_changed'] == true) 'last_changed',
            ],
            options: [
              ('name', l.calendarEditName),
              ('icon', l.intercomCallButtonIcon),
              ('state', l.nativeDashboardsInfoState),
              ('last_changed', l.nativeDashboardsInfoLastChanged),
            ],
            apply: (v) {
              final on = {if (v is List) ...v.map((e) => '$e')};
              var next = withField(
                card,
                'show_name',
                on.contains('name') ? null : false,
              );
              next = withField(
                next,
                'show_icon',
                on.contains('icon') ? null : false,
              );
              next = withField(
                next,
                'show_state',
                on.contains('state') == (kind != 'name')
                    ? null
                    : on.contains('state'),
              );
              return withField(
                next,
                'show_last_changed',
                on.contains('last_changed') ? true : null,
              );
            },
          ),
          if (slider) ...[
            if (ranged) ...[
              numberField(
                'min_value',
                l.nativeDashboardsGraphMin,
                placeholder: volume ? '0' : null,
              ),
              numberField(
                'max_value',
                l.nativeDashboardsGraphMax,
                placeholder: volume ? '100' : null,
              ),
            ],
            if (domain == 'light')
              toggle(
                'allow_light_slider_to_0',
                l.nativeDashboardsSlideToOff,
                on: card['allow_light_slider_to_0'] == true,
                store: (v) => v ? true : null,
              ),
          ],
        ];
      }()
    else if (type == 'clock-weather')
      ...() {
        // The clock's format as clock-weather-card's time_format, the
        // device's until set, and the weather now under it.
        final on24 = switch ('${card['time_format'] ?? ''}') {
          '24' => true,
          '12' => false,
          _ => h24,
        };
        // clock-weather-card's hide_clock, and hide_weather of ours for
        // the weather now, each over its own settings.
        final clock = card['hide_clock'] != true;
        final weather = card['hide_weather'] != true;
        return [
          if (clock || weather)
            toggle(
              'weather_scene',
              l.nativeDashboardsWeatherScene,
              on: card['weather_scene'] == true,
              store: (v) => v ? true : null,
            ),
          if ((clock || weather) && card['weather_scene'] == true)
            toggle(
              'weather_scene_animation',
              l.nativeDashboardsWeatherSceneAnimate,
              on: card['weather_scene_animation'] != false,
              store: (v) => v ? null : false,
              parent: 'weather_scene',
            ),
          toggle(
            'hide_clock',
            l.nativeDashboardsShowClock,
            on: clock,
            store: (v) => v ? null : true,
          ),
          if (clock) ...[
            toggle(
              'time_format',
              l.settingScreensaverClock24hTitle,
              on: on24,
              store: (v) => v ? '24' : '12',
              parent: 'hide_clock',
            ),
            if (!on24)
              toggle(
                'hide_am_pm',
                l.settingScreensaverClockAmPmTitle,
                on: card['hide_am_pm'] != true,
                store: (v) => v ? null : true,
                parent: 'hide_clock',
              ),
            // Seconds after the minutes, small and high, as the Digital
            // clock's show_seconds.
            toggle(
              'show_seconds',
              l.settingScreensaverClockSecondsTitle,
              on: card['show_seconds'] == true,
              store: (v) => v ? true : null,
              parent: 'hide_clock',
            ),
          ],
          toggle(
            'hide_weather',
            l.nativeDashboardsShowWeather,
            on: weather,
            store: (v) => v ? null : true,
          ),
          // Under the clock: without it the weather says itself, as it
          // does over a weather scene.
          if (weather && clock && card['weather_scene'] != true)
            toggle(
              'show_current',
              l.nativeDashboardsShowCurrentWeather,
              on: card['show_current'] == true,
              store: (v) => v ? true : null,
              parent: 'hide_weather',
            ),
        ];
      }()
    else if (type == 'markdown') ...[
      // Home Assistant's text_only: the text alone, on no card.
      toggle(
        'text_only',
        l.nativeDashboardsShowCardBackground,
        on: card['text_only'] != true,
        store: (v) => v ? null : true,
      ),
    ] else if (type == 'template') ...[
      template('icon', l.intercomCallButtonIcon, placeholder: 'mdi:home'),
      template('icon_color', l.nativeDashboardsIconColor, placeholder: 'amber'),
      template(
        'picture',
        l.nativeDashboardsPicture,
        placeholder: "{{ state_attr('person.you', 'entity_picture') }}",
      ),
      template(
        'badge_icon',
        l.nativeDashboardsBadgeIcon,
        placeholder: 'mdi:alert',
      ),
      template('badge_color', l.nativeDashboardsBadgeColor, placeholder: 'red'),
      SettingRow(
        id: 'layout',
        kind: 'choice',
        title: l.nativeDashboardsLayout,
        value: card['layout'] == 'vertical' ? 'vertical' : 'horizontal',
        options: [
          ('horizontal', l.nativeDashboardsHorizontal),
          ('vertical', l.nativeDashboardsVertical),
        ],
        apply: (v) {
          final vertical = v == 'vertical';
          final next = set('layout', vertical ? 'vertical' : null);
          if (vertical && (card['grid_options'] as Map?)?['rows'] == 1) {
            return withContentHeight(next, parsed.grid.columns);
          }
          return next;
        },
      ),
      toggle(
        'multiline_secondary',
        l.nativeDashboardsWrapSecondaryInfo,
        on: card['multiline_secondary'] == true,
        store: (v) => v ? true : null,
      ),
    ] else if (type == 'clock') ...[
      // Home Assistant's Clock card: clock_size, show_seconds and
      // time_format, and the date under it. Both can be written in a
      // pattern of their own (#2116).
      SettingRow(
        id: 'clock_size',
        kind: 'choice',
        title: l.nativeDashboardsClockSize,
        value: switch (card['clock_size']) {
          'small' => 'small',
          'large' => 'large',
          _ => 'medium',
        },
        options: [
          ('small', l.nativeDashboardsSmall),
          ('medium', l.nativeDashboardsMedium),
          ('large', l.nativeDashboardsLarge),
        ],
        apply: (v) => set('clock_size', v == 'medium' ? null : v),
      ),
      // The time as it reads at five past four in the afternoon, so 12
      // hours and 24 are told apart at any time of day.
      ...() {
        final format = clockCardTimeFormat(card, h24: h24);
        final sample = DateTime(2026, 1, 1, 16, 5, 9);
        String time(Map<String, Object?> config) {
          final (digits, amPm) = clockCardTime(config, sample, h24: h24);
          return amPm == null ? digits : '$digits $amPm';
        }

        return [
          SettingRow(
            id: 'time_format',
            kind: 'select',
            title: l.nativeDashboardsTimeFormat,
            // 12 hours with no AM or PM is a choice of its own here and
            // clock-weather-card's hide_am_pm in the card.
            value: format == '12' && card['hide_am_pm'] == true
                ? '12_plain'
                : format,
            options: [
              ('24', time(const {'time_format': '24'})),
              ('12', time(const {'time_format': '12'})),
              (
                '12_plain',
                time(const {'time_format': '12', 'hide_am_pm': true}),
              ),
              ('custom', l.nativeDashboardsFormatCustom),
            ],
            apply: (v) {
              var next = set('time_format', v == '12_plain' ? '12' : v);
              next = withField(
                next,
                'hide_am_pm',
                v == '12_plain' ? true : null,
              );
              return v == 'custom'
                  ? next
                  : withField(next, 'time_pattern', null);
            },
          ),
          if (format == 'custom') ...[
            pattern(
              'time_pattern',
              l.nativeDashboardsTimePattern,
              placeholder: clockTimePatternDefault(h24: h24),
              parent: 'time_format',
            ),
            letters(
              'time_pattern',
              const ['HH', 'h', 'mm', 'ss', 'a'],
              sample,
              parent: 'time_format',
            ),
          ] else
            toggle(
              'show_seconds',
              l.settingScreensaverClockSecondsTitle,
              on: card['show_seconds'] == true,
              store: (v) => v ? true : null,
            ),
        ];
      }(),
      toggle(
        'show_date',
        l.settingScreensaverClockDateTitle,
        on: card['show_date'] == true,
        store: (v) => v ? true : null,
      ),
      // How the date reads, each choice named by today's date (#2116).
      if (card['show_date'] == true)
        ...() {
          final now = DateTime.now();
          final format = clockCardDateFormat(card);
          return [
            SettingRow(
              id: 'date_format',
              kind: 'select',
              title: l.nativeDashboardsDateFormat,
              value: format,
              options: [
                for (final f in const [
                  'full',
                  'short',
                  'numeric',
                  'numeric_year',
                ])
                  (f, clockCardDate({'date_format': f}, now)),
                ('custom', l.nativeDashboardsFormatCustom),
              ],
              parent: 'show_date',
              apply: (v) {
                final next = set('date_format', v == 'full' ? null : v);
                return v == 'custom'
                    ? next
                    : withField(next, 'date_pattern', null);
              },
            ),
            if (format == 'custom') ...[
              pattern(
                'date_pattern',
                l.nativeDashboardsDatePattern,
                placeholder: clockDatePatternDefault,
                parent: 'show_date',
              ),
              letters(
                'date_pattern',
                const ['EEE', 'EEEE', 'd', 'MMM', 'MMMM', 'MM', 'yyyy'],
                now,
                parent: 'show_date',
              ),
            ],
          ];
        }(),
      // The title, the time and the date at the card's left or right
      // edge, centered until set (#1884).
      SettingRow(
        id: 'alignment',
        kind: 'choice',
        title: l.nativeDashboardsAlignment,
        value: switch (card['alignment']) {
          'start' => 'start',
          'end' => 'end',
          _ => 'center',
        },
        options: [
          ('start', l.nativeDashboardsAlignLeft),
          ('center', l.nativeDashboardsAlignCenter),
          ('end', l.nativeDashboardsAlignRight),
        ],
        apply: (v) => set('alignment', v == 'center' ? null : v),
      ),
      // The Clock screensaver's fonts and weights. Default is the skin's
      // font and a light time, and writes nothing (#2055).
      SettingRow(
        id: 'font',
        kind: 'select',
        title: l.settingScreensaverClockFontTitle,
        value: clockCardFont(card) ?? 'default',
        options: [
          ('default', l.screensaverFontDefault),
          for (final font in defs.fontFamilyOptions)
            (font, defs.fontFamilyLabels[font] ?? font),
        ],
        apply: (v) => set('font', v == 'default' ? null : v),
      ),
      SettingRow(
        id: 'font_weight',
        kind: 'select',
        title: l.settingScreensaverClockFontWeightTitle,
        value: switch (card['font_weight']) {
          'light' => 'light',
          'regular' => 'regular',
          'medium' => 'medium',
          'bold' => 'bold',
          'black' => 'black',
          _ => 'default',
        },
        options: [
          ('default', l.screensaverFontDefault),
          ('light', l.screensaverFontLight),
          ('regular', l.screensaverFontRegular),
          ('medium', l.screensaverFontMedium),
          ('bold', l.screensaverFontBold),
          ('black', l.screensaverFontBlack),
        ],
        apply: (v) => set('font_weight', v == 'default' ? null : v),
      ),
    ] else if (type == 'timers') ...[
      // How each timer shows what it has left, in rows or tiles.
      SettingRow(
        id: 'style',
        kind: 'choice',
        title: l.nativeDashboardsHeadingStyle,
        value: timersStyleOf(card),
        options: [
          ('bar', l.nativeDashboardsGaugeBar),
          ('fill', l.nativeDashboardsFill),
          ('ring', l.nativeDashboardsGaugeRing),
          ('flip', l.screensaverStyleFlip),
        ],
        apply: (v) => set('style', v == 'bar' ? null : v),
      ),
      SettingRow(
        id: 'layout',
        kind: 'choice',
        title: l.nativeDashboardsLayout,
        value: timersVertical(card) ? 'vertical' : 'horizontal',
        options: [
          ('horizontal', l.nativeDashboardsHorizontal),
          ('vertical', l.nativeDashboardsVertical),
        ],
        apply: (v) => set('layout', v == 'vertical' ? v : null),
      ),
      // The plus sets a timer of any length on the card, with buttons
      // that add time or a keypad.
      SettingRow(
        id: 'timer_input',
        kind: 'choice',
        title: l.nativeDashboardsTimerInput,
        value: timersKeypad(card) ? 'keypad' : 'buttons',
        options: [
          ('buttons', l.nativeDashboardsCoverButtons),
          ('keypad', l.nativeDashboardsTimerKeypad),
        ],
        apply: (v) => set('timer_input', v == 'keypad' ? v : null),
      ),
      // The lengths a tap starts, under the timers.
      SettingRow(
        id: 'quick_timers',
        kind: 'chips',
        title: l.nativeDashboardsQuickTimers,
        value: [
          for (final m in quickTimersOf(DashboardCard.fromJson(card, ''))) '$m',
        ],
        options: [
          for (final m in quickTimerChoices) ('$m', quickTimerLabel(l, m)),
        ],
        apply: (v) {
          final picked = {
            if (v is List)
              for (final e in v)
                if (int.tryParse('$e') case final m?) m,
          }.toList()..sort();
          // None is kept as false: an empty list would read as unset.
          return set(
            'quick_timers',
            picked.isEmpty
                ? false
                : listEquals(picked, defaultQuickTimers)
                ? null
                : picked,
          );
        },
      ),
    ] else if (type == 'time-alarm') ...[
      // How the card shows the alarms.
      SettingRow(
        id: 'layout',
        kind: 'select',
        title: l.nativeDashboardsLayout,
        value: alarmLayoutOf(card),
        options: [
          ('list', l.todoLayoutList),
          ('tiles', l.nativeDashboardsAlarmTiles),
          ('next', l.alarmsNextWidget),
          ('ring', l.nativeDashboardsGaugeRing),
          ('flip', l.screensaverStyleFlip),
          ('week', l.calendarViewWeek),
          ('compact', l.mediaCompact),
        ],
        apply: (v) => set('layout', v == 'list' ? null : v),
      ),
      // All of them until a count is picked. A line counts the rest.
      if (alarmCardListing.contains(alarmLayoutOf(card)))
        SettingRow(
          id: 'alarms',
          kind: 'select',
          title: l.nativeDashboardsAlarmCount,
          value: '${alarmCountOf(card) ?? 'all'}',
          options: [
            ('all', l.entityPickerAll),
            for (var i = 1; i <= 12; i++) ('$i', '$i'),
          ],
          apply: (v) => set('alarms', int.tryParse('$v')),
        ),
      if (const {'list', 'tiles'}.contains(alarmLayoutOf(card)))
        toggle(
          'show_off',
          l.nativeDashboardsAlarmShowOff,
          on: alarmShowsOff(card),
          store: (v) => v ? null : false,
        ),
      // The plus sets an alarm on the card, on a wheel or a keypad. One
      // row has no plus.
      if (alarmLayoutOf(card) != 'compact')
        SettingRow(
          id: 'alarm_input',
          kind: 'choice',
          title: l.nativeDashboardsAlarmInput,
          value: alarmKeypad(card) ? 'keypad' : 'wheel',
          options: [
            ('wheel', l.nativeDashboardsAlarmWheel),
            ('keypad', l.nativeDashboardsTimerKeypad),
          ],
          apply: (v) => set('alarm_input', v == 'keypad' ? v : null),
        ),
      if (alarmCardSkipping.contains(alarmLayoutOf(card)))
        toggle(
          'show_skip',
          l.settingAlarmsSkipMinutesTitle,
          on: alarmShowsSkip(card),
          store: (v) => v ? null : false,
        ),
      // The skin's accent until one is picked.
      SettingRow(
        id: 'color',
        kind: 'color',
        title: l.settingLedVoiceAccentColorTitle,
        value: textOf(card['color']),
        apply: (v) => set('color', v),
      ),
    ] else if (type == 'mini-media-player') ...[
      // The player with its controls, or only the artwork and the words.
      SettingRow(
        id: 'layout',
        kind: 'select',
        title: l.nativeDashboardsLayout,
        value: miniPlayerLayoutOf(card) ?? 'standard',
        options: [
          ('standard', l.nativeDashboardsPlayerStandard),
          ('cover', l.nativeDashboardsPlayerCover),
          ('poster', l.nativeDashboardsPlayerPoster),
        ],
        apply: (v) => set('layout', v == 'standard' ? null : v),
      ),
      if (miniPlayerLayoutOf(card) == null) ...[
        // The artwork always shows beside the track. mini-media-player's
        // artwork: cover lays it behind the whole card as well.
        toggle(
          'artwork',
          l.nativeDashboardsShowArtworkBackground,
          on: card['artwork'] == 'cover',
          store: (v) => v ? 'cover' : null,
        ),
        toggle(
          'show_controls',
          l.nativeDashboardsShowControls,
          on: card['show_controls'] != false,
          store: (v) => v ? null : false,
        ),
        if (card['show_controls'] != false) ...[
          toggle(
            'show_volume',
            l.mediaShowVolume,
            on: card['show_volume'] != false,
            store: (v) => v ? null : false,
          ),
          // The library plays on the kiosk's player, so a Home Assistant
          // media player's card has no way into it.
          if (textOf(card['entity']) == null)
            toggle(
              'show_library',
              l.nativeDashboardsLibraryButton,
              on: card['show_library'] != false,
              store: (v) => v ? null : false,
            ),
        ],
      ],
      // The button that lists a Home Assistant media player's sources,
      // where it has some. The kiosk's own player has none.
      if (textOf(card['entity']) != null)
        toggle(
          'show_source',
          l.nativeDashboardsSourceButton,
          on: card['show_source'] == true,
          store: (v) => v ? true : null,
        ),
      // A Home Assistant media player's power button, where it can be
      // turned on or off. The kiosk's own player has no power to switch.
      // Over the artwork of the other layouts it is one to ask for.
      if (textOf(card['entity']) != null)
        toggle(
          'show_power',
          l.nativeDashboardsPowerButton,
          on: miniPlayerLayoutOf(card) == null
              ? card['show_power'] != false
              : card['show_power'] == true,
          store: miniPlayerLayoutOf(card) == null
              ? (v) => v ? null : false
              : (v) => v ? true : null,
        ),
    ] else if (type == 'calendar') ...[
      // How the card lays its events out.
      SettingRow(
        id: 'layout',
        kind: 'select',
        title: l.nativeDashboardsLayout,
        value: calendarLayoutOf(card),
        options: [
          ('agenda', l.nativeDashboardsCalendarAgenda),
          ('up-next', l.calendarUpNext),
          ('week', l.nativeDashboardsCalendarWeekStrip),
          ('compact', l.mediaCompact),
        ],
        // A count of events kept for one layout is not another's.
        apply: (v) =>
            withField(set('layout', v == 'agenda' ? null : v), 'events', null),
      ),
      // The calendars of Settings > Calendar the card keeps to: all of
      // them until some are taken out.
      if (manager?.calendar?.calendars case final calendars?
          when calendars.isNotEmpty)
        SettingRow(
          id: 'calendars',
          kind: 'chips',
          title: l.calendarCalendarsSection,
          value: calendarPickOf(card) ?? [for (final c in calendars) c.entity],
          options: [
            for (final c in calendars)
              (c.entity, c.name.isEmpty ? c.entity : c.name),
          ],
          apply: (v) {
            final picked = {if (v is List) ...v.map((e) => '$e')};
            final kept = [
              for (final c in calendars)
                if (picked.contains(c.entity)) c.entity,
            ];
            // All of them, or none, is every calendar.
            return set(
              'calendars',
              kept.isEmpty || kept.length == calendars.length ? null : kept,
            );
          },
        ),
      if (calendarLayoutOf(card) == 'agenda')
        SettingRow(
          id: 'days',
          kind: 'step',
          title: l.nativeDashboardsCalendarDays,
          value: calendarDaysOf(card),
          min: 1,
          max: 7,
          apply: (v) => set('days', v == 3 ? null : v),
        ),
      if (calendarLayoutOf(card) != 'compact') ...[
        SettingRow(
          id: 'events',
          kind: 'step',
          title: l.nativeDashboardsCalendarEvents,
          value: calendarEventsOf(card),
          min: 1,
          max: 12,
          apply: (v) => set(
            'events',
            v == calendarDefaultEvents(calendarLayoutOf(card)) ? null : v,
          ),
        ),
        toggle(
          'show_location',
          l.calendarFieldLocation,
          on: calendarShowsLocation(card),
          store: (v) => v ? null : false,
        ),
      ],
    ] else if (type == 'todo') ...[
      // How the card lays the lists out.
      SettingRow(
        id: 'layout',
        kind: 'select',
        title: l.nativeDashboardsLayout,
        value: todoLayoutOf(card),
        options: [
          ('list', l.todoLayoutList),
          ('chips', l.todoLayoutChips),
          ('today', l.todoToday),
          ('lists', l.todoLists),
          ('compact', l.mediaCompact),
          ('count', l.todoLayoutCount),
        ],
        // A count of items kept for one layout is not another's.
        apply: (v) =>
            withField(set('layout', v == 'list' ? null : v), 'items', null),
      ),
      // The pick of lists Today and Lists keep to: all of them until some
      // are taken out. The one list of the other layouts is under General.
      if (manager?.todo?.lists case final lists? when lists.isNotEmpty)
        if (!todoCardOneList.contains(todoLayoutOf(card)))
          SettingRow(
            id: 'lists',
            kind: 'chips',
            title: l.todoLists,
            value: todoPickOf(card) ?? [for (final list in lists) list.entity],
            options: [for (final list in lists) (list.entity, list.name)],
            apply: (v) {
              final picked = {if (v is List) ...v.map((e) => '$e')};
              final kept = [
                for (final list in lists)
                  if (picked.contains(list.entity)) list.entity,
              ];
              // All of them, or none, is every list.
              return set(
                'lists',
                kept.isEmpty || kept.length == lists.length ? null : kept,
              );
            },
          ),
      // The lists a List or Chips card adds to its own: with any picked the
      // card has a chip for each and draws the one tapped.
      if (manager?.todo?.lists case final lists? when lists.length > 1)
        if (todoCardSwitching.contains(todoLayoutOf(card)))
          SettingRow(
            id: 'more_lists',
            kind: 'chips',
            title: l.todoCardMoreLists,
            value: [
              for (final id in todoMoreOf(card))
                if (id != todoEntityOf(card)) id,
            ],
            options: [
              for (final list in lists)
                if (list.entity != todoEntityOf(card)) (list.entity, list.name),
            ],
            apply: (v) {
              final picked = {if (v is List) ...v.map((e) => '$e')};
              final kept = [
                for (final list in lists)
                  if (picked.contains(list.entity) &&
                      list.entity != todoEntityOf(card))
                    list.entity,
              ];
              return set('more_lists', kept.isEmpty ? null : kept);
            },
          ),
      if (const {'list', 'chips', 'today'}.contains(todoLayoutOf(card)))
        SettingRow(
          id: 'items',
          kind: 'step',
          title: l.todoCardItems,
          value: todoItemsOf(card),
          min: 1,
          max: 30,
          apply: (v) => set(
            'items',
            v == todoDefaultItems(todoLayoutOf(card)) ? null : v,
          ),
        ),
      if (todoLayoutOf(card) == 'list') ...[
        toggle(
          'show_completed',
          l.todoCardCompleted,
          on: todoShowsCompleted(card),
          store: (v) => v ? true : null,
        ),
        toggle(
          'show_due',
          l.todoCardDue,
          on: todoShowsDue(card),
          store: (v) => v ? null : false,
        ),
      ],
      if (const {'list', 'chips'}.contains(todoLayoutOf(card)))
        toggle(
          'add_button',
          l.todoCardAdd,
          on: todoShowsAdd(card),
          store: (v) => v ? null : false,
        ),
      if (const {'list', 'chips', 'today'}.contains(todoLayoutOf(card)))
        toggle(
          'confirm',
          l.todoCardConfirm,
          on: todoConfirms(card),
          store: (v) => v ? true : null,
        ),
    ] else if (type == 'profile-switcher') ...[
      SettingRow(
        id: 'layout',
        kind: 'select',
        title: l.nativeDashboardsLayout,
        value: profileSwitcherLayoutOf(card),
        options: [
          ('compact', l.mediaCompact),
          ('chips', usersMsg(context, 'usersCardLayoutChips', 'User chips')),
        ],
        apply: (v) => set('layout', v == 'compact' ? null : v),
      ),
      toggle(
        'show_role',
        usersMsg(context, 'usersCardShowRole', 'Show role'),
        on: profileSwitcherShowsRole(card),
        store: (v) => v ? true : null,
      ),
    ] else if (type == 'energy-flow') ...[
      // The diagram, the same readings as rows, or one row of the grid.
      SettingRow(
        id: 'layout',
        kind: 'select',
        title: l.nativeDashboardsLayout,
        value: energyLayoutOf(card),
        options: [
          ('flow', l.nativeDashboardsEnergyLayoutFlow),
          ('list', l.nativeDashboardsEnergyLayoutList),
          ('compact', l.mediaCompact),
        ],
        apply: (v) => set('layout', v == 'flow' ? null : v),
      ),
      // The card's own sensors, or the sources of Home Assistant's Energy
      // settings, which always add up a period.
      SettingRow(
        id: 'source',
        kind: 'select',
        title: l.nativeDashboardsEnergySensors,
        value: energySourceOf(card),
        options: [
          ('card', l.nativeDashboardsEnergySourceCard),
          ('energy', l.nativeDashboardsEnergySourceEnergy),
        ],
        apply: (v) => set('source', v == 'energy' ? 'energy' : null),
      ),
      // What each sensor reads now, or what energy sensors counted over
      // a period, as Home Assistant's energy distribution card shows.
      SettingRow(
        id: 'period',
        kind: 'select',
        title: l.nativeDashboardsStatisticPeriod,
        value: energyPeriodName(card),
        options: [
          if (energySourceOf(card) == 'card')
            ('now', l.nativeDashboardsEnergyPeriodNow),
          ('today', l.calendarToday),
          ('yesterday', l.nativeDashboardsPeriodYesterday),
          ('this_week', l.nativeDashboardsPeriodThisWeek),
          ('last_week', l.nativeDashboardsPeriodLastWeek),
          ('this_month', l.nativeDashboardsPeriodThisMonth),
          ('last_month', l.nativeDashboardsPeriodLastMonth),
          ('this_year', l.nativeDashboardsPeriodThisYear),
          ('last_year', l.nativeDashboardsPeriodLastYear),
          if (energyPeriodName(card) == 'custom')
            ('custom', l.calendarColorCustom),
        ],
        apply: (v) => switch (v) {
          'custom' => card,
          'now' => set('period', null),
          _ => set('period', statisticPeriodOf('$v')),
        },
      ),
      SettingRow(
        id: 'period.note',
        kind: 'note',
        title: energySourceOf(card) == 'energy'
            ? l.nativeDashboardsEnergySourceNote
            : l.nativeDashboardsEnergyPeriodNote,
      ),
    ] else if (type == 'thermostat') ...[
      // A row with the target between minus and plus, as Mushroom's
      // climate card, in place of the dial.
      toggle(
        'layout',
        l.nativeDashboardsCompactStyle,
        on: card['layout'] == 'compact',
        store: (v) => v ? 'compact' : null,
      ),
    ] else if (type == 'glance') ...[
      toggle(
        'show_name',
        l.nativeDashboardsShowName,
        on: card['show_name'] != false,
        store: (v) => v ? null : false,
      ),
      toggle(
        'show_icon',
        l.screensaverOverlayShowIcon,
        on: card['show_icon'] != false,
        store: (v) => v ? null : false,
      ),
      toggle(
        'show_state',
        l.nativeDashboardsShowState,
        on: card['show_state'] != false,
        store: (v) => v ? null : false,
      ),
      // Its own id: 'columns' is the card's width under Size, and the
      // remote admin finds a row by its id.
      SettingRow(
        id: 'entity_columns',
        kind: 'step',
        title: l.nativeDashboardsColumns,
        value: card['columns'] is int
            ? card['columns']
            : DashboardCard.fromJson(card, '').entityRows.length.clamp(1, 5),
        min: 1,
        max: 8,
        apply: (v) => set('columns', v),
      ),
    ] else if (type == 'badges') ...[
      // On while the state is hidden until it is set, as the badges
      // draw. What is picked here is kept either way, so the name stays
      // off with the state off too.
      toggle(
        'show_name',
        l.nativeDashboardsShowName,
        on: badgeShowsName(card),
        store: (v) => v,
      ),
      toggle(
        'show_icon',
        l.screensaverOverlayShowIcon,
        on: card['show_icon'] != false,
        store: (v) => v ? null : false,
      ),
      // A person's photo in place of the icon.
      toggle(
        'show_entity_picture',
        l.nativeDashboardsShowEntityPicture,
        on: card['show_entity_picture'] == true,
        store: (v) => v ? true : null,
      ),
      toggle(
        'show_state',
        l.nativeDashboardsShowState,
        on: card['show_state'] != false,
        store: (v) => v ? null : false,
      ),
      // Off, each badge is its icon and its text with no chip.
      toggle(
        'show_background',
        l.nativeDashboardsShowBadgeBackground,
        on: badgesShowBackground(card),
        store: (v) => v ? null : false,
      ),
      SettingRow(
        id: 'alignment',
        kind: 'choice',
        title: l.nativeDashboardsAlignment,
        value: switch (card['alignment']) {
          'start' => 'start',
          'end' => 'end',
          _ => 'center',
        },
        options: [
          ('start', l.nativeDashboardsAlignLeft),
          ('center', l.nativeDashboardsAlignCenter),
          ('end', l.nativeDashboardsAlignRight),
        ],
        apply: (v) => set('alignment', v == 'center' ? null : v),
      ),
    ] else if (type == 'picture') ...[
      // Its entity's name, state and last update across the picture's foot.
      if (textOf(card['entity']) != null) ...[
        toggle(
          'show_name',
          l.nativeDashboardsShowName,
          on: card['show_name'] != false,
          store: (v) => v ? null : false,
        ),
        toggle(
          'show_state',
          l.nativeDashboardsShowState,
          on: card['show_state'] != false,
          store: (v) => v ? null : false,
        ),
        toggle(
          'show_last_updated',
          l.nativeDashboardsShowLastUpdated,
          on: card['show_last_updated'] == true,
          store: (v) => v ? true : null,
        ),
      ],
      SettingRow(
        id: 'fit_mode',
        kind: 'choice',
        title: l.nativeDashboardsFit,
        value: switch (card['fit_mode']) {
          'contain' => 'contain',
          'fill' => 'fill',
          _ => 'cover',
        },
        options: [
          ('cover', l.nativeDashboardsFitCover),
          ('contain', l.nativeDashboardsFitContain),
          ('fill', l.nativeDashboardsFitFill),
        ],
        apply: (v) => set('fit_mode', v == 'cover' ? null : v),
      ),
    ] else if (type == 'navigation') ...[
      toggle(
        'show_name',
        l.nativeDashboardsShowName,
        on: card['show_name'] != false,
        store: (v) => v ? null : false,
      ),
      SettingRow(
        id: 'icon_size',
        kind: 'step',
        title: l.nativeDashboardsIconSize,
        value: number('icon_size', 24),
        shown: '${number('icon_size', 24)} px',
        min: 12,
        max: 64,
        step: 2,
        apply: (v) => set('icon_size', v == 24 ? null : v),
      ),
    ] else if (type == 'map') ...[
      // Home Assistant's OpenStreetMap map as it is, dark, gray or muted,
      // as the skin by default, or a tile server of the user's own.
      SettingRow(
        id: 'theme_mode',
        kind: 'select',
        title: l.nativeDashboardsMapStyle,
        value: switch (card['theme_mode']) {
          'light' ||
          'dark' ||
          'gray' ||
          'muted' ||
          'custom' => '${card['theme_mode']}',
          _ => 'auto',
        },
        options: [
          ('auto', l.nativeDashboardsAuto),
          ('light', l.deviceThemeLight),
          ('dark', l.deviceThemeDark),
          ('gray', l.nativeDashboardsMapGray),
          ('muted', l.nativeDashboardsMapMuted),
          ('custom', l.calendarColorCustom),
        ],
        apply: (v) => withField(
          set('theme_mode', v == 'auto' ? null : v),
          'dark_mode',
          null,
        ),
      ),
      if (card['theme_mode'] == 'custom')
        SettingRow(
          id: 'tile_url',
          kind: 'text',
          parent: 'theme_mode',
          title: l.nativeDashboardsMapTileUrl,
          value: '${card['tile_url'] ?? ''}',
          placeholder: 'https://tile.example.com/{z}/{x}/{y}.png',
          merge: true,
          apply: (v) => set(
            'tile_url',
            '${v ?? ''}'.trim().isEmpty ? null : '${v ?? ''}'.trim(),
          ),
        ),
      SettingRow(
        id: 'marker_style',
        kind: 'choice',
        title: l.nativeDashboardsMapMarkers,
        value: switch (card['marker_style']) {
          'pin' || 'dot' => '${card['marker_style']}',
          _ => 'picture',
        },
        options: [
          ('picture', l.nativeDashboardsPicture),
          ('pin', l.nativeDashboardsMapPin),
          ('dot', l.nativeDashboardsMapDot),
        ],
        apply: (v) => set('marker_style', v == 'picture' ? null : v),
      ),
      toggle(
        'show_names',
        l.nativeDashboardsShowName,
        on: card['show_names'] == true,
        store: (v) => v ? true : null,
      ),
      toggle(
        'show_accuracy',
        l.nativeDashboardsMapAccuracy,
        on: card['show_accuracy'] != false,
        store: (v) => v ? null : false,
      ),
    ] else if (type == 'gauge') ...[
      // Home Assistant's half circle, or the kiosk's ring or bar.
      SettingRow(
        id: 'gauge_style',
        kind: 'choice',
        title: l.nativeDashboardsHeadingStyle,
        value: gaugeStyle(card['gauge_style']),
        options: [
          ('classic', l.nativeDashboardsGaugeClassic),
          ('ring', l.nativeDashboardsGaugeRing),
          ('bar', l.nativeDashboardsGaugeBar),
        ],
        apply: (v) => set('gauge_style', v == 'classic' ? null : v),
      ),
      toggle(
        'needle',
        l.nativeDashboardsGaugeNeedle,
        on: card['needle'] == true,
        store: (v) => v ? true : null,
      ),
      numberField('min', l.nativeDashboardsGraphMin, placeholder: '0'),
      numberField('max', l.nativeDashboardsGraphMax, placeholder: '100'),
      SettingRow(
        id: 'unit',
        kind: 'text',
        title: l.nativeDashboardsUnit,
        value: '${card['unit'] ?? ''}',
        placeholder: l.nativeDashboardsFromEntity,
        merge: true,
        apply: (v) => set('unit', '${v ?? ''}'.trim()),
      ),
      // Home Assistant's segments: the gauge takes each color from its
      // value up. An older severity turns into segments once changed here.
      SettingRow(
        id: 'segments',
        kind: 'thresholds',
        title: l.nativeDashboardsColorThresholds,
        value: [
          for (final seg in gaugeSegments(card))
            {'value': seg.from, 'color': seg.color, 'label': ?seg.label},
        ],
        apply: (v) => withField(
          set('segments', [
            if (v is List)
              for (final th in v)
                if (th is Map)
                  {
                    'from': switch (th['value']) {
                      final num n when n == n.roundToDouble() => n.round(),
                      final num n => n,
                      _ => 0,
                    },
                    'color': th['color'] is String ? th['color'] : 'primary',
                    'label': ?th['label'],
                  },
          ]),
          'severity',
          null,
        ),
      ),
    ] else if (type == 'picture-entity') ...[
      toggle(
        'camera_view',
        l.nativeDashboardsLiveVideo,
        on: card['camera_view'] == 'live',
        store: (v) => v ? 'live' : null,
      ),
      // Home Assistant's aspect_ratio: the card's shape, else the video's.
      SettingRow(
        id: 'aspect_ratio',
        kind: 'select',
        title: l.nativeDashboardsAspectRatio,
        value: switch ('${card['aspect_ratio'] ?? ''}') {
          '16:9' ||
          '4:3' ||
          '3:2' ||
          '1:1' ||
          '21:9' ||
          '9:16' => '${card['aspect_ratio']}',
          _ => 'auto',
        },
        options: [
          ('auto', l.nativeDashboardsAuto),
          for (final r in const ['16:9', '4:3', '3:2', '1:1', '21:9', '9:16'])
            (r, r),
        ],
        apply: (v) => set('aspect_ratio', v == 'auto' ? null : v),
      ),
      SettingRow(
        id: 'fit_mode',
        kind: 'choice',
        title: l.nativeDashboardsFit,
        value: switch (card['fit_mode']) {
          'contain' => 'contain',
          'fill' => 'fill',
          _ => 'cover',
        },
        options: [
          ('cover', l.nativeDashboardsFitCover),
          ('contain', l.nativeDashboardsFitContain),
          ('fill', l.nativeDashboardsFitFill),
        ],
        apply: (v) => set('fit_mode', v == 'cover' ? null : v),
      ),
      toggle(
        'show_name',
        l.nativeDashboardsShowName,
        on: card['show_name'] != false,
        store: (v) => v ? null : false,
      ),
      if (!kioskCamera)
        toggle(
          'show_state',
          l.nativeDashboardsShowState,
          on: card['show_state'] != false,
          store: (v) => v ? null : false,
        ),
      // A button that opens the camera full screen, in the camera view.
      toggle(
        'show_fullscreen',
        l.nativeDashboardsShowFullScreenButton,
        on: card['show_fullscreen'] != false,
        store: (v) => v ? null : false,
      ),
      // What the picture plays over, WebRTC or HLS, or Snapshot for the
      // still picture, in the top right corner.
      toggle(
        'show_protocol',
        l.nativeDashboardsShowProtocol,
        on: card['show_protocol'] == true,
        store: (v) => v ? true : null,
      ),
    ] else if (type == 'light') ...[
      SettingRow(
        id: 'icon',
        kind: 'icon',
        title: l.intercomCallButtonIcon,
        value: textOf(card['icon']),
        placeholder: l.nativeDashboardsFromEntity,
        apply: (v) => set('icon', v),
      ),
      showName,
    ] else if (type == 'statistic') ...[
      SettingRow(
        id: 'icon',
        kind: 'icon',
        title: l.intercomCallButtonIcon,
        value: textOf(card['icon']),
        placeholder: l.nativeDashboardsFromEntity,
        apply: (v) => set('icon', v),
      ),
      SettingRow(
        id: 'color',
        kind: 'color',
        title: l.nativeDashboardsIconColor,
        value: textOf(card['color']),
        apply: (v) => set('color', v),
      ),
    ] else if (const {
      'tile',
      'button',
      'cover',
      'fan',
      'vacuum',
    }.contains(type)) ...[
      SettingRow(
        id: 'icon',
        kind: 'icon',
        title: l.intercomCallButtonIcon,
        value: textOf(card['icon']),
        placeholder: l.nativeDashboardsFromEntity,
        apply: (v) => set('icon', v),
      ),
      SettingRow(
        id: 'color',
        kind: 'color',
        title: l.nativeDashboardsIconColor,
        value: textOf(card['color']),
        apply: (v) => set('color', v),
      ),
      // A Vacuum card's layouts: Mushroom's two, one row with the buttons
      // beside the name, and a large icon under the battery and the fan
      // speed.
      if (type == 'vacuum')
        SettingRow(
          id: 'layout',
          kind: 'select',
          title: l.nativeDashboardsLayout,
          value: vacuumLayoutOf(card),
          options: [
            ('horizontal', l.nativeDashboardsHorizontal),
            ('vertical', l.nativeDashboardsVertical),
            ('compact', l.mediaCompact),
            ('large', l.nativeDashboardsLarge),
          ],
          apply: (v) => set('layout', v == 'horizontal' ? null : v),
        )
      // A Fan card's: the same first three, and its speed as a ring around
      // a large icon.
      else if (type == 'fan')
        SettingRow(
          id: 'layout',
          kind: 'select',
          title: l.nativeDashboardsLayout,
          value: fanLayoutOf(card),
          options: [
            ('horizontal', l.nativeDashboardsHorizontal),
            ('vertical', l.nativeDashboardsVertical),
            ('compact', l.mediaCompact),
            ('ring', l.nativeDashboardsGaugeRing),
          ],
          apply: (v) => set('layout', v == 'horizontal' ? null : v),
        )
      else
        SettingRow(
          id: 'layout',
          kind: 'choice',
          title: l.nativeDashboardsLayout,
          value: parsed.squareTile
              ? 'square'
              : switch (type) {
                  'tile' => card['vertical'] == true,
                  // A Mushroom cover card is horizontal unless it says
                  // vertical.
                  'cover' => card['layout'] == 'vertical',
                  _ => card['layout'] != 'horizontal',
                }
              ? 'vertical'
              : 'horizontal',
          options: [
            ('vertical', l.nativeDashboardsVertical),
            ('horizontal', l.nativeDashboardsHorizontal),
            if (type == 'tile' || type == 'button')
              ('square', l.nativeDashboardsSquare),
          ],
          apply: (v) {
            final vertical = v == 'vertical', square = v == 'square';
            // One row has no room for an icon over a name.
            Map<String, Object?> tall(Map<String, Object?> next) =>
                (vertical || square) &&
                    (card['grid_options'] as Map?)?['rows'] == 1
                ? withContentHeight(next, parsed.grid.columns)
                : next;
            return switch (type) {
              'tile' => tall(
                withField(
                  set('vertical', vertical ? true : null),
                  'layout',
                  square ? 'square' : null,
                ),
              ),
              'button' =>
                square
                    ? tall(set('layout', 'square'))
                    : set('layout', vertical ? null : 'horizontal'),
              'cover' => set('layout', vertical ? 'vertical' : null),
              _ => set('layout', vertical ? null : 'horizontal'),
            };
          },
        ),
      // The top right corner of a square tile.
      if (type == 'tile' && parsed.squareTile) ...[
        SettingRow(
          id: 'corner',
          kind: 'select',
          title: l.screensaverOverlayCorner,
          value: switch (card['corner']) {
            'icon' || 'entity' || 'button' || 'switch' => card['corner'],
            _ => 'none',
          },
          options: [
            ('none', l.fleetNone),
            ('icon', l.intercomCallButtonIcon),
            ('entity', l.screensaverOverlayEntity),
            ('button', l.gestureButton),
            ('switch', l.nativeDashboardsPillSwitch),
          ],
          apply: (v) => set('corner', v == 'none' ? null : v),
        ),
        if (const {'entity', 'button', 'switch'}.contains(card['corner']))
          SettingRow(
            id: 'corner_entity',
            parent: 'corner',
            kind: 'entity',
            title: l.nativeDashboardsCornerEntity,
            value: textOf(card['corner_entity']),
            placeholder: l.nativeDashboardsCardEntity,
            allowClear: true,
            apply: (v) => set('corner_entity', v),
          ).perKiosk(card),
        if (const {'icon', 'entity', 'button'}.contains(card['corner']))
          SettingRow(
            id: 'corner_icon',
            parent: 'corner',
            kind: 'icon',
            title: l.nativeDashboardsCornerIcon,
            value: textOf(card['corner_icon']),
            placeholder: card['corner'] == 'icon'
                ? null
                : l.nativeDashboardsFromEntity,
            apply: (v) => set('corner_icon', v),
          ),
        if (card['corner'] == 'entity' || card['corner'] == 'button')
          ...actionRows(
            context,
            card,
            'corner_action',
            l.nativeDashboardsCornerAction,
            type: type,
            views: views,
            manager: manager,
          ),
      ],
      if (type == 'tile') showName,
      // A person's photo in place of the icon, as Home Assistant's tile.
      if (type == 'tile')
        toggle(
          'show_entity_picture',
          l.nativeDashboardsShowEntityPicture,
          on: card['show_entity_picture'] == true,
          store: (v) => v ? true : null,
        ),
      if (type == 'tile')
        // What shows under the name, as the tile's hide_state and
        // state_content. A tile with its text in a Text input field does
        // not repeat it there, so it has no State to pick.
        SettingRow(
          id: 'secondary_info',
          kind: 'select',
          title: l.nativeDashboardsSecondaryInfo,
          value: card['hide_state'] == true
              ? 'none'
              : card['state_content'] == 'last_changed'
              ? 'last_changed'
              : card['state_content'] == 'entities'
              ? 'entities'
              : parsed.showsTextField
              ? 'none'
              : 'state',
          options: [
            if (!parsed.showsTextField) ('state', l.nativeDashboardsInfoState),
            ('last_changed', l.nativeDashboardsInfoLastChanged),
            ('entities', l.settingScreensaverGlanceEntitiesTitle),
            ('none', l.fleetNone),
          ],
          apply: (v) => withField(
            set('hide_state', v == 'none' ? true : null),
            'state_content',
            v == 'last_changed' || v == 'entities' ? v : null,
          ),
        ),
      if (type == 'tile' &&
          card['hide_state'] != true &&
          card['state_content'] == 'entities')
        ...readings('state_entities', parent: 'secondary_info'),
      if (type == 'tile' &&
          card['hide_state'] != true &&
          !const {'last_changed', 'entities'}.contains(card['state_content']))
        ...lightState(parent: 'secondary_info'),
      if (const {'cover', 'fan', 'vacuum'}.contains(type))
        // mushroom-cover-card's secondary_info, and mushroom-vacuum-card's.
        SettingRow(
          id: 'secondary_info',
          kind: 'select',
          title: l.nativeDashboardsSecondaryInfo,
          value: switch (card['secondary_info']) {
            'none' => 'none',
            'last-changed' => 'last-changed',
            _ => 'state',
          },
          options: [
            ('state', l.nativeDashboardsInfoState),
            ('last-changed', l.nativeDashboardsInfoLastChanged),
            ('none', l.fleetNone),
          ],
          apply: (v) => set('secondary_info', v == 'state' ? null : v),
        ),
      // The icon sways while the vacuum cleans and fades in and out on its
      // way back, as mushroom-vacuum-card's icon_animation. A fan's turns
      // while it runs.
      if (type == 'vacuum' || type == 'fan')
        toggle(
          'icon_animation',
          l.nativeDashboardsVacuumAnimateIcon,
          on: card['icon_animation'] == true,
          store: (v) => v ? true : null,
        ),
      // Home Assistant's button show_name, show_icon and show_state: the
      // name and the icon show unless turned off, the state once asked.
      if (type == 'button') ...[
        toggle(
          'show_name',
          l.nativeDashboardsShowName,
          on: card['show_name'] != false,
          store: (v) => v ? null : false,
        ),
        toggle(
          'show_icon',
          l.screensaverOverlayShowIcon,
          on: card['show_icon'] != false,
          store: (v) => v ? null : false,
        ),
        toggle(
          'show_state',
          l.nativeDashboardsShowState,
          on: card['show_state'] == true,
          store: (v) => v ? true : null,
        ),
        if (card['show_state'] == true) ...lightState(parent: 'show_state'),
      ],
    ],
    // Off, the card is its content on the page.
    if (cardHasBackground(type))
      toggle(
        'show_background',
        l.nativeDashboardsShowCardBackground,
        on: !parsed.bare,
        store: (v) => v ? null : false,
      ),
    // Any card's own background over the theme's, but a Heading's, which
    // has none, and a card's with its background off.
    if (!const {'heading', 'separator', 'popup'}.contains(type) &&
        !parsed.bare &&
        (type != 'badges' || badgesShowBackground(card)))
      SettingRow(
        id: 'background_color',
        kind: 'color',
        title: l.nativeDashboardsCardBackground,
        value: textOf(card['background_color']),
        apply: (v) => set('background_color', v),
      ),
  ];

  // A Light card's buttons beside its name and its slider.
  final lightControls = [
    SettingRow(
      id: 'toggle_entity',
      kind: 'entity',
      title: l.nativeDashboardsLightExtraButton,
      value: textOf(card['toggle_entity']),
      // A select opens the list of its options in place of a toggle.
      domains: const [
        'switch',
        'input_boolean',
        'light',
        'fan',
        'automation',
        'select',
        'input_select',
      ],
      placeholder: l.entityPickerChoose,
      allowClear: true,
      apply: (v) => set('toggle_entity', v),
    ).perKiosk(card),
    if (card['toggle_entity'] != null) ...[
      SettingRow(
        id: 'toggle_icon',
        parent: 'toggle_entity',
        kind: 'icon',
        title: l.nativeDashboardsLightExtraIcon,
        value: textOf(card['toggle_icon']),
        placeholder: l.nativeDashboardsFromEntity,
        apply: (v) => set('toggle_icon', v),
      ),
      SettingRow(
        id: 'toggle_color',
        parent: 'toggle_entity',
        kind: 'color',
        title: l.nativeDashboardsIconColor,
        value: textOf(card['toggle_color']),
        apply: (v) => set('toggle_color', v),
      ),
    ],
    for (final (key, title, parent) in [
      ('show_power', l.nativeDashboardsPowerButton, null),
      ('show_slider', l.nativeDashboardsPillSlider, null),
      // They change what the slider sets, so they go with it.
      if (card['show_slider'] != false) ...[
        (
          'show_color_temp_control',
          l.nativeDashboardsColorTempButton,
          'show_slider',
        ),
        ('show_color_control', l.nativeDashboardsColorButton, 'show_slider'),
      ],
    ])
      toggle(
        key,
        title,
        on: card[key] != false,
        store: (v) => v ? null : false,
        parent: parent,
      ),
    lightTransition(),
  ];
  final lightScenes = SettingRow(
    id: 'scenes',
    kind: 'entities',
    title: l.nativeDashboardsTemplateScenes,
    value: [
      for (final row in listOf(card['scenes']))
        if (row is Map) row.cast<String, Object?>() else {'entity': '$row'},
    ],
    // A select or an input select is a chip that opens its options.
    domains: const ['scene', 'script', 'select', 'input_select'],
    colors: true,
    options: entityNames(card['scenes']),
    apply: (v) => set('scenes', v is List && v.isNotEmpty ? v : null),
  );

  final controls = [
    for (final (key, title) in [
      ('show_buttons_control', l.nativeDashboardsCoverButtons),
      ('show_position_control', l.nativeDashboardsCoverPosition),
      ('show_tilt_position_control', l.nativeDashboardsCoverTilt),
    ])
      toggle(key, title, on: card[key] == true, store: (v) => v ? true : null),
    // A position slider that fills as the cover closes.
    if (card['show_position_control'] == true)
      toggle(
        'invert_position',
        l.nativeDashboardsCoverInvertPosition,
        on: card['invert_position'] == true,
        store: (v) => v ? true : null,
        parent: 'show_position_control',
      ),
    // The buttons that ask first, while the card shows its buttons.
    if (card['show_buttons_control'] == true)
      ...coverConfirm(
        card['confirmation'],
        (v) => set('confirmation', v),
        parent: 'show_buttons_control',
      ),
    // How the cover opens, which Home Assistant does not say: the more
    // info dialog draws and drags it so, and the buttons point that way.
    SettingRow(
      id: 'opens',
      kind: 'select',
      title: l.nativeDashboardsCoverOpens,
      value: coverOpens(card['opens']),
      options: [
        ('left', l.nativeDashboardsOpensLeft),
        ('right', l.nativeDashboardsOpensRight),
        ('both', l.nativeDashboardsOpensBoth),
        ('up', l.nativeDashboardsOpensUp),
        ('down', l.nativeDashboardsOpensDown),
      ],
      apply: (v) => set('opens', v == 'left' ? null : v),
    ),
  ];

  // The buttons a vacuum shows, of those the vacuum supports once it is
  // known. All of them follows the vacuum.
  SettingRow vacuumButtons(
    String id,
    Object? own,
    Map<String, Object?>? attributes,
    Map<String, Object?> Function(Object? commands) store, {
    String? parent,
  }) {
    final can = attributes == null
        ? vacuumCommandNames
        : [
            for (final c in vacuumCommands(
              EntityState(
                entityId: 'vacuum.x',
                state: 'docked',
                attributes: attributes,
              ),
            ))
              c.name,
          ];
    final offered = [
      for (final name in vacuumCommandNames)
        if (can.contains(name) || (own is List && own.contains(name))) name,
    ];
    return SettingRow(
      id: id,
      parent: parent,
      kind: 'chips',
      title: l.nativeDashboardsCoverButtons,
      value: own is List
          ? [
              for (final name in offered)
                if (own.contains(name)) name,
            ]
          : offered,
      options: [
        for (final name in offered)
          (
            name,
            switch (name) {
              'start_pause' => l.nativeDashboardsVacuumStartPause,
              'stop' => l.nativeDashboardsVacuumStop,
              'clean_spot' => l.nativeDashboardsVacuumCleanSpot,
              'clean_area' => l.nativeDashboardsVacuumCleanRooms,
              'locate' => l.nativeDashboardsVacuumLocate,
              _ => l.nativeDashboardsVacuumReturn,
            },
          ),
      ],
      apply: (v) => store(
        v is List && v.length < offered.length
            ? [
                for (final name in offered)
                  if (v.contains(name)) name,
              ]
            : null,
      ),
    );
  }

  final vacuumAttributes = type != 'vacuum'
      ? null
      : switch (card['entity']) {
          final String id => manager?.entities[id]?.attributes,
          _ => null,
        };
  final vacuumControls = type != 'vacuum'
      ? const <SettingRow>[]
      : [
          vacuumButtons(
            'commands',
            card['commands'],
            vacuumAttributes,
            // An empty list stays, for a card with no buttons, where
            // every other emptied list is taken off its card.
            (v) => v is List && v.isEmpty
                ? {...card, 'commands': const <String>[]}
                : set('commands', v),
          ),
          // A compact card has no row for it.
          if (vacuumLayoutOf(card) != 'compact')
            toggle(
              'show_fan_speed',
              l.nativeDashboardsFanSpeed,
              on: card['show_fan_speed'] == true,
              store: (v) => v ? true : null,
            ),
          // What else the card shows of the vacuum, such as its cleaning
          // progress, the room it is in or whether it charges: the first
          // few, each a reading over its name. A compact card has no room
          // for them.
          if (vacuumLayoutOf(card) != 'compact')
            SettingRow(
              id: 'entities',
              kind: 'entities',
              title: l.settingScreensaverGlanceEntitiesTitle,
              value: [
                for (final row in listOf(card['entities']))
                  if (row is Map)
                    row.cast<String, Object?>()
                  else
                    {'entity': '$row'},
              ],
              options: entityNames(card['entities']),
              apply: (v) =>
                  set('entities', v is List && v.isNotEmpty ? v : null),
            ),
          // The vacuum's battery, a sensor of its own in Home Assistant.
          SettingRow(
            id: 'battery_entity',
            kind: 'entity',
            title: l.nativeDashboardsVacuumBattery,
            value: textOf(card['battery_entity']),
            domains: const ['sensor'],
            placeholder: l.entityPickerChoose,
            allowClear: true,
            apply: (v) => set('battery_entity', v),
          ).perKiosk(card),
        ];

  // The controls a fan shows, of those it supports once it is known and
  // its layout has room for. All of them follows the fan.
  final fanOffered = type != 'fan'
      ? const <String>[]
      : () {
          final attributes = switch (card['entity']) {
            final String id => manager?.entities[id]?.attributes,
            _ => null,
          };
          final can = attributes == null
              ? fanControlNames
              : fanControls(
                  EntityState(
                    entityId: 'fan.x',
                    state: 'off',
                    attributes: attributes,
                  ),
                );
          final own = card['controls'];
          final compact = fanLayoutOf(card) == 'compact';
          return [
            for (final name in fanControlNames)
              if (!compact || fanCompactControls.contains(name))
                if (can.contains(name) || (own is List && own.contains(name)))
                  name,
          ];
        }();
  final fanRows = type != 'fan'
      ? const <SettingRow>[]
      : [
          SettingRow(
            id: 'controls',
            kind: 'chips',
            title: l.nativeDashboardsControls,
            value: switch (card['controls']) {
              final List own => [
                for (final name in fanOffered)
                  if (own.contains(name)) name,
              ],
              _ => fanOffered,
            },
            options: [
              for (final name in fanOffered)
                (
                  name,
                  switch (name) {
                    'speed' => l.nativeDashboardsFanSpeed,
                    'preset_modes' => l.nativeDashboardsPresetModes,
                    'oscillate' => l.nativeDashboardsFanOscillation,
                    'direction' => l.nativeDashboardsFanDirection,
                    _ => l.nativeDashboardsPowerButton,
                  },
                ),
            ],
            // An empty list stays, for a card with no controls, where every
            // other emptied list is taken off its card. The controls this
            // layout or this fan has no place for keep their choice.
            apply: (v) {
              final picked = v is List ? v : const <Object?>[];
              final own = card['controls'];
              final next = [
                for (final name in fanControlNames)
                  if (fanOffered.contains(name)
                      ? picked.contains(name)
                      : own is! List || own.contains(name))
                    name,
              ];
              return next.length == fanControlNames.length
                  ? set('controls', null)
                  : {...card, 'controls': next};
            },
          ),
          // The light of a ceiling fan, an entity of its own in Home
          // Assistant.
          SettingRow(
            id: 'light_entity',
            kind: 'entity',
            title: l.nativeDashboardsLightCard,
            value: textOf(card['light_entity']),
            domains: const ['light', 'switch'],
            placeholder: l.entityPickerChoose,
            allowClear: true,
            apply: (v) => set('light_entity', v),
          ).perKiosk(card),
        ];

  final entities = [
    SettingRow(
      id: 'entities',
      kind: 'entities',
      title: l.settingScreensaverGlanceEntitiesTitle,
      value: [
        for (final row in listOf(card['entities']))
          if (row is Map) row.cast<String, Object?>() else {'entity': '$row'},
      ],
      colors: true,
      rowIcons: type != 'mini-graph',
      // A row of an Entities card can hide its name.
      rowNames: type == 'entities',
      // A badge opens its own settings: what it shows, its actions and
      // when it shows.
      opens: type == 'badges',
      // What a map can place: people, trackers and zones.
      domains: type == 'map'
          ? const ['person', 'device_tracker', 'zone']
          : null,
      options: entityNames(card['entities']),
      apply: (v) => set('entities', v is List && v.isNotEmpty ? v : null),
    ),
    // A row's own icon color shows while its entity is on. This keeps it
    // while the entity is off too.
    if (type != 'mini-graph' && type != 'map')
      toggle(
        'color_when_off',
        l.nativeDashboardsIconColorsWhenOff,
        on: card['color_when_off'] == true,
        store: (v) => v ? true : null,
      ),
    // A pencil beside the texts and numbers of an Entities card, once it
    // has one.
    if (type == 'entities' &&
        (card['show_edit_icon'] == true ||
            entityNames(card['entities']).any((e) => takesTypedValue(e.$1))))
      SettingRow(
        id: 'show_edit_icon',
        kind: 'switch',
        title: l.nativeDashboardsShowEditIcon,
        value: card['show_edit_icon'] == true,
        apply: (v) => set('show_edit_icon', v == true ? true : null),
      ),
  ];

  // A Pill card's sub-buttons: each an entity with its own name and
  // icon, and whether they all show their names and states.
  final subs = [
    if (card['sub_button'] case final List list)
      for (final b in list)
        if (b is Map) b.cast<String, Object?>(),
  ];
  Map<String, Object?> setSubs(String key, bool on) => set('sub_button', [
    for (final b in subs) withField(b, key, on ? true : null),
  ]);
  final subButtons = [
    SettingRow(
      id: 'sub_button',
      kind: 'entities',
      title: l.nativeDashboardsSubButtons,
      value: subs,
      options: entityNames(card['sub_button']),
      apply: (v) => set('sub_button', v is List && v.isNotEmpty ? v : null),
    ),
    if (subs.isNotEmpty) ...[
      SettingRow(
        id: 'sub_names',
        kind: 'switch',
        title: l.nativeDashboardsShowName,
        value: subs.every((b) => b['show_name'] == true),
        apply: (v) => setSubs('show_name', v == true),
      ),
      SettingRow(
        id: 'sub_states',
        kind: 'switch',
        title: l.nativeDashboardsShowState,
        value: subs.every((b) => b['show_state'] == true),
        apply: (v) => setSubs('show_state', v == true),
      ),
    ],
  ];

  // How a Map card fits, follows and moves.
  final map = [
    SettingRow(
      id: 'default_zoom',
      kind: 'step',
      title: l.nativeDashboardsMapDefaultZoom,
      value: number('default_zoom', 14),
      min: 1,
      max: 19,
      apply: (v) => set('default_zoom', v == 14 ? null : v),
    ),
    SettingRow(
      id: 'hours_to_show',
      kind: 'step',
      title: l.nativeDashboardsHoursToShow,
      value: number('hours_to_show', 0),
      shown: number('hours_to_show', 0) == 0 ? l.screensaverOff : null,
      min: 0,
      max: 168,
      apply: (v) => set('hours_to_show', v == 0 ? null : v),
    ),
    toggle(
      'auto_fit',
      l.nativeDashboardsMapFollow,
      on: card['auto_fit'] == true,
      store: (v) => v ? true : null,
    ),
    toggle(
      'fit_zones',
      l.nativeDashboardsMapFitZones,
      on: card['fit_zones'] == true,
      store: (v) => v ? true : null,
    ),
    toggle(
      'interactive',
      l.nativeDashboardsMapPanZoom,
      on: card['interactive'] != false,
      store: (v) => v ? null : false,
    ),
    toggle(
      'show_fullscreen',
      l.nativeDashboardsShowFullScreenButton,
      on: card['show_fullscreen'] != false,
      store: (v) => v ? null : false,
    ),
  ];

  final show = mapOf(card['show']);
  // What only lines have is left out for bars.
  final bars = show['graph'] == 'bar';
  final daily = card['group_by'] == 'date';
  final graph = [
    // mini-graph-card's `show.graph`.
    SettingRow(
      id: 'graph_type',
      kind: 'choice',
      title: l.nativeDashboardsGraphKind,
      value: bars ? 'bar' : 'line',
      options: [
        ('line', l.nativeDashboardsGraphLine),
        ('bar', l.nativeDashboardsGraphBars),
      ],
      apply: (v) {
        final next = {...show}..remove('graph');
        if (v == 'bar') next['graph'] = 'bar';
        return withField(
          // Lines have their points by the hour.
          v == 'bar' ? card : withField(card, 'group_by', null),
          'show',
          next.isEmpty ? null : next,
        );
      },
    ),
    if (bars && listOf(card['entities']).length > 1)
      toggle(
        'stacked',
        l.nativeDashboardsGraphStacked,
        on: card['stacked'] == true,
        store: (v) => v ? true : null,
      ),
    SettingRow(
      id: 'hours_to_show',
      kind: 'step',
      title: l.nativeDashboardsHoursToShow,
      value: number('hours_to_show', 24),
      min: bars && daily ? 24 : 1,
      max: 168,
      step: bars && daily ? 24 : 1,
      // mini-graph-card's defaults are left out.
      apply: (v) => set('hours_to_show', v == 24 ? null : v),
    ),
    SettingRow(
      id: 'height',
      kind: 'step',
      title: l.nativeDashboardsGraphHeight,
      value: number('height', 150),
      min: 30,
      max: 300,
      step: 10,
      apply: (v) => set('height', v == 150 ? null : v),
    ),
    // mini-graph-card's lower_bound and upper_bound: empty follows the
    // readings. A number typed with `~` makes that end soft.
    for (final (key, title) in [
      ('lower_bound', l.nativeDashboardsGraphMin),
      ('upper_bound', l.nativeDashboardsGraphMax),
    ])
      SettingRow(
        id: key,
        kind: 'text',
        title: title,
        value: switch (graphBound(card[key])?.value) {
          final double n when n == n.roundToDouble() => '${n.round()}',
          final double n => '$n',
          null => '',
        },
        placeholder: l.nativeDashboardsAuto,
        merge: true,
        apply: (v) {
          final typed = graphBound('${v ?? ''}');
          if (typed == null) return set(key, null);
          // A bound keeps its softness while its number is retyped, and a
          // new one takes the other's.
          final other = graphBound(
            card[key == 'lower_bound' ? 'upper_bound' : 'lower_bound'],
          );
          final soft =
              typed.soft || (graphBound(card[key]) ?? other)?.soft == true;
          return set(key, graphBoundValue(typed.value, soft: soft));
        },
      ),
    if (graphBound(card['lower_bound']) != null ||
        graphBound(card['upper_bound']) != null)
      SettingRow(
        id: 'soft_bounds',
        kind: 'switch',
        title: l.nativeDashboardsGraphSoftBounds,
        value: [
          for (final key in const ['lower_bound', 'upper_bound'])
            ?graphBound(card[key]),
        ].every((b) => b.soft),
        apply: (v) {
          var next = card;
          for (final key in const ['lower_bound', 'upper_bound']) {
            if (graphBound(card[key]) case final b?) {
              next = withField(
                next,
                key,
                graphBoundValue(b.value, soft: v == true),
              );
            }
          }
          return next;
        },
      ),
    if (!bars)
      SettingRow(
        id: 'line_width',
        kind: 'step',
        title: l.nativeDashboardsLineWidth,
        value: number('line_width', 5),
        min: 1,
        max: 10,
        apply: (v) => set('line_width', v == 5 ? null : v),
      ),
    // The first line's color when it has none of its own and no colors
    // by value apply.
    SettingRow(
      id: 'line_color',
      kind: 'color',
      title: bars
          ? l.nativeDashboardsGraphBarColor
          : l.nativeDashboardsLineColor,
      value: switch (card['line_color']) {
        final List list when list.isNotEmpty => '${list.first}',
        final String c => c,
        _ => null,
      },
      apply: (v) => set('line_color', v),
    ),
    // mini-graph-card's color_thresholds: the line and its fill take each
    // color from its value up, blending between them.
    SettingRow(
      id: 'color_thresholds',
      kind: 'thresholds',
      title: l.nativeDashboardsColorThresholds,
      value: [
        if (card['color_thresholds'] case final List list)
          for (final th in list)
            if (th is Map) th.cast<String, Object?>(),
      ],
      apply: (v) => set(
        'color_thresholds',
        v is List && v.isNotEmpty
            ? [
                for (final th in v)
                  if (th is Map)
                    {
                      'value': th['value'] is num ? th['value'] : 0,
                      'color': ?th['color'],
                    },
              ]
            : null,
      ),
    ),
    if (bars)
      SettingRow(
        id: 'bar_time',
        kind: 'select',
        title: l.nativeDashboardsGraphBarTime,
        value: switch (card['group_by']) {
          'date' => 'date',
          'hour' => '1',
          _ => switch (card['points_per_hour']) {
            final num n when n == n.roundToDouble() => '${n.round()}',
            final num n => '$n',
            _ => '0.5',
          },
        },
        options: [
          for (final minutes in const [5, 10, 15, 30])
            ('${60 ~/ minutes}', l.nativeDashboardsTimerMinutes('$minutes')),
          for (final (n, hours) in const [('1', 1), ('0.5', 2), ('0.25', 4)])
            (n, l.nativeDashboardsTimerHours('$hours')),
          ('date', l.nativeDashboardsGraphOneDay),
        ],
        // A bar for each day takes days to show.
        apply: (v) {
          final n = num.tryParse('$v');
          var next = withField(card, 'group_by', v == 'date' ? 'date' : null);
          next = withField(
            next,
            'points_per_hour',
            n == null || n == 0.5 ? null : (n == n.round() ? n.round() : n),
          );
          return v == 'date' && number('hours_to_show', 24) < 48
              ? withField(next, 'hours_to_show', 168)
              : next;
        },
      )
    else
      SettingRow(
        id: 'points_per_hour',
        kind: 'select',
        title: l.nativeDashboardsPointsPerHour,
        value: switch (card['points_per_hour']) {
          final num n when n == n.roundToDouble() => '${n.round()}',
          final num n => '$n',
          _ => '0.5',
        },
        options: [
          for (final n in const ['0.5', '1', '2', '4', '6', '12', '30', '60'])
            (n, n),
        ],
        // mini-graph-card's default, one point each two hours, left out.
        apply: (v) {
          final n = num.tryParse('$v');
          return withField(
            withField(card, 'group_by', null),
            'points_per_hour',
            n == null || n == 0.5 ? null : (n == n.round() ? n.round() : n),
          );
        },
      ),
    SettingRow(
      id: 'aggregate_func',
      kind: 'select',
      title: bars
          ? l.nativeDashboardsGraphBarValue
          : l.nativeDashboardsPointValue,
      value: switch (card['aggregate_func']) {
        'max' || 'min' || 'first' || 'last' => '${card['aggregate_func']}',
        _ => 'avg',
      },
      options: [
        ('avg', l.nativeDashboardsGraphAverageShown),
        ('max', l.nativeDashboardsPointHighest),
        ('min', l.nativeDashboardsPointLowest),
        ('first', l.nativeDashboardsPointFirst),
        ('last', l.nativeDashboardsPointLast),
      ],
      apply: (v) => set('aggregate_func', v == 'avg' ? null : v),
    ),
    SettingRow(
      id: 'font_size',
      kind: 'step',
      title: l.nativeDashboardsStateSize,
      value: number('font_size', 100),
      shown: '${number('font_size', 100)} %',
      min: 50,
      max: 200,
      step: 5,
      apply: (v) => set('font_size', v == 100 ? null : v),
    ),
    if (show['name'] != false)
      SettingRow(
        id: 'name_size',
        kind: 'step',
        title: l.nativeDashboardsGraphNameSize,
        value: number('name_size', 100),
        shown: '${number('name_size', 100)} %',
        min: 50,
        max: 200,
        step: 5,
        apply: (v) => set('name_size', v == 100 ? null : v),
      ),
    SettingRow(
      id: 'decimals',
      kind: 'step',
      title: l.nativeDashboardsDecimals,
      value: number('decimals', -1),
      shown: card['decimals'] is int ? null : l.nativeDashboardsAuto,
      min: -1,
      max: 3,
      apply: (v) => set('decimals', v is int && v >= 0 ? v : null),
    ),
    // Each of several values needs a name of its own, so only a single one
    // can go beside the card's (#2117). It is at the right there.
    if (graphValueCanGoBeside(card))
      toggle(
        'state_position',
        l.nativeDashboardsGraphValueBeside,
        on: card['state_position'] == 'name',
        store: (v) => v ? 'name' : null,
      ),
    // Only beside the value is there something to line the name up with.
    if (graphValueBeside(card) && show['name'] != false)
      SettingRow(
        id: 'align_name',
        kind: 'choice',
        title: l.nativeDashboardsGraphNameAlignment,
        value: card['align_name'] == 'top' ? 'top' : 'bottom',
        options: [
          ('top', l.nativeDashboardsMarginTop),
          ('bottom', l.nativeDashboardsMarginBottom),
        ],
        apply: (v) => set('align_name', v == 'top' ? 'top' : null),
      ),
    // A value beside the name leaves no second row to bring closer (#2203).
    if (!graphValueBeside(card) &&
        (show['name'] != false ||
            show['icon'] != false ||
            show['state'] != false))
      toggle(
        'compact_header',
        l.nativeDashboardsGraphCompactHeader,
        on: card['compact_header'] == true,
        store: (v) => v ? true : null,
      ),
    if (!graphValueBeside(card))
      SettingRow(
        id: 'align_state',
        kind: 'choice',
        title: l.nativeDashboardsAlignment,
        value: switch (card['align_state']) {
          'center' => 'center',
          'right' => 'right',
          _ => 'left',
        },
        options: [
          ('left', l.nativeDashboardsAlignLeft),
          ('center', l.nativeDashboardsAlignCenter),
          ('right', l.nativeDashboardsAlignRight),
        ],
        apply: (v) => set('align_state', v == 'left' ? null : v),
      ),
    // mini-graph-card's `show` switches: name to fill on unless turned
    // off, extrema and average off unless turned on, as there. Its
    // `labels` puts values up the graph's edge and `time_labels`, the
    // kiosk's own, times under it.
    SettingRow(
      id: 'show',
      kind: 'chips',
      title: l.nativeDashboardsShow,
      value: [
        for (final key in const ['name', 'icon', 'state', 'legend', 'fill'])
          if (show[key] != false) key,
        for (final key in const [
          'extrema',
          'average',
          'labels',
          'time_labels',
          'latest',
        ])
          if (show[key] == true) key,
      ],
      options: [
        ('name', l.calendarEditName),
        ('icon', l.intercomCallButtonIcon),
        ('state', l.nativeDashboardsInfoState),
        ('legend', l.nativeDashboardsLegend),
        if (!bars) ('fill', l.nativeDashboardsFill),
        ('extrema', l.nativeDashboardsGraphExtrema),
        ('average', l.nativeDashboardsGraphAverageShown),
        ('labels', l.nativeDashboardsGraphValueLabels),
        ('time_labels', l.nativeDashboardsGraphTimeLabels),
        if (!bars) ('latest', l.nativeDashboardsGraphLatest),
      ],
      apply: (v) {
        final on = {
          if (v is List) ...v.map((e) => '$e'),
          // Not offered for bars, and kept as they are for lines.
          if (bars && show['fill'] != false) 'fill',
          if (bars && show['latest'] == true) 'latest',
        };
        final next = {
          ...show,
          for (final key in const ['name', 'icon', 'state', 'legend', 'fill'])
            key: on.contains(key) ? null : false,
          for (final key in const [
            'extrema',
            'average',
            'labels',
            'time_labels',
            'latest',
          ])
            key: on.contains(key) ? true : null,
        }..removeWhere((_, x) => x == null);
        return set('show', next.isEmpty ? null : next);
      },
    ),
    if (!bars)
      toggle(
        'smoothing',
        l.nativeDashboardsSmoothing,
        on: card['smoothing'] != false,
        store: (v) => v ? null : false,
      ),
    if (show['labels'] == true)
      toggle(
        'labels_side',
        l.nativeDashboardsGraphLabelsRight,
        on: card['labels_side'] == 'right',
        store: (v) => v ? 'right' : null,
      ),
    // Several entities that all show their value always have it so, and a
    // value beside the card's name has no room under it.
    if (!graphValueBeside(card) &&
        show['state'] != false &&
        show['legend'] != false &&
        !graphAllValues(card))
      toggle(
        'legend_position',
        l.nativeDashboardsGraphLegendUnder,
        on: card['legend_position'] == 'state',
        store: (v) => v ? 'state' : null,
      ),
    if (entityNames(card['entities']) case final lines
        when lines.isNotEmpty && !bars)
      SettingRow(
        id: 'dashed',
        kind: 'chips',
        title: l.nativeDashboardsGraphDashed,
        value: [
          for (final row in listOf(card['entities']))
            if (row case {'entity': final String id, 'dashed': true}) id,
        ],
        options: lines,
        apply: (v) {
          final on = {if (v is List) ...v.map((e) => '$e')};
          return set('entities', [
            for (final row in listOf(card['entities']))
              () {
                final own = row is Map
                    ? {...row.cast<String, Object?>()}
                    : <String, Object?>{'entity': row};
                own.remove('dashed');
                if (on.contains(own['entity'])) own['dashed'] = true;
                // A plain id stays one.
                return row is Map || own.length > 1 ? own : row;
              }(),
          ]);
        },
      ),
    // Behind the lines: when an entity was on, and a range of values.
    SettingRow(
      id: 'shade_entity',
      kind: 'entity',
      title: l.nativeDashboardsGraphShade,
      value: textOf(card['shade_entity']),
      placeholder: l.fleetNone,
      allowClear: true,
      apply: (v) => set('shade_entity', v),
    ).perKiosk(card),
    for (final (key, title) in [
      ('from', l.nativeDashboardsGraphRangeFrom),
      ('to', l.nativeDashboardsGraphRangeTo),
      ('name', l.nativeDashboardsGraphRangeName),
    ])
      if (key != 'name' || graphBand(card['band']) != null)
        SettingRow(
          id: 'band_$key',
          kind: 'text',
          title: title,
          value: switch (mapOf(card['band'])[key]) {
            final num n when n == n.roundToDouble() => '${n.round()}',
            final Object v => '$v',
            null => '',
          },
          placeholder: key == 'name' ? null : l.fleetNone,
          merge: true,
          apply: (v) {
            final typed = '${v ?? ''}'.trim();
            final next = {
              ...mapOf(card['band']),
              key: key == 'name'
                  ? (typed.isEmpty ? null : typed)
                  : num.tryParse(typed),
            }..removeWhere((_, x) => x == null);
            // A name alone says nothing.
            return set(
              'band',
              next['from'] == null && next['to'] == null ? null : next,
            );
          },
        ),
  ];

  final forecast = [
    // clock-weather-card's hide_forecast_section, over the days it lists.
    toggle(
      'hide_forecast_section',
      l.nativeDashboardsShowForecast,
      on: card['hide_forecast_section'] != true,
      store: (v) => v ? null : true,
    ),
    if (card['hide_forecast_section'] != true)
      SettingRow(
        id: 'forecast_rows',
        kind: 'step',
        title: l.nativeDashboardsForecastDays,
        value: number('forecast_rows', 3),
        min: 1,
        max: 7,
        parent: 'hide_forecast_section',
        apply: (v) => set('forecast_rows', v == 3 ? null : v),
      ),
    SettingRow(
      id: 'temperature_sensor',
      kind: 'entity',
      title: l.nativeDashboardsTemperatureSensor,
      value: textOf(card['temperature_sensor']),
      domains: const ['sensor'],
      placeholder: l.entityPickerChoose,
      allowClear: true,
      apply: (v) => set('temperature_sensor', v),
    ).perKiosk(card),
  ];

  final featureOn = {
    for (final f in listOf(card['features']))
      if (f is Map) f['type'],
  };
  // A feature of the card's with [key] set to [value].
  Map<String, Object?> withFeature(String type, String key, Object? value) =>
      set('features', [
        for (final x in listOf(card['features']))
          if (x is Map && x['type'] == type)
            withField(x.cast<String, Object?>(), key, value)
          else
            x,
      ]);
  final known = switch (card['entity']) {
    final String id => manager?.entities[id]?.attributes,
    _ => null,
  };
  final attributes = known ?? const <String, Object?>{};
  final offered = offeredFeatures(card, known);
  final features = [
    for (final f in offered) ...[
      SettingRow(
        id: 'feature:$f',
        kind: 'switch',
        title: switch (f) {
          'light-brightness' => l.nativeDashboardsLightBrightness,
          'cover-open-close' => l.nativeDashboardsCoverOpenClose,
          'select-options' => l.nativeDashboardsSelectOptions,
          'fan-speed' => l.nativeDashboardsFanSpeed,
          'fan-preset-modes' => l.nativeDashboardsPresetModes,
          'fan-oscillate' => l.nativeDashboardsFanOscillation,
          'fan-direction' => l.nativeDashboardsFanDirection,
          'light-color-temp' => l.nativeDashboardsFeatureLightColorTemp,
          'cover-position' => l.nativeDashboardsFeatureCoverPosition,
          'toggle' => l.nativeDashboardsFeatureToggle,
          'target-temperature' => l.nativeDashboardsFeatureTargetTemperature,
          'lock-commands' => l.nativeDashboardsFeatureLockCommands,
          'vacuum-commands' => l.nativeDashboardsFeatureVacuumCommands,
          'alarm-modes' => l.nativeDashboardsFeatureAlarmModes,
          'numeric-input' => l.nativeDashboardsFeatureNumericInput,
          'text-input' => l.nativeDashboardsFeatureTextInput,
          'media-player-volume-slider' => l.nativeDashboardsFeatureVolumeSlider,
          'climate-fan-modes' => l.nativeDashboardsFanModes,
          'climate-swing-modes' => l.nativeDashboardsSwingModes,
          'climate-swing-horizontal-modes' =>
            l.nativeDashboardsSwingHorizontalModes,
          'climate-preset-modes' => l.nativeDashboardsPresetModes,
          _ => l.nativeDashboardsHvacModes,
        },
        value: featureOn.contains(f),
        // In the order the card offers them, whichever was turned on last.
        apply: (v) {
          final own = listOf(card['features']);
          final byType = {
            for (final x in own)
              if (x is Map) x['type']: x,
          };
          return set('features', [
            for (final o in offered)
              if (o == f ? v == true : byType.containsKey(o))
                byType[o] ?? {'type': f},
            for (final x in own)
              if (!(x is Map && offered.contains(x['type']))) x,
          ]);
        },
      ),
      // Cover open and close: the buttons that ask first.
      if (featureOn.contains(f) && f == 'cover-open-close')
        ...coverConfirm(
          [
            for (final x in listOf(card['features']))
              if (x is Map && x['type'] == f) x['confirmation'],
          ].first,
          (v) => withFeature(f, 'confirmation', v),
          parent: 'feature:$f',
          suffix: ':$f',
        ),
      // Vacuum commands: which of the vacuum's buttons it shows.
      if (featureOn.contains(f) && f == 'vacuum-commands')
        vacuumButtons(
          'commands:$f',
          [
            for (final x in listOf(card['features']))
              if (x is Map && x['type'] == f) x['commands'],
          ].first,
          known,
          (v) => v is List && v.isEmpty
              ? set('features', [
                  for (final x in listOf(card['features']))
                    if (x is Map && x['type'] == f)
                      {...x, 'commands': const <String>[]}
                    else
                      x,
                ])
              : withFeature(f, 'commands', v),
          parent: 'feature:$f',
        ),
      // A climate's or a fan's mode feature: a dropdown or buttons, and
      // which of the entity's modes it offers.
      if (featureOn.contains(f) && climateModeLists.containsKey(f))
        ...() {
          final (list, field) = climateModeLists[f]!;
          final feature = [
            for (final x in listOf(card['features']))
              if (x is Map && x['type'] == f) x.cast<String, Object?>(),
          ].first;
          final all = [
            if (attributes[list] case final List raw)
              for (final m in raw)
                if (m is String) m,
          ];
          final own = feature[list];
          String word(String m) => manager == null
              ? m
              : field == null
              ? manager.stateWord('climate', m)
              : manager.attributeWord(f.split('-').first, field, m);
          return [
            SettingRow(
              id: 'style:$f',
              parent: 'feature:$f',
              kind: 'choice',
              title: l.nativeDashboardsHeadingStyle,
              value: feature['style'] == 'icons' ? 'icons' : 'dropdown',
              options: [
                ('dropdown', l.nativeDashboardsDropdown),
                ('icons', l.nativeDashboardsCoverButtons),
              ],
              apply: (v) =>
                  withFeature(f, 'style', v == 'icons' ? 'icons' : null),
            ),
            if (all.isNotEmpty)
              SettingRow(
                id: 'modes:$f',
                parent: 'feature:$f',
                kind: 'chips',
                title: l.nativeDashboardsModes,
                value: own is List ? [for (final m in own) '$m'] : all,
                options: [for (final m in all) (m, word(m))],
                // All of them follows the entity's own list.
                apply: (v) => withFeature(
                  f,
                  list,
                  v is List && v.length < all.length ? v : null,
                ),
              ),
          ];
        }(),
      // Numeric input: a step down and up, or a bar across the range.
      if (featureOn.contains(f) && f == 'numeric-input')
        SettingRow(
          id: 'style:$f',
          parent: 'feature:$f',
          kind: 'choice',
          title: l.nativeDashboardsHeadingStyle,
          value:
              [
                for (final x in listOf(card['features']))
                  if (x is Map && x['type'] == f) x['style'],
              ].contains('slider')
              ? 'slider'
              : 'buttons',
          options: [
            ('buttons', l.nativeDashboardsCoverButtons),
            ('slider', l.nativeDashboardsPillSlider),
          ],
          apply: (v) =>
              withFeature(f, 'style', v == 'slider' ? 'slider' : null),
        ),
      // Text input: a pencil at the end of the field.
      if (featureOn.contains(f) && f == 'text-input')
        SettingRow(
          id: 'show_edit_icon:$f',
          parent: 'feature:$f',
          kind: 'switch',
          title: l.nativeDashboardsShowEditIcon,
          value: listOf(card['features']).any(
            (x) => x is Map && x['type'] == f && x['show_edit_icon'] == true,
          ),
          apply: (v) =>
              withFeature(f, 'show_edit_icon', v == true ? true : null),
        ),
      // Volume: the part of the range the bar covers, in percent.
      if (featureOn.contains(f) && f == 'media-player-volume-slider')
        ...() {
          final feature = [
            for (final x in listOf(card['features']))
              if (x is Map && x['type'] == f) x.cast<String, Object?>(),
          ].first;
          SettingRow bound(String key, String title, String placeholder) =>
              SettingRow(
                id: '$key:$f',
                parent: 'feature:$f',
                kind: 'text',
                title: title,
                value: switch (feature[key]) {
                  final num n when n == n.roundToDouble() => '${n.round()}',
                  final num n => '$n',
                  _ => '',
                },
                placeholder: placeholder,
                merge: true,
                apply: (v) =>
                    withFeature(f, key, num.tryParse('${v ?? ''}'.trim())),
              );
          return [
            bound('min_value', l.nativeDashboardsGraphMin, '0'),
            bound('max_value', l.nativeDashboardsGraphMax, '100'),
          ];
        }(),
      // Alarm modes: which of the alarm's modes it offers.
      if (featureOn.contains(f) && f == 'alarm-modes')
        ...() {
          final all = alarmModesOf(
            known == null
                ? null
                : EntityState(
                    entityId: '${card['entity']}',
                    state: '',
                    attributes: known,
                  ),
          );
          final own = [
            for (final x in listOf(card['features']))
              if (x is Map && x['type'] == f) x['modes'],
          ].first;
          return [
            if (all.length > 1)
              SettingRow(
                id: 'modes:$f',
                parent: 'feature:$f',
                kind: 'chips',
                title: l.nativeDashboardsModes,
                value: own is List
                    ? [
                        for (final m in own)
                          if (all.contains(m)) '$m',
                      ]
                    : all,
                options: [
                  for (final m in all)
                    (
                      m,
                      manager?.stateWord('alarm_control_panel', m) ??
                          m.replaceAll('_', ' '),
                    ),
                ],
                // All of them follows the alarm's own list.
                apply: (v) => withFeature(
                  f,
                  'modes',
                  v is List && v.length < all.length ? v : null,
                ),
              ),
          ];
        }(),
    ],
    // Where a tile's features sit: under its name or the first beside
    // it, as Home Assistant's features_position. A vertical tile has them
    // under it only.
    if (type == 'tile' &&
        featureOn.isNotEmpty &&
        card['vertical'] != true &&
        !parsed.squareTile)
      SettingRow(
        id: 'features_position',
        kind: 'choice',
        title: l.nativeDashboardsFeaturesPosition,
        value: card['features_position'] == 'inline' ? 'inline' : 'bottom',
        options: [
          ('bottom', l.nativeDashboardsMarginBottom),
          ('inline', l.nativeDashboardsFeaturesInline),
        ],
        apply: (v) => set('features_position', v == 'inline' ? 'inline' : null),
      ),
  ];

  List<SettingRow> action(String key, String title) => actionRows(
    context,
    card,
    key,
    title,
    type: type,
    views: views,
    manager: manager,
  );

  // A plugin card's own settings, each under its key on the card, in the
  // groups its manifest names. The groups come in the order their first
  // settings do, and a setting without one is in the card's own.
  final plugin = isPluginCardType(type) ? dashboardPluginCards[type] : null;
  final pluginGroups = <String, List<SettingRow>>{};
  for (final setting in plugin?.settings ?? const <PluginCardSetting>[]) {
    (pluginGroups[setting.group ?? plugin!.name] ??= []).add(
      _pluginRow(setting, card, entityNames),
    );
  }
  final hasActions =
      isPluginCardType(type) ||
      const {
        'tile',
        'button',
        'light',
        'sensor',
        'statistic',
        'thermostat',
        'picture-entity',
        'picture',
        'cover',
        'fan',
        'vacuum',
        'template',
        'gauge',
        'pill',
        'badges',
        'clock-weather',
        'calendar',
        'todo',
        'energy-flow',
        'mini-media-player',
      }.contains(type);
  final grid = parsed.grid;
  // A card that can size itself to its content keeps doing so until Fit
  // to content goes off, which hands the height to Rows.
  final auto = parsed.autoHeight;
  final fits = parsed.canFitContent || auto;
  // A stack's cards, each named by its kind and what it shows. One added
  // by its kind alone, as the remote admin adds it, starts as Add card
  // starts it.
  final stackCards = [
    if (card['cards'] case final List list)
      for (final c in list)
        if (c is Map) c.cast<String, Object?>(),
  ];
  String cardLabel(Map<String, Object?> c) {
    final kind = cardTypeName(context, '${c['type'] ?? 'tile'}');
    final entity = c['entity'] is String ? c['entity'] as String : null;
    final what =
        [
          c['name'],
          c['heading'],
          c['title'],
        ].whereType<String>().where((x) => x.trim().isNotEmpty).firstOrNull ??
        (entity == null
            ? null
            : manager?.entities[entity]?.friendlyName ?? entity);
    return what == null ? kind : '$kind · $what';
  }

  // The colors and the icon the card wears while conditions are met, in
  // place of its own: its icon and its color where the card draws its
  // entity's icon, and its background's. On a card of rows they color each
  // row by its own entity, and a condition that names no entity is about
  // the card's, or the row's.
  final rowsRuled = rowRuledCardTypes.contains(type);
  final ruleSubject = rowsRuled
      ? entityNames(card['entities']).firstOrNull?.$1
      : switch (card['entity']) {
          final String id when id.isNotEmpty => id,
          _ => null,
        };
  final colorRules = colorRulesRow(
    context,
    card['color_rules'],
    options: [
      if (cardDrawsRuledIcon(card)) ('icon', l.intercomCallButtonIcon),
      if (const {
            'tile',
            'button',
            'cover',
            'fan',
            'vacuum',
            'pill',
          }.contains(type) ||
          rowsRuled)
        ('color', l.nativeDashboardsIconColor),
      if (type != 'entities' &&
          type != 'glance' &&
          !parsed.bare &&
          (type != 'badges' || badgesShowBackground(card)))
        ('background_color', l.nativeDashboardsCardBackground),
    ],
    subject: ruleSubject,
    placeholder: rowsRuled
        ? l.nativeDashboardsEachEntity
        : ruleSubject == null
        ? null
        : l.nativeDashboardsCardEntity,
    manager: manager,
    set: (rules) => set('color_rules', rules),
  );

  return [
    if (general.isNotEmpty) SettingGroup('general', l.voiceGeneral, general),
    if (holds)
      SettingGroup(
        'cards',
        tabs ? l.nativeDashboardsTabs : l.nativeDashboardsStackCards,
        [
          SettingRow(
            id: 'cards',
            kind: 'cards',
            holder: type,
            title: tabs ? l.nativeDashboardsTabs : l.nativeDashboardsStackCards,
            value: stackCards,
            options: [
              for (final (i, c) in stackCards.indexed)
                (
                  '$i',
                  tabs ? '${tabLabel(c, i)} · ${cardLabel(c)}' : cardLabel(c),
                ),
            ],
            apply: (v) => set('cards', [
              if (v is List)
                for (final c in v)
                  if (c is Map)
                    c.length == 1 && c['type'] is String
                        ? newCard(c['type'] as String)
                        : c.cast<String, Object?>(),
            ]),
          ),
        ],
      ),
    // A tab's card names its tab and gives it an icon.
    if (holder == 'tabs')
      SettingGroup('tab', l.nativeDashboardsTab, [
        SettingRow(
          id: 'tab_name',
          kind: 'text',
          title: l.calendarEditName,
          value: '${card['tab_name'] ?? ''}',
          placeholder: tabLabel({...card}..remove('tab_name'), null),
          merge: true,
          apply: (v) => set('tab_name', '${v ?? ''}'.trim()),
        ),
        SettingRow(
          id: 'tab_icon',
          kind: 'icon',
          title: l.intercomCallButtonIcon,
          value: textOf(card['tab_icon']),
          apply: (v) => set('tab_icon', v),
        ),
      ]),
    for (final MapEntry(key: title, value: rows) in pluginGroups.entries)
      SettingGroup(
        title == plugin!.name ? 'plugin' : 'plugin:$title',
        title,
        rows,
      ),
    if (type == 'navigation')
      SettingGroup('buttons', l.nativeDashboardsCoverButtons, [
        navigationButtonsRow(context, card, views),
      ]),
    // A stack's look is its cards' own.
    if (appearance.isNotEmpty && !holds)
      SettingGroup('appearance', l.esphomeAppearance, appearance),
    if (type == 'cover')
      SettingGroup('controls', l.nativeDashboardsControls, controls),
    if (type == 'vacuum')
      SettingGroup('controls', l.nativeDashboardsControls, vacuumControls),
    if (type == 'fan')
      SettingGroup('controls', l.nativeDashboardsControls, fanRows),
    if (type == 'light') ...[
      SettingGroup('controls', l.nativeDashboardsControls, lightControls),
      SettingGroup('scenes', l.nativeDashboardsTemplateScenes, [lightScenes]),
    ],
    if (const {
      'entities',
      'mini-graph',
      'glance',
      'badges',
      'map',
    }.contains(type))
      SettingGroup(
        'entities',
        l.settingScreensaverGlanceEntitiesTitle,
        entities,
      ),
    if (type == 'mini-graph')
      SettingGroup('graph', l.nativeDashboardsGraph, graph),
    if (type == 'map') SettingGroup('map', l.nativeDashboardsMap, map),
    if (type == 'energy-flow')
      ...energyFlowGroups(context, card, manager: manager),
    if (type == 'clock-weather')
      SettingGroup('forecast', l.screensaverOverlayForecast, forecast),
    if (features.isNotEmpty)
      SettingGroup('features', l.groundControlFeatures, features),
    if (type == 'pill')
      SettingGroup('sub_buttons', l.nativeDashboardsSubButtons, subButtons),
    // A popup's header, then its size, the room around it and its look.
    if (popup) ...[
      SettingGroup('header', l.nativeDashboardsHeader, [
        SettingRow(
          id: 'show_header',
          kind: 'switch',
          title: l.nativeDashboardsPopupShowHeader,
          value: card['show_header'] != false,
          apply: (v) => set('show_header', v == false ? false : null),
        ),
        if (card['show_header'] != false) ...[
          // The line under its name, in place of its entity's state.
          template(
            'subtitle',
            l.nativeDashboardsHeadingStyleSubtitle,
            placeholder: "{{ states('sensor.temperature') }} °C",
          ),
          ...subButtons,
        ],
        ...popupLook.closing,
      ]),
      SettingGroup('size', l.nativeDashboardsSize, popupLook.size),
      SettingGroup('margins', l.nativeDashboardsMargins, popupLook.margins),
      SettingGroup(
        'appearance',
        l.screensaverOverlayAppearance,
        popupLook.look,
      ),
    ],
    if (hasActions)
      SettingGroup('actions', l.pluginActions, [
        ...action('tap_action', l.nativeDashboardsTap),
        // The view of the Calendar view a Calendar card's own tap opens
        // on.
        if (type == 'calendar' && card['tap_action'] is! Map)
          SettingRow(
            id: 'calendar_view',
            parent: 'tap_action',
            kind: 'select',
            title: l.settingScreensaverCalendarViewTitle,
            value: calendarCardViews.contains(card['calendar_view'])
                ? card['calendar_view']
                : 'default',
            options: [
              ('default', l.settingCalendarDefaultViewTitle),
              ('day', l.calendarViewDay),
              ('week', l.calendarViewWeek),
              ('month', l.calendarViewMonth),
              ('schedule', l.calendarViewSchedule),
            ],
            apply: (v) => set('calendar_view', v == 'default' ? null : v),
          ),
        ...action('hold_action', l.gestureHoldPress),
        // A Tile's or a Button's light, which its tap, its features and
        // its more info change.
        if (const {'tile', 'button'}.contains(type) &&
            (textOf(card['entity']) ?? '').startsWith('light.'))
          lightTransition(),
      ]),
    // Any card with a background or an icon to color.
    if (!const {'heading', 'separator', 'popup'}.contains(type))
      SettingGroup('colors', colorRules.title, [colorRules]),
    // A popup is never drawn in its section, so it has no place to size
    // or hide.
    if (!popup)
      SettingGroup('visibility', l.nativeDashboardsVisibility, [
        _visibility(context, card),
      ]),
    if (!popup)
      SettingGroup('size', l.nativeDashboardsSize, [
        SettingRow(
          id: 'columns',
          kind: 'step',
          title: l.nativeDashboardsWidth,
          value: grid.columns,
          shown: '${grid.columns} / 12',
          min: 1,
          max: 12,
          apply: (v) => auto
              ? withContentHeight(card, v as int)
              : withGrid(card, v as int, grid.rows),
        ),
        if (fits)
          SettingRow(
            id: 'fit',
            kind: 'switch',
            title: l.nativeDashboardsFitContent,
            value: auto,
            apply: (v) => v == true
                ? withContentHeight(card, grid.columns)
                : withGrid(card, grid.columns, grid.rows),
          ),
        if (!fits || !auto)
          SettingRow(
            id: 'rows',
            kind: 'step',
            title: l.nativeDashboardsRows,
            value: grid.rows,
            min: 1,
            max: 12,
            parent: fits ? 'fit' : null,
            apply: (v) => withGrid(card, grid.columns, v as int),
          ),
        // What a card that holds others does with the ones it has no room
        // for: a card as tall as its cards has none of them.
        if (holds && !auto)
          toggle(
            'scroll',
            l.nativeDashboardsScroll,
            on: card['scroll'] == true,
            store: (v) => v ? true : null,
            parent: 'fit',
          ),
        // The card's own Text scale, in place of its view's. Default
        // writes nothing, so the card follows its view. A Picture card
        // has no words to size.
        if (type != 'picture') ...[
          SettingRow(
            id: 'text_scale',
            kind: 'select',
            title: l.settingSendspinFullscreenTextScaleTitle,
            value: ownScalePercent(card['text_scale']) == null ? '' : 'own',
            options: [
              ('', l.nativeDashboardsThemeDefault),
              ('own', l.calendarColorCustom),
            ],
            // Its own starts at the one it had, so nothing moves until it
            // is changed.
            apply: (v) => set(
              'text_scale',
              v == 'own'
                  ? ownScalePercent(card['text_scale']) ?? textScale
                  : null,
            ),
          ),
          if (ownScalePercent(card['text_scale']) case final own?)
            SettingRow(
              id: 'text_scale_value',
              kind: 'step',
              title: l.screensaverOverlayScale,
              value: own,
              shown: '$own %',
              min: ownScaleLeast,
              max: ownScaleMost,
              step: 5,
              parent: 'text_scale',
              apply: (v) => set('text_scale', v),
            ),
        ],
        // The card's own Icon scale, on the cards that draw an entity's
        // icon at a size of its own and on the cards that hold others.
        // Default writes nothing, so the icons keep their usual size or
        // take the scale of the card that holds this one.
        if (DashboardCard.iconScaleTypes.contains(type)) ...[
          SettingRow(
            id: 'icon_scale',
            kind: 'select',
            title: l.nativeDashboardsIconScale,
            value: ownIconScalePercent(card['icon_scale']) == null ? '' : 'own',
            options: [
              ('', l.nativeDashboardsThemeDefault),
              ('own', l.calendarColorCustom),
            ],
            apply: (v) => set(
              'icon_scale',
              v == 'own'
                  ? ownIconScalePercent(card['icon_scale']) ?? iconScale
                  : null,
            ),
          ),
          if (ownIconScalePercent(card['icon_scale']) case final own?)
            SettingRow(
              id: 'icon_scale_value',
              kind: 'step',
              title: l.screensaverOverlayScale,
              value: own,
              shown: '$own %',
              min: ownScaleLeast,
              max: ownIconScaleMost,
              step: 10,
              parent: 'icon_scale',
              apply: (v) => set('icon_scale', v),
            ),
        ],
      ]),
  ];
}

/// The row the card editors draw for [setting] of a plugin card: its value
/// is the card's, or the setting's default while the card has none.
SettingRow _pluginRow(
  PluginCardSetting setting,
  Map<String, Object?> card,
  List<(String, String)> Function(Object? rows) entityNames,
) {
  final key = setting.key;
  final value = card[key] ?? setting.defaultValue;
  Map<String, Object?> set(Object? v) => withField(card, key, v);
  return switch (setting.type) {
    'number' => SettingRow(
      id: key,
      kind: 'step',
      title: setting.name,
      value: value is num ? value.round() : setting.min ?? 0,
      min: setting.min,
      max: setting.max,
      step: setting.step,
      apply: (v) => set(v is num ? v.round() : null),
    ),
    'switch' => SettingRow(
      id: key,
      kind: 'switch',
      title: setting.name,
      value: value == true,
      apply: (v) => set(v == true),
    ),
    'entity' => SettingRow(
      id: key,
      kind: 'entity',
      title: setting.name,
      value: textOf(value),
      domains: setting.domains,
      placeholder: setting.placeholder,
      allowClear: true,
      apply: (v) => key == 'entity'
          ? withCardEntity(card, v as String?)
          : set(v is String && v.isNotEmpty ? v : null),
    ).perKiosk(card, hides: key == 'entity' && hidesWithoutEntity(card)),
    'entities' => SettingRow(
      id: key,
      kind: 'entities',
      title: setting.name,
      value: [
        for (final row in (value is List ? value : const []))
          if (row is Map) row.cast<String, Object?>() else {'entity': '$row'},
      ],
      domains: setting.domains,
      options: entityNames(value),
      apply: (v) => set(v is List ? v : const []),
    ),
    'select' => SettingRow(
      id: key,
      kind: 'select',
      title: setting.name,
      value: value is String ? value : setting.options.firstOrNull?.$1,
      options: setting.options,
      apply: set,
    ),
    'color' || 'icon' => SettingRow(
      id: key,
      kind: setting.type,
      title: setting.name,
      value: textOf(value),
      placeholder: setting.placeholder,
      apply: set,
    ),
    // Rows of the setting's own fields, kept on the card as a list of
    // maps: a door's name, its sensor and its lock.
    'list' when setting.list != null => SettingRow(
      id: key,
      kind: 'list',
      title: setting.name,
      value: setting.cleanRows(value) ?? const <Map<String, Object?>>[],
      list: setting.list,
      apply: (v) => set(setting.cleanRows(v)),
    ),
    _ => SettingRow(
      id: key,
      kind: setting.type == 'template' ? 'template' : 'text',
      title: setting.name,
      value: '${value ?? ''}',
      placeholder: setting.placeholder,
      merge: true,
      apply: (v) => set('${v ?? ''}'.trim().isEmpty ? null : '$v'),
    ),
  };
}

SettingRow _visibility(BuildContext context, Map<String, Object?> part) =>
    SettingRow(
      id: 'visibility',
      kind: 'visibility',
      title: l10n(context).nativeDashboardsVisibility,
      value: [
        if (part['visibility'] case final List list)
          for (final c in list)
            if (c is Map) c.cast<String, Object?>(),
      ],
      apply: (v) =>
          withField(part, 'visibility', v is List && v.isNotEmpty ? v : null),
    );

/// The settings of the section [section] of [view], as the section
/// settings panel groups them. [cardGap] is the room the section takes
/// from its view between cards, which a room of its own starts from.
List<SettingGroup> sectionSettings(
  BuildContext context,
  DashboardView view,
  Map<String, Object?> section, {
  int cardGap = 8,
}) {
  final l = l10n(context);
  final max = view.maxColumns;
  final span = switch (section['column_span']) {
    final int n when n >= 1 => n.clamp(1, max),
    _ => 1,
  };
  return [
    SettingGroup('size', l.nativeDashboardsSize, [
      SettingRow(
        id: 'column_span',
        kind: 'step',
        title: l.nativeDashboardsWidth,
        value: span,
        shown: '$span / $max',
        min: 1,
        max: max,
        apply: (v) =>
            withField(section, 'column_span', v is int && v > 1 ? v : null),
      ),
      SettingRow(
        id: 'span_note',
        kind: 'note',
        title: l.nativeDashboardsSectionWidthHint,
      ),
    ]),
    // The section's own room between its cards, in place of its view's.
    // The room between sections is the view's alone.
    SettingGroup(
      'layout',
      l.nativeDashboardsLayout,
      spacingRows(
        context,
        section['spacing'],
        inherit: l.nativeDashboardsSpacingViewDefault,
        cardGap: cardGap,
        part: (spacing) => withField(section, 'spacing', spacing),
      ),
    ),
    SettingGroup('visibility', l.nativeDashboardsVisibility, [
      _visibility(context, section),
    ]),
  ];
}

/// The settings of [view], as the view settings panel groups them.
/// [edges] gives the room each side keeps by default on this screen.
/// [uiScale] and [textScale] are the two scales under Settings > Native
/// Dashboards in percent, which a scale of the view's own starts from.
/// [cardGap] and [sectionGap] are the room the view takes from its
/// dashboard between cards and between sections, which a room of its own
/// starts from. The ready-made gradients of its background show in their
/// dark look with [gradientDark].
List<SettingGroup> viewSettings(
  BuildContext context,
  DashboardView view, {
  required int Function(String side) edges,
  int uiScale = 100,
  int textScale = 100,
  int cardGap = 8,
  int sectionGap = 16,
  bool gradientDark = false,
}) {
  final l = l10n(context);
  final raw = view.raw;
  Map<String, Object?> set(String key, Object? value) =>
      withField(raw, key, value);
  // Whole percents adding up to 100, as the column steppers show them.
  final pct = [for (final s in view.columnWidths) (s * 100).round()];
  pct[pct.length - 1] += 100 - pct.fold(0, (a, b) => a + b);
  return [
    SettingGroup('general', l.voiceGeneral, [
      SettingRow(
        id: 'title',
        kind: 'text',
        title: l.calendarEditName,
        value: '${raw['title'] ?? ''}',
        merge: true,
        apply: (v) => set('title', '${v ?? ''}'.trim()),
      ),
      SettingRow(
        id: 'icon',
        kind: 'icon',
        title: l.intercomCallButtonIcon,
        value: view.icon,
        apply: (v) => set('icon', v),
      ),
    ]),
    SettingGroup('layout', l.nativeDashboardsLayout, [
      SettingRow(
        id: 'max_columns',
        kind: 'step',
        title: l.nativeDashboardsMaxSections,
        value: view.maxColumns,
        min: 1,
        max: 4,
        // Four is Home Assistant's default, left out.
        apply: (v) => set('max_columns', v == 4 ? null : v),
      ),
      if (view.maxColumns > 1)
        SettingRow(
          id: 'column_widths',
          kind: 'columns',
          title: l.nativeDashboardsEqualWidths,
          value: pct,
          apply: (v) => set(
            'column_widths',
            v is List && v.isNotEmpty ? [for (final x in v) x as num] : null,
          ),
        ),
      // The view's own room between cards and between sections, in place
      // of its dashboard's.
      ...spacingRows(
        context,
        view.raw['spacing'],
        inherit: l.nativeDashboardsPopupPositionDashboard,
        cardGap: cardGap,
        sectionGap: sectionGap,
        part: (spacing) => set('spacing', spacing),
      ),
    ]),
    SettingGroup('margins', l.nativeDashboardsMargins, [
      for (final (side, title) in [
        ('top', l.nativeDashboardsMarginTop),
        ('left', l.nativeDashboardsMarginLeft),
        ('bottom', l.nativeDashboardsMarginBottom),
        ('right', l.nativeDashboardsMarginRight),
      ])
        SettingRow(
          id: 'margin:$side',
          kind: 'step',
          title: title,
          value: edges(side),
          shown: '${edges(side)} px',
          min: 0,
          max: 200,
          step: 4,
          apply: (v) => set('margins', {
            if (raw['margins'] case final Map old)
              ...old.cast<String, Object?>(),
            side: v,
          }),
        ),
    ]),
    // The view's own UI scale and Text scale, in place of the two under
    // Settings > Native Dashboards while the view is on screen. Default
    // writes nothing, so the view follows Settings.
    SettingGroup('sizing', l.nativeDashboardsSizing, [
      for (final (key, title, settings) in [
        ('ui_scale', l.settingNativeDashboardsUiScaleTitle, uiScale),
        ('text_scale', l.settingSendspinFullscreenTextScaleTitle, textScale),
      ]) ...[
        SettingRow(
          id: key,
          kind: 'select',
          title: title,
          value: ownScalePercent(raw[key]) == null ? '' : 'own',
          options: [
            ('', l.nativeDashboardsThemeDefault),
            ('own', l.calendarColorCustom),
          ],
          // Its own starts at the one of Settings, so nothing moves until
          // it is changed.
          apply: (v) => set(
            key,
            v == 'own' ? ownScalePercent(raw[key]) ?? settings : null,
          ),
        ),
        if (ownScalePercent(raw[key]) case final own?)
          SettingRow(
            id: '${key}_value',
            kind: 'step',
            title: l.screensaverOverlayScale,
            value: own,
            shown: '$own %',
            min: ownScaleLeast,
            max: ownScaleMost,
            step: 5,
            parent: key,
            apply: (v) => set(key, v),
          ),
      ],
    ]),
    // The view's own background, over its dashboard's.
    SettingGroup(
      'background',
      l.voiceBackground,
      backgroundRows(
        context,
        raw['background'],
        inherit: l.nativeDashboardsPopupPositionDashboard,
        gradientDark: gradientDark,
        part: (background) => set('background', background),
      ),
    ),
    SettingGroup('visibility', l.nativeDashboardsVisibility, [
      _visibility(context, raw),
    ]),
  ];
}

/// The rows of a popup's look: where it opens ([place]), how large it is
/// ([size]), the room it keeps from the screen's edges ([margins]), its
/// sheet and the page behind it ([look]) and how it closes ([closing]).
///
/// [raw] is a Popup card, whose keys are the look's own, or a dashboard
/// document, which names each with [prefix] in front, for all its popups.
/// A card's rows give the card with the new value through [part] and name
/// [inherit] for a value of none of its own, which leaves it to the
/// dashboard. A dashboard's rows give the document through [doc].
({
  List<SettingRow> place,
  List<SettingRow> size,
  List<SettingRow> margins,
  List<SettingRow> look,
  List<SettingRow> closing,
})
popupLookRows(
  BuildContext context,
  Map<String, Object?> raw, {
  String prefix = '',
  String? inherit,
  Map<String, Object?> Function(String key, Object? value)? part,
  Map<String, Object?> Function(
    Map<String, Object?> doc,
    String key,
    Object? value,
  )?
  doc,
}) {
  final l = l10n(context);
  Object? at(String key) => raw['$prefix$key'];
  // A row that stores what [store] makes of its value under [key].
  SettingRow row({
    required String id,
    required String key,
    required String kind,
    required String title,
    required Object? value,
    required Object? Function(Object? value) store,
    List<(String, String)> options = const [],
    String? placeholder,
    String? parent,
  }) => SettingRow(
    id: '$prefix$id',
    kind: kind,
    title: title,
    value: value,
    options: options,
    placeholder: placeholder,
    parent: parent == null ? null : '$prefix$parent',
    merge: kind == 'text',
    apply: part == null ? null : (v) => part(key, store(v)),
    applyDoc: doc == null ? null : (d, v) => doc(d, key, store(v)),
  );
  // A length typed in: pixels, or a percent of the screen.
  SettingRow length(String key, String title, String usual) => row(
    id: key,
    key: key,
    kind: 'text',
    title: title,
    value: PopupLength.parse(at(key))?.shown ?? '',
    placeholder: inherit ?? usual,
    store: (v) => PopupLength.parse('${v ?? ''}'.trim())?.stored,
  );
  String plain(num n) => n == n.roundToDouble() ? '${n.round()}' : '$n';
  // A number typed in, from 0 to [most]. [scale] is what the field shows
  // of what is stored, such as 100 for a percent of a share.
  num? typed(Object? v, num most, [num scale = 1]) {
    final n = num.tryParse('${v ?? ''}'.replaceAll('%', '').trim());
    if (n == null || !n.isFinite || n < 0) return null;
    final stored = (n > most * scale ? most * scale : n) / scale;
    return stored == stored.roundToDouble() ? stored.round() : stored;
  }

  // One part of an object such as `margins`, left out when empty. The
  // object goes with its last part.
  Map<String, Object?>? withPart(String key, String name, Object? value) {
    final next = {...mapOf(at(key))};
    if (value == null) {
      next.remove(name);
    } else {
      next[name] = value;
    }
    return next.isEmpty ? null : next;
  }

  num? numberAt(String key, [String? name]) {
    final v = name == null ? at(key) : mapOf(at(key))[name];
    return v is num && v.isFinite && v >= 0 ? v : null;
  }

  final position = switch (at('position')) {
    final String p when popupPositions.contains(p) => p,
    _ => null,
  };
  final height = popupHeight(at('height'));
  final closes = at('close_button');
  final outside = at('close_on_backdrop');
  final onOff = [('true', l.pluginOn), ('false', l.screensaverOff)];
  return (
    place: [
      // A list, since the names do not fit side by side in every
      // language. A dashboard's popups are at the bottom until it says,
      // so the bottom writes nothing there.
      row(
        id: 'position',
        key: 'position',
        kind: 'select',
        title: l.nativeDashboardsPopupPosition,
        value: position ?? (inherit == null ? 'bottom' : 'default'),
        options: [
          if (inherit != null) ('default', inherit),
          ('bottom', l.nativeDashboardsMarginBottom),
          ('center', l.nativeDashboardsAlignCenter),
          ('top', l.nativeDashboardsMarginTop),
          ('left', l.nativeDashboardsMarginLeft),
          ('right', l.nativeDashboardsMarginRight),
          ('top-left', l.screensaverMediaTopLeft),
          ('top-right', l.screensaverMediaTopRight),
          ('bottom-left', l.screensaverMediaBottomLeft),
          ('bottom-right', l.screensaverMediaBottomRight),
        ],
        store: (v) =>
            popupPositions.contains(v) && (inherit != null || v != 'bottom')
            ? v
            : null,
      ),
    ],
    size: [
      length('width', l.nativeDashboardsWidth, plain(popupWidth)),
      // As tall as its cards, its maximum height, or a height of its
      // own, which starts at half the screen.
      row(
        id: 'height',
        key: 'height',
        kind: 'select',
        title: l.nativeDashboardsHeight,
        value: switch (height) {
          'content' => 'content',
          'full' => 'full',
          PopupLength() => 'own',
          _ => inherit == null ? 'content' : 'default',
        },
        options: [
          if (inherit != null) ('default', inherit),
          ('content', l.nativeDashboardsFitContent),
          ('full', l.nativeDashboardsPopupMaxHeight),
          ('own', l.calendarColorCustom),
        ],
        store: (v) => switch (v) {
          'full' => 'full',
          'own' => height is PopupLength ? height.stored : '50%',
          // A dashboard's popups fit their cards until it says.
          'content' when inherit != null => 'content',
          _ => null,
        },
      ),
      if (height is PopupLength)
        row(
          id: 'height_value',
          key: 'height',
          kind: 'text',
          title: l.nativeDashboardsHeight,
          value: height.shown,
          parent: 'height',
          store: (v) =>
              (PopupLength.parse('${v ?? ''}'.trim()) ?? height).stored,
        ),
      length(
        'max_height',
        l.nativeDashboardsPopupMaxHeight,
        '${plain(popupMaxHeight * 100)}%',
      ),
      SettingRow(
        id: '${prefix}size_note',
        kind: 'note',
        title: l.nativeDashboardsPopupSizeHint,
      ),
    ],
    margins: [
      for (final (side, title) in [
        ('top', l.nativeDashboardsMarginTop),
        ('bottom', l.nativeDashboardsMarginBottom),
        ('left', l.nativeDashboardsMarginLeft),
        ('right', l.nativeDashboardsMarginRight),
      ])
        row(
          id: 'margin_$side',
          key: 'margins',
          kind: 'text',
          title: title,
          value: switch (numberAt('margins', side)) {
            final n? => plain(n),
            _ => '',
          },
          // What its position gives it.
          placeholder: inherit ?? l.nativeDashboardsAuto,
          store: (v) => withPart('margins', side, typed(v, popupMarginMost)),
        ),
    ],
    look: [
      row(
        id: 'radius',
        key: 'radius',
        kind: 'text',
        title: l.nativeDashboardsPopupRadius,
        value: switch (numberAt('radius')) {
          final n? => plain(n),
          _ => '',
        },
        placeholder: inherit ?? l.nativeDashboardsThemeDefault,
        store: (v) => typed(v, popupRadiusMost),
      ),
      row(
        id: 'background_color',
        key: 'background_color',
        kind: 'color',
        title: l.voiceBackground,
        value: textOf(at('background_color')),
        store: (v) => v is String && v.isNotEmpty ? v : null,
      ),
      // How dark the page behind it goes, typed as a percent and kept
      // as a share of 1.
      row(
        id: 'backdrop_dim',
        key: 'backdrop',
        kind: 'text',
        title: l.nativeDashboardsPopupDim,
        value: switch (numberAt('backdrop', 'dim')) {
          final n? => '${plain(((n > 1 ? 1 : n) * 100).roundToDouble())}%',
          _ => '',
        },
        placeholder: inherit ?? l.nativeDashboardsThemeDefault,
        store: (v) => withPart('backdrop', 'dim', typed(v, 1, 100)),
      ),
      row(
        id: 'backdrop_blur',
        key: 'backdrop',
        kind: 'text',
        title: l.nativeDashboardsPopupBlur,
        value: switch (numberAt('backdrop', 'blur')) {
          final n? => plain(n),
          _ => '',
        },
        placeholder: inherit ?? '0',
        store: (v) => withPart('backdrop', 'blur', typed(v, popupBlurMost)),
      ),
      SettingRow(
        id: '${prefix}backdrop_note',
        kind: 'note',
        title: l.nativeDashboardsPopupBlurHint,
      ),
    ],
    closing: [
      // A popup with no handle to drag it away by has a close button
      // until it says.
      row(
        id: 'close_button',
        key: 'close_button',
        kind: 'select',
        title: l.nativeDashboardsShowCloseButton,
        value: closes is bool ? '$closes' : '',
        options: [('', inherit ?? l.nativeDashboardsAuto), ...onOff],
        store: (v) => switch (v) {
          'true' => true,
          'false' => false,
          _ => null,
        },
      ),
      // A touch outside a popup closes it until it says. A card says
      // either, over its dashboard.
      if (inherit != null)
        row(
          id: 'close_on_backdrop',
          key: 'close_on_backdrop',
          kind: 'select',
          title: l.nativeDashboardsPopupCloseOutside,
          value: outside is bool ? '$outside' : '',
          options: [('', inherit), ...onOff],
          store: (v) => switch (v) {
            'true' => true,
            'false' => false,
            _ => null,
          },
        )
      else
        row(
          id: 'close_on_backdrop',
          key: 'close_on_backdrop',
          kind: 'switch',
          title: l.nativeDashboardsPopupCloseOutside,
          value: outside != false,
          store: (v) => v == false ? false : null,
        ),
    ],
  );
}

/// The rows of a dashboard's or a view's own room between cards and
/// between sections ([raw], its `spacing`): for each a choice of
/// [inherit] or Custom, and with Custom the room in pixels. Custom starts
/// at [cardGap] or [sectionGap], what the part takes until then. A
/// section has the room between its cards alone, with no [sectionGap]. A
/// view or a section writes its part with [part], a dashboard its
/// document with [doc].
List<SettingRow> spacingRows(
  BuildContext context,
  Object? raw, {
  required String inherit,
  required int cardGap,
  int? sectionGap,
  Map<String, Object?> Function(Map<String, Object?>? spacing)? part,
  Map<String, Object?> Function(
    Map<String, Object?> doc,
    String between,
    num? value,
  )?
  doc,
}) {
  final l = l10n(context);
  return [
    for (final (between, title, usual) in [
      ('cards', l.nativeDashboardsSpaceBetweenCards, cardGap),
      if (sectionGap != null)
        ('sections', l.nativeDashboardsSpaceBetweenSections, sectionGap),
    ]) ...[
      SettingRow(
        id: 'spacing:$between',
        kind: 'select',
        title: title,
        value: ownSpacing(raw, between) == null ? '' : 'own',
        options: [('', inherit), ('own', l.calendarColorCustom)],
        // Its own starts at the room it has, so the cards stay where they
        // are until it is changed.
        apply: part == null
            ? null
            : (v) => part(
                spacingWith(
                  raw,
                  between,
                  v == 'own' ? ownSpacing(raw, between) ?? usual : null,
                ),
              ),
        applyDoc: doc == null
            ? null
            : (d, v) => doc(
                d,
                between,
                v == 'own' ? ownSpacing(raw, between) ?? usual : null,
              ),
      ),
      if (ownSpacing(raw, between)?.round() case final own?)
        SettingRow(
          id: 'spacing:${between}_value',
          kind: 'step',
          title: l.nativeDashboardsSpacing,
          value: own,
          shown: '$own px',
          min: 0,
          max: spacingMost,
          step: 2,
          parent: 'spacing:$between',
          apply: part == null
              ? null
              : (v) => part(spacingWith(raw, between, v is num ? v : own)),
          applyDoc: doc == null
              ? null
              : (d, v) => doc(d, between, v is num ? v : own),
        ),
    ],
  ];
}

/// The rows of a dashboard's or a view's own background ([raw], its
/// `background`): its kind, then the color, the gradient or the address of
/// the kind picked. [inherit] names the choice of none of its own, which leaves the
/// background to what it would be without it: the dashboard's for a view,
/// the one of Settings > Native Dashboards for a dashboard. A view's rows
/// give the view with the new background through [part], a dashboard's the
/// document through [doc]. The ready-made gradients show in their dark look
/// with [gradientDark].
List<SettingRow> backgroundRows(
  BuildContext context,
  Object? raw, {
  required String inherit,
  required bool gradientDark,
  Map<String, Object?> Function(Map<String, Object?>? background)? part,
  Map<String, Object?> Function(
    Map<String, Object?> doc,
    Map<String, Object?>? background,
  )?
  doc,
}) {
  final l = l10n(context);
  final kind = switch (raw) {
    final Map m when ownBackgroundKinds.contains(m['type']) =>
      m['type'] as String,
    _ => '',
  };
  SettingRow row(
    String id,
    String rowKind,
    String title,
    Object? value,
    Map<String, Object?>? Function(Object? value) next, {
    List<(String, String)> options = const [],
    String? placeholder,
    bool child = false,
  }) => SettingRow(
    id: id,
    kind: rowKind,
    title: title,
    value: value,
    options: options,
    placeholder: placeholder,
    merge: rowKind == 'text',
    dark: gradientDark,
    parent: child ? 'background' : null,
    apply: part == null ? null : (v) => part(next(v)),
    applyDoc: doc == null ? null : (d, v) => doc(d, next(v)),
  );
  final own = raw is Map ? raw : const {};
  return [
    row(
      'background',
      'select',
      l.voiceBackground,
      kind,
      (v) => backgroundOfKind(raw, '${v ?? ''}'),
      options: [
        ('', inherit),
        ('skin', l.nativeDashboardsSkin),
        ('color', l.calendarEditColor),
        ('gradient', l.nativeDashboardsGradient),
        ('image', l.screensaverModeUrl),
      ],
    ),
    if (kind == 'color')
      row(
        'background_color',
        'color',
        l.nativeDashboardsCardBackground,
        textOf(own['color']),
        (v) => backgroundWith(raw, 'color', v),
        child: true,
      ),
    if (kind == 'gradient')
      row(
        'background_gradient',
        'gradient',
        l.nativeDashboardsGradient,
        textOf(own['gradient']) ?? defaultGradient,
        // Only a gradient the app draws is written.
        (v) => v is String && isGradient(v)
            ? backgroundWith(
                raw,
                'gradient',
                gradientPresets.containsKey(v) ? v : cleanGradient(v),
              )
            : own.cast<String, Object?>(),
        options: gradientChoices(l),
        child: true,
      ),
    // A full address, or a path on Home Assistant.
    if (kind == 'image')
      row(
        'background_image',
        'text',
        l.screensaverModeUrl,
        '${own['image'] ?? ''}',
        (v) => backgroundWith(raw, 'image', v),
        placeholder: '/local/wall.jpg',
        child: true,
      ),
  ];
}

/// The skins a dashboard can wear, by the Skin setting's value with their
/// names: the built-in ones, then the ones plugins bring.
List<(String, String)> dashboardSkinChoices(BuildContext context) => [
  for (final id in defs.nativeDashboardsTheme.options ?? const <String>[])
    (
      id,
      defs.nativeDashboardsTheme.localizedOption(
        context,
        id,
        defs.nativeDashboardsTheme.optionLabels?[id] ?? id,
      ),
    ),
  for (final e in dashboardSkins.names.entries) (e.key, e.value),
];

/// The settings of the whole dashboard [d], as the Dashboard settings
/// panel groups them: the order of its views, and the view it goes back to
/// when no one uses it with how long it waits. Each row changes the
/// dashboard's document ([SettingRow.applyDoc]). [gradientDark] is as in
/// [viewSettings].
List<SettingGroup> dashboardSettings(
  BuildContext context,
  NativeDashboard d, {
  int cardGap = 8,
  int sectionGap = 16,
  bool gradientDark = false,
}) {
  final l = l10n(context);
  final views = d.views;
  final back = d.idleReturn;
  // The skin of Settings first, then every skin, then the dashboard's own
  // when the kiosk lacks it.
  final known = dashboardSkinChoices(context);
  final skins = [
    ('', l.nativeDashboardsSkinSameAsSettings),
    ...known,
    if (d.skin case final own? when !known.any((o) => o.$1 == own))
      (own, isPluginDashboardSkin(own) ? l.voiceSkinUnavailablePlugin : own),
  ];
  return [
    // The order of the view tabs, dragged in a list.
    if (views.length > 1)
      SettingGroup('order', l.nativeDashboardsViewOrder, [
        SettingRow(
          id: 'view_order',
          kind: 'views',
          title: l.nativeDashboardsViewOrder,
          value: [
            for (final v in views)
              {
                'path': v.path,
                'title': v.title,
                'icon': v.icon ?? 'mdi:view-dashboard-outline',
              },
          ],
          applyDoc: (doc, v) => orderViews(doc, [
            if (v is List)
              for (final x in v) x is Map ? '${x['path'] ?? ''}' : '$x',
          ]),
        ),
      ]),
    // The view is kept by its path, so it stays the same view when the
    // views change places. Turning it on starts with the kiosk's default view.
    SettingGroup('idle_return', l.nativeDashboardsReturnToView, [
      SettingRow(
        id: 'idle_return',
        kind: 'switch',
        title: l.nativeDashboardsReturnWhenIdle,
        value: back != null,
        applyDoc: (doc, v) => withIdleReturn(doc, v == true ? '' : null),
      ),
      if (back != null) ...[
        SettingRow(
          id: 'idle_return_view',
          parent: 'idle_return',
          kind: 'select',
          title: l.libraryView,
          value: back.view ?? '',
          options: [
            ('', l.nativeDashboardsDefaultView),
            for (final v in views) (v.path, v.title),
          ],
          applyDoc: (doc, v) =>
              withIdleReturn(doc, '$v', seconds: back.seconds),
        ),
        SettingRow(
          id: 'idle_return_seconds',
          parent: 'idle_return',
          kind: 'step',
          title: l.nativeDashboardsReturnAfter,
          value: back.seconds,
          shown: '${back.seconds} s',
          min: idleReturnLeast,
          max: idleReturnMost,
          step: 10,
          applyDoc: (doc, v) => withIdleReturn(
            doc,
            back.view ?? '',
            seconds: v is num ? v.round() : back.seconds,
          ),
        ),
      ],
      SettingRow(
        id: 'idle_return_note',
        kind: 'note',
        title: l.nativeDashboardsReturnWhenIdleHint,
      ),
    ]),
    // The X of a dashboard opened over the kiosk. The start dashboard and
    // a Compass view never draw one, and the row is there all the same,
    // since the same dashboard can be opened either way.
    SettingGroup('close_button', l.nativeDashboardsCloseButton, [
      SettingRow(
        id: 'close_button',
        kind: 'switch',
        title: l.nativeDashboardsShowCloseButton,
        value: d.closeButton,
        applyDoc: (doc, v) => withCloseButton(doc, v != false),
      ),
      SettingRow(
        id: 'close_button_note',
        kind: 'note',
        title: l.nativeDashboardsShowCloseButtonHint,
      ),
    ]),
    // What a card with no name of its own calls its entity: Home
    // Assistant's full name, which has the device's name in front, or
    // with the switch on the entity's own.
    SettingGroup('entity_names', l.nativeDashboardsEntityNames, [
      SettingRow(
        id: 'short_names',
        kind: 'switch',
        title: l.nativeDashboardsShortNames,
        value: d.shortNames,
        applyDoc: (doc, v) => withShortNames(doc, on: v == true),
      ),
      SettingRow(
        id: 'short_names_note',
        kind: 'note',
        title: l.nativeDashboardsShortNamesHint,
      ),
    ]),
    // Where the dashboard's popups open, how large they are, what they
    // look like and how they close, but for a Popup card with its own.
    // The groups are there with no Popup card too, since a plugin card
    // can bring a popup of its own.
    ...() {
      final rows = popupLookRows(
        context,
        d.raw,
        prefix: 'popup_',
        doc: withPopupDefault,
      );
      String under(String title) => '${l.nativeDashboardsPopup} · $title';
      return [
        SettingGroup('popup', l.nativeDashboardsPopup, [
          ...rows.place,
          ...rows.closing,
        ]),
        SettingGroup('popup_size', under(l.nativeDashboardsSize), rows.size),
        SettingGroup(
          'popup_margins',
          under(l.nativeDashboardsMargins),
          rows.margins,
        ),
        SettingGroup(
          'popup_appearance',
          under(l.screensaverOverlayAppearance),
          rows.look,
        ),
      ];
    }(),
    // The room every view keeps between its cards and between its
    // sections, but for a view with a room of its own. [cardGap] and
    // [sectionGap] are the usual ones on this screen.
    SettingGroup(
      'layout',
      l.nativeDashboardsLayout,
      spacingRows(
        context,
        d.raw['spacing'],
        inherit: l.nativeDashboardsThemeDefault,
        cardGap: cardGap,
        sectionGap: sectionGap,
        doc: withDashboardSpacing,
      ),
    ),
    // The dashboard's own skin, in place of the one of Settings > Native
    // Dashboards. A skin the dashboard names and the kiosk lacks, such as
    // a plugin's whose plugin is gone, stays in the list so it shows what
    // the dashboard holds.
    SettingGroup('skin', l.nativeDashboardsSkin, [
      SettingRow(
        id: 'skin',
        kind: 'select',
        title: l.nativeDashboardsSkin,
        value: d.skin ?? '',
        options: skins,
        // Only a skin of the list is written.
        applyDoc: (doc, v) => skins.any((o) => o.$1 == v)
            ? withSkin(doc, v is String && v.isNotEmpty ? v : null)
            : doc,
      ),
    ]),
    // The dashboard's own background, over the one of Settings > Native
    // Dashboards. A view's own goes over this one.
    SettingGroup(
      'background',
      l.voiceBackground,
      backgroundRows(
        context,
        d.raw['background'],
        inherit: l.nativeDashboardsThemeDefault,
        gradientDark: gradientDark,
        doc: withDashboardBackground,
      ),
    ),
  ];
}

/// The buttons of the Navigation card [card] as a `buttons` row: its own,
/// or a button for each of [views] until one is changed. Each is a map of
/// `icon`, `name`, `navigation_path` (a view's path or a link such as
/// `ks://calendar`) and `icon_color`. The row's options are the views to
/// go to. Clearing it goes back to the views.
/// The popups of a dashboard with [views], for a Go to list: each by its
/// `#` link, named "Popup · " and its name.
List<(String, String)> popupOptions(
  BuildContext context,
  List<DashboardView> views,
) {
  final l = l10n(context);
  return [
    for (final v in views)
      for (final section in [?v.header, ...v.sections, ?v.footer])
        for (final c in section.cards)
          if (c.isPopup && c.popupHash.isNotEmpty)
            (
              '#${c.popupHash}',
              '${l.nativeDashboardsPopup} · ${c.name ?? c.popupHash}',
            ),
  ];
}

/// The name a Navigation button takes from what it goes to, until named:
/// a view's title, or a popup's name without the "Popup · " before it.
String navigationTargetName(String path, String label) {
  if (!path.startsWith('#')) return label;
  final dot = label.indexOf(' · ');
  return dot < 0 ? label : label.substring(dot + 3);
}

SettingRow navigationButtonsRow(
  BuildContext context,
  Map<String, Object?> card,
  List<DashboardView> views,
) {
  final own = card['buttons'];
  final custom = own is List && own.isNotEmpty;
  return SettingRow(
    id: 'buttons',
    kind: 'buttons',
    title: l10n(context).nativeDashboardsCoverButtons,
    value: custom
        ? [
            for (final b in own)
              if (b is Map) b.cast<String, Object?>(),
          ]
        : [
            for (final v in views)
              {
                'icon': v.icon ?? 'mdi:view-dashboard-outline',
                'name': v.title,
                'navigation_path': v.path,
              },
          ],
    // Its views, and its popups, which a button opens over the view.
    options: [
      for (final v in views) (v.path, v.title),
      ...popupOptions(context, views),
    ],
    allowClear: custom,
    apply: (v) => withField(card, 'buttons', v is List ? v : null),
  );
}

/// The settings of the dock [dock], as its settings panel groups them.
/// [edges] gives the room the dock keeps on each side where it stands and
/// [cardGap] the usual room between its cards on this screen, which a
/// room of its own starts from. Without them the dock is taken to stand
/// alone on its edge of a regular screen.
List<SettingGroup> dockSettings(
  BuildContext context,
  Map<String, Object?> dock,
  ScreenClass screen, {
  int Function(String side)? edges,
  int? cardGap,
}) {
  final l = l10n(context);
  Map<String, Object?> set(String key, Object? value) =>
      withField(dock, key, value);
  final edge = switch (dock['edge']) {
    final String e when dockEdges.contains(e) => e,
    _ => 'left',
  };
  final side = edge == 'left' || edge == 'right';
  final usual = defaultDockSize(edge, screen).round();
  final size = switch (dock['size']) {
    final num v when v > 0 => v.round(),
    _ => usual,
  };
  final flat = dock['style'] == 'flat';
  final room = dockPadding(DashboardMetrics.of(screen));
  // The side that faces the view keeps half the usual room.
  final facing = switch (edge) {
    'left' => 'right',
    'right' => 'left',
    'top' => 'bottom',
    _ => 'top',
  };
  int margin(String side) =>
      edges?.call(side) ?? (side == facing ? room / 2 : room).round();
  return [
    SettingGroup('general', l.voiceGeneral, [
      SettingRow(
        id: 'edge',
        kind: 'select',
        title: l.nativeDashboardsDockEdge,
        value: edge,
        options: [
          ('left', l.nativeDashboardsMarginLeft),
          ('right', l.nativeDashboardsMarginRight),
          ('top', l.nativeDashboardsMarginTop),
          ('bottom', l.nativeDashboardsMarginBottom),
        ],
        // A new edge starts at its own usual size.
        apply: (v) => withField(set('edge', v), 'size', null),
      ),
      SettingRow(
        id: 'style',
        kind: 'choice',
        title: l.nativeDashboardsHeadingStyle,
        value: dock['style'] == 'flat' ? 'flat' : 'floating',
        options: [
          ('floating', l.nativeDashboardsDockFloating),
          ('flat', l.nativeDashboardsDockFlat),
        ],
        apply: (v) => set('style', v == 'flat' ? 'flat' : null),
      ),
      SettingRow(
        id: 'size',
        kind: 'step',
        title: side ? l.nativeDashboardsWidth : l.nativeDashboardsHeight,
        value: size,
        shown: '$size px',
        // Down to a slim bar of icons.
        min: 32,
        max: 320,
        step: 4,
        apply: (v) => set('size', v == usual ? null : v),
      ),
      // Where its cards stand when they do not fill it, such as a
      // Navigation card half as wide as its bar.
      SettingRow(
        id: 'alignment',
        kind: 'choice',
        title: l.nativeDashboardsAlignment,
        value: switch (dock['alignment']) {
          'center' => 'center',
          'end' => 'end',
          _ => 'start',
        },
        options: [
          (
            'start',
            side ? l.nativeDashboardsMarginTop : l.nativeDashboardsAlignLeft,
          ),
          ('center', l.nativeDashboardsAlignCenter),
          (
            'end',
            side
                ? l.nativeDashboardsMarginBottom
                : l.nativeDashboardsAlignRight,
          ),
        ],
        apply: (v) => set('alignment', v == 'start' ? null : v),
      ),
      SettingRow(
        id: 'order_note',
        kind: 'note',
        title: l.nativeDashboardsDockOrderHint,
      ),
    ]),
    // A floating dock's own room between its cards and around them. A
    // flat dock's cards fill it, so it has neither.
    if (!flat) ...[
      SettingGroup(
        'layout',
        l.nativeDashboardsLayout,
        spacingRows(
          context,
          dock['spacing'],
          inherit: l.nativeDashboardsThemeDefault,
          cardGap: cardGap ?? room.round(),
          part: (spacing) => set('spacing', spacing),
        ),
      ),
      SettingGroup('margins', l.nativeDashboardsMargins, [
        for (final (side, title) in [
          ('top', l.nativeDashboardsMarginTop),
          ('left', l.nativeDashboardsMarginLeft),
          ('bottom', l.nativeDashboardsMarginBottom),
          ('right', l.nativeDashboardsMarginRight),
        ])
          SettingRow(
            id: 'margin:$side',
            kind: 'step',
            title: title,
            value: margin(side),
            shown: '${margin(side)} px',
            min: 0,
            max: dockMarginMost,
            step: 2,
            apply: (v) => set('margins', {
              if (dock['margins'] case final Map old)
                ...old.cast<String, Object?>(),
              side: v,
            }),
          ),
      ]),
    ],
    SettingGroup('visibility', l.nativeDashboardsVisibility, [
      _visibility(context, dock),
    ]),
  ];
}

/// A Tap or Hold action's rows: the kind, then what it needs under it.
/// Perform action takes Home Assistant's action, an optional entity and
/// optional data. Navigate takes a view of the dashboard or a link. An
/// action set here, other than Nothing, can ask before it runs, with a
/// question of its own.
/// [type] names what Default does, or [defaultLabel] when given, such as a
/// badge's, which runs its Badges card's action.
List<SettingRow> actionRows(
  BuildContext context,
  Map<String, Object?> card,
  String key,
  String title, {
  required String type,
  List<DashboardView> views = const [],
  NativeDashboardManager? manager,
  String? defaultLabel,
}) {
  final l = l10n(context);
  Map<String, Object?> set(String key, Object? value) =>
      withField(card, key, value);
  final cardEntity = card['entity'] is String ? card['entity'] as String : null;
  final own = card[key] is Map
      ? (card[key] as Map).cast<String, Object?>()
      : null;
  final kind = switch (own?['action']) {
    null => 'default',
    'call-service' => 'perform-action',
    final a => '$a',
  };
  // A Picture card can open its picture over the whole screen.
  final fullscreen = type == 'picture';
  final known = {
    'default',
    if (fullscreen) 'fullscreen',
    'toggle',
    'more-info',
    'history',
    'perform-action',
    'navigate',
    'kiosk-action',
    'none',
  };
  final custom = !known.contains(kind);
  // One field of the action, left out when empty.
  Map<String, Object?> part(String field, Object? value) {
    final next = {...?own};
    if (value == null ||
        (value is String && value.isEmpty) ||
        (value is Map && value.isEmpty)) {
      next.remove(field);
    } else {
      next[field] = value;
    }
    return set(key, next);
  }

  final service = '${own?['perform_action'] ?? own?['service'] ?? ''}';
  final target = own?['target'] is Map
      ? (own!['target'] as Map).cast<String, Object?>()
      : const <String, Object?>{};
  final ids = target['entity_id'];
  final targetEntity = ids is String
      ? ids
      : ids is List && ids.isNotEmpty
      ? '${ids.first}'
      : null;
  // The entity domains the action acts on, once Home Assistant's list of
  // actions has loaded: null for an action that takes none. Any entity
  // until then.
  final actions = PickCatalog.of('actions');
  // Loaded here too for the remote editor, which picks in the browser.
  if (kind == 'perform-action' && actions.value == null && manager != null) {
    final spec = serviceSpec(context, manager.commands, all: true);
    unawaited(PickCatalog.load(spec.key, spec.loader));
  }
  final listed = actions.value?.find(service);
  final takes = listed == null
      ? const <String>[]
      : listed.raw['entity_domains'] is List
      ? [for (final d in listed.raw['entity_domains'] as List) '$d']
      : null;
  final data = own?['data'];
  final path = '${own?['navigation_path'] ?? ''}';
  const link = '\u0000link';
  // The dashboard's popups go in the list too, each by its `#` link.
  final popups = popupOptions(context, views);
  final isView =
      views.any((v) => v.path == path) || popups.any((p) => p.$1 == path);
  // Home Assistant's `confirmation`: true, or `{text: …}` for a question
  // of the action's own.
  final ask = own?['confirmation'];
  final asks = ask != null && ask != false;
  final question = ask is Map ? '${ask['text'] ?? ''}' : '';
  return [
    SettingRow(
      id: key,
      kind: 'select',
      title: title,
      value: custom ? 'custom' : kind,
      options: [
        // What Default does for this card and its entity.
        (
          'default',
          defaultLabel ??
              l.nativeDashboardsDefaultAction(switch (key == 'hold_action'
                  ? defaultHoldKind(type, cardEntity)
                  : defaultTapKind(type, cardEntity)) {
                'toggle' => l.gestureToggleEntity,
                'run' => l.nativeDashboardsActionRun,
                'press' => l.nativeDashboardsActionPress,
                'more-info' => l.nativeDashboardsMoreInfo,
                'edit' => l.nativeDashboardsEditValue,
                'popup' => l.nativeDashboardsPopup,
                'calendar' => l.gestureOpenCalendar,
                'todo' => l.gestureOpenTodo,
                'now-playing' => l.libraryOpenNowPlaying,
                'fullscreen' => l.nativeDashboardsFullScreen,
                _ => l.fleetNothing,
              }),
        ),
        ('toggle', l.gestureToggleEntity),
        ('more-info', l.nativeDashboardsMoreInfo),
        ('history', l.nativeDashboardsHistory),
        if (fullscreen) ('fullscreen', l.nativeDashboardsFullScreen),
        ('perform-action', l.nativeDashboardsPerformAction),
        ('navigate', l.nativeDashboardsNavigate),
        ('kiosk-action', l.nativeDashboardsKioskAction),
        ('none', l.fleetNothing),
        // An action the editor does not build stays as it was.
        if (custom) ('custom', l.nativeDashboardsCustomAction),
      ],
      apply: (v) => v == 'custom' || v == kind
          ? card
          : set(key, switch (v) {
              'default' => null,
              'navigate' => {
                'action': 'navigate',
                if (views.isNotEmpty) 'navigation_path': views.first.path,
              },
              _ => {'action': v},
            }),
    ),
    if (kind == 'perform-action') ...[
      SettingRow(
        id: '$key:action',
        parent: key,
        kind: 'service',
        title: l.gestureAction,
        value: service,
        placeholder: l.gestureChooseAction,
        apply: (v) {
          final name = '${v ?? ''}'.trim();
          final next = {...?own, 'action': 'perform-action'}..remove('service');
          if (name.isEmpty) {
            next.remove('perform_action');
          } else {
            next['perform_action'] = name;
          }
          // An entity the new action cannot act on goes with the old one.
          final picked = PickCatalog.of('actions').value?.find(name);
          final domains = picked?.raw['entity_domains'];
          if (targetEntity != null &&
              picked != null &&
              (domains is! List ||
                  (domains.isNotEmpty &&
                      !domains.contains(targetEntity.split('.').first)))) {
            next.remove('target');
          }
          return set(key, next);
        },
      ),
      if (takes != null)
        SettingRow(
          id: '$key:entity',
          parent: key,
          kind: 'entity',
          title: l.gestureEntityOptional,
          value: targetEntity,
          domains: takes,
          allowClear: true,
          apply: (v) {
            final id = '${v ?? ''}'.trim();
            return part(
              'target',
              {...target, 'entity_id': id.isEmpty ? null : id}
                ..removeWhere((_, x) => x == null),
            );
          },
        ),
      SettingRow(
        id: '$key:data',
        parent: key,
        kind: 'json',
        title: l.nativeDashboardsActionData,
        value: data is Map && data.isNotEmpty ? data : null,
        placeholder: '{"brightness_pct": 60}',
        merge: true,
        // The editors send an object, or null for none.
        apply: (v) => v == null || v is Map ? part('data', v) : card,
      ),
    ],
    // Any of the actions a gesture runs, from the same chooser.
    if (kind == 'kiosk-action')
      SettingRow(
        id: '$key:kiosk',
        parent: key,
        kind: 'kioskAction',
        title: l.gestureAction,
        value: own?['kiosk_action'] is Map ? own!['kiosk_action'] : null,
        apply: (v) => part('kiosk_action', v is Map && v.isNotEmpty ? v : null),
      ),
    if (kind == 'navigate') ...[
      SettingRow(
        id: '$key:goto',
        parent: key,
        kind: 'select',
        title: l.nativeDashboardsGoTo,
        value: isView ? path : link,
        options: [
          for (final v in views) (v.path, v.title),
          ...popups,
          (link, l.nativeDashboardsLink),
        ],
        apply: (v) => v == link
            ? part('navigation_path', isView ? null : path)
            : part('navigation_path', v),
      ),
      if (!isView)
        SettingRow(
          id: '$key:link',
          parent: key,
          kind: 'text',
          title: l.nativeDashboardsLink,
          value: path,
          placeholder: 'ks://calendar',
          merge: true,
          apply: (v) => part('navigation_path', '${v ?? ''}'.trim()),
        ),
    ],
    // Default runs what the card would with no action set, and has no
    // action of its own to carry the question.
    if (own != null && kind != 'none') ...[
      SettingRow(
        id: '$key:confirm',
        parent: key,
        kind: 'switch',
        title: l.nativeDashboardsConfirmAction,
        value: asks,
        apply: (v) => part('confirmation', v == true ? true : null),
      ),
      if (asks)
        SettingRow(
          id: '$key:question',
          parent: key,
          kind: 'text',
          title: l.nativeDashboardsConfirmQuestion,
          value: question,
          placeholder: l.nativeDashboardsConfirmDefault,
          merge: true,
          apply: (v) {
            final text = '${v ?? ''}'.trim();
            return part(
              'confirmation',
              text.isEmpty
                  ? true
                  : {...(ask is Map ? ask : const {}), 'text': text},
            );
          },
        ),
    ],
  ];
}

/// Whether the rules of a `color_rules` row can give an icon too, by its
/// [options]. The row is then Colors and icons by state.
bool rulesGiveIcon(List<(String, String)> options) =>
    options.any((o) => o.$1 == 'icon');

/// Normalizes a rule's `flash_speed` for storage: `slow`, `fast` or a
/// custom millisecond integer, and null for the default `normal` speed.
Object? normalizeFlashSpeed(Object? raw) {
  if (raw == 'slow' || raw == 'fast') return raw;
  if (raw == 'normal' || raw == null) return null;
  final ms = switch (raw) {
    final num n when n.isFinite => n.round(),
    final String s => int.tryParse(s.trim()),
    _ => null,
  };
  if (ms == null) return null;
  final clamped = ms.clamp(minFlashPeriodMs, maxFlashPeriodMs);
  return clamped == normalFlashPeriodMs ? null : clamped;
}

/// The Colors by state row of a card or a badge: [rules], its
/// `color_rules`, each an icon, a color or two with the conditions it
/// shows under. [options] are the colors a rule can give, with `icon`
/// where it can give an icon, [subject] the entity a condition that names
/// none is about and [placeholder] what its Entity field says then. [set]
/// gives the part with the new rules.
SettingRow colorRulesRow(
  BuildContext context,
  Object? rules, {
  required List<(String, String)> options,
  required Map<String, Object?> Function(List<Object?> rules) set,
  String? subject,
  String? placeholder,
  NativeDashboardManager? manager,
}) => SettingRow(
  id: 'color_rules',
  kind: 'color_rules',
  title: rulesGiveIcon(options)
      ? l10n(context).nativeDashboardsColorIconRules
      : l10n(context).nativeDashboardsColorRules,
  value: colorRulesOf(rules),
  options: options,
  shown: subject,
  placeholder: placeholder,
  apply: (v) => set([
    if (v is List)
      for (final rule in v)
        if (rule is Map)
          () {
            final flash = switch (rule['flash']) {
              'pulse' || 'blink' => rule['flash'] as String,
              _ => null,
            };
            final speed = flash == null
                ? null
                : normalizeFlashSpeed(rule['flash_speed']);
            return <String, Object?>{
              // A state condition added without a state starts at the one
              // its entity has now.
              if (rule['conditions'] case final List list when list.isNotEmpty)
                'conditions': manager == null
                    ? list
                    : withStartStates(
                        list,
                        subject,
                        (id) => manager.entities[id],
                      ),
              for (final key in const ['icon', 'color', 'background_color'])
                if (rule[key] case final String c when c.isNotEmpty) key: c,
              'flash': ?flash,
              'flash_speed': ?speed,
            };
          }(),
  ]),
);

/// The settings a row of [card]'s list opens, one level down from the
/// card: a badge of a Badges card or a device of an Energy flow card.
/// With them come the panel's title and the group of the card's settings
/// that Back opens on. Null for a card whose rows open none and for an
/// [index] past its list.
({List<SettingGroup> groups, String title, String back})? rowSettings(
  BuildContext context,
  Map<String, Object?> card,
  int index, {
  List<DashboardView> views = const [],
  NativeDashboardManager? manager,
}) {
  final l = l10n(context);
  final rows = switch (card['type']) {
    'badges' => card['entities'],
    'energy-flow' => card['devices'],
    _ => null,
  };
  if (rows is! List || index < 0 || index >= rows.length) return null;
  return card['type'] == 'badges'
      ? (
          groups: badgeSettings(
            context,
            card,
            index,
            views: views,
            manager: manager,
          ),
          title: l.nativeDashboardsBadge,
          back: 'entities',
        )
      : (
          groups: energyDeviceSettings(context, card, index, manager: manager),
          title: l.nativeDashboardsEnergyDevice,
          back: 'devices',
        );
}

/// The settings of the badge at [index] of the Badges card [card], one
/// level down from the card's Entities: what it shows, what a tap and a
/// hold run and when it shows. Each row gives the card with the badge
/// changed. Show name, icon and state are kept on the badge only where
/// they differ from the card's, so the badge follows the card otherwise.
List<SettingGroup> badgeSettings(
  BuildContext context,
  Map<String, Object?> card,
  int index, {
  List<DashboardView> views = const [],
  NativeDashboardManager? manager,
}) {
  final l = l10n(context);
  final list = [
    for (final r in listOf(card['entities']))
      if (r is Map) r.cast<String, Object?>() else {'entity': '$r'},
  ];
  if (index < 0 || index >= list.length) {
    throw RangeError.index(index, list, 'badge');
  }
  final badge = list[index];
  final entity = badge['entity'] is String ? badge['entity'] as String : '';
  Map<String, Object?> set(String key, Object? value) =>
      withField(badge, key, value);
  Map<String, Object?> put(Map<String, Object?> next) => {
    ...card,
    'entities': [for (final (i, r) in list.indexed) i == index ? next : r],
  };
  List<SettingRow> wrap(List<SettingRow> rows) => [
    for (final r in rows)
      r.apply == null ? r : r.withApply((v) => put(r.apply!(v))),
  ];
  SettingRow show(String key, String title, bool cardOn) => SettingRow(
    id: key,
    kind: 'switch',
    title: title,
    value: badge[key] is bool ? badge[key] as bool : cardOn,
    apply: (v) => set(key, (v == true) == cardOn ? null : v == true),
  );
  String kindName(Object? action) =>
      switch (action is Map ? action['action'] : null) {
        'toggle' => l.gestureToggleEntity,
        'more-info' => l.nativeDashboardsMoreInfo,
        'history' => l.nativeDashboardsHistory,
        'perform-action' || 'call-service' => l.nativeDashboardsPerformAction,
        'navigate' => l.nativeDashboardsNavigate,
        'kiosk-action' => l.nativeDashboardsKioskAction,
        'none' => l.fleetNothing,
        _ => l.nativeDashboardsCustomAction,
      };
  // A badge with no action of its own runs its card's, else more info on
  // a tap and nothing on a hold.
  String defaultOf(String key) => l.nativeDashboardsDefaultAction(
    card[key] is Map
        ? kindName(card[key])
        : key == 'tap_action'
        ? l.nativeDashboardsMoreInfo
        : l.fleetNothing,
  );
  return [
    SettingGroup(
      'general',
      l.voiceGeneral,
      wrap([
        SettingRow(
          id: 'entity',
          kind: 'entity',
          title: l.settingScreensaverCelestialEntityTitle,
          value: entity,
          placeholder: l.entityPickerChoose,
          apply: (v) {
            final id = '${v ?? ''}'.trim();
            return id.isEmpty ? badge : set('entity', id);
          },
        ).perKiosk(badge),
        SettingRow(
          id: 'name',
          kind: 'text',
          title: l.calendarEditName,
          value: '${badge['name'] ?? ''}',
          placeholder:
              (badge[kioskEntitiesKey] == null
                  ? manager?.entities[entity]?.friendlyName
                  : null) ??
              l.nativeDashboardsFromEntity,
          merge: true,
          apply: (v) => set('name', '${v ?? ''}'.trim()),
        ),
        SettingRow(
          id: 'icon',
          kind: 'icon',
          title: l.intercomCallButtonIcon,
          value: textOf(badge['icon']),
          placeholder: l.nativeDashboardsFromEntity,
          apply: (v) => set('icon', v),
        ),
        SettingRow(
          id: 'color',
          kind: 'color',
          title: l.nativeDashboardsIconColor,
          value: textOf(badge['color']),
          apply: (v) => set('color', v),
        ),
        // The badge's own background over the card's, while the card
        // draws one.
        if (badgesShowBackground(card))
          SettingRow(
            id: 'background_color',
            kind: 'color',
            title: l.nativeDashboardsCardBackground,
            value: textOf(badge['background_color']),
            apply: (v) => set('background_color', v),
          ),
        // The card's when it sets one. Else the name shows in the place
        // of a hidden state, and what is picked here is kept either way.
        if (card['show_name'] is bool)
          show(
            'show_name',
            l.nativeDashboardsShowName,
            card['show_name'] == true,
          )
        else
          SettingRow(
            id: 'show_name',
            kind: 'switch',
            title: l.nativeDashboardsShowName,
            value: badgeShowsName(card, badge),
            apply: (v) => set('show_name', v == true),
          ),
        show(
          'show_icon',
          l.screensaverOverlayShowIcon,
          card['show_icon'] != false,
        ),
        show(
          'show_entity_picture',
          l.nativeDashboardsShowEntityPicture,
          card['show_entity_picture'] == true,
        ),
        show(
          'show_state',
          l.nativeDashboardsShowState,
          card['show_state'] != false,
        ),
      ]),
    ),
    SettingGroup(
      'actions',
      l.pluginActions,
      wrap([
        for (final (key, title) in [
          ('tap_action', l.nativeDashboardsTap),
          ('hold_action', l.gestureHoldPress),
        ])
          ...actionRows(
            context,
            badge,
            key,
            title,
            type: 'badges',
            views: views,
            manager: manager,
            defaultLabel: defaultOf(key),
          ),
      ]),
    ),
    // The badge's own colors and icons by state, before its card's: each
    // is the first one a rule of either gives.
    SettingGroup(
      'colors',
      l.nativeDashboardsColorIconRules,
      wrap([
        colorRulesRow(
          context,
          badge['color_rules'],
          options: [
            ('icon', l.intercomCallButtonIcon),
            ('color', l.nativeDashboardsIconColor),
            if (badgesShowBackground(card))
              ('background_color', l.nativeDashboardsCardBackground),
          ],
          subject: entity.isEmpty ? null : entity,
          placeholder: l.nativeDashboardsBadgeEntity,
          manager: manager,
          set: (rules) => set('color_rules', rules),
        ),
      ]),
    ),
    SettingGroup('visibility', l.nativeDashboardsVisibility, [
      ...wrap([_visibility(context, badge)]),
    ]),
  ];
}
