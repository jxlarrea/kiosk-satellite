/// Every key a dashboard document takes, and the check the remote admin's
/// code editor runs on what is typed.
///
/// The editors' panels only ever write keys the app reads. Code typed by
/// hand can write anything, and a key nothing reads would sit in the
/// document doing nothing: a misspelled `entitiy` leaves a card with no
/// entity and no word about why. So typed code is strict: a key this file
/// does not name is refused, and so is a value of the wrong kind. What a
/// document already held before the edit passes with a warning, since a
/// newer app on another kiosk of the fleet may have written it.
///
/// A key belongs here once a card, a view or the dashboard reads it. The
/// test of this file applies every row of the settings panels and fails
/// when one writes a key that is not here.
library;

import '../settings/definitions.dart'
    show fontFamilyOptions, isPluginDashboardSkin, nativeDashboardsTheme;
import 'dashboard_conditions.dart' show maxFlashPeriodMs, minFlashPeriodMs;
import 'dashboard_editing.dart' show cardEntityDomains, cardNeedsEntity;
import 'dashboard_energy.dart';
import 'dashboard_gradient.dart';
import 'dashboard_kiosks.dart' show kioskEntitiesKey, kioskOthersKey;
import 'dashboard_model.dart';
import 'dashboard_popup.dart';
import 'dashboard_users.dart' show profileSwitcherLayouts;
import 'dashboard_yaml.dart';
import 'plugin_cards.dart';

/// What a key holds. [kinds] has a letter for each kind of value it takes:
/// `s` text, `n` a number, `i` a whole number, `b` true or false, `l` a
/// list, `m` an object, or `*` for anything. Nothing at all (null) is
/// refused but under `*`: a key is left out to take its default. An
/// object's own keys are [shape], or the shape named [ref], and any key
/// passes when it has neither. Each entry of a list is [items]. [values]
/// are the only texts it takes, when the app knows them all, and a number
/// is held to them too when [numbersToo]. A number stays from [min] to
/// [max]. An object [needs] the keys named. [format] is what a text must
/// read as: `entity`, `color`, `icon`, `time`, `service`, `path` (a view
/// of the dashboard, a popup's `#hash` or a link), `media` (a screen
/// condition's query), `size` (a percent such as `70%`) or `height` (a
/// percent, `content` or `full`). An object can have a [format] too:
/// `kiosk_entities` holds entities by setting and then by kiosk.
class Field {
  const Field(
    this.kinds, {
    this.shape,
    this.ref,
    this.items,
    this.values,
    this.numbersToo = false,
    this.min,
    this.max,
    this.needs = const [],
    this.format,
  });

  final String kinds;
  final Map<String, Field>? shape;
  final String? ref;
  final Field? items;
  final List<String>? values;
  final bool numbersToo;
  final num? min;
  final num? max;
  final List<String> needs;
  final String? format;
}

const _text = Field('s');
const _textOrNumber = Field('sn');
const _number = Field('n');
const _flag = Field('b');
const _any = Field('*');
const _entity = Field('s', format: 'entity');
const _color = Field('s', format: 'color');
const _icon = Field('s', format: 'icon');
const _textList = Field('l', items: Field('sn'));
const _action = Field('m', ref: 'action');
const _conditions = Field('l', items: Field('m', ref: 'condition'));

/// Which of a cover's own buttons ask before they run, and their question.
const _coverConfirmation = Field(
  'm',
  shape: {'open': _flag, 'close': _flag, 'text': _textOrNumber},
);

/// The shapes that name themselves or one another.
const _shapes = <String, Map<String, Field>>{
  'condition': conditionFields,
  'action': actionFields,
};

const _weekdays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

/// What a `kiosk_state` condition can ask about.
const kioskStateNames = [
  'timer_running',
  'timer_paused',
  'timer_ringing',
  'alarm_ringing',
  'ha_unreachable',
];

/// A visibility condition, of any kind.
const conditionFields = <String, Field>{
  'condition': Field(
    's',
    values: [
      'state',
      'numeric_state',
      'screen',
      'time',
      'person_at_kiosk',
      'active_user',
      'active_role',
      'this_kiosk',
      'kiosk_state',
      'and',
      'or',
    ],
  ),
  'entity': _entity,
  'state': Field('snbl', items: Field('snb')),
  'state_not': Field('snbl', items: Field('snb')),
  'above': _textOrNumber,
  'below': _textOrNumber,
  'media_query': Field('s', format: 'media'),
  'after': Field('s', format: 'time'),
  'before': Field('s', format: 'time'),
  'weekday': Field(
    'sl',
    values: _weekdays,
    items: Field('s', values: _weekdays),
  ),
  'people': Field('sl', items: _text),
  'users': Field('sl', items: _text),
  'roles': Field('sl', items: _text),
  'kiosks': Field('sl', items: _text),
  'conditions': _conditions,
};

/// The keys a condition of each kind cannot do without. One of each list
/// is enough. A `state` and a `numeric_state` condition of a color rule
/// may leave out their entity, which is then the card's own.
const _conditionNeeds = <String, List<List<String>>>{
  'state': [
    ['entity'],
    ['state', 'state_not'],
  ],
  'numeric_state': [
    ['entity'],
    ['above', 'below'],
  ],
  'screen': [
    ['media_query'],
  ],
  'time': [
    ['after', 'before', 'weekday'],
  ],
  'this_kiosk': [
    ['kiosks'],
  ],
  'kiosk_state': [
    ['state'],
  ],
  'and': [
    ['conditions'],
  ],
  'or': [
    ['conditions'],
  ],
};

/// What a tap, a hold or a double tap runs.
const actionFields = <String, Field>{
  'action': Field(
    's',
    values: [
      'toggle',
      'perform-action',
      'call-service',
      'kiosk-action',
      'player',
      'more-info',
      'history',
      'popup',
      'navigate',
      'fullscreen',
      'none',
    ],
  ),
  'confirmation': Field('bm', shape: {'text': _textOrNumber}),
  'perform_action': Field('s', format: 'service'),
  'service': Field('s', format: 'service'),
  'data': Field('m'),
  'target': Field('m'),
  'kiosk_action': Field('m', needs: ['type']),
  'command': Field(
    's',
    values: [
      'play',
      'pause',
      'next',
      'previous',
      'play_pause',
      'mute',
      'volume',
      'now_playing',
      'play_item',
    ],
  ),
  'volume': Field('sn', min: 0, max: 1),
  'id': _textOrNumber,
  'entity': _entity,
  'cover_opens': Field('s', values: ['left', 'right', 'both', 'up', 'down']),
  'card': Field('m'),
  'navigation_path': Field('s', format: 'path'),
};

/// The keys an action of each kind cannot do without. One of each list is
/// enough.
const _actionNeeds = <String, List<List<String>>>{
  'perform-action': [
    ['perform_action', 'service'],
  ],
  'call-service': [
    ['perform_action', 'service'],
  ],
  'kiosk-action': [
    ['kiosk_action'],
  ],
  'player': [
    ['command'],
  ],
  'navigate': [
    ['navigation_path'],
  ],
};

const _colorRules = Field(
  'l',
  items: Field(
    'm',
    shape: {
      'conditions': _conditions,
      'color': _color,
      'background_color': _color,
      'icon': _icon,
      'flash': Field('s', values: ['pulse', 'blink']),
      'flash_speed': Field(
        'is',
        values: ['slow', 'normal', 'fast'],
        min: minFlashPeriodMs,
        max: maxFlashPeriodMs,
      ),
    },
  ),
);

const _gridOptions = Field(
  'm',
  shape: {
    'columns': Field('i', min: 1, max: 12),
    'rows': Field('is', values: ['auto'], min: 1, max: 12),
  },
);

/// The entities picked per kiosk beside the ones they replace, by the
/// setting's key and then by the kiosk's fleet id.
const _kioskEntities = Field('m', format: 'kiosk_entities');

/// One entity of a card's list: its ID alone, or an object that names it.
Field _rows([Map<String, Field> more = const {}]) => Field(
  'l',
  items: Field(
    'sm',
    format: 'entity',
    needs: const ['entity'],
    shape: {
      'entity': _entity,
      kioskEntitiesKey: _kioskEntities,
      'name': _text,
      'icon': _icon,
      'color': _color,
      ...more,
    },
  ),
);

/// A dashboard's or a view's own background: the skin's, a color, a
/// gradient or an image.
const _ownBackground = Field(
  'm',
  needs: ['type'],
  shape: {
    'type': Field('s', values: ownBackgroundKinds),
    'color': _color,
    'gradient': Field('s', format: 'gradient'),
    'image': _text,
  },
);

