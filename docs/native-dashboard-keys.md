# Native dashboard keys

Every key the [code editor](native-dashboards.md#editing-as-code) of a native dashboard takes. A key under another is written with a dot, and a key of each entry of a list with `[]`: `grid_options.columns` and `entities[].name`. A key left out takes its default. Colors are a name such as `red` or `deep-orange`, `#rrggbb` or `#rrggbbaa`. The `color` and `background_color` of a card and of its entities also take a [color of the skin](native-dashboards.md#colors): `text`, `primary`, `accent` or `disabled`.

This page is written from the app, so it matches the version it ships with. Keys can change between versions. Saved dashboards are updated automatically.

## Dashboard

The app sets `schema`, `id` and `path`. They are not shown in the editor.

| Key | Value |
| --- | --- |
| `title` | text |
| `icon` | icon |
| `theme` | text or object |
| `views` | list of [views](#view) |
| `docks` | list of [docks](#dock) |
| `idle_return` | object |
| `idle_return.view` | text |
| `idle_return.seconds` | number, 10 to 86400 |
| `close_button` | `true` or `false` |
| `popup_position` | `bottom`, `center`, `top`, `left`, `right`, `top-left`, `top-right`, `bottom-left`, `bottom-right` |
| `popup_width` | pixels as a number or a percent such as `70%` |
| `popup_height` | `content`, `full`, pixels as a number or a percent such as `70%` |
| `popup_max_height` | pixels as a number or a percent such as `70%` |
| `popup_margins` | object |
| `popup_margins.top` | number, 0 to 2000 |
| `popup_margins.left` | number, 0 to 2000 |
| `popup_margins.bottom` | number, 0 to 2000 |
| `popup_margins.right` | number, 0 to 2000 |
| `popup_radius` | number, 0 to 64 |
| `popup_background_color` | color |
| `popup_backdrop` | object |
| `popup_backdrop.dim` | number, 0 to 1 |
| `popup_backdrop.blur` | number, 0 to 40 |
| `popup_close_button` | `true` or `false` |
| `popup_close_on_backdrop` | `true` or `false` |
| `short_names` | `true` or `false` |
| `skin` | text |
| `spacing` | object |
| `spacing.cards` | number, 0 to 64 |
| `spacing.sections` | number, 0 to 64 |
| `background` | object. Needs `type`. |
| `background.type` | `skin`, `color`, `gradient`, `image` |
| `background.color` | color |
| `background.gradient` | gradient name such as `aurora` or a CSS gradient |
| `background.image` | text |
| `created_size` | object |
| `created_size.width` | number, at least 1 |
| `created_size.height` | number, at least 1 |

## View

| Key | Value |
| --- | --- |
| `path` | text |
| `title` | text |
| `icon` | icon |
| `sections` | list of [sections](#section) |
| `header` | a [section](#section) |
| `footer` | a [section](#section) |
| `margins` | object |
| `margins.top` | number, 0 to 400 |
| `margins.left` | number, 0 to 400 |
| `margins.bottom` | number, 0 to 400 |
| `margins.right` | number, 0 to 400 |
| `spacing` | object |
| `spacing.cards` | number, 0 to 64 |
| `spacing.sections` | number, 0 to 64 |
| `max_columns` | whole number, 1 to 4 |
| `column_widths` | list of numbers, at least 0.001 |
| `background` | object. Needs `type`. |
| `background.type` | `skin`, `color`, `gradient`, `image` |
| `background.color` | color |
| `background.gradient` | gradient name such as `aurora` or a CSS gradient |
| `background.image` | text |
| `ui_scale` | whole number, 50 to 200 |
| `text_scale` | whole number, 50 to 200 |
| `visibility` | list of [conditions](#visibility-conditions) |

## Section

A view's `header` and `footer` take the same keys.

| Key | Value |
| --- | --- |
| `id` | text |
| `cards` | list of cards |
| `column` | whole number, 0 to 3 |
| `column_span` | whole number, 1 to 4 |
| `spacing` | object |
| `spacing.cards` | number, 0 to 64 |
| `visibility` | list of [conditions](#visibility-conditions) |

## Dock

| Key | Value |
| --- | --- |
| `id` | text |
| `edge` | `left`, `right`, `top`, `bottom` |
| `size` | number, 24 to 640 |
| `style` | `floating`, `flat` |
| `alignment` | `start`, `center`, `end` |
| `margins` | object |
| `margins.top` | number, 0 to 64 |
| `margins.left` | number, 0 to 64 |
| `margins.bottom` | number, 0 to 64 |
| `margins.right` | number, 0 to 64 |
| `spacing` | object |
| `spacing.cards` | number, 0 to 64 |
| `cards` | list of cards |
| `visibility` | list of [conditions](#visibility-conditions) |

## Every card

A card with no `type` is a Tile. `tab_name` and `tab_icon` name a card on a tab of a Tabs card.

| Key | Value |
| --- | --- |
| `type` | text |
| `kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `id` | text |
| `name` | text |
| `icon` | icon |
| `color` | color |
| `background_color` | color |
| `show_background` | `true` or `false` |
| `visibility` | list of [conditions](#visibility-conditions) |
| `color_rules` | list of objects |
| `color_rules[].conditions` | list of [conditions](#visibility-conditions) |
| `color_rules[].color` | color |
| `color_rules[].background_color` | color |
| `color_rules[].icon` | icon |
| `color_rules[].flash` | `pulse`, `blink` |
| `color_rules[].flash_speed` | whole number, 400 to 10000 or `slow`, `normal`, `fast` |
| `grid_options` | object |
| `grid_options.columns` | whole number, 1 to 12 |
| `grid_options.rows` | whole number, 1 to 12 or `auto` |
| `text_scale` | whole number, 50 to 200 |
| `transition` | number, 0 to 6553 |
| `tab_name` | text |
| `tab_icon` | icon |

## Cards

The keys of each card type, besides those of every card.

### Heading

`type: heading`

| Key | Value |
| --- | --- |
| `heading` | text or number |
| `icon` | icon |
| `heading_style` | `title`, `subtitle` |
| `alignment` | `start`, `center`, `end` |
| `info` | `entities`, `count` |
| `entities` | list of entity IDs or objects. Needs `entity`. |
| `entities[].entity` | entity ID |
| `entities[].kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `entities[].name` | text |
| `entities[].icon` | icon |
| `entities[].color` | color |
| `dot_entity` | entity ID |

### Button

`type: button`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `layout` | `vertical`, `horizontal`, `square` |
| `show_icon` | `true` or `false` |
| `show_name` | `true` or `false` |
| `show_state` | `true` or `false` |
| `state_content` | `brightness`, `state`, `color_temp_kelvin` |
| `icon_scale` | whole number, 50 to 400 |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Sensor

`type: sensor`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Statistic

`type: statistic`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `stat_type` | `mean`, `min`, `max`, `change` |
| `period` | object |
| `period.calendar` | object. Needs `period`. |
| `period.calendar.period` | `hour`, `day`, `week`, `month`, `year` |
| `period.calendar.offset` | whole number |
| `period.fixed_period` | object |
| `period.fixed_period.start_time` | text |
| `period.fixed_period.end_time` | text |
| `period.rolling_window` | object |
| `unit` | text |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Entities

`type: entities`

| Key | Value |
| --- | --- |
| `title` | text or number |
| `entities` | list of entity IDs or objects. Needs `entity`. |
| `entities[].entity` | entity ID |
| `entities[].kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `entities[].name` | text |
| `entities[].icon` | icon |
| `entities[].color` | color |
| `entities[].show_name` | `true` or `false` |
| `color_when_off` | `true` or `false` |
| `show_edit_icon` | `true` or `false` |
| `icon_scale` | whole number, 50 to 400 |

### Tile

`type: tile`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `layout` | `square` |
| `corner` | `icon`, `entity`, `button`, `switch` |
| `corner_entity` | entity ID |
| `corner_icon` | icon |
| `corner_action` | an [action](#actions) |
| `vertical` | `true` or `false` |
| `show_name` | `true` or `false` |
| `hide_state` | `true` or `false` |
| `state_content` | text or list of texts |
| `state_entities` | list of entity IDs or objects. Needs `entity`. |
| `state_entities[].entity` | entity ID |
| `state_entities[].kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `state_entities[].name` | text |
| `state_entities[].icon` | icon |
| `state_entities[].color` | color |
| `dot_entity` | entity ID |
| `show_entity_picture` | `true` or `false` |
| `features` | list of objects. Needs `type`. |
| `features[].type` | `light-brightness`, `light-color-temp`, `cover-open-close`, `cover-position`, `select-options`, `fan-speed`, `fan-preset-modes`, `fan-oscillate`, `fan-direction`, `toggle`, `climate-hvac-modes`, `target-temperature`, `lock-commands`, `vacuum-commands`, `alarm-modes`, `numeric-input`, `text-input`, `media-player-volume-slider` |
| `features[].style` | `icons`, `dropdown`, `buttons`, `slider` |
| `features[].show_edit_icon` | `true` or `false` |
| `features[].min_value` | number, 0 to 100 |
| `features[].max_value` | number, 0 to 100 |
| `features[].step` | number, at least 0.001 |
| `features[].hvac_modes` | list of texts |
| `features[].preset_modes` | list of texts |
| `features[].confirmation` | object |
| `features[].confirmation.open` | `true` or `false` |
| `features[].confirmation.close` | `true` or `false` |
| `features[].confirmation.text` | text or number |
| `features[].commands` | list of `start_pause`, `stop`, `clean_spot`, `clean_area`, `locate`, `return_home` |
| `features[].modes` | list of `armed_home`, `armed_away`, `armed_night`, `armed_vacation`, `armed_custom_bypass`, `disarmed` |
| `features_position` | `bottom`, `inline` |
| `icon_scale` | whole number, 50 to 400 |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Glance

`type: glance`

| Key | Value |
| --- | --- |
| `title` | text or number |
| `entities` | list of entity IDs or objects. Needs `entity`. |
| `entities[].entity` | entity ID |
| `entities[].kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `entities[].name` | text |
| `entities[].icon` | icon |
| `entities[].color` | color |
| `entities[].tap_action` | an [action](#actions) |
| `columns` | whole number, 1 to 8 |
| `show_name` | `true` or `false` |
| `show_icon` | `true` or `false` |
| `show_state` | `true` or `false` |
| `color_when_off` | `true` or `false` |
| `icon_scale` | whole number, 50 to 400 |

### Badges

`type: badges`

| Key | Value |
| --- | --- |
| `entities` | list of entity IDs or objects. Needs `entity`. |
| `entities[].entity` | entity ID |
| `entities[].kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `entities[].name` | text |
| `entities[].icon` | icon |
| `entities[].color` | color |
| `entities[].background_color` | color |
| `entities[].show_name` | `true` or `false` |
| `entities[].show_state` | `true` or `false` |
| `entities[].show_icon` | `true` or `false` |
| `entities[].show_entity_picture` | `true` or `false` |
| `entities[].visibility` | list of [conditions](#visibility-conditions) |
| `entities[].color_rules` | list of objects |
| `entities[].color_rules[].conditions` | list of [conditions](#visibility-conditions) |
| `entities[].color_rules[].color` | color |
| `entities[].color_rules[].background_color` | color |
| `entities[].color_rules[].icon` | icon |
| `entities[].color_rules[].flash` | `pulse`, `blink` |
| `entities[].color_rules[].flash_speed` | whole number, 400 to 10000 or `slow`, `normal`, `fast` |
| `entities[].tap_action` | an [action](#actions) |
| `entities[].hold_action` | an [action](#actions) |
| `alignment` | `start`, `center`, `end` |
| `show_name` | `true` or `false` |
| `show_state` | `true` or `false` |
| `show_icon` | `true` or `false` |
| `show_entity_picture` | `true` or `false` |
| `show_background` | `true` or `false` |
| `color_when_off` | `true` or `false` |
| `icon_scale` | whole number, 50 to 400 |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Picture

`type: picture`

| Key | Value |
| --- | --- |
| `image` | text |
| `image_entity` | entity ID |
| `entity` | entity ID |
| `show_name` | `true` or `false` |
| `show_state` | `true` or `false` |
| `show_last_updated` | `true` or `false` |
| `fit_mode` | `cover`, `contain`, `fill` |
| `aspect_ratio` | text or number |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Camera

`type: picture-entity`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `camera` | text |
| `camera_source` | text |
| `camera_view` | `live` |
| `fit_mode` | `cover`, `contain`, `fill` |
| `aspect_ratio` | text or number |
| `show_name` | `true` or `false` |
| `show_state` | `true` or `false` |
| `show_fullscreen` | `true` or `false` |
| `show_protocol` | `true` or `false` |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Markdown

`type: markdown`

Takes any other key too, for its templates to read as `config`.

| Key | Value |
| --- | --- |
| `title` | text or number |
| `content` | text or number |
| `text_only` | `true` or `false` |
| `refresh_interval` | whole number, 1 to 60 |

### Template

`type: template`

Takes any other key too, for its templates to read as `config`.

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `primary` | text or number |
| `secondary` | text or number |
| `icon` | text |
| `icon_color` | text |
| `picture` | text |
| `badge_icon` | text |
| `badge_color` | text |
| `layout` | `horizontal`, `vertical` |
| `multiline_secondary` | `true` or `false` |
| `refresh_interval` | whole number, 1 to 60 |
| `icon_scale` | whole number, 50 to 400 |
| `double_tap_action` | an [action](#actions) |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Light

`type: light`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `toggle_entity` | entity ID |
| `toggle_icon` | icon |
| `toggle_color` | color |
| `show_name` | `true` or `false` |
| `show_power` | `true` or `false` |
| `show_slider` | `true` or `false` |
| `show_color_temp_control` | `true` or `false` |
| `show_color_control` | `true` or `false` |
| `scenes` | list of entity IDs or objects. Needs `entity`. |
| `scenes[].entity` | entity ID |
| `scenes[].kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `scenes[].name` | text |
| `scenes[].icon` | icon |
| `scenes[].color` | color |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Thermostat

`type: thermostat`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `layout` | `dial`, `compact` |
| `features` | list of objects. Needs `type`. |
| `features[].type` | `climate-hvac-modes`, `climate-fan-modes`, `climate-swing-modes`, `climate-swing-horizontal-modes`, `climate-preset-modes` |
| `features[].style` | `icons`, `dropdown` |
| `features[].hvac_modes` | list of texts |
| `features[].fan_modes` | list of texts |
| `features[].swing_modes` | list of texts |
| `features[].swing_horizontal_modes` | list of texts |
| `features[].preset_modes` | list of texts |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Cover

`type: cover`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `layout` | `horizontal`, `vertical` |
| `secondary_info` | `state`, `last-changed`, `none` |
| `show_buttons_control` | `true` or `false` |
| `show_position_control` | `true` or `false` |
| `invert_position` | `true` or `false` |
| `show_tilt_position_control` | `true` or `false` |
| `opens` | `left`, `right`, `both`, `up`, `down` |
| `confirmation` | object |
| `confirmation.open` | `true` or `false` |
| `confirmation.close` | `true` or `false` |
| `confirmation.text` | text or number |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Vacuum

`type: vacuum`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `layout` | `horizontal`, `vertical`, `compact`, `large` |
| `secondary_info` | `state`, `last-changed`, `none` |
| `commands` | list of `start_pause`, `stop`, `clean_spot`, `clean_area`, `locate`, `return_home` |
| `entities` | list of entity IDs or objects. Needs `entity`. |
| `entities[].entity` | entity ID |
| `entities[].kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `entities[].name` | text |
| `entities[].icon` | icon |
| `entities[].color` | color |
| `show_fan_speed` | `true` or `false` |
| `battery_entity` | entity ID |
| `icon_animation` | `true` or `false` |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Fan

`type: fan`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `layout` | `horizontal`, `vertical`, `compact`, `ring` |
| `secondary_info` | `state`, `last-changed`, `none` |
| `controls` | list of `speed`, `preset_modes`, `oscillate`, `direction`, `power` |
| `light_entity` | entity ID |
| `icon_animation` | `true` or `false` |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Mini graph

`type: mini-graph`

| Key | Value |
| --- | --- |
| `entities` | list of entity IDs or objects. Needs `entity`. |
| `entities[].entity` | entity ID |
| `entities[].kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `entities[].name` | text |
| `entities[].icon` | icon |
| `entities[].color` | color |
| `entities[].show_state` | `true` or `false` |
| `entities[].dashed` | `true` or `false` |
| `shade_entity` | entity ID |
| `band` | object |
| `band.from` | number |
| `band.to` | number |
| `band.name` | text |
| `stacked` | `true` or `false` |
| `labels_side` | `left`, `right` |
| `legend_position` | `row`, `state` |
| `state_position` | `row`, `name` |
| `hours_to_show` | number, 0.1 to 8784 |
| `points_per_hour` | number, 0.001 to 3600 |
| `group_by` | `interval`, `hour`, `date` |
| `aggregate_func` | `avg`, `max`, `min`, `first`, `last` |
| `decimals` | whole number, 0 to 10 |
| `line_width` | number, 1 to 10 |
| `line_color` | color or list of colors |
| `color_thresholds` | list of objects. Needs `value` and `color`. |
| `color_thresholds[].value` | number |
| `color_thresholds[].color` | color |
| `font_size` | number, 50 to 200 |
| `align_state` | `left`, `center`, `right` |
| `name_size` | number, 50 to 200 |
| `align_name` | `top`, `bottom` |
| `compact_header` | `true` or `false` |
| `smoothing` | `true` or `false` |
| `height` | number, 24 to 400 |
| `lower_bound` | number or `~` and a number for a soft bound |
| `upper_bound` | number or `~` and a number for a soft bound |
| `show` | object |
| `show.name` | `true` or `false` |
| `show.icon` | `true` or `false` |
| `show.state` | `true` or `false` |
| `show.legend` | `true` or `false` |
| `show.fill` | `true` or `false` |
| `show.graph` | `true` or `false` or `line`, `bar` |
| `show.extrema` | `true` or `false` |
| `show.average` | `true` or `false` |
| `show.labels` | `true` or `false` |
| `show.time_labels` | `true` or `false` |
| `show.latest` | `true` or `false` |

### Clock and weather

`type: clock-weather`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `temperature_sensor` | entity ID |
| `hide_clock` | `true` or `false` |
| `hide_weather` | `true` or `false` |
| `hide_forecast_section` | `true` or `false` |
| `forecast_rows` | whole number, 1 to 7 |
| `time_format` | `12`, `24` |
| `hide_am_pm` | `true` or `false` |
| `show_seconds` | `true` or `false` |
| `show_current` | `true` or `false` |
| `weather_scene` | `true` or `false` |
| `weather_scene_animation` | `true` or `false` |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Clock

`type: clock`

| Key | Value |
| --- | --- |
| `title` | text or number |
| `clock_size` | `small`, `medium`, `large` |
| `time_format` | `12`, `24`, `custom` |
| `time_pattern` | text |
| `hide_am_pm` | `true` or `false` |
| `show_seconds` | `true` or `false` |
| `show_date` | `true` or `false` |
| `date_format` | `full`, `short`, `numeric`, `numeric_year`, `custom` |
| `date_pattern` | text |
| `alignment` | `start`, `center`, `end` |
| `font` | `default`, `rubik`, `nunito`, `inter`, `oswald`, `roboto_slab`, `system`, `serif`, `condensed`, `monospace`, `casual`, `cursive`, `lcd` |
| `font_weight` | `default`, `light`, `regular`, `medium`, `bold`, `black` |

### Gauge

`type: gauge`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `gauge_style` | `classic`, `ring`, `bar` |
| `needle` | `true` or `false` |
| `min` | number |
| `max` | number |
| `unit` | text |
| `segments` | list of objects. Needs `from` and `color`. |
| `segments[].from` | number |
| `segments[].color` | color |
| `segments[].label` | text or number |
| `severity` | object |
| `severity.green` | number |
| `severity.yellow` | number |
| `severity.red` | number |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Map

`type: map`

| Key | Value |
| --- | --- |
| `title` | text |
| `entities` | list of entity IDs or objects. Needs `entity`. |
| `entities[].entity` | entity ID |
| `entities[].kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `entities[].name` | text |
| `entities[].icon` | icon |
| `entities[].color` | color |
| `entities[].label` | text |
| `entities[].focus` | `true` or `false` |
| `theme_mode` | `auto`, `light`, `dark`, `gray`, `muted`, `custom` |
| `dark_mode` | `true` or `false` |
| `tile_url` | text |
| `marker_style` | `picture`, `pin`, `dot` |
| `show_names` | `true` or `false` |
| `show_accuracy` | `true` or `false` |
| `default_zoom` | number, 1 to 19 |
| `hours_to_show` | number, 0 to 8784 |
| `auto_fit` | `true` or `false` |
| `fit_zones` | `true` or `false` |
| `interactive` | `true` or `false` |
| `show_fullscreen` | `true` or `false` |

### Separator

`type: separator`

| Key | Value |
| --- | --- |
| `separator_style` | `line`, `space` |
| `orientation` | `horizontal`, `vertical` |
| `alignment` | `start`, `center`, `end` |
| `line_style` | `solid`, `dashed`, `dotted` |
| `thickness` | number, 1 to 8 |
| `spacing` | number, 0 to 64 |
| `height` | number, 4 to 400 |

### Pill

`type: pill`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `button_type` | `switch`, `slider`, `state`, `name` |
| `show_name` | `true` or `false` |
| `show_icon` | `true` or `false` |
| `show_state` | `true` or `false` |
| `show_last_changed` | `true` or `false` |
| `use_accent_color` | `true` or `false` |
| `read_only_slider` | `true` or `false` |
| `allow_light_slider_to_0` | `true` or `false` |
| `min_value` | number |
| `max_value` | number |
| `step` | number, at least 0.001 |
| `sub_button` | list of objects |
| `sub_button[].kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `sub_button[].entity` | entity ID |
| `sub_button[].name` | text |
| `sub_button[].icon` | icon |
| `sub_button[].show_name` | `true` or `false` |
| `sub_button[].show_state` | `true` or `false` |
| `sub_button[].show_icon` | `true` or `false` |
| `sub_button[].show_background` | `true` or `false` |
| `sub_button[].tap_action` | an [action](#actions) |
| `sub_button[].hold_action` | an [action](#actions) |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Popup

`type: popup`

| Key | Value |
| --- | --- |
| `cards` | list of cards |
| `entity` | entity ID |
| `hash` | text |
| `auto_close` | number, 1000 to 86400000 |
| `position` | `bottom`, `center`, `top`, `left`, `right`, `top-left`, `top-right`, `bottom-left`, `bottom-right` |
| `width` | pixels as a number or a percent such as `70%` |
| `height` | `content`, `full`, pixels as a number or a percent such as `70%` |
| `max_height` | pixels as a number or a percent such as `70%` |
| `margins` | object |
| `margins.top` | number, 0 to 2000 |
| `margins.left` | number, 0 to 2000 |
| `margins.bottom` | number, 0 to 2000 |
| `margins.right` | number, 0 to 2000 |
| `radius` | number, 0 to 64 |
| `backdrop` | object |
| `backdrop.dim` | number, 0 to 1 |
| `backdrop.blur` | number, 0 to 40 |
| `close_button` | `true` or `false` |
| `close_on_backdrop` | `true` or `false` |
| `anchor` | `tap` |
| `show_header` | `true` or `false` |
| `subtitle` | text |
| `sub_button` | list of objects |
| `sub_button[].kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `sub_button[].entity` | entity ID |
| `sub_button[].name` | text |
| `sub_button[].icon` | icon |
| `sub_button[].show_name` | `true` or `false` |
| `sub_button[].show_state` | `true` or `false` |
| `sub_button[].show_icon` | `true` or `false` |
| `sub_button[].show_background` | `true` or `false` |
| `sub_button[].tap_action` | an [action](#actions) |
| `sub_button[].hold_action` | an [action](#actions) |
| `tap_action` | an [action](#actions) |

### Swipe

`type: swipe`

| Key | Value |
| --- | --- |
| `cards` | list of cards |
| `autoplay` | number, 1 to 86400 |
| `show_dots` | `true` or `false` |
| `dots_position` | `below`, `heading` |
| `loop` | `true` or `false` |
| `scroll` | `true` or `false` |
| `icon_scale` | whole number, 50 to 400 |

### Tabs

`type: tabs`

| Key | Value |
| --- | --- |
| `cards` | list of cards |
| `default_tab` | whole number, at least 0 |
| `alignment` | `start`, `center`, `end` |
| `scroll` | `true` or `false` |
| `icon_scale` | whole number, 50 to 400 |

### Grid

`type: grid`

| Key | Value |
| --- | --- |
| `cards` | list of cards |
| `columns` | whole number, 1 to 6 |
| `square` | `true` or `false` |
| `scroll` | `true` or `false` |
| `icon_scale` | whole number, 50 to 400 |

### Vertical stack

`type: vertical-stack`

| Key | Value |
| --- | --- |
| `cards` | list of cards |
| `frame` | `true` or `false` |
| `scroll` | `true` or `false` |
| `icon_scale` | whole number, 50 to 400 |

### Horizontal stack

`type: horizontal-stack`

| Key | Value |
| --- | --- |
| `cards` | list of cards |
| `frame` | `true` or `false` |
| `scroll` | `true` or `false` |
| `icon_scale` | whole number, 50 to 400 |

### Navigation

`type: navigation`

| Key | Value |
| --- | --- |
| `buttons` | list of objects |
| `buttons[].icon` | icon |
| `buttons[].name` | text or number |
| `buttons[].navigation_path` | view path, `#popup` or link |
| `buttons[].icon_color` | color |
| `buttons[].badge_entities` | text or list of texts |
| `show_name` | `true` or `false` |
| `icon_size` | number, 12 to 64 |

### Mini media player

`type: mini-media-player`

| Key | Value |
| --- | --- |
| `entity` | entity ID |
| `layout` | `cover`, `poster` |
| `artwork` | `cover` |
| `show_controls` | `true` or `false` |
| `show_volume` | `true` or `false` |
| `show_library` | `true` or `false` |
| `show_source` | `true` or `false` |
| `show_power` | `true` or `false` |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Timers

`type: timers`

| Key | Value |
| --- | --- |
| `title` | text or number |
| `style` | `bar`, `fill`, `ring`, `flip` |
| `layout` | `horizontal`, `vertical` |
| `timer_input` | `buttons`, `keypad` |
| `quick_timers` | list of numbers, 1 to 1439 or `true` or `false` |

### Time Alarm

`type: time-alarm`

| Key | Value |
| --- | --- |
| `title` | text or number |
| `layout` | `list`, `tiles`, `next`, `ring`, `flip`, `week`, `compact` |
| `alarms` | whole number, 1 to 12 |
| `show_off` | `true` or `false` |
| `alarm_input` | `wheel`, `keypad` |
| `show_skip` | `true` or `false` |

### Calendar

`type: calendar`

| Key | Value |
| --- | --- |
| `title` | text or number |
| `layout` | `agenda`, `up-next`, `week`, `compact` |
| `calendars` | list of texts |
| `days` | whole number, 1 to 7 |
| `events` | whole number, 1 to 12 |
| `show_location` | `true` or `false` |
| `calendar_view` | `day`, `week`, `month`, `schedule` |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### To-do

`type: todo`

| Key | Value |
| --- | --- |
| `title` | text or number |
| `layout` | `list`, `chips`, `today`, `lists`, `compact`, `count` |
| `entity` | entity ID |
| `lists` | list of texts |
| `more_lists` | list of texts |
| `items` | whole number, 1 to 30 |
| `show_completed` | `true` or `false` |
| `show_due` | `true` or `false` |
| `add_button` | `true` or `false` |
| `confirm` | `true` or `false` |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Profile switcher

`type: profile-switcher`

| Key | Value |
| --- | --- |
| `name` | text or number |
| `layout` | `compact`, `chips` |
| `show_role` | `true` or `false` |

### Energy flow

`type: energy-flow`

| Key | Value |
| --- | --- |
| `title` | text or number |
| `layout` | `flow`, `list`, `compact` |
| `period` | object |
| `period.calendar` | object. Needs `period`. |
| `period.calendar.period` | `hour`, `day`, `week`, `month`, `year` |
| `period.calendar.offset` | whole number |
| `period.fixed_period` | object |
| `period.fixed_period.start_time` | text |
| `period.fixed_period.end_time` | text |
| `period.rolling_window` | object |
| `source` | `card`, `energy` |
| `grid` | object |
| `grid.kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `grid.entity` | entity ID |
| `grid.return_entity` | entity ID |
| `grid.invert` | `true` or `false` |
| `grid.name` | text or number |
| `grid.icon` | icon |
| `grid.color` | color |
| `grid.return_color` | color |
| `grid.both_directions` | `true` or `false` |
| `grid.detail` | entity ID |
| `grid.outage_entity` | entity ID |
| `grid.outage_state` | text or number or `true` or `false` |
| `solar` | object |
| `solar.kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `solar.entity` | entity ID |
| `solar.name` | text or number |
| `solar.icon` | icon |
| `solar.color` | color |
| `solar.detail` | entity ID |
| `battery` | object |
| `battery.kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `battery.entity` | entity ID |
| `battery.charging_entity` | entity ID |
| `battery.level_entity` | entity ID |
| `battery.invert` | `true` or `false` |
| `battery.name` | text or number |
| `battery.icon` | icon |
| `battery.color` | color |
| `battery.charging_color` | color |
| `battery.detail` | entity ID |
| `home` | object |
| `home.kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `home.entity` | entity ID |
| `home.name` | text or number |
| `home.icon` | icon |
| `home.color` | color |
| `home.detail` | entity ID |
| `low_carbon` | object |
| `low_carbon.kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `low_carbon.entity` | entity ID |
| `low_carbon.invert` | `true` or `false` |
| `low_carbon.name` | text or number |
| `low_carbon.icon` | icon |
| `low_carbon.color` | color |
| `gas` | object |
| `gas.kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `gas.entity` | entity ID |
| `gas.name` | text or number |
| `gas.icon` | icon |
| `gas.color` | color |
| `gas.detail` | entity ID |
| `water` | object |
| `water.kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `water.entity` | entity ID |
| `water.name` | text or number |
| `water.icon` | icon |
| `water.color` | color |
| `water.detail` | entity ID |
| `devices` | list of objects. Needs `entity`. |
| `devices[].kiosk_entities` | [entities per kiosk](native-dashboards.md#per-kiosk-entities) |
| `devices[].entity` | entity ID |
| `devices[].name` | text or number |
| `devices[].icon` | icon |
| `devices[].color` | color |
| `devices[].hide_below` | number, 0 to 100000 |
| `devices[].hide_at_zero` | `true` or `false` |
| `devices[].detail` | entity ID |
| `dots` | `true` or `false` |
| `idle_lines` | `dim`, `show`, `hide` |
| `sort_devices` | `true` or `false` |
| `kilo_from` | number, 0 to 100000 |
| `kw_decimals` | whole number, 0 to 3 |
| `max_power` | number, 100 to 100000 |
| `line_width` | number, 1 to 8 |
| `circle_width` | number, 1 to 8 |
| `tap_action` | an [action](#actions) |
| `hold_action` | an [action](#actions) |

### Plugin cards

`type: plugin:<plugin>/<card>`. A plugin's card takes `entity`, `forecast_entity`, `tap_action`, `hold_action` and the keys of its own settings.

## Visibility conditions

An entry of a `visibility` list or of the `conditions` of a color rule. Each condition uses the keys of its kind.

| Key | Value |
| --- | --- |
| `condition` | `state`, `numeric_state`, `screen`, `time`, `person_at_kiosk`, `active_user`, `active_role`, `this_kiosk`, `kiosk_state`, `and`, `or` |
| `entity` | entity ID |
| `state` | text or number or `true` or `false` or list of values |
| `state_not` | text or number or `true` or `false` or list of values |
| `above` | text or number |
| `below` | text or number |
| `media_query` | text |
| `after` | time such as `08:30` |
| `before` | time such as `08:30` |
| `weekday` | `mon`, `tue`, `wed`, `thu`, `fri`, `sat`, `sun` or list of `mon`, `tue`, `wed`, `thu`, `fri`, `sat`, `sun` |
| `people` | text or list of texts |
| `users` | text or list of texts |
| `roles` | text or list of texts |
| `kiosks` | text or list of texts |
| `conditions` | list of [conditions](#visibility-conditions) |

## Actions

What `tap_action`, `hold_action` and `double_tap_action` hold. Each action uses the keys of its kind.

| Key | Value |
| --- | --- |
| `action` | `toggle`, `perform-action`, `call-service`, `kiosk-action`, `player`, `more-info`, `history`, `popup`, `navigate`, `fullscreen`, `none` |
| `confirmation` | `true` or `false` or object |
| `confirmation.text` | text or number |
| `perform_action` | action such as `light.turn_on` |
| `service` | action such as `light.turn_on` |
| `data` | object |
| `target` | object |
| `kiosk_action` | object. Needs `type`. |
| `command` | `play`, `pause`, `next`, `previous`, `play_pause`, `mute`, `volume`, `now_playing`, `play_item` |
| `volume` | text or number, 0 to 1 |
| `id` | text or number |
| `entity` | entity ID |
| `cover_opens` | `left`, `right`, `both`, `up`, `down` |
| `card` | object |
| `navigation_path` | view path, `#popup` or link |