/// The room a dashboard or a view keeps between its cards and between
/// its sections, in logical pixels.
const _spacing = Field(
  'm',
  shape: {
    'cards': Field('n', min: 0, max: spacingMost),
    'sections': Field('n', min: 0, max: spacingMost),
  },
);

/// A view's own UI scale or Text scale, in percent.
const _ownScale = Field('i', min: ownScaleLeast, max: ownScaleMost);

/// A card's own Icon scale, in percent.
const _ownIconScale = Field('i', min: ownScaleLeast, max: ownIconScaleMost);

/// A popup's width or maximum height: logical pixels, or a percent of the
/// screen's side as text.
const _popupSize = Field('ns', format: 'size', min: 1);

/// A popup's height: as tall as its cards, its maximum height, logical
/// pixels or a percent of the screen's height.
const _popupHeight = Field('ns', format: 'height', min: 1);

const _popupMargin = Field('n', min: 0, max: popupMarginMost);

const _popupPosition = Field('s', values: popupPositions);
const _popupMargins = Field(
  'm',
  shape: {
    'top': _popupMargin,
    'left': _popupMargin,
    'bottom': _popupMargin,
    'right': _popupMargin,
  },
);
const _popupRadius = Field('n', min: 0, max: popupRadiusMost);
const _popupBackdrop = Field(
  'm',
  shape: {
    'dim': Field('n', min: 0, max: 1),
    'blur': Field('n', min: 0, max: popupBlurMost),
  },
);

/// The look of a popup, as a Popup card names it. Its sheet's color is
/// its `background_color`, which every card takes. A dashboard names each
/// with `popup_` in front ([popupDefaultKeys]).
const _popupLook = <String, Field>{
  'position': _popupPosition,
  'width': _popupSize,
  'height': _popupHeight,
  'max_height': _popupSize,
  'margins': _popupMargins,
  'radius': _popupRadius,
  'backdrop': _popupBackdrop,
  'close_button': _flag,
  'close_on_backdrop': _flag,
};

/// The keys of the dashboard itself. `schema`, `id` and `path` are the
/// app's to set, and `views` and `docks` are checked part by part.
const dashboardFields = <String, Field>{
  'title': _text,
  'icon': _icon,
  'theme': Field('sm'),
  'views': Field('l'),
  'docks': Field('l'),
  'idle_return': Field(
    'm',
    shape: {
      'view': _text,
      'seconds': Field('n', min: idleReturnLeast, max: idleReturnMost),
    },
  ),
  'close_button': _flag,
  // The look of its popups, each a Popup card's key with `popup_` in
  // front.
  'popup_position': _popupPosition,
  'popup_width': _popupSize,
  'popup_height': _popupHeight,
  'popup_max_height': _popupSize,
  'popup_margins': _popupMargins,
  'popup_radius': _popupRadius,
  'popup_background_color': _color,
  'popup_backdrop': _popupBackdrop,
  'popup_close_button': _flag,
  'popup_close_on_backdrop': _flag,
  'short_names': _flag,
  'skin': Field('s', format: 'skin'),
  'spacing': _spacing,
  'background': _ownBackground,
  'created_size': Field(
    'm',
    shape: {'width': Field('n', min: 1), 'height': Field('n', min: 1)},
  ),
};

/// The keys of a dashboard the app sets and a person never does. Its
/// path is what every link to it carries, from this kiosk's start page to
/// the buttons of other dashboards, so it stays as it was made.
const dashboardOwnKeys = {'schema', 'id', 'path'};

const _margin = Field('n', min: 0, max: viewMarginMost);
const _dockMargin = Field('n', min: 0, max: dockMarginMost);

const viewFields = <String, Field>{
  'path': _text,
  'title': _text,
  'icon': _icon,
  'sections': Field('l'),
  'header': Field('m'),
  'footer': Field('m'),
  'margins': Field(
    'm',
    shape: {
      'top': _margin,
      'left': _margin,
      'bottom': _margin,
      'right': _margin,
    },
  ),
  'spacing': _spacing,
  'max_columns': Field('i', min: 1, max: 4),
  'column_widths': Field('l', items: Field('n', min: 0.001)),
  'background': _ownBackground,
  'ui_scale': _ownScale,
  'text_scale': _ownScale,
  'visibility': _conditions,
};

/// A section of a view, and a view's header and footer.
const sectionFields = <String, Field>{
  'id': _text,
  'cards': Field('l'),
  'column': Field('i', min: 0, max: 3),
  'column_span': Field('i', min: 1, max: 4),
  // Between its cards alone: the room between sections is the view's.
  'spacing': Field('m', shape: {'cards': Field('n', min: 0, max: spacingMost)}),
  'visibility': _conditions,
};

const dockFields = <String, Field>{
  'id': _text,
  'edge': Field('s', values: ['left', 'right', 'top', 'bottom']),
  'size': Field('n', min: dockSizeLeast, max: dockSizeMost),
  'style': Field('s', values: ['floating', 'flat']),
  'alignment': Field('s', values: ['start', 'center', 'end']),
  'margins': Field(
    'm',
    shape: {
      'top': _dockMargin,
      'left': _dockMargin,
      'bottom': _dockMargin,
      'right': _dockMargin,
    },
  ),
  // Between its cards alone.
  'spacing': Field('m', shape: {'cards': Field('n', min: 0, max: spacingMost)}),
  'cards': Field('l'),
  'visibility': _conditions,
};

/// The keys every card takes, whatever its type. A card inside another
/// names its tab with `tab_name`, or its own `name`, and shows `tab_icon`
/// or its own `icon` there.
const commonCardFields = <String, Field>{
  'type': _text,
  kioskEntitiesKey: _kioskEntities,
  'id': _text,
  'name': _text,
  'icon': _icon,
  'color': _color,
  'background_color': _color,
  // No card behind what it shows. A Badges card's is about its badges.
  'show_background': _flag,
  'visibility': _conditions,
  'color_rules': _colorRules,
  'grid_options': _gridOptions,
  'text_scale': _ownScale,
  // The seconds the card's lights take to change.
  'transition': Field('n', min: 0, max: lightTransitionMost),
  'tab_name': _text,
  'tab_icon': _icon,
};

/// Home Assistant's period, over which a Statistic card and an Energy
/// flow card ask for statistics: a calendar one, as the settings write
/// it, or a fixed or a rolling one written by hand.
const _period = Field(
  'm',
  shape: {
    'calendar': Field(
      'm',
      needs: ['period'],
      shape: {
        'period': Field('s', values: ['hour', 'day', 'week', 'month', 'year']),
        'offset': Field('i'),
      },
    ),
    'fixed_period': Field('m', shape: {'start_time': _text, 'end_time': _text}),
    'rolling_window': Field('m'),
  },
);

const _tapAndHold = <String, Field>{
  'tap_action': _action,
  'hold_action': _action,
};

/// The small buttons of a Pill card and of a popup's header.
const _subButtons = Field(
  'l',
  items: Field(
    'm',
    shape: {
      kioskEntitiesKey: _kioskEntities,
      'entity': _entity,
      'name': _text,
      'icon': _icon,
      'show_name': _flag,
      'show_state': _flag,
      'show_icon': _flag,
      'show_background': _flag,
      ..._tapAndHold,
    },
  ),
);

const _fits = Field('s', values: ['cover', 'contain', 'fill']);

/// The seconds between renders of a Markdown or Template card's
/// templates that read the time.
const _templateRefresh = Field(
  'i',
  min: templateRefreshLeast,
  max: templateRefreshMost,
);
const _ends = Field('s', values: ['start', 'center', 'end']);
const _clockFormat = Field('sn', values: ['12', '24'], numbersToo: true);

/// A Digital clock card's `time_format`, which can be its own `time_pattern`
/// too.
const _digitalClockFormat = Field(
  'sn',
  values: ['12', '24', 'custom'],
  numbersToo: true,
);

/// The buttons a vacuum shows, of the commands it supports.
const _vacuumCommands = Field(
  'l',
  items: Field(
    's',
    values: [
      'start_pause',
      'stop',
      'clean_spot',
      'clean_area',
      'locate',
      'return_home',
    ],
  ),
);

/// A feature of a Tile card.
const _tileFeatures = Field(
  'l',
  items: Field(
    'm',
    needs: ['type'],
    shape: {
      'type': Field(
        's',
        values: [
          'light-brightness',
          'light-color-temp',
          'cover-open-close',
          'cover-position',
          'select-options',
          'fan-speed',
          'fan-preset-modes',
          'fan-oscillate',
          'fan-direction',
          'toggle',
          'climate-hvac-modes',
          'target-temperature',
          'lock-commands',
          'vacuum-commands',
          'alarm-modes',
          'numeric-input',
          'text-input',
          'media-player-volume-slider',
        ],
      ),
      // HVAC and preset modes: buttons or a dropdown. Numeric input:
      // buttons or a slider.
      'style': Field('s', values: ['icons', 'dropdown', 'buttons', 'slider']),
      // Text input: a pencil at the end of the field.
      'show_edit_icon': _flag,
      // Media player volume: the part of the range the bar covers, in
      // percent.
      'min_value': Field('n', min: 0, max: 100),
      'max_value': Field('n', min: 0, max: 100),
      'step': Field('n', min: 0.001),
      'hvac_modes': _textList,
      // Fan preset modes: the modes to show.
      'preset_modes': _textList,
      // Cover open and close: the buttons that ask first.
      'confirmation': _coverConfirmation,
      // Vacuum commands: the buttons to show.
      'commands': _vacuumCommands,
      // Alarm modes: the modes to show.
      'modes': Field(
        'l',
        items: Field(
          's',
          values: [
            'armed_home',
            'armed_away',
            'armed_night',
            'armed_vacation',
            'armed_custom_bypass',
            'disarmed',
          ],
        ),
      ),
    },
  ),
);

/// A feature of a Thermostat card: one of the climate entity's lists of
/// modes, as buttons or a dropdown, with the modes to show.
const _climateFeatures = Field(
  'l',
  items: Field(
    'm',
    needs: ['type'],
    shape: {
      'type': Field(
        's',
        values: [
          'climate-hvac-modes',
          'climate-fan-modes',
          'climate-swing-modes',
          'climate-swing-horizontal-modes',
          'climate-preset-modes',
        ],
      ),
      'style': Field('s', values: ['icons', 'dropdown']),
      'hvac_modes': _textList,
      'fan_modes': _textList,
      'swing_modes': _textList,
      'swing_horizontal_modes': _textList,
      'preset_modes': _textList,
    },
  ),
);

/// The keys of each card type, besides [commonCardFields].
final Map<String, Map<String, Field>> cardFields = {
  'heading': {
    'heading': _textOrNumber,
    'icon': _icon,
    'heading_style': const Field('s', values: ['title', 'subtitle']),
    'alignment': _ends,
    // What stands at its right end: the readings of its entities, or how
    // many of them are on.
    'info': const Field('s', values: ['entities', 'count']),
    'entities': _rows(),
    'dot_entity': _entity,
  },
  'button': const {
    'entity': _entity,
    'layout': Field('s', values: ['vertical', 'horizontal', 'square']),
    'show_icon': _flag,
    'show_name': _flag,
    'show_state': _flag,
    // What a light's state shows, by the names a Tile's takes (#2118).
    'state_content': Field(
      's',
      values: ['brightness', 'state', 'color_temp_kelvin'],
    ),
    'icon_scale': _ownIconScale,
    ..._tapAndHold,
  },
  'sensor': const {'entity': _entity, ..._tapAndHold},
  'statistic': const {
    'entity': _entity,
    'stat_type': Field('s', values: statisticTypes),
    'period': _period,
    'unit': _text,
    ..._tapAndHold,
  },
  'entities': {
    'title': _textOrNumber,
    'entities': _rows(const {'show_name': _flag}),
    'color_when_off': _flag,
    // A pencil beside the texts and numbers a tap edits.
    'show_edit_icon': _flag,
    'icon_scale': _ownIconScale,
  },
  'tile': {
    'entity': _entity,
    // Square, where Home Assistant's own two layouts are `vertical`.
    'layout': const Field('s', values: ['square']),
    'corner': const Field('s', values: ['icon', 'entity', 'button', 'switch']),
    'corner_entity': _entity,
    'corner_icon': _icon,
    'corner_action': _action,
    'vertical': _flag,
    'show_name': _flag,
    'hide_state': _flag,
    'state_content': const Field('sl', items: _text),
    'state_entities': _rows(),
    'dot_entity': _entity,
    'show_entity_picture': _flag,
    'features': _tileFeatures,
    'features_position': const Field('s', values: ['bottom', 'inline']),
    'icon_scale': _ownIconScale,
    ..._tapAndHold,
  },
  'glance': {
    'title': _textOrNumber,
    'entities': _rows(const {'tap_action': _action}),
    'columns': const Field('i', min: 1, max: 8),
    'show_name': _flag,
    'show_icon': _flag,
    'show_state': _flag,
    'color_when_off': _flag,
    'icon_scale': _ownIconScale,
  },
  'badges': {
    'entities': _rows(const {
      'background_color': _color,
      'show_name': _flag,
      'show_state': _flag,
      'show_icon': _flag,
      'show_entity_picture': _flag,
      'visibility': _conditions,
      'color_rules': _colorRules,
      ..._tapAndHold,
    }),
    'alignment': _ends,
    'show_name': _flag,
    'show_state': _flag,
    'show_icon': _flag,
    'show_entity_picture': _flag,
    'show_background': _flag,
    'color_when_off': _flag,
    'icon_scale': _ownIconScale,
    ..._tapAndHold,
  },
  'picture': const {
    'image': _text,
    'image_entity': _entity,
    'entity': _entity,
    'show_name': _flag,
    'show_state': _flag,
    'show_last_updated': _flag,
    'fit_mode': _fits,
    'aspect_ratio': _textOrNumber,
    ..._tapAndHold,
  },
  'picture-entity': const {
    'entity': _entity,
    'camera': _text,
    'camera_source': _text,
    'camera_view': Field('s', values: ['live']),
    'fit_mode': _fits,
    'aspect_ratio': _textOrNumber,
    'show_name': _flag,
    'show_state': _flag,
    'show_fullscreen': _flag,
    'show_protocol': _flag,
    ..._tapAndHold,
  },
  'markdown': const {
    'title': _textOrNumber,
    'content': _textOrNumber,
    'text_only': _flag,
    'refresh_interval': _templateRefresh,
  },
  'template': const {
    'entity': _entity,
    'primary': _textOrNumber,
    'secondary': _textOrNumber,
    // Templates, as the colors and the pictures beside them: Home
    // Assistant renders them, so they are no icon name or color to check.
    'icon': _text,
    'icon_color': _text,
    'picture': _text,
    'badge_icon': _text,
    'badge_color': _text,
    'layout': Field('s', values: ['horizontal', 'vertical']),
    'multiline_secondary': _flag,
    'refresh_interval': _templateRefresh,
    'icon_scale': _ownIconScale,
    'double_tap_action': _action,
    ..._tapAndHold,
  },
  'light': {
    'entity': _entity,
    'toggle_entity': _entity,
    'toggle_icon': _icon,
    'toggle_color': _color,
    'show_name': _flag,
    'show_power': _flag,
    'show_slider': _flag,
    'show_color_temp_control': _flag,
    'show_color_control': _flag,
    'scenes': _rows(),
    ..._tapAndHold,
  },
  'thermostat': const {
    'entity': _entity,
    'layout': Field('s', values: ['dial', 'compact']),
    'features': _climateFeatures,
    ..._tapAndHold,
  },
  'cover': const {
    'entity': _entity,
    'layout': Field('s', values: ['horizontal', 'vertical']),
    'secondary_info': Field('s', values: ['state', 'last-changed', 'none']),
    'show_buttons_control': _flag,
    'show_position_control': _flag,
    'invert_position': _flag,
    'show_tilt_position_control': _flag,
    'opens': Field('s', values: ['left', 'right', 'both', 'up', 'down']),
    'confirmation': _coverConfirmation,
    ..._tapAndHold,
  },
  'vacuum': {
    'entity': _entity,
    'layout': const Field(
      's',
      values: ['horizontal', 'vertical', 'compact', 'large'],
    ),
    'secondary_info': const Field(
      's',
      values: ['state', 'last-changed', 'none'],
    ),
    'commands': _vacuumCommands,
    'entities': _rows(),
    'show_fan_speed': _flag,
    'battery_entity': _entity,
    'icon_animation': _flag,
    ..._tapAndHold,
  },
  'fan': const {
    'entity': _entity,
    'layout': Field('s', values: ['horizontal', 'vertical', 'compact', 'ring']),
    'secondary_info': Field('s', values: ['state', 'last-changed', 'none']),
    'controls': Field(
      'l',
      items: Field(
        's',
        values: ['speed', 'preset_modes', 'oscillate', 'direction', 'power'],
      ),
    ),
    'light_entity': _entity,
    'icon_animation': _flag,
    ..._tapAndHold,
  },
  'mini-graph': {
    'entities': _rows(const {'show_state': _flag, 'dashed': _flag}),
    'shade_entity': _entity,
    'band': const Field(
      'm',
      shape: {'from': _number, 'to': _number, 'name': _text},
    ),
    'stacked': _flag,
    'labels_side': const Field('s', values: ['left', 'right']),
    'legend_position': const Field('s', values: ['row', 'state']),
    'state_position': const Field('s', values: ['row', 'name']),
    'hours_to_show': const Field('n', min: 0.1, max: maxHistoryHours),
    'points_per_hour': const Field('n', min: 0.001, max: 3600),
    // A point or bar for each hour or day instead of `points_per_hour`.
    'group_by': const Field('s', values: ['interval', 'hour', 'date']),
    'aggregate_func': const Field(
      's',
      values: ['avg', 'max', 'min', 'first', 'last'],
    ),
    'decimals': const Field('i', min: 0, max: 10),
    'line_width': const Field('n', min: 1, max: 10),
    'line_color': const Field('sl', format: 'color', items: _color),
    'color_thresholds': const Field(
      'l',
      items: Field(
        'm',
        needs: ['value', 'color'],
        shape: {'value': _number, 'color': _color},
      ),
    ),
    'font_size': const Field('n', min: 50, max: 200),
    'align_state': const Field('s', values: ['left', 'center', 'right']),
    'name_size': const Field('n', min: 50, max: 200),
    'align_name': const Field('s', values: ['top', 'bottom']),
    'compact_header': _flag,
    'smoothing': _flag,
    'height': const Field('n', min: 24, max: 400),
    // The value scale's ends: a number, or `~` and one for a soft end.
    'lower_bound': const Field('ns', format: 'bound'),
    'upper_bound': const Field('ns', format: 'bound'),
    'show': const Field(
      'm',
      shape: {
        'name': _flag,
        'icon': _flag,
        'state': _flag,
        'legend': _flag,
        'fill': _flag,
        // The graph's kind as mini-graph-card names it, or false for none.
        'graph': Field('bs', values: ['line', 'bar']),
        'extrema': _flag,
        'average': _flag,
        'labels': _flag,
        'time_labels': _flag,
        'latest': _flag,
      },
    ),
  },
  'clock-weather': const {
    'entity': _entity,
    'temperature_sensor': _entity,
    'hide_clock': _flag,
    'hide_weather': _flag,
    'hide_forecast_section': _flag,
    'forecast_rows': Field('i', min: 1, max: 7),
    'time_format': _clockFormat,
    'hide_am_pm': _flag,
    'show_seconds': _flag,
    'show_current': _flag,
    'weather_scene': _flag,
    'weather_scene_animation': _flag,
    ..._tapAndHold,
  },
  'clock': const {
    'title': _textOrNumber,
    'clock_size': Field('s', values: ['small', 'medium', 'large']),
    'time_format': _digitalClockFormat,
    // Letters such as `H:mm`, for a `time_format` of `custom` (#2116).
    'time_pattern': _text,
    'hide_am_pm': _flag,
    'show_seconds': _flag,
    'show_date': _flag,
    'date_format': Field(
      's',
      values: ['full', 'short', 'numeric', 'numeric_year', 'custom'],
    ),
    // Letters such as `EEE, d MMM`, for a `date_format` of `custom`.
    'date_pattern': _text,
    'alignment': _ends,
    // The Clock screensaver's Font Family and Font weight values (#2055).
    'font': Field('s', values: ['default', ...fontFamilyOptions]),
    'font_weight': Field(
      's',
      values: ['default', 'light', 'regular', 'medium', 'bold', 'black'],
    ),
  },
  'gauge': const {
    'entity': _entity,
    'gauge_style': Field('s', values: ['classic', 'ring', 'bar']),
    'needle': _flag,
    'min': _number,
    'max': _number,
    'unit': _text,
    'segments': Field(
      'l',
      items: Field(
        'm',
        needs: ['from', 'color'],
        shape: {'from': _number, 'color': _color, 'label': _textOrNumber},
      ),
    ),
    'severity': Field(
      'm',
      shape: {'green': _number, 'yellow': _number, 'red': _number},
    ),
    ..._tapAndHold,
  },
  'map': {
    'title': _text,
    'entities': _rows(const {'label': _text, 'focus': _flag}),
    'theme_mode': const Field(
      's',
      values: ['auto', 'light', 'dark', 'gray', 'muted', 'custom'],
    ),
    'dark_mode': _flag,
    'tile_url': _text,
    'marker_style': const Field('s', values: ['picture', 'pin', 'dot']),
    'show_names': _flag,
    'show_accuracy': _flag,
    'default_zoom': const Field('n', min: 1, max: 19),
    'hours_to_show': const Field('n', min: 0, max: maxHistoryHours),
    'auto_fit': _flag,
    'fit_zones': _flag,
    'interactive': _flag,
    'show_fullscreen': _flag,
  },
  'separator': const {
    'separator_style': Field('s', values: ['line', 'space']),
    'orientation': Field('s', values: ['horizontal', 'vertical']),
    'alignment': _ends,
    'line_style': Field('s', values: ['solid', 'dashed', 'dotted']),
    'thickness': Field('n', min: 1, max: 8),
    'spacing': Field('n', min: 0, max: 64),
    'height': Field('n', min: 4, max: 400),
  },
  'pill': const {
    'entity': _entity,
    'button_type': Field('s', values: ['switch', 'slider', 'state', 'name']),
    'show_name': _flag,
    'show_icon': _flag,
    'show_state': _flag,
    'show_last_changed': _flag,
    'use_accent_color': _flag,
    'read_only_slider': _flag,
    'allow_light_slider_to_0': _flag,
    'min_value': _number,
    'max_value': _number,
    'step': Field('n', min: 0.001),
    'sub_button': _subButtons,
    ..._tapAndHold,
  },
  'popup': const {
    'cards': Field('l'),
    'entity': _entity,
    'hash': _text,
    'auto_close': Field('n', min: 1000, max: 86400000),
    ..._popupLook,
    // Next to the card touched to open it.
    'anchor': Field('s', values: ['tap']),
    'show_header': _flag,
    'subtitle': _text,
    'sub_button': _subButtons,
    'tap_action': _action,
  },
  'swipe': const {
    'cards': Field('l'),
    'autoplay': Field('n', min: 1, max: 86400),
    'show_dots': _flag,
    'dots_position': Field('s', values: ['below', 'heading']),
    'loop': _flag,
    'scroll': _flag,
    'icon_scale': _ownIconScale,
  },
  'tabs': const {
    'cards': Field('l'),
    'default_tab': Field('i', min: 0),
    'alignment': _ends,
    'scroll': _flag,
    'icon_scale': _ownIconScale,
  },
  'grid': const {
    'cards': Field('l'),
    'columns': Field('i', min: 1, max: 6),
    'square': _flag,
    'scroll': _flag,
    'icon_scale': _ownIconScale,
  },
  'vertical-stack': const {
    'cards': Field('l'),
    'frame': _flag,
    'scroll': _flag,
    'icon_scale': _ownIconScale,
  },
  'horizontal-stack': const {
    'cards': Field('l'),
    'frame': _flag,
    'scroll': _flag,
    'icon_scale': _ownIconScale,
  },
  'navigation': const {
    'buttons': Field(
      'l',
      items: Field(
        'm',
        shape: {
          'icon': _icon,
          'name': _textOrNumber,
          'navigation_path': Field('s', format: 'path'),
          'icon_color': _color,
          'badge_entities': Field('sl', items: _entity),
        },
      ),
    ),
    'show_name': _flag,
    'icon_size': Field('n', min: 12, max: 64),
  },
  'mini-media-player': const {
    'entity': _entity,
    'layout': Field('s', values: ['cover', 'poster']),
    'artwork': Field('s', values: ['cover']),
    'show_controls': _flag,
    'show_volume': _flag,
    'show_library': _flag,
    'show_source': _flag,
    'show_power': _flag,
    ..._tapAndHold,
  },
  'timers': const {
    'title': _textOrNumber,
    'style': Field('s', values: ['bar', 'fill', 'ring', 'flip']),
    'layout': Field('s', values: ['horizontal', 'vertical']),
    'timer_input': Field('s', values: ['buttons', 'keypad']),
    'quick_timers': Field('lb', items: Field('n', min: 1, max: 1439)),
  },
  'time-alarm': const {
    'title': _textOrNumber,
    'layout': Field(
      's',
      values: ['list', 'tiles', 'next', 'ring', 'flip', 'week', 'compact'],
    ),
    'alarms': Field('i', min: 1, max: 12),
    'show_off': _flag,
    'alarm_input': Field('s', values: ['wheel', 'keypad']),
    'show_skip': _flag,
  },
  'calendar': const {
    'title': _textOrNumber,
    'layout': Field('s', values: ['agenda', 'up-next', 'week', 'compact']),
    'calendars': Field('l', items: Field('s', format: 'entity')),
    'days': Field('i', min: 1, max: 7),
    'events': Field('i', min: 1, max: 12),
    'show_location': _flag,
    'calendar_view': Field('s', values: ['day', 'week', 'month', 'schedule']),
    ..._tapAndHold,
  },
  'todo': const {
    'title': _textOrNumber,
    'layout': Field(
      's',
      values: ['list', 'chips', 'today', 'lists', 'compact', 'count'],
    ),
    'entity': Field('s', format: 'entity'),
    'lists': Field('l', items: Field('s', format: 'entity')),
    'more_lists': Field('l', items: Field('s', format: 'entity')),
    'items': Field('i', min: 1, max: 30),
    'show_completed': _flag,
    'show_due': _flag,
    'add_button': _flag,
    'confirm': _flag,
    ..._tapAndHold,
  },
  'profile-switcher': const {
    'name': _textOrNumber,
    'layout': Field('s', values: profileSwitcherLayouts),
    'show_role': _flag,
  },
  // Each part of the diagram is an object of its own, with its sensor
  // under `entity`.
  'energy-flow': const {
    'title': _textOrNumber,
    'layout': Field('s', values: energyLayouts),
    // With none the card shows what each sensor reads now.
    'period': _period,
    'source': Field('s', values: energySources),
    'grid': Field(
      'm',
      shape: {
        kioskEntitiesKey: _kioskEntities,
        'entity': _entity,
        'return_entity': _entity,
        'invert': _flag,
        'name': _textOrNumber,
        'icon': _icon,
        'color': _color,
        'return_color': _color,
        'both_directions': _flag,
        'detail': _entity,
        'outage_entity': _entity,
        'outage_state': Field('snb'),
      },
    ),
    'solar': Field(
      'm',
      shape: {
        kioskEntitiesKey: _kioskEntities,
        'entity': _entity,
        'name': _textOrNumber,
        'icon': _icon,
        'color': _color,
        'detail': _entity,
      },
    ),
    'battery': Field(
      'm',
      shape: {
        kioskEntitiesKey: _kioskEntities,
        'entity': _entity,
        'charging_entity': _entity,
        'level_entity': _entity,
        'invert': _flag,
        'name': _textOrNumber,
        'icon': _icon,
        'color': _color,
        'charging_color': _color,
        'detail': _entity,
      },
    ),
    'home': Field(
      'm',
      shape: {
        kioskEntitiesKey: _kioskEntities,
        'entity': _entity,
        'name': _textOrNumber,
        'icon': _icon,
        'color': _color,
        'detail': _entity,
      },
    ),
    'low_carbon': Field(
      'm',
      shape: {
        kioskEntitiesKey: _kioskEntities,
        'entity': _entity,
        'invert': _flag,
        'name': _textOrNumber,
        'icon': _icon,
        'color': _color,
      },
    ),
    'gas': Field(
      'm',
      shape: {
        kioskEntitiesKey: _kioskEntities,
        'entity': _entity,
        'name': _textOrNumber,
        'icon': _icon,
        'color': _color,
        'detail': _entity,
      },
    ),
    'water': Field(
      'm',
      shape: {
        kioskEntitiesKey: _kioskEntities,
        'entity': _entity,
        'name': _textOrNumber,
        'icon': _icon,
        'color': _color,
        'detail': _entity,
      },
    ),
    'devices': Field(
      'l',
      items: Field(
        'm',
        needs: ['entity'],
        shape: {
          kioskEntitiesKey: _kioskEntities,
          'entity': _entity,
          'name': _textOrNumber,
          'icon': _icon,
          'color': _color,
          'hide_below': Field('n', min: 0, max: energyHideBelowMost),
          'hide_at_zero': _flag,
          'detail': _entity,
        },
      ),
    ),
    'dots': _flag,
    'idle_lines': Field('s', values: energyIdleLines),
    'sort_devices': _flag,
    'kilo_from': Field('n', min: 0, max: 100000),
    'kw_decimals': Field('i', min: 0, max: 3),
    'max_power': Field('n', min: 100, max: 100000),
    'line_width': Field('n', min: 1, max: 8),
    'circle_width': Field('n', min: 1, max: 8),
    ..._tapAndHold,
  },
};

/// The names a color can be given by, besides `#rrggbb` and `#rrggbbaa`.
const cardColorNames = {
  'primary',
  'accent',
  'text',
  'disabled',
  'state',
  'red',
  'pink',
  'purple',
  'deep-purple',
  'indigo',
  'blue',
  'light-blue',
  'cyan',
  'teal',
  'green',
  'light-green',
  'lime',
  'yellow',
  'amber',
  'orange',
  'deep-orange',
  'brown',
  'light-grey',
  'grey',
  'dark-grey',
  'blue-grey',
  'black',
  'white',
};

/// The card types whose own keys are open: Home Assistant renders their
/// templates with the whole card as `config`, so a template reads any key
/// its author gives the card.
const openCardTypes = {'markdown', 'template'};

/// The keys a plugin's card takes besides [commonCardFields] and those its
/// settings name.
const _pluginCardFields = <String, Field>{
  'entity': _entity,
  'forecast_entity': _entity,
  ..._tapAndHold,
};

/// The keys of a card of [type], or null for a type this app does not
/// draw. A plugin's card takes the keys its settings declare.
Map<String, Field>? fieldsOfCard(String type) {
  final own = cardFields[type];
  if (own != null) return {...commonCardFields, ...own};
  final plugin = dashboardPluginCards[type];
  if (plugin == null) return null;
  return {
    ...commonCardFields,
    ..._pluginCardFields,
    for (final s in plugin.settings) s.key: _pluginField(s),
  };
}

Field _pluginField(PluginCardSetting s) => switch (s.type) {
  'number' => _number,
  'switch' => _flag,
  'entity' => _entity,
  'select' || 'color' || 'icon' => _text,
  'entities' => _rows(),
  'list' when s.list?['fields'] is List => Field(
    'l',
    items: Field(
      'm',
      shape: {
        for (final f in s.list!['fields'] as List)
          if (f is Map) '${f['key']}': _any,
      },
    ),
  ),
  _ => _any,
};

/// The most cards and views one dashboard takes from typed code.
const dashboardCodeMaxCards = 2000;
const dashboardCodeMaxViews = 64;

/// What the code editor is open on.
enum CodeScope { dashboard, view, card }

/// What typed code is checked against besides the keys: the rest of the
/// dashboard it is part of and the home. [viewPaths] and [popupHashes] are
/// what a `navigation_path` can go to, in the whole dashboard with the
/// code in its place. [otherIds] are the ids of the parts outside the
/// code, each as `card:`, `section:` or `dock:` and its id. [entities] is
/// every entity of Home Assistant. Any of the three first is null when it
/// is not known, and is then not checked. [looseTypes] are the card types
/// a plugin skin draws from its own template, whose keys the app cannot
/// know.
class CodeContext {
  const CodeContext({
    this.viewPaths,
    this.popupHashes,
    this.entities,
    this.otherIds = const {},
    this.looseTypes = const {},
  });

  final Set<String>? viewPaths;
  final Set<String>? popupHashes;
  final Set<String>? entities;
  final Set<String> otherIds;
  final Set<String> looseTypes;
}

/// The paths of the views of [doc], a view with none by its place.
Set<String> dashboardViewPaths(Object? doc) => {
  if (doc case {'views': final List views})
    for (final (i, v) in views.indexed)
      v is Map && v['path'] is String ? '${v['path']}' : '$i',
};

/// What opens each popup of [doc], without the `#`: its `hash`, else its
/// name.
Set<String> dashboardPopupHashes(Object? doc) {
  final out = <String>{};
  void walk(Object? node) {
    if (node is Map) {
      if (node['type'] == 'popup') {
        final own =
            node['hash'] is String && '${node['hash']}'.trim().isNotEmpty
            ? '${node['hash']}'.trim()
            : node['name'] is String
            ? '${node['name']}'.trim()
            : '';
        final hash = own.startsWith('#') ? own.substring(1) : own;
        if (hash.isNotEmpty) out.add(hash);
      }
      node.values.forEach(walk);
    } else if (node is List) {
      node.forEach(walk);
    }
  }

  walk(doc);
  return out;
}

/// Where [doc] goes inside itself: every `navigation_path` that names a
/// view or a popup, and the view of its `idle_return`.
List<String> dashboardLinks(Object? doc) {
  final out = <String>[];
  void walk(Object? node) {
    if (node is Map) {
      if (node['navigation_path'] case final String path) {
        if (!_isLink(path) && path.isNotEmpty) out.add(path);
      }
      node.values.forEach(walk);
    } else if (node is List) {
      node.forEach(walk);
    }
  }

  walk(doc);
  if (doc case {'idle_return': {'view': final String view}}) out.add(view);
  return out;
}

/// The ids [doc] gives its cards, sections and docks, each as its kind and
/// its id, once for each time it is given.
List<String> dashboardIds(Object? doc) {
  final out = <String>[];
  void cards(Object? list) {
    if (list is! List) return;
    for (final c in list) {
      if (c is! Map) continue;
      if (c['id'] case final String id) out.add('card:$id');
      cards(c['cards']);
    }
  }

  void section(Object? s) {
    if (s is! Map) return;
    if (s['id'] case final String id) out.add('section:$id');
    cards(s['cards']);
  }

  if (doc is! Map) return out;
  // A card or a view on its own.
  if (doc['views'] == null && doc['sections'] == null) {
    cards([doc]);
    return out;
  }
  void view(Object? v) {
    if (v is! Map) return;
    if (v['sections'] case final List sections) sections.forEach(section);
    section(v['header']);
    section(v['footer']);
  }

  if (doc['views'] case final List views) {
    views.forEach(view);
  } else {
    view(doc);
  }
  if (doc['docks'] case final List docks) {
    for (final d in docks) {
      if (d is! Map) continue;
      if (d['id'] case final String id) out.add('dock:$id');
      cards(d['cards']);
    }
  }
  return out;
}

/// Whether a `navigation_path` goes somewhere outside the dashboard: a
/// `ks://` link or another address.
bool _isLink(String path) => path.contains(':') || path.startsWith('/');

/// Checks typed code. [value] is what [readDashboardYaml] read: the whole
/// dashboard (without the keys the app sets), one view or one card. [read]
/// gives each issue its line. [before] is that part as it was stored, with
/// [beforeContext] around it: what was already wrong there only warns, and
/// is marked as kept. [holder] is the type of the card a card is inside. A
/// view on its own is the one at [viewIndex] beside [otherViewPaths].
List<CodeIssue> checkDashboardCode(
  CodeScope scope,
  Object? value, {
  CodeRead? read,
  Object? before,
  String? holder,
  CodeContext context = const CodeContext(),
  CodeContext? beforeContext,
  int? viewIndex,
  Set<String> otherViewPaths = const {},
}) {
  final old = _Checker(null, beforeContext ?? context)
    .._part(scope, before, holder, viewIndex, otherViewPaths);
  final now = _Checker(read, context)
    .._part(scope, value, holder, viewIndex, otherViewPaths);
  final known = {for (final i in old.found) i.signature};
  return [
    for (final i in now.found)
      known.contains(i.signature) ? i.issue.asKept() : i.issue,
  ];
}

/// The keys of [value] (as [checkDashboardCode] takes it) that this app
/// does not know, for the test that every key the editors write is known.
List<String> unknownDashboardKeys(CodeScope scope, Object? value) => [
  for (final i in (_Checker(
    null,
    const CodeContext(),
  ).._part(scope, value, null, null, const {})).found)
    if (i.issue.code.startsWith('unknownKey')) i.signature,
];

typedef _Found = ({CodeIssue issue, String signature});

final _entityId = RegExp(r'^[a-z0-9_]+\.[a-z0-9_]+$');
final _serviceName = RegExp(r'^[a-z0-9_]+\.[a-z0-9_]+$');
final _iconName = RegExp(r'^[a-z0-9][a-z0-9-]*$');
final _clockTime = RegExp(r'^([01]?\d|2[0-3]):[0-5]\d(:[0-5]\d)?$');
final _hexColor = RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');
final _rgbColor = RegExp(
  r'^(rgba?\(\s*)?\d*\.?\d+(\s*,\s*\d*\.?\d+){2,3}\s*\)?$',
);
final _widthQuery = RegExp(r'\(\s*(min|max)-width\s*:\s*\d+(\.\d+)?px\s*\)');

/// Whether [value] is a color a card draws.
bool isCardColor(String value) =>
    cardColorNames.contains(value) ||
    _hexColor.hasMatch(value) ||
    _rgbColor.hasMatch(value.trim());

String _plain(num n) => n == n.roundToDouble() ? '${n.round()}' : '$n';

class _Checker {
  _Checker(this.read, this.context);

  final CodeRead? read;
  final CodeContext context;
  final found = <_Found>[];
  var _cards = 0;
  var _tooMany = false;

  /// What a `navigation_path` can go to. The whole dashboard says so
  /// itself, and a part of one is told.
  Set<String>? _viewPaths;
  Set<String>? _popupHashes;

  /// The ids met so far, with the ones outside the code.
  late final _ids = <String>{...context.otherIds};

  void _part(
    CodeScope scope,
    Object? value,
    String? holder,
    int? viewIndex,
    Set<String> otherViewPaths,
  ) {
    if (value == null && read == null) return;
    _viewPaths = context.viewPaths;
    _popupHashes = context.popupHashes;
    switch (scope) {
      case CodeScope.dashboard:
        _viewPaths = dashboardViewPaths(value);
        _popupHashes = dashboardPopupHashes(value);
        _dashboard(value);
      case CodeScope.view:
        _view(value, '', {
          for (final p in otherViewPaths) p: -1,
        }, index: viewIndex);
      case CodeScope.card:
        _card(value, '', holder: holder);
    }
  }

  void _add(
    String code,
    String message,
    String at,
    String where, {
    Map<String, String> args = const {},
    bool warning = false,
  }) {
    final place = read?.place(at);
    found.add((
      issue: CodeIssue(
        code,
        message,
        args: args,
        line: place?.$1,
        column: place?.$2,
        warning: warning,
      ),
      // What is wrong and in which kind of part, wherever it stands.
      signature: '$where|$code|${args.values.join('|')}',
    ));
  }

  /// [value] as an object, or null with an issue said.
  Map<String, Object?>? _object(Object? value, String at, String where) {
    if (value is Map) return value.cast<String, Object?>();
    _add('rootNotMap', 'This must be made of key: value lines.', at, where);
    return null;
  }

  /// Says an id a second part has.
  void _id(String kind, Object? id, String at, String where) {
    if (id is! String || _ids.add('$kind:$id')) return;
    _add(
      'duplicateId',
      'Another part of the dashboard has the id "$id".',
      codePointer(at, 'id'),
      where,
      args: {'id': id},
    );
  }

  void _dashboard(Object? value) {
    final doc = _object(value, '', 'dashboard');
    if (doc == null) return;
    for (final key in dashboardOwnKeys) {
      if (doc.containsKey(key)) {
        _add(
          'readOnlyKey',
          '"$key" is set by the app. Remove it.',
          codePointer('', key),
          'dashboard',
          args: {'key': key},
        );
      }
    }
    _keys(
      {...doc}..removeWhere((k, _) => dashboardOwnKeys.contains(k)),
      dashboardFields,
      '',
      'dashboard',
    );
    // A return to a view the dashboard does not have would be dropped by
    // the save, with nothing said.
    if (doc case {'idle_return': {'view': final String view}}) {
      if (!_viewPaths!.contains(view)) {
        _add(
          'unknownView',
          'No view has the path "$view".',
          '/idle_return/view',
          'dashboard.idle_return',
          args: {'path': view},
        );
      }
    }
    final views = doc['views'];
    if (views is List) {
      if (views.length > dashboardCodeMaxViews) {
        _add('tooLarge', 'The code is too large.', '/views', 'dashboard');
      }
      final paths = <String, int>{};
      for (final (i, v) in views.indexed) {
        final at = codePointer('/views', i);
        if (v is! Map) {
          _entry('views', at, 'dashboard');
          continue;
        }
        _view(v, at, paths, index: i);
      }
    }
    final docks = doc['docks'];
    if (docks is List) {
      for (final (i, d) in docks.indexed) {
        final at = codePointer('/docks', i);
        if (d is! Map) {
          _entry('docks', at, 'dashboard');
          continue;
        }
        final dock = d.cast<String, Object?>();
        _keys(dock, dockFields, at, 'dock');
        _id('dock', dock['id'], at, 'dock');
        _cardList(dock['cards'], codePointer(at, 'cards'), 'dock');
      }
    }
  }

  void _entry(String key, String at, String where) => _add(
    'entryNotMap',
    'Every entry of "$key" must be made of key: value lines.',
    at,
    where,
    args: {'key': key},
  );

  void _path(Object? path, String at, String where) {
    if (path is String && !dashboardPathPattern.hasMatch(path)) {
      _add(
        'badPath',
        '"path" takes lowercase letters, digits and hyphens.',
        at,
        where,
        args: {'key': 'path'},
      );
    }
  }

  /// A view at [at]. [paths] are the paths of the views before it, by the
  /// place of each, so one a second view takes is said.
  void _view(Object? value, String at, Map<String, int> paths, {int? index}) {
    final view = _object(value, at, 'view');
    if (view == null) return;
    _keys(view, viewFields, at, 'view');
    final path = view['path'];
    _path(path, codePointer(at, 'path'), 'view');
    if (index != null) {
      final name = path is String ? path : '$index';
      if (paths.containsKey(name)) {
        _add(
          'repeatedViewPath',
          'Another view has the path "$name".',
          path is String ? codePointer(at, 'path') : at,
          'view',
          args: {'path': name},
        );
      }
      paths[name] = index;
    }
    final sections = view['sections'];
    if (sections is List) {
      for (final (i, s) in sections.indexed) {
        final here = codePointer(codePointer(at, 'sections'), i);
        if (s is! Map) {
          _entry('sections', here, 'view');
          continue;
        }
        _section(s.cast<String, Object?>(), here);
      }
    }
    for (final band in const ['header', 'footer']) {
      if (view[band] case final Map b) {
        _section(b.cast<String, Object?>(), codePointer(at, band));
      }
    }
  }

  void _section(Map<String, Object?> section, String at) {
    _keys(section, sectionFields, at, 'section');
    _id('section', section['id'], at, 'section');
    _cardList(section['cards'], codePointer(at, 'cards'), 'section');
  }

  void _cardList(Object? cards, String at, String where, {String? holder}) {
    if (cards is! List) return;
    for (final (i, c) in cards.indexed) {
      final here = codePointer(at, i);
      if (c is! Map) {
        _entry('cards', here, where);
        continue;
      }
      _card(c, here, holder: holder);
    }
  }

  void _card(Object? value, String at, {String? holder}) {
    final card = _object(value, at, 'card');
    if (card == null) return;
    if (++_cards > dashboardCodeMaxCards) {
      if (!_tooMany) _add('tooLarge', 'The code is too large.', at, 'card');
      _tooMany = true;
      return;
    }
    final typed = card['type'];
    if (typed != null && typed is! String) {
      _kind(codePointer(at, 'type'), 'type', _text, 'card');
      return;
    }
    final type = typed is String && typed.isNotEmpty ? typed : 'tile';
    final where = 'card:$type';
    if (holder != null && !fitsInside(holder, type)) {
      _add(
        'cannotHold',
        'A $holder card cannot hold a $type card.',
        codePointer(at, 'type'),
        where,
        args: {'holder': holder, 'type': type},
      );
    }
    final fields = fieldsOfCard(type);
    if (fields == null) {
      // A plugin's card whose plugin is not on this kiosk may be drawn by
      // another kiosk of the fleet.
      _add(
        'unknownCardType',
        'There is no card of type "$type".',
        codePointer(at, 'type'),
        where,
        args: {'type': type},
        warning: isPluginCardType(type),
      );
      return;
    }
    _keys(
      card,
      fields,
      at,
      where,
      open: openCardTypes.contains(type),
      loose: context.looseTypes.contains(type),
    );
    _id('card', card['id'], at, where);
    _cardEntity(card, type, at, where);
    if (holderCardTypes.contains(type)) {
      _cardList(card['cards'], codePointer(at, 'cards'), where, holder: type);
    }
  }

  /// What a card is about: one that shows an entity and names none draws
  /// an empty card, and one of the wrong kind draws nothing it can use.
  void _cardEntity(
    Map<String, Object?> card,
    String type,
    String at,
    String where,
  ) {
    final entity = card['entity'];
    if (entity == null) {
      final own =
          (type == 'pill' && card['button_type'] == 'name') ||
          (type == 'picture-entity' && card['camera'] is String);
      if (cardNeedsEntity(type) && !own) {
        _missing(const ['entity'], at, where, warning: true);
      }
    } else if (entity is String && _entityId.hasMatch(entity)) {
      final domains = cardEntityDomains(type);
      if (domains.isNotEmpty && !domains.contains(entity.split('.').first)) {
        _add(
          'wrongDomain',
          'A $type card takes an entity of ${domains.join(', ')}.',
          codePointer(at, 'entity'),
          where,
          args: {'type': type, 'domains': domains.join(', ')},
          warning: true,
        );
      }
    }
    if (type == 'picture' &&
        card['image'] == null &&
        card['image_entity'] == null) {
      _missing(const ['image', 'image_entity'], at, where, warning: true);
    }
  }

  /// Says the object at [at] lacks every one of [keys].
  void _missing(
    List<String> keys,
    String at,
    String where, {
    bool warning = false,
  }) => _add(
    'missingKey',
    'This needs ${keys.join(' / ')}.',
    at,
    where,
    args: {'keys': keys.join(' / ')},
    warning: warning,
  );

  /// The keys of [map] against [fields]. An [open] map takes any other
  /// key, and a [loose] one warns about it.
  void _keys(
    Map<String, Object?> map,
    Map<String, Field> fields,
    String at,
    String where, {
    bool open = false,
    bool loose = false,
  }) {
    for (final MapEntry(:key, :value) in map.entries) {
      final here = codePointer(at, key);
      final field = fields[key];
      if (field == null) {
        if (open) continue;
        final near = _nearest(key, fields.keys);
        _add(
          near == null ? 'unknownKey' : 'unknownKeySuggest',
          near == null
              ? 'Unknown key "$key".'
              : 'Unknown key "$key". Did you mean "$near"?',
          here,
          where,
          args: {'key': key, 'suggestion': ?near},
          warning: loose,
        );
        continue;
      }
      _value(value, field, here, key, '$where.$key');
    }
  }

  /// [entry] is on for an entry of the list [key] holds.
  void _value(
    Object? value,
    Field field,
    String at,
    String key,
    String where, {
    bool entry = false,
  }) {
    if (field.kinds == '*') return;
    // A key with nothing after it is a line left unfinished: it reads as
    // no value at all, which no key takes. A key left out is the way to
    // ask for the default.
    if (value == null) {
      _add(
        entry ? 'emptyEntry' : 'emptyValue',
        entry
            ? '"$key" has an entry with no value.'
            : '"$key" has no value. Give it one or remove the line.',
        at,
        where,
        args: {'key': key},
      );
      return;
    }
    final kind = switch (value) {
      String() => 's',
      bool() => 'b',
      int() => 'i',
      num() => 'n',
      List() => 'l',
      Map() => 'm',
      _ => '?',
    };
    final fits =
        field.kinds.contains(kind) ||
        (kind == 'i' && field.kinds.contains('n'));
    if (!fits) {
      _kind(at, key, field, where);
      return;
    }
    if (value is num) _checkNumber(value, field, at, key, where);
    if (value is String) _checkText(value, field, at, key, where);
    if (value is Map) {
      final object = value.cast<String, Object?>();
      final shape = field.shape ?? _shapes[field.ref];
      if (shape != null) _keys(object, shape, at, where);
      final lacks = [
        for (final k in field.needs)
          if (object[k] == null) k,
      ];
      for (final k in lacks) {
        // A key there with no value has been said already.
        if (!object.containsKey(k)) _missing([k], at, where);
      }
      if (field.ref == 'condition') _condition(object, at, where);
      if (field.ref == 'action') _action(object, at, where);
      if (field.format == 'kiosk_entities') _kioskPicks(object, at, where);
    }
    if (value is List && field.items != null) {
      for (final (i, item) in value.indexed) {
        _value(item, field.items!, codePointer(at, i), key, where, entry: true);
      }
    }
  }

  /// Each kiosk's entity for a setting, and `others: false` for kiosks
  /// that show nothing. An empty one is the choice that stands for none.
  void _kioskPicks(Map<String, Object?> all, String at, String where) {
    for (final MapEntry(key: setting, value: picks) in all.entries) {
      final here = codePointer(at, setting);
      if (picks is! Map) {
        _value(picks, const Field('m'), here, setting, where);
        continue;
      }
      for (final MapEntry(key: kiosk, value: entity) in picks.entries) {
        if (entity == '') continue;
        _value(
          entity,
          kiosk == kioskOthersKey ? _flag : _entity,
          codePointer(here, '$kiosk'),
          '$kiosk',
          '$where.$setting',
        );
      }
    }
  }

  void _checkNumber(
    num value,
    Field field,
    String at,
    String key,
    String where,
  ) {
    final least = field.min, most = field.max;
    if (field.numbersToo && field.values != null) {
      if (!field.values!.contains(_plain(value))) {
        _unknownValue(_plain(value), field, at, key, where);
      }
      return;
    }
    if ((least == null || value >= least) && (most == null || value <= most)) {
      return;
    }
    if (least != null && most != null) {
      _add(
        'outOfRange',
        '"$key" takes ${_plain(least)} to ${_plain(most)}.',
        at,
        where,
        args: {'key': key, 'min': _plain(least), 'max': _plain(most)},
      );
    } else if (least != null) {
      _add(
        'tooSmall',
        '"$key" must be at least ${_plain(least)}.',
        at,
        where,
        args: {'key': key, 'min': _plain(least)},
      );
    }
  }

  void _unknownValue(
    String value,
    Field field,
    String at,
    String key,
    String where,
  ) => _add(
    'unknownValue',
    '"$key" does not take "$value". It takes ${field.values!.join(', ')}.',
    at,
    where,
    args: {'key': key, 'value': value, 'values': field.values!.join(', ')},
  );

  void _checkText(
    String value,
    Field field,
    String at,
    String key,
    String where,
  ) {
    if (field.values != null && !field.values!.contains(value)) {
      _unknownValue(value, field, at, key, where);
      return;
    }
    switch (field.format) {
      case 'entity':
        if (!_entityId.hasMatch(value)) {
          _add(
            'badEntity',
            '"$value" is not an entity ID. An entity ID looks like '
                'light.kitchen.',
            at,
            where,
            args: {'value': value},
          );
        } else if (context.entities case final all? when !all.contains(value)) {
          _add(
            'unknownEntity',
            'Home Assistant has no entity "$value".',
            at,
            where,
            args: {'value': value},
            warning: true,
          );
        }
      case 'service':
        if (!_serviceName.hasMatch(value)) {
          _add(
            'badService',
            '"$value" is not an action of Home Assistant. One looks like '
                'light.turn_on.',
            at,
            where,
            args: {'value': value},
          );
        }
      case 'skin':
        // A plugin's skin is taken by its shape: the plugin may be on
        // another kiosk of the fleet, and without it the dashboard wears
        // the Default skin.
        final builtIn = nativeDashboardsTheme.options ?? const <String>[];
        if (!builtIn.contains(value) && !isPluginDashboardSkin(value)) {
          final values = [...builtIn, 'plugin:id/key'].join(', ');
          _add(
            'unknownValue',
            '"$key" does not take "$value". It takes $values.',
            at,
            where,
            args: {'key': key, 'value': value, 'values': values},
          );
        }
      case 'time':
        if (!_clockTime.hasMatch(value)) {
          _add(
            'badTime',
            '"$key" must be a time such as 08:30.',
            at,
            where,
            args: {'key': key},
          );
        }
      case 'color':
        if (!isCardColor(value)) {
          _add(
            'unknownColor',
            '"$value" is not a color the app knows.',
            at,
            where,
            args: {'value': value},
            warning: true,
          );
        }
      case 'icon':
        final name = value.trim().toLowerCase();
        if (!_iconName.hasMatch(
          name.startsWith('mdi:') ? name.substring(4) : name,
        )) {
          _add(
            'badIcon',
            '"$value" is not an icon name. One looks like mdi:home.',
            at,
            where,
            args: {'value': value},
            warning: true,
          );
        }
      case 'media':
        if (!_widthQuery.hasMatch(value)) {
          _add(
            'badMediaQuery',
            '"$key" needs a part such as (min-width: 768px).',
            at,
            where,
            args: {'key': key},
          );
        }
      case 'path':
        _link(value, at, where);
      case 'size' || 'height':
        final words = field.format == 'height'
            ? const ['content', 'full']
            : const <String>[];
        if (!words.contains(value) && PopupLength.parse(value) == null) {
          final values = [...words, '320', '70%'].join(', ');
          _add(
            'unknownValue',
            '"$key" does not take "$value". It takes $values.',
            at,
            where,
            args: {'key': key, 'value': value, 'values': values},
          );
        }
      case 'bound':
        if (graphBound(value) == null) {
          _add(
            'badBound',
            '"$key" must be a number such as 0 or ~0.',
            at,
            where,
            args: {'key': key},
          );
        }
      case 'gradient':
        if (!isGradient(value)) {
          _add(
            'badGradient',
            '"$key" must be the name of a gradient such as $defaultGradient, '
                'a linear-gradient or a radial-gradient.',
            at,
            where,
            args: {'key': key, 'example': defaultGradient},
          );
        }
    }
  }

  /// A `navigation_path`: a popup's `#hash`, a link, else a view.
  void _link(String path, String at, String where) {
    if (path.startsWith('#')) {
      final hashes = _popupHashes;
      if (hashes != null && !hashes.contains(path.substring(1))) {
        _add(
          'unknownPopup',
          'No popup opens with "$path".',
          at,
          where,
          args: {'hash': path},
        );
      }
    } else if (!_isLink(path)) {
      final views = _viewPaths;
      if (views != null && !views.contains(path)) {
        _add(
          'unknownView',
          'No view has the path "$path".',
          at,
          where,
          args: {'path': path},
        );
      }
    }
  }

  /// What a condition of its kind cannot do without: a condition that
  /// lacks it is always met, or never, whatever it was meant to ask.
  void _condition(Map<String, Object?> c, String at, String where) {
    final kind = c['condition'];
    if (kind == null) {
      if (!c.containsKey('condition')) _missing(const ['condition'], at, where);
      return;
    }
    for (final oneOf in _conditionNeeds[kind] ?? const <List<String>>[]) {
      // The entity of a color rule's condition is the card's own.
      if (oneOf.first == 'entity' && where.contains('color_rules')) continue;
      if (oneOf.every((k) => !c.containsKey(k))) _missing(oneOf, at, where);
    }
    if (kind == 'kiosk_state') {
      final states = switch (c['state']) {
        final List list => list,
        final String one => [one],
        _ => const <Object?>[],
      };
      for (final s in states) {
        if (!kioskStateNames.contains(s)) {
          _add(
            'unknownValue',
            '"state" does not take "$s". It takes ${kioskStateNames.join(', ')}.',
            codePointer(at, 'state'),
            where,
            args: {
              'key': 'state',
              'value': '$s',
              'values': kioskStateNames.join(', '),
            },
          );
        }
      }
    }
  }

  /// What an action of its kind cannot do without: without it the tap
  /// does nothing.
  void _action(Map<String, Object?> a, String at, String where) {
    final kind = a['action'];
    if (kind == null) {
      if (!a.containsKey('action')) _missing(const ['action'], at, where);
      return;
    }
    for (final oneOf in _actionNeeds[kind] ?? const <List<String>>[]) {
      if (oneOf.every((k) => !a.containsKey(k))) _missing(oneOf, at, where);
    }
  }

  /// Says [key] holds a value of the wrong kind for [field].
  void _kind(String at, String key, Field field, String where) {
    final (code, what) = switch (field.kinds) {
      's' => ('expectText', 'text'),
      'n' => ('expectNumber', 'a number'),
      'i' => ('expectWhole', 'a whole number'),
      'b' => ('expectFlag', 'true or false'),
      'l' => ('expectList', 'a list'),
      'm' => ('expectMap', 'made of key: value lines'),
      _ => ('wrongValue', ''),
    };
    _add(
      code,
      code == 'wrongValue'
          ? '"$key" has a value of the wrong kind.'
          : '"$key" must be $what.',
      at,
      where,
      args: {'key': key},
    );
  }
}

/// The one of [known] that [key] most likely meant, or null.
String? _nearest(String key, Iterable<String> known) {
  String? best;
  // Two letters swapped count as two, so a key of four takes that many.
  var least = key.length <= 3 ? 2 : 3;
  for (final k in known) {
    if ((k.length - key.length).abs() >= least) continue;
    final d = _distance(key, k);
    if (d < least) {
      least = d;
      best = k;
    }
  }
  return best;
}

/// How many letters to add, drop or change to make [a] into [b].
int _distance(String a, String b) {
  var last = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 0; i < a.length; i++) {
    final row = List<int>.filled(b.length + 1, i + 1);
    for (var j = 0; j < b.length; j++) {
      final swap = last[j] + (a[i] == b[j] ? 0 : 1);
      final drop = last[j + 1] + 1;
      final add = row[j] + 1;
      row[j + 1] = swap < drop
          ? (swap < add ? swap : add)
          : (drop < add ? drop : add);
    }
    last = row;
  }
  return last[b.length];
}
