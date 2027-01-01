import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/locale_dates.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/calendar/calendar_model.dart';
import 'package:kiosk_satellite/managers/home_assistant/forecast.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_calendar.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_editing.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_media.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_fields.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/voice_timers/voice_timer_manager.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_timers.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_todo.dart';
import 'package:kiosk_satellite/managers/todo/todo_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/managers/native_dashboards/plugin_cards.dart';
import 'package:kiosk_satellite/ui/kit.dart' show KsDropdown;
import 'package:kiosk_satellite/ui/native_dashboard/timers_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/confirm_dialog.dart';
import 'package:kiosk_satellite/ui/native_dashboard/template_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/template_view.dart';
import 'package:kiosk_satellite/ui/native_dashboard/vector_view.dart';
import 'package:kiosk_satellite/ui/native_dashboard/camera_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/card_picture.dart';
import 'package:kiosk_satellite/ui/resized_image.dart';
import 'package:kiosk_satellite/ui/native_dashboard/clock_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_editor.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_skins.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/vacuum_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/glass_material.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dial_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/pill_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/popup_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/separator_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/gauge_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/map_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/holder_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/graph_cards.dart';
import 'package:kiosk_satellite/ui/mdi_icon.dart';
import 'package:kiosk_satellite/ui/native_dashboard/more_info.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/native_dashboard/extra_cards.dart';
import 'package:kiosk_satellite/ui/native_dashboard/light_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/media_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/navigation_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';
import 'package:kiosk_satellite/ui/native_dashboard/statistic_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/skins_worn.dart';
import 'package:kiosk_satellite/ui/native_dashboard/wood_material.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// The office panel of the Echo Show 5, as a native dashboard.
Map<String, Object?> officeDoc() => {
  'schema': 1,
  'id': 'office',
  'path': 'office',
  'title': 'Office',
  'views': [
    {
      'path': 'main',
      'title': 'Office',
      'max_columns': 2,
      'sections': [
        {
          'cards': [
            {'type': 'heading', 'heading': 'Lights'},
            {
              'type': 'button',
              'name': 'Bright',
              'icon': 'mdi:lightbulb-group',
              'tap_action': {
                'action': 'perform-action',
                'perform_action': 'script.scene_office_showcase',
              },
              'grid_options': {'columns': 4, 'rows': 2},
            },
            {
              'type': 'tile',
              'entity': 'light.office_cove_lights',
              'name': 'Cove',
              'features': [
                {'type': 'light-brightness'},
              ],
              'grid_options': {'columns': 12},
            },
          ],
        },
        {
          'cards': [
            {
              'type': 'heading',
              'heading': 'Covers',
              'heading_style': 'subtitle',
              'alignment': 'end',
            },
            {
              'type': 'tile',
              'entity': 'cover.office_curtains',
              'name': 'Curtains',
              'features': [
                {'type': 'cover-open-close'},
              ],
              'grid_options': {'columns': 12},
            },
          ],
        },
      ],
    },
  ],
};

/// A view with the two dial cards.
Map<String, Object?> dialsDoc() => {
  'schema': 1,
  'id': 'dials',
  'path': 'dials',
  'title': 'Dials',
  'views': [
    {
      'path': 'main',
      'title': 'Dials',
      'max_columns': 1,
      'sections': [
        {
          'cards': [
            {'type': 'light', 'entity': 'light.office_cove_lights'},
            {
              'type': 'thermostat',
              'entity': 'climate.office',
              'features': [
                {'type': 'climate-hvac-modes'},
              ],
            },
          ],
        },
      ],
    },
  ],
};

/// Map tiles a test lands or fails by hand, named `z/x/y`.
class _FakeTiles {
  /// Every tile asked for, in order.
  final asked = <String>[];
  final _loads = <String, _FakeTileLoad>{};

  ImageProvider? source(int z, int x, int y) => _FakeTile('$z/$x/$y', this);

  /// The tiles asked for that have not landed or failed.
  List<String> get waiting => [
    for (final e in _loads.entries)
      if (!e.value.over) e.key,
  ];

  void land(String name, ui.Image image) =>
      _loads[name]!.land(ImageInfo(image: image.clone()));

  /// Fails [name] and forgets it, as a network image does: with a network
  /// error, or with the server's 404 when it is [missing] there.
  void fail(String name, {bool missing = false}) {
    _loads[name]!.fail(
      missing
          ? NetworkImageLoadException(statusCode: 404, uri: Uri.parse(name))
          : 'no route',
    );
    PaintingBinding.instance.imageCache.evict(_FakeTile(name, this));
  }
}

class _FakeTile extends ImageProvider<_FakeTile> {
  const _FakeTile(this.name, this.tiles);

  final String name;
  final _FakeTiles tiles;

  @override
  Future<_FakeTile> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_FakeTile key, ImageDecoderCallback decode) {
    tiles.asked.add(name);
    return tiles._loads[name] = _FakeTileLoad();
  }

  @override
  bool operator ==(Object other) =>
      other is _FakeTile && other.name == name && other.tiles == tiles;

  @override
  int get hashCode => Object.hash(name, tiles);
}

class _FakeTileLoad extends ImageStreamCompleter {
  bool over = false;

  void land(ImageInfo info) {
    over = true;
    setImage(info);
  }

  void fail(Object error) {
    over = true;
    reportError(exception: error, silent: true);
  }
}

class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <String>[];
  Set<String> watched = const {};

  /// Whether calls reach Home Assistant.
  bool reachable = true;

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {
    watched = ids;
    keptOpen = keepOpen;
  }

  /// Whether the last watch kept the connection open with no entity.
  bool keptOpen = false;

  /// The options the entity registry holds for every entity, such as a
  /// lock's default code.
  Map<String, Object?>? registryOptions;

  /// The areas Home Assistant lists, in its order.
  List<Map<String, Object?>> areas = [
    {'area_id': 'office', 'name': 'Study'},
  ];

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => switch (message['type']) {
    'config/entity_registry/get' => {
      'success': true,
      'result': {
        'area_id': null,
        'device_id': 'desk',
        'options': ?registryOptions,
      },
    },
    'config/device_registry/list' => {
      'success': true,
      'result': [
        {'id': 'desk', 'area_id': 'office'},
      ],
    },
    'config/area_registry/list' => {'success': true, 'result': areas},
    // Two readings an hour apart for each entity asked about.
    'history/history_during_period' => {
      'success': true,
      'result': {
        for (final id in message['entity_ids'] as List)
          '$id': [
            {
              's': '20',
              'lu': DateTime.now().millisecondsSinceEpoch / 1000 - 3600,
            },
            {'s': '22', 'lu': DateTime.now().millisecondsSinceEpoch / 1000},
          ],
      },
    },
    'recorder/statistic_during_period' => _statistic(message),
    _ => null,
  };

  /// What Home Assistant's long term statistics answer with, whatever is
  /// asked, or null for no answer, and what was asked.
  Map<String, Object?>? statistics = const {};
  final statisticAsks = <Map<String, Object?>>[];

  Map? _statistic(Map<String, Object?> message) {
    statisticAsks.add(message);
    final answer = statistics;
    return answer == null ? null : {'success': true, 'result': answer};
  }

  /// The daily forecast subscription's events go here, and Home
  /// Assistant's refusal of it for an entity with no daily forecast.
  void Function(Map event)? forecastEvents;
  void Function(String error, [String? code])? forecastRefused;

  /// The twice daily forecast subscriptions opened, by handle.
  final halfDayEvents = <int, void Function(Map event)>{};

  /// The hourly forecast subscriptions opened, by handle, and Home
  /// Assistant's refusal of each twice daily or hourly one.
  final hourlyEvents = <int, void Function(Map event)>{};
  final foldedRefused =
      <int, void Function(String error, [String? code])?>{};

  /// The subscriptions asked for again after Home Assistant refused them
  /// for now, by handle, and the daily forecast's handle.
  final askedAgain = <int>[];
  int? forecastHandle;

  @override
  void askAgain(int handle) => askedAgain.add(handle);

  /// The templates cards subscribed to, by template, with where their
  /// results and errors go.
  final templates =
      <String, (void Function(Map) onEvent, void Function(String)? onError)>{};
  final unsubscribed = <int>[];
  int _handles = 1;
  final _templateOf = <int, String>{};

  @override
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error, [String? code])? onError,
  }) {
    final handle = ++_handles;
    if (message['type'] == 'weather/subscribe_forecast') {
      if (message['forecast_type'] == 'daily') {
        forecastEvents = onEvent;
        forecastRefused = onError;
        forecastHandle = handle;
      } else {
        (message['forecast_type'] == 'hourly'
                ? hourlyEvents
                : halfDayEvents)[handle] =
            onEvent;
        foldedRefused[handle] = onError;
      }
    }
    if (message['type'] == 'render_template') {
      final template = '${message['template']}';
      templates[template] = (onEvent, onError);
      _templateOf[handle] = template;
      templateAsks.add(template);
    }
    return handle;
  }

  /// Every template subscribed to, in order, one entry each time.
  final templateAsks = <String>[];

  @override
  void unsubscribe(int handle) {
    unsubscribed.add(handle);
    final template = _templateOf.remove(handle);
    // A template asked again is subscribed to anew before the
    // subscription it had closes.
    if (template != null && !_templateOf.containsValue(template)) {
      templates.remove(template);
    }
  }

  @override
  Future<bool> callService(
    String domain,
    String service, {
    Map<String, Object?> data = const {},
    Map<String, Object?>? target,
  }) async {
    calls.add(
      [
        '$domain.$service ${target?['entity_id'] ?? ''}'.trim(),
        if (data.isNotEmpty) '$data',
      ].join(' '),
    );
    return reachable;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the model', () {
    test('reads a dashboard and the sizes Home Assistant gives each card', () {
      final d = NativeDashboard.fromJson(officeDoc());
      expect(d.path, 'office');
      final view = d.view(null);
      expect(view.maxColumns, 2);
      final cards = view.sections.first.cards;
      expect(cards[0].grid, (columns: 12, rows: 1));
      expect(cards[1].grid, (columns: 4, rows: 2));
      // A tile with one feature row is two rows high.
      expect(cards[2].grid, (columns: 12, rows: 2));
      expect(view.entityIds, {
        'light.office_cove_lights',
        'cover.office_curtains',
      });
    });

    test('refuses what it cannot draw', () {
      expect(
        () => NativeDashboard.fromJson({...officeDoc(), 'schema': 99}),
        throwsFormatException,
      );
      expect(
        () => NativeDashboard.fromJson({...officeDoc(), 'path': 'Not ok'}),
        throwsFormatException,
      );
      expect(
        () => NativeDashboard.fromJson({...officeDoc(), 'views': []}),
        throwsFormatException,
      );
    });
  });

  group('the entity store', () {
    test('applies Home Assistant compressed state messages', () {
      final store = EntityStore();
      store.applyCompressed({
        'a': {
          'light.a': {
            's': 'on',
            'a': {'brightness': 128, 'friendly_name': 'A'},
            'lc': 1700000000.0,
          },
        },
      });
      expect(store['light.a']!.state, 'on');
      store.applyCompressed({
        'c': {
          'light.a': {
            '+': {
              's': 'off',
              'a': {'color_mode': 'brightness'},
            },
            '-': {
              'a': ['brightness'],
            },
          },
        },
      });
      final a = store['light.a']!;
      expect(a.state, 'off');
      expect(a.attributes.containsKey('brightness'), isFalse);
      expect(a.attributes['color_mode'], 'brightness');
      expect(a.friendlyName, 'A');
      store.applyCompressed({
        'r': ['light.a'],
      });
      expect(store['light.a'], isNull);
    });

    test('paints the cache only until Home Assistant confirms a state', () {
      final store = EntityStore()
        ..seed({
          'light.a': {'s': 'on', 'a': <String, Object?>{}},
        });
      expect(store['light.a']!.confirmed, isFalse);
      store.applyCompressed({
        'a': {
          'light.a': {'s': 'off', 'a': <String, Object?>{}},
        },
      });
      store.seed({
        'light.a': {'s': 'on', 'a': <String, Object?>{}},
      });
      expect(store['light.a']!.state, 'off');
      expect(store.snapshot(['light.a']).keys, ['light.a']);
    });
  });

  group('the layout', () {
    final view = NativeDashboard.fromJson(officeDoc()).view(null);

    test('fits two section columns on a tablet and one on a phone', () {
      final m = DashboardMetrics.of(ScreenClass.regular);
      expect(layoutView(view, 1280, m).columns, 2);
      expect(layoutView(view, 390, m).columns, 1);
    });

    test('equal widths and the same widths set by hand lay out alike', () {
      final m = DashboardMetrics.of(ScreenClass.regular);
      DashboardView two([Object? widths]) => DashboardView.fromJson({
        'path': 'w',
        'max_columns': 2,
        'column_widths': ?widths,
        'sections': [
          {'cards': <Object?>[]},
          {'cards': <Object?>[]},
        ],
      }, 0);
      // About what is left of a 788 wide screen beside a navigation rail:
      // two columns narrower than 300 each, wide enough for two asked for.
      expect(layoutView(two(), 640, m).columns, 2);
      expect(layoutView(two([50, 50]), 640, m).columns, 2);
      // A view left at Home Assistant's four keeps its fitting.
      final auto = DashboardView.fromJson({
        'path': 'a',
        'sections': [
          {'cards': <Object?>[]},
          {'cards': <Object?>[]},
        ],
      }, 0);
      expect(layoutView(auto, 640, m).columns, 1);
    });

    test('places cards inside their section without overlap', () {
      final layout = layoutView(
        view,
        1280,
        DashboardMetrics.of(ScreenClass.regular),
      );
      final rects = layout.cards.map((p) => p.rect).toList();
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          expect(
            rects[i].overlaps(rects[j]),
            isFalse,
            reason: '$i and $j overlap',
          );
        }
      }
      // The heading row is shorter than a card row.
      expect(rects[0].height, 40);
      expect(rects[1].height, 56 * 2 + 8);
    });
    test('keeps the view margins from the screen edges', () {
      final m = DashboardMetrics.of(ScreenClass.regular);
      final doc = officeDoc();
      final views = (doc['views'] as List).cast<Map<String, Object?>>();
      views.first['margins'] = {'left': 40, 'right': 0, 'bottom': 24};
      final own = NativeDashboard.fromJson(doc).view(null);
      final usual = layoutView(view, 1280, m);
      final layout = layoutView(own, 1280, m);
      final lefts = layout.cards.map((p) => p.rect.left);
      expect(lefts.reduce(math.min), 40);
      final rights = layout.cards.map((p) => p.rect.right);
      expect(rights.reduce(math.max), closeTo(1280, .01));
      final bottom = layout.cards.map((p) => p.rect.bottom).reduce(math.max);
      expect(layout.height, closeTo(bottom + 24, .01));
      // Left out, a side keeps the usual room, and edit mode keeps the
      // margin inside its spread.
      expect(own.margin('top'), isNull);
      expect(m.edge(own, 'top'), m.gap);
      expect(usual.cards.map((p) => p.rect.left).reduce(math.min), m.padding);
      expect(
        layoutView(
          own,
          1280,
          m.editing,
        ).cards.map((p) => p.rect.left).reduce(math.min),
        40 + m.editing.spread,
      );
    });

    test('flows each section to the top of the shortest column', () {
      final m = DashboardMetrics.of(ScreenClass.regular);
      Map<String, Object?> section(int rows, {int span = 1}) => {
        if (span > 1) 'column_span': span,
        'cards': [
          {
            'type': 'tile',
            'entity': 'light.a',
            'grid_options': {'columns': 12, 'rows': rows},
          },
        ],
      };
      ViewLayout lay(List<Map<String, Object?>> sections) => layoutView(
        NativeDashboard.fromJson({
          'schema': 1,
          'id': 'grid',
          'path': 'grid',
          'title': 'Grid',
          'views': [
            {'path': 'v', 'max_columns': 2, 'sections': sections},
          ],
        }).views.single,
        1280,
        m,
      );
      // A short section and a tall one side by side: the third flows right
      // under the short one, not under the tall one.
      final s = lay([section(1), section(4), section(1)]).sections;
      expect(s[2].left, s[0].left);
      expect(s[2].top, s[0].bottom + m.sectionGap);
      expect(s[2].top, lessThan(s[1].bottom));
      // A section across both columns starts under the taller of them.
      final w = lay([section(1), section(4), section(1, span: 2)]).sections;
      expect(w[2].top, w[1].bottom + m.sectionGap);
    });

    test('a header and a footer take the full width', () {
      final m = DashboardMetrics.of(ScreenClass.regular);
      Map<String, Object?> band(String type) => {
        'cards': [
          {'type': type, 'entity': 'light.a', 'heading': 'Home'},
        ],
      };
      final layout = layoutView(
        NativeDashboard.fromJson({
          'schema': 1,
          'id': 'grid',
          'path': 'grid',
          'title': 'Grid',
          'views': [
            {
              'path': 'v',
              'max_columns': 2,
              'header': band('heading'),
              'footer': band('tile'),
              'sections': [
                {
                  'cards': [
                    {'type': 'tile', 'entity': 'light.a'},
                  ],
                },
                {
                  'cards': [
                    {'type': 'tile', 'entity': 'light.a'},
                  ],
                },
              ],
            },
          ],
        }).views.single,
        1280,
        m,
      );
      final header = layout.header!, footer = layout.footer!;
      expect(header.width, 1280 - 2 * m.padding);
      expect(footer.width, header.width);
      expect(layout.sections.every((s) => s.top > header.bottom), isTrue);
      expect(layout.sections.every((s) => s.bottom < footer.top), isTrue);
    });

    test("keeps a section in its column, at the view's own widths", () {
      final m = DashboardMetrics.of(ScreenClass.regular);
      Map<String, Object?> section(int? column) => {
        'column': ?column,
        'cards': [
          {'type': 'tile', 'entity': 'light.a'},
        ],
      };
      final layout = layoutView(
        NativeDashboard.fromJson({
          'schema': 1,
          'id': 'grid',
          'path': 'grid',
          'title': 'Grid',
          'views': [
            {
              'path': 'v',
              'max_columns': 3,
              'column_widths': [28, 44, 28],
              'sections': [section(2), section(2), section(null)],
            },
          ],
        }).views.single,
        1280,
        m,
      );
      expect(layout.ownColumns, isTrue);
      final w = layout.columnWidths;
      expect(w[1] / w[0], closeTo(44 / 28, .01));
      // Both pinned sections stand in the last column, one under the
      // other, and the unpinned one flows to the shortest, the first.
      expect(layout.sectionColumns, [2, 2, 0]);
      expect(layout.sections[1].top, greaterThan(layout.sections[0].top));
      expect(layout.sections[2].left, layout.columnLefts[0]);
      // Too narrow for its widths, the view takes equal columns.
      final narrow = layoutView(
        NativeDashboard.fromJson({
          'schema': 1,
          'id': 'grid',
          'path': 'grid',
          'title': 'Grid',
          'views': [
            {
              'path': 'v',
              'max_columns': 3,
              'column_widths': [28, 44, 28],
              'sections': [section(2)],
            },
          ],
        }).views.single,
        700,
        m,
      );
      expect(narrow.ownColumns, isFalse);
      // The editor keeps them, narrower, so a panel beside it does not
      // shuffle the sections.
      final kept = layoutView(
        NativeDashboard.fromJson({
          'schema': 1,
          'id': 'grid',
          'path': 'grid',
          'title': 'Grid',
          'views': [
            {
              'path': 'v',
              'max_columns': 3,
              'column_widths': [28, 44, 28],
              'sections': [section(2)],
            },
          ],
        }).views.single,
        700,
        m,
        keepColumns: true,
      );
      expect(kept.ownColumns, isTrue);
      expect(kept.sectionColumns, [2]);
    });
  });

  test('card options size buttons, tiles and pictures', () {
    final m = DashboardMetrics.of(ScreenClass.regular);
    DashboardCard card(Map<String, Object?> c) =>
        DashboardCard.fromJson(c, 'c');
    expect(buttonHeight(card({'type': 'button'}), m), 84);
    expect(
      buttonHeight(card({'type': 'button', 'layout': 'horizontal'}), m),
      m.rowHeight,
    );
    expect(
      buttonHeight(card({'type': 'button', 'show_state': true}), m),
      greaterThan(84),
    );
    expect(card({'type': 'tile', 'vertical': true}).grid.rows, 2);
    expect(card({'type': 'picture-entity'}).autoHeight, isTrue);
    expect(pictureAspectRatio(card({'type': 'picture-entity'})), 16 / 9);
    expect(
      pictureAspectRatio(
        card({'type': 'picture-entity', 'aspect_ratio': '4:3'}),
      ),
      4 / 3,
    );
    expect(
      pictureAspectRatio(
        card({'type': 'picture-entity', 'aspect_ratio': '50%'}),
      ),
      2,
    );
  });

  test('a dial reads a touch along its 270 degree ring', () {
    const size = Size(200, 200);
    // Bottom left starts the ring, the top is halfway and bottom right ends
    // it. The open gap at the bottom picks the nearer end.
    expect(dialFraction(const Offset(29, 171), size), closeTo(0, .01));
    expect(dialFraction(const Offset(100, 0), size), closeTo(.5, .01));
    expect(dialFraction(const Offset(171, 171), size), closeTo(1, .01));
    expect(dialFraction(const Offset(90, 200), size), 0);
    expect(dialFraction(const Offset(110, 200), size), 1);
    // Only the ring band takes a drag: the middle is for taps.
    expect(dialTouchOnRing(const Offset(100, 10), 200, 14), isTrue);
    expect(dialTouchOnRing(const Offset(100, 100), 200, 14), isFalse);
  });

  test('the light and thermostat cards take their sizes', () {
    final cards = NativeDashboard.fromJson(
      dialsDoc(),
    ).view(null).sections.first.cards;
    // The Light card spans the section and sizes itself to its rows.
    expect(cards[0].grid.columns, 12);
    expect(cards[0].autoHeight, isTrue);
    expect(cards[1].grid, (columns: 12, rows: 5));
  });

  testWidgets('cards name their colors as Home Assistant tiles do', (
    tester,
  ) async {
    late DashboardTheme t;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            t = DashboardTheme.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(t.namedColor('red'), isNotNull);
    expect(t.namedColor('#112233'), const Color(0xFF112233));
    expect(t.namedColor('state'), isNull);
    expect(t.namedColor(null), isNull);
    expect(t.namedColor('primary'), t.primary);
  });

  test('a map places, fits and names its tiles as web maps do', () {
    // The world's middle and corners.
    expect(mapWorld(0, 0).dx, closeTo(.5, 1e-9));
    expect(mapWorld(0, 0).dy, closeTo(.5, 1e-9));
    expect(mapWorld(85.0511, -180).dx, closeTo(0, 1e-9));
    expect(mapWorld(85.0511, -180).dy, closeTo(0, 1e-4));
    // A kilometer at the equator is 1/40075 of the world.
    expect(mapMetersToWorld(1000, 0), closeTo(1 / 40075.016686, 1e-9));
    expect(mapMetersToWorld(1000, 60), closeTo(2 / 40075.016686, 1e-6));

    // One place shows at the default zoom, never closer.
    final one = mapFit([Rect.fromLTWH(.3, .4, 0, 0)], const Size(400, 300));
    expect(one.zoom, mapDefaultZoom);
    expect(one.center, const Offset(.3, .4));
    // Two places far apart: a zoom that holds both inside the padding.
    final a = mapWorld(-0.18, -78.47), b = mapWorld(-2.17, -79.92);
    final two = mapFit([
      Rect.fromLTWH(a.dx, a.dy, 0, 0),
      Rect.fromLTWH(b.dx, b.dy, 0, 0),
    ], const Size(400, 300));
    final scale = mapTileSize * math.pow(2, two.zoom);
    expect((a.dx - b.dx).abs() * scale, lessThanOrEqualTo(400 - 112 + .01));
    expect((a.dy - b.dy).abs() * scale, lessThanOrEqualTo(300 - 112 + .01));
    expect(two.zoom, lessThan(mapDefaultZoom));

    String url(Map<String, Object?> c, {bool dark = false}) =>
        mapTileUrl(c, dark: dark, retina: false, z: 3, x: 4, y: 2);
    // Home Assistant's own OpenStreetMap tiles, whatever the style.
    expect(url({}), '/api/map_tiles/raster/3/4/2.png');
    expect(url({'theme_mode': 'dark'}), '/api/map_tiles/raster/3/4/2.png');
    // Light and dark as the skin, or as set. Gray and muted recolor them.
    expect(mapStyle(const {}, dark: true), 'dark');
    expect(mapStyle(const {'theme_mode': 'light'}, dark: true), 'light');
    expect(mapStyle(const {'dark_mode': true}, dark: false), 'dark');
    expect(mapStyleMatrix('light'), isNull);
    for (final style in ['dark', 'gray', 'muted']) {
      expect(mapStyleMatrix(style), hasLength(20), reason: style);
    }
    // Dark turns white paper near black and keeps it gray.
    final dark = mapStyleMatrix('dark')!;
    double channel(int row) =>
        dark[row * 5] * 255 +
        dark[row * 5 + 1] * 255 +
        dark[row * 5 + 2] * 255 +
        dark[row * 5 + 4];
    for (final row in [0, 1, 2]) {
      expect(channel(row), closeTo(0, 1));
    }
    // Gray leaves no color.
    final gray = mapStyleMatrix('gray')!;
    expect(gray[0], closeTo(gray[5], 1e-9));
    expect(gray[1], closeTo(gray[11], 1e-9));
    expect(
      url({
        'theme_mode': 'custom',
        'tile_url': 'https://{s}.tiles.local/{z}/{x}/{y}{r}.png',
      }),
      'https://a.tiles.local/3/4/2.png',
    );
    // A custom style without an address keeps Home Assistant's map.
    expect(url({'theme_mode': 'custom'}), '/api/map_tiles/raster/3/4/2.png');

    expect(mapInitials('Xavier Larrea'), 'XL');
    expect(mapInitials('  car  '), 'C');
    expect(mapInitials('one two three four'), 'OTT');
  });

  test('a map places its entities, zones with their circles', () {
    final states = {
      'person.ana': const EntityState(
        entityId: 'person.ana',
        state: 'home',
        attributes: {
          'friendly_name': 'Ana Ruiz',
          'latitude': -0.18,
          'longitude': -78.47,
          'gps_accuracy': 20,
        },
      ),
      'device_tracker.car': const EntityState(
        entityId: 'device_tracker.car',
        state: 'not_home',
        attributes: {'latitude': '-0.2', 'longitude': '-78.5'},
      ),
      'zone.home': const EntityState(
        entityId: 'zone.home',
        state: '1',
        attributes: {
          'friendly_name': 'Home',
          'latitude': -0.18,
          'longitude': -78.47,
          'radius': 100,
          'icon': 'mdi:home',
        },
      ),
      // No position: left off the map.
      'person.leo': const EntityState(entityId: 'person.leo', state: 'away'),
    };
    final places = mapPlaces([
      {'entity': 'person.ana'},
      {
        'entity': 'device_tracker.car',
        'name': 'Car',
        'icon': 'mdi:car',
        'color': '#ff0000',
        'focus': false,
      },
      {'entity': 'zone.home'},
      {'entity': 'person.leo'},
      {'entity': 'person.nobody'},
    ], (id) => states[id]);
    expect(places.map((p) => p.id), [
      'person.ana',
      'device_tracker.car',
      'zone.home',
    ]);
    final ana = places[0], car = places[1], home = places[2];
    expect(ana.label, 'AR');
    expect(ana.color, mapMarkerColor);
    expect(ana.accuracy, 20);
    expect(ana.box.isEmpty, isTrue);
    expect(car.name, 'Car');
    expect(car.icon, 'mdi:car');
    expect(car.color, const Color(0xFFFF0000));
    expect(car.focus, isFalse);
    expect(home.zone, isTrue);
    expect(home.color, mapZoneColor);
    expect(home.icon, 'mdi:home');
    expect(home.box.width, closeTo(2 * mapMetersToWorld(100, -0.18), 1e-12));
  });

  test('a map takes the tiles of the level nearest its zoom', () {
    expect(mapTileLevel(14.4), 14);
    expect(mapTileLevel(14.5), 15);
    expect(mapTileLevel(0), 1);
    expect(mapTileLevel(25), 19);
    // The middle of the world at zoom 3, on a screen four tiles wide and
    // three tall: five columns and four rows around it.
    const size = Size(1024, 768);
    final own = mapTileRange(const Offset(.5, .5), 3, size, 3);
    expect((own.x0, own.x1, own.y0, own.y1), (2, 6, 2, 5));
    // The level above covers it with three columns and two rows.
    final above = mapTileRange(const Offset(.5, .5), 3, size, 2);
    expect((above.x0, above.x1, above.y0, above.y1), (1, 3, 1, 2));
    // Columns run past the edge of the world. Rows stop at it.
    final edge = mapTileRange(const Offset(0, 0), 3, size, 3);
    expect((edge.x0, edge.x1, edge.y0, edge.y1), (-2, 2, 0, 1));
  });

  testWidgets('a map loads a few tiles at a time, the nearest first', (
    tester,
  ) async {
    final image = (await tester.runAsync(
      () => createTestImage(width: 1, height: 1),
    ))!;
    addTearDown(image.dispose);
    final fake = _FakeTiles();
    final tiles = MapTiles(source: fake.source, parallel: 4);
    addTearDown(tiles.dispose);
    var told = 0;
    tiles.addListener(() => told++);
    const size = Size(1024, 768);
    tiles.show(const Offset(.5, .5), 3, size);
    // 20 tiles of its level and 6 of the level above are in view. Four
    // are asked for, of the level above, which covers the map soonest.
    expect(tiles.held, 26);
    expect(tiles.loading, 4);
    expect(fake.asked, hasLength(4));
    expect(fake.asked.every((t) => t.startsWith('2/')), isTrue);
    // Each one that lands lets the next go, and tells the map to draw.
    final first = fake.asked.first.split('/').map(int.parse).toList();
    expect(tiles.image(first[0], first[1], first[2]), isNull);
    fake.land(fake.asked.first, image);
    expect(told, 1);
    expect(tiles.loading, 4);
    expect(fake.asked, hasLength(5));
    expect(tiles.image(first[0], first[1], first[2]), isNotNull);
    while (fake.waiting.any((t) => t.startsWith('2/'))) {
      fake.land(fake.waiting.firstWhere((t) => t.startsWith('2/')), image);
    }
    // Then its own level, from the middle out.
    final own = fake.asked.where((t) => t.startsWith('3/')).toList();
    expect(own, hasLength(4));
    expect(own.toSet(), {'3/3/3', '3/4/3', '3/3/4', '3/4/4'});

    // The map moves two tiles east before the rest load. The column that
    // left the view is never asked for.
    tiles.show(const Offset(.75, .5), 3, size);
    while (fake.waiting.isNotEmpty) {
      fake.land(fake.waiting.first, image);
    }
    expect(tiles.loading, 0);
    expect(fake.asked.where((t) => t.startsWith('3/2/')), isEmpty);
    expect(fake.asked.toSet(), hasLength(fake.asked.length));
    // What landed after it left is let go: the map holds its view alone.
    expect(tiles.image(3, 3, 3), isNull);
    expect(tiles.image(3, 6, 3), isNotNull);
    expect(tiles.held, 26);

    // Another map of the same place takes them from the image cache at
    // once, with nothing asked for again.
    final again = MapTiles(source: fake.source, parallel: 4);
    addTearDown(again.dispose);
    final before = fake.asked.length;
    again.show(const Offset(.75, .5), 3, size);
    expect(again.loading, 0);
    expect(again.image(3, 6, 3), isNotNull);
    expect(fake.asked, hasLength(before));
  });

  testWidgets('a map asks again for a tile that failed', (tester) async {
    final image = (await tester.runAsync(
      () => createTestImage(width: 1, height: 1),
    ))!;
    addTearDown(image.dispose);
    final fake = _FakeTiles();
    final tiles = MapTiles(source: fake.source, parallel: 2);
    var told = 0;
    tiles.addListener(() => told++);
    // One tile of level 1 covers a small map of the far north west.
    const size = Size(64, 64);
    tiles.show(const Offset(.1, .1), 1, size);
    expect(fake.asked, ['1/0/0']);
    fake.fail('1/0/0');
    expect(tiles.loading, 0);
    expect(tiles.image(1, 0, 0), isNull);
    await tester.pump(const Duration(seconds: 4));
    expect(fake.asked, ['1/0/0', '1/0/0']);
    fake.land('1/0/0', image);
    expect(tiles.image(1, 0, 0), isNotNull);
    expect(told, greaterThan(0));
    // Three failures in a row and it is left out while it stays in view.
    tiles.show(const Offset(.9, .9), 1, size);
    for (var i = 0; i < 3; i++) {
      expect(fake.asked.where((t) => t == '1/1/1'), hasLength(i + 1));
      fake.fail('1/1/1');
      await tester.pump(const Duration(seconds: 4));
    }
    expect(fake.asked.where((t) => t == '1/1/1'), hasLength(3));
    // A tile the server does not have is not asked for again.
    tiles.show(const Offset(.1, .9), 1, size);
    fake.fail('1/0/1', missing: true);
    await tester.pump(const Duration(seconds: 4));
    expect(fake.asked.where((t) => t == '1/0/1'), hasLength(1));
    tiles.dispose();
  });

  test('a card color can carry its opacity', () {
    final half = hexCardColor('#1e88e580')!;
    expect(half.r * 255, closeTo(0x1e, .5));
    expect(half.b * 255, closeTo(0xe5, .5));
    expect(half.a * 255, closeTo(0x80, .5));
    expect(hexCardColor('#1e88e5'), const Color(0xFF1E88E5));
    expect(hexCardColor('#1e88e'), isNull);
    expect(hexCardColor('red'), isNull);
    // Written back as it was read, solid colors without their alpha.
    expect(hexOfCardColor(half), '#1e88e580');
    expect(hexOfCardColor(const Color(0xFF1E88E5)), '#1e88e5');
    expect(settingColor('#1e88e580'), half);
  });

  testWidgets('a see-through card color keeps the card readable', (
    tester,
  ) async {
    late DashboardTheme light;
    late DashboardTheme glass;
    late DashboardTheme notebook;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (context) {
            light = DashboardTheme.of(context);
            glass = DashboardTheme.of(context, id: 'glass');
            notebook = DashboardTheme.of(context, id: 'notebook');
            return const SizedBox();
          },
        ),
      ),
    );
    expect(light.namedColor('#00000040')!.a, closeTo(.25, .01));
    expect(cardColor(light, 'rgba(0, 0, 0, 0.5)')!.a, closeTo(.5, .01));
    expect(cardColor(light, '10,20,30,0.25')!.a, closeTo(.25, .01));
    expect(cardColor(light, 'rgb(10, 20, 30)')!.a, 1);
    // Black at 10% over the light page still reads as light: dark text.
    final faint = light.onCard(const Color(0x1A000000));
    expect(faint.card.a, closeTo(.1, .01));
    expect(faint.dark, isFalse);
    // Solid black takes light text.
    expect(light.onCard(const Color(0xFF000000)).dark, isTrue);
    // On Glass the opacity scales the tint a color has always had.
    final solid = glass.onCard(const Color(0xFF1E88E5)).card.a;
    expect(solid, closeTo(.55, .01));
    expect(
      glass.onCard(const Color(0x801E88E5)).card.a,
      closeTo(solid * .5, .01),
    );
    expect(glass.onCard(const Color(0x801E88E5)).text, glass.text);
    // On Notebook it is how strongly the marker covers the paper.
    expect(notebook.onCard(const Color(0x801E88E5)).card.a, closeTo(.5, .01));
  });

  test('a wood card keeps its place on the sheet', () {
    // The same seed for a card each time the app runs.
    expect(
      WoodGrain.of('card-1', child: const SizedBox()).seed,
      WoodGrain.of('card-1', child: const SizedBox()).seed,
    );
    expect(
      WoodGrain.of('card-1', child: const SizedBox()).seed,
      isNot(WoodGrain.of('card-2', child: const SizedBox()).seed),
    );
    // One sheet for both rotations of a screen, as wide as its long side.
    expect(
      WoodBoards.sheetFor(const Size(1280, 800)),
      WoodBoards.sheetFor(const Size(800, 1280)),
    );
    expect(WoodBoards.sheetFor(const Size(1280, 800)).width, 1280);
    expect(WoodBoards.sheetFor(const Size(787, 393)).width, 832);
    // Without its shader a board is not drawn, and the wood is its tone.
    expect(
      WoodBoards().board(Woods.card(dark: true), const Size(64, 64), 1),
      isNull,
    );
    // The cards are of a lighter wood than the page.
    for (final dark in [true, false]) {
      expect(
        Woods.card(dark: dark).tone.computeLuminance(),
        greaterThan(Woods.page(dark: dark).tone.computeLuminance()),
      );
    }
  });

  testWidgets('a row icon color can stay while its entity is off', (
    tester,
  ) async {
    late DashboardTheme t;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            t = DashboardTheme.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    const on = EntityState(entityId: 'light.desk', state: 'on');
    const off = EntityState(entityId: 'light.desk', state: 'off');
    const row = {'entity': 'light.desk', 'color': '#ff0000'};
    const red = Color(0xFFFF0000);
    expect(rowIconColor(t, const {}, row, on), red);
    expect(rowIconColor(t, const {}, row, off), t.muted);
    expect(rowIconColor(t, const {'color_when_off': true}, row, off), red);
    // A row without a color of its own: the state's.
    expect(
      rowIconColor(t, const {'color_when_off': true}, const {}, off),
      t.muted,
    );
    // A color of the skin, which a rule holds whatever the state. For a
    // row `disabled` is the muted color an off row has.
    expect(rowIconColor(t, const {}, const {}, on, ruled: 'disabled'), t.muted);
    expect(rowIconColor(t, const {}, const {}, off, ruled: 'text'), t.text);
    expect(rowIconColor(t, const {}, const {}, on, ruled: 'accent'), t.primary);
    expect(rowIconColor(t, const {}, const {'color': 'text'}, on), t.text);
    expect(t.namedColor('text'), t.text);
    expect(t.namedColor('disabled'), t.inactive ?? t.muted);
    expect(t.skinColor('black'), isNull);
    expect(isCardColor('text'), isTrue);
    expect(rowIconColor(t, const {}, const {}, on), t.domainColor(on));
  });

  testWidgets('the Default controls keep their corners', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final c = DashboardTheme.of(context).controls;
    // A feature row, a mode button on a short panel, a dialog button and a
    // tall slider.
    expect(c.corners(const Size.square(40)).topLeft.x, closeTo(12.8, .01));
    expect(c.corners(const Size.square(34)).topLeft.x, closeTo(10.9, .1));
    expect(c.corners(const Size.square(56)).topLeft.x, closeTo(17.9, .1));
    expect(c.corners(const Size(120, 320)).topLeft.x, 32);
    expect(c.rim, isNull);
  });

  test('keeps only the service names the more info dialog shows', () {
    bool keep(String k) => DashboardHaSocket.keepServiceWord(k);
    expect(keep('component.light.services.turn_on.name'), isTrue);
    expect(
      keep('component.light.services.turn_on.fields.color_temp_kelvin.name'),
      isTrue,
    );
    expect(keep('component.light.services.turn_on.description'), isFalse);
    expect(keep('component.zwave_js.services.ping.name'), isFalse);
    expect(
      keep('component.light.services.turn_on.sections.advanced.name'),
      isFalse,
    );
  });

  test('stops drawing under a screensaver that covers it', () {
    expect(screensaverHidesDashboard(null), isFalse);
    expect(screensaverHidesDashboard('dim'), isFalse);
    expect(screensaverHidesDashboard('dashboard'), isFalse);
    for (final view in [
      'clock',
      'black',
      'blank',
      'media',
      'website',
      'weather_mood',
    ]) {
      expect(screensaverHidesDashboard(view), isTrue, reason: view);
    }
  });

  test('a narrow Glance card takes more lines, not narrower entities', () {
    final m = DashboardMetrics.of(ScreenClass.regular);
    final card = DashboardCard.fromJson({
      'type': 'glance',
      'columns': 5,
      'entities': ['a.1', 'a.2', 'a.3', 'a.4', 'a.5', 'a.6'],
    }, 'g/0');
    expect(glanceColumns(card, 1000, m), 5);
    final narrow = glanceColumns(card, 300, m);
    expect(narrow, lessThan(5));
    expect(
      glanceHeight(card, 300, m),
      greaterThan(glanceHeight(card, 1000, m)),
    );
  });

  test('an Entities card is as tall as its lines unless it sets rows', () {
    final m = DashboardMetrics.of(ScreenClass.regular);
    final card = DashboardCard.fromJson({
      'type': 'entities',
      'entities': ['light.a', 'lock.b', 'sensor.c'],
    }, 'e/0');
    expect(card.autoHeight, isTrue);
    expect(
      cardAutoHeight(card, 400, m),
      2 * entitiesEdge(m) + 3 * entityLineHeight(m),
    );
    final fixed = DashboardCard.fromJson({
      'type': 'entities',
      'entities': ['light.a'],
      'grid_options': {'rows': 4},
    }, 'e/1');
    expect(fixed.autoHeight, isFalse);
  });

  testWidgets('a dock tap that slides past Android\'s slop still counts', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            gestureSettings: DeviceGestureSettings(touchSlop: 8),
          ),
          child: Builder(
            builder: (context) => withTapSlop(
              context,
              24,
              Center(
                child: SizedBox.square(
                  dimension: 100,
                  child: Material(child: InkWell(onTap: () => taps++)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final at = tester.getCenter(find.byType(InkWell));
    final gesture = await tester.startGesture(at);
    await gesture.moveBy(const Offset(14, 6));
    await gesture.up();
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('a clock shows both digits of its seconds (#1797)', (
    tester,
  ) async {
    // A real font, whose digits are not all one width.
    await tester.runAsync(() async {
      final font = FontLoader('Rubik')
        ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
      await font.load();
    });
    for (final amPm in [null, 'AM']) {
      for (final seconds in ['10', '20', '11', '50']) {
        await tester.pumpWidget(
          MaterialApp(
            // A font of its own, as a dashboard skin's can be.
            theme: ThemeData(fontFamily: 'Rubik'),
            home: Center(
              child: ClockTime(
                time: '8:22',
                seconds: seconds,
                amPm: amPm,
                size: 60,
                color: const Color(0xFFFFFFFF),
              ),
            ),
          ),
        );
        final text = tester.renderObject<RenderParagraph>(find.text(seconds));
        expect(text.didExceedMaxLines, isFalse, reason: '$seconds $amPm');
        expect(
          text.size.width,
          greaterThanOrEqualTo(text.getMaxIntrinsicWidth(double.infinity) - .5),
          reason: '$seconds $amPm',
        );
      }
    }
  });

  test('a Markdown card leaves out blank lines around its text '
      '(issue #1782)', () {
    expect(markdownText('Hello\n'), 'Hello');
    expect(markdownText('Hello\n\n  '), 'Hello');
    expect(markdownText('\n\nHello\nWorld'), 'Hello\nWorld');
    // Spaces that open a code block stay.
    expect(markdownText('\n    code'), '    code');
    final m = DashboardMetrics.of(ScreenClass.regular);
    DashboardCard md(String content) =>
        DashboardCard.fromJson({'type': 'markdown', 'content': content}, 'md');
    expect(
      markdownCardHeight(md('One line\n'), 300, m),
      markdownCardHeight(md('One line'), 300, m),
    );
  });

  test('a Mini graph labels its values and times (issue #1776)', () {
    // Round steps for the values, three or so up the graph.
    expect(GraphPainter.niceStep(4.2 / 3), 1);
    expect(GraphPainter.niceStep(0.7 / 3), 0.2);
    expect(GraphPainter.niceStep(130 / 3), 50);
    // Whole hours or days for the times, four or so across.
    expect(
      GraphPainter.timeStep(const Duration(hours: 24)),
      const Duration(hours: 6),
    );
    expect(
      GraphPainter.timeStep(const Duration(hours: 6)),
      const Duration(hours: 2),
    );
    expect(
      GraphPainter.timeStep(const Duration(days: 7)),
      const Duration(days: 2),
    );
    final ticks = GraphPainter.timeTicks(
      DateTime(2026, 12, 8, 9, 30),
      DateTime(2026, 12, 9, 9, 30),
      const Duration(hours: 6),
    );
    expect(ticks.map((t) => '${t.day} ${t.hour}'), [
      '8 12',
      '8 18',
      '9 0',
      '9 6',
    ]);
    // The time labels take a row of their own under the lines.
    final m = DashboardMetrics.of(ScreenClass.regular);
    DashboardCard graph(Map<String, Object?> show) => DashboardCard.fromJson({
      'type': 'mini-graph',
      'entities': ['sensor.t'],
      'show': show,
    }, 'card');
    final plain = miniGraphHeight(graph({}), 400, m);
    // The value labels take room above and below the lines, which keep
    // their height.
    expect(
      miniGraphHeight(graph({'labels': true}), 400, m),
      closeTo(
        plain + MiniGraphSizes(graph({'labels': true}), m).valueRow * 2,
        1e-9,
      ),
    );
    expect(
      miniGraphHeight(graph({'time_labels': true}), 400, m),
      closeTo(
        plain + MiniGraphSizes(graph({'time_labels': true}), m).timeRow,
        1e-9,
      ),
    );
    // Both drawn over a day of readings.
    final now = DateTime(2026, 12, 9, 9, 30);
    final points = [
      for (var h = 0; h <= 24; h += 2)
        (
          at: now.subtract(Duration(hours: 24 - h)),
          value: 20 + math.sin(h / 4) * 3,
        ),
    ];
    final labels = <String>[];
    final painter = GraphPainter(
      lines: [
        (
          color: const Color(0xFF03A9F4),
          points: points,
          thresholds: const [],
          dashed: false,
        ),
      ],
      width: 5,
      smooth: true,
      fill: true,
      valueLabel: (v, step) {
        labels.add(v.toStringAsFixed(0));
        return v.toStringAsFixed(0);
      },
      unit: '°C',
      timeLabel: (at, step) {
        labels.add('${at.hour}h');
        return '${at.hour}h';
      },
      timeRow: 20,
    );
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), const Size(400, 160));
    recorder.endRecording().dispose();
    // Readings from about 17 to 23 keep their scale, labeled at the
    // steps of 2 inside it, and the day's whole six hours.
    expect(labels, ['18', '20', '22', '12h', '18h', '0h', '6h']);
    // A short graph with no room for the steps labels the highest and
    // lowest readings, as mini-graph-card does.
    labels.clear();
    final short = ui.PictureRecorder();
    GraphPainter(
      lines: [
        (
          color: const Color(0xFF03A9F4),
          points: points,
          thresholds: const [],
          dashed: false,
        ),
      ],
      width: 5,
      smooth: true,
      fill: true,
      valueLabel: (v, step) {
        labels.add(v.toStringAsFixed(0));
        return v.toStringAsFixed(0);
      },
    ).paint(Canvas(short), const Size(400, 48));
    short.endRecording().dispose();
    expect(labels, ['17', '23']);
    // Threshold fills paint without error and skip repaints for equal inputs.
    final thresholdPainterA = GraphPainter(
      lines: [
        (
          color: const Color(0xFF03A9F4),
          points: points,
          thresholds: const [
            (18.0, Color(0xFF4CAF50)),
            (22.0, Color(0xFFE74C3C)),
          ],
          dashed: false,
        ),
      ],
      width: 5,
      smooth: true,
      fill: true,
    );
    final thresholdPainterB = GraphPainter(
      lines: [
        (
          color: const Color(0xFF03A9F4),
          points: points,
          thresholds: const [
            (18.0, Color(0xFF4CAF50)),
            (22.0, Color(0xFFE74C3C)),
          ],
          dashed: false,
        ),
      ],
      width: 5,
      smooth: true,
      fill: true,
    );
    final rec = ui.PictureRecorder();
    thresholdPainterA.paint(Canvas(rec), const Size(400, 120));
    rec.endRecording().dispose();
    expect(thresholdPainterB.shouldRepaint(thresholdPainterA), isFalse);
  });

  test(
    'EntityStore skips notifications when compressed deltas change nothing',
    () {
      final store = EntityStore();
      var notifications = 0;
      store.watch('sensor.grid').addListener(() => notifications++);
      final updated = store.watchUpdated('sensor.grid');
      store.applyCompressed({
        'a': {
          'sensor.grid': {
            's': '3200',
            'a': {'unit_of_measurement': 'W'},
            'lc': 1700000000,
          },
        },
      });
      expect(notifications, 1);
      final attrsBefore = store['sensor.grid']!.attributes;
      // A timestamp-only lu update or unchanged attribute delta notifies nobody.
      store.applyCompressed({
        'c': {
          'sensor.grid': {
            '+': {
              'lu': 1700000005,
              'a': {'unit_of_measurement': 'W'},
            },
          },
        },
      });
      expect(notifications, 1);
      // What shows the time of the last update still learns of it (#2199).
      expect(
        updated.value,
        DateTime.fromMillisecondsSinceEpoch(1700000005 * 1000),
      );
      // A state-only update reuses the immutable attributes map without copying.
      store.applyCompressed({
        'c': {
          'sensor.grid': {
            '+': {'s': '3215'},
          },
        },
      });
      expect(notifications, 2);
      expect(identical(store['sensor.grid']!.attributes, attrsBefore), isTrue);
    },
  );

  group('the screen', () {
    late Directory dir;
    late NativeDashboardManager manager;
    late _FakeSocket socket;
    late CommandRegistry commands;

    setUpAll(() async {
      final font = FontLoader('Rubik')
        ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
      await font.load();
    });

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('native-dashboards');
      final log = Logger();
      socket = _FakeSocket(log);
      commands = CommandRegistry(log);
      manager = NativeDashboardManager(
        EventBus(),
        commands,
        log,
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
        socket: socket,
      );
      await manager.init();
      await manager.put(officeDoc());
    });

    tearDown(() async {
      await dir.delete(recursive: true);
    });

    testWidgets('draws the cards with their live states and runs taps', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      expect(manager.open('office'), isTrue);
      expect(socket.watched, {
        'light.office_cove_lights',
        'cover.office_curtains',
      });
      manager.entities.applyCompressed({
        'a': {
          'light.office_cove_lights': {
            's': 'on',
            'a': {'brightness': 204},
          },
          'cover.office_curtains': {'s': 'closed', 'a': <String, Object?>{}},
        },
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Stack(
            children: [
              NativeDashboardScreen(
                manager: manager,
                dashboard: manager.current.value!,
                viewPath: manager.viewPath,
                onClose: manager.close,
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      // The dashboard's top is its own: no title bar, only a close button.
      expect(find.text('Office'), findsNothing);
      expect(find.text('Cove'), findsOneWidget);
      expect(find.text('80%'), findsOneWidget);
      expect(find.text('Closed'), findsOneWidget);
      // A subtitle heading is smaller and in the secondary text color.
      final title = tester.widget<Text>(find.text('Lights')).style!;
      final subtitle = tester.widget<Text>(find.text('Covers')).style!;
      expect(subtitle.fontSize, lessThan(title.fontSize!));
      expect(subtitle.color, isNot(title.color));
      // An end aligned heading sits at the right of its section.
      final covers = tester.getRect(find.text('Covers'));
      final cards = tester.getRect(find.text('Closed'));
      expect(covers.right, greaterThan(cards.right));
      await tester.tapAt(tester.getCenter(find.text('Cove')));
      await tester.tap(find.text('Bright'));
      await tester.tap(find.bySemanticsLabel('Close').first);
      expect(socket.calls, [
        'light.toggle light.office_cove_lights {transition: 2}',
        'script.scene_office_showcase',
        'cover.close_cover cover.office_curtains',
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a card with no name of its own shows Home Assistant\'s '
        "full name, and its entity's own name on a dashboard with Short "
        'entity names on (#1875)', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const rgb = 'light.woonkamer_vitrines_rgbw_ledcontroller_rgb';
      const main = 'light.woonkamer_vitrines_rgbw_ledcontroller';
      const device = 'Woonkamer Vitrines RGBW Ledcontroller';
      Map<String, Object?> doc({required bool short}) => {
        'schema': 1,
        'id': 'names',
        'path': 'names',
        'title': 'Names',
        'short_names': ?(short ? true : null),
        'views': [
          {
            'path': 'main',
            'title': 'Names',
            'sections': [
              {
                'cards': [
                  {'type': 'tile', 'entity': rgb},
                  {'type': 'tile', 'entity': main},
                  {'type': 'tile', 'entity': rgb, 'name': 'Typed'},
                ],
              },
            ],
          },
        ],
      };
      Future<void> show({required bool short}) async {
        await tester.runAsync(() => manager.put(doc(short: short)));
        manager.close();
        expect(manager.open('names'), isTrue);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Stack(
              children: [
                NativeDashboardScreen(
                  key: ValueKey(short),
                  manager: manager,
                  dashboard: manager.current.value!,
                  viewPath: manager.viewPath,
                  onClose: manager.close,
                ),
              ],
            ),
          ),
        );
        await tester.pump();
      }

      manager.entities.applyCompressed({
        'a': {
          rgb: {
            's': 'on',
            'a': {'friendly_name': '$device Vitrines RGB'},
          },
          main: {
            's': 'on',
            'a': {'friendly_name': device},
          },
        },
      });
      // The registry says the light's own name and that the main light
      // has none.
      manager.applyNames({rgb: 'Vitrines RGB', main: null});

      // A dashboard that never set it, as it always was: the device's
      // name and the entity's together.
      await show(short: false);
      expect(find.text('$device Vitrines RGB'), findsOneWidget);
      expect(find.text('Vitrines RGB'), findsNothing);
      expect(find.text(device), findsOneWidget);
      expect(find.text('Typed'), findsOneWidget);

      // Short entity names: the entity's own. An entity with no name of
      // its own keeps its device's, and a name typed on the card stays.
      await show(short: true);
      expect(find.text('Vitrines RGB'), findsOneWidget);
      expect(find.text('$device Vitrines RGB'), findsNothing);
      expect(find.text(device), findsOneWidget);
      expect(find.text('Typed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a dashboard opened over the kiosk draws its close button '
        'unless its settings turn it off', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Future<void> show({bool closes = true}) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Stack(
              children: [
                NativeDashboardScreen(
                  key: UniqueKey(),
                  manager: manager,
                  dashboard: manager.current.value!,
                  viewPath: manager.viewPath,
                  onClose: closes ? manager.close : null,
                ),
              ],
            ),
          ),
        );
        await tester.pump();
      }

      final x = find.byIcon(Icons.close);
      expect(manager.open('office'), isTrue);
      await show();
      expect(x, findsOneWidget);
      // The start dashboard and a Compass view have nothing to close.
      await show(closes: false);
      expect(x, findsNothing);

      // Close button off in Dashboard settings: the cards draw as before
      // and the X is gone.
      await tester.runAsync(
        () => manager.put(withCloseButton(officeDoc(), false)),
      );
      expect(manager.open('office'), isTrue);
      expect(manager.current.value!.closeButton, isFalse);
      await show();
      expect(find.text('Cove'), findsOneWidget);
      expect(x, findsNothing);
      // It still closes, as back does.
      manager.close();
      expect(manager.current.value, isNull);

      // On again, the X is back and closes the dashboard.
      await tester.runAsync(
        () => manager.put(withCloseButton(officeDoc(), true)),
      );
      expect(manager.open('office'), isTrue);
      await show();
      expect(x, findsOneWidget);
      await tester.tap(x);
      expect(manager.current.value, isNull);
      expect(tester.takeException(), isNull);
    });

    test('a ks://dashboard start URL makes it the start dashboard', () {
      manager.setHomeLink('ks://dashboard/office/main');
      expect(manager.home.value?.id, 'office');
      expect(manager.homeViewPath.value, 'main');
      expect(socket.watched, {
        'light.office_cove_lights',
        'cover.office_curtains',
      });
      manager.setHomeLink('ks://dashboard/missing');
      expect(manager.home.value, isNull);
      expect(manager.homeLinked, isTrue);
      manager.setHomeLink('https://ha.example/lovelace/0');
      expect(manager.homeLinked, isFalse);
      expect(socket.watched, isEmpty);
    });

    test('deleting the start dashboard hands the start URL back', () async {
      var gone = 0;
      manager.onHomeGone = () async => gone++;
      manager.setHomeLink('ks://dashboard/office/main');
      await manager.put({...officeDoc(), 'id': 'other', 'path': 'other'});
      // Another dashboard going leaves the start dashboard in place.
      expect(await manager.delete('other'), isTrue);
      expect(gone, 0);
      expect(await manager.delete('office'), isTrue);
      expect(gone, 1);
      manager.setHomeLink('');
    });

    test('a deleted dashboard is taken out of what holds it', () async {
      final had = <Set<String>>[];
      manager.onDashboardsGone = () async =>
          had.add({for (final d in manager.dashboards.value.values) d.path});
      await manager.put({...officeDoc(), 'id': 'other', 'path': 'other'});
      expect(had, isEmpty);
      // Asked once the dashboard is gone, with what is left.
      expect(await manager.delete('other'), isTrue);
      expect(had, hasLength(1));
      expect(had.single, isNot(contains('other')));
      expect(had.single, contains('office'));
      // Nothing went, nothing to take out.
      expect(await manager.delete('other'), isFalse);
      expect(had, hasLength(1));

      // Asked at start as well, for a layout that held one deleted before.
      final log = Logger();
      final again = NativeDashboardManager(
        EventBus(),
        CommandRegistry(log),
        log,
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
        socket: _FakeSocket(log),
      );
      final atStart = <Set<String>>[];
      again.onDashboardsGone = () async =>
          atStart.add({for (final d in again.dashboards.value.values) d.path});
      await again.init();
      expect(atStart, [
        {'office'},
      ]);
    });

    testWidgets('the start dashboard opens and edits where it is', (
      tester,
    ) async {
      manager.setHomeLink('ks://dashboard/office/main');
      // Opening it shows the start dashboard, not a second copy over it.
      expect(manager.open('office'), isTrue);
      expect(manager.current.value, isNull);
      expect(manager.edit('office'), isTrue);
      expect(manager.current.value, isNull);
      expect(manager.editingHome, isTrue);
      await tester.pumpWidget(
        MaterialApp(home: NativeDashboardHome(manager: manager)),
      );
      expect(find.text('Done'), findsOneWidget);
      await manager.finishEditing();
      await tester.pump();
      expect(find.text('Done'), findsNothing);
      expect(manager.current.value, isNull);
      expect(find.byType(NativeDashboardScreen), findsOneWidget);
      manager.setHomeLink('');
    });

    Future<void> pumpScreen(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Stack(
            children: [
              NativeDashboardScreen(
                manager: manager,
                dashboard: manager.current.value!,
                viewPath: manager.viewPath,
                onClose: manager.close,
              ),
              NativeMoreInfoLayer(manager: manager),
            ],
          ),
        ),
      );
      await tester.pump();
    }

    void seedStates() => manager.entities.applyCompressed({
      'a': {
        'light.office_cove_lights': {
          's': 'on',
          'a': {
            'friendly_name': 'Cove lights',
            'brightness': 204,
            'supported_color_modes': ['color_temp'],
            'color_mode': 'color_temp',
            'color_temp_kelvin': 2700,
            'min_color_temp_kelvin': 2700,
            'max_color_temp_kelvin': 6500,
          },
          'lc':
              DateTime.now()
                  .subtract(const Duration(minutes: 12))
                  .millisecondsSinceEpoch /
              1000,
        },
        'cover.office_curtains': {
          's': 'open',
          'a': {'current_position': 40, 'supported_features': 15},
        },
      },
    });

    test('Open on kiosk says why while the kiosk editor is open', () async {
      manager.edit('office');
      final r = await commands.execute('openNativeDashboard', {
        'path': 'office',
      });
      expect(r.ok, isFalse);
      expect(r.error, 'kiosk_editing: Office');
      manager.editor.value = null;
      final again = await commands.execute('openNativeDashboard', {
        'path': 'office',
      });
      expect(again.ok, isTrue);
    });

    test('the Home Assistant status speaks for native dashboards while no '
        'dashboard page is in use', () async {
      Future<Object?> status() async =>
          ((await commands.execute('nativeDashboardStatus', {})).data
              as Map)['home'];
      // A Home Assistant page in use: its own filter check answers.
      manager.pageInUse = () => true;
      expect(await status(), isNull);
      // No page, as in Compass with only native views: the dashboard on
      // screen, or none between views.
      manager.pageInUse = () => false;
      expect(await status(), {
        'title': null,
        'path': null,
        'connected': false,
        'entities': 0,
      });
      expect(manager.open('office'), isTrue);
      final open = await status() as Map;
      expect(open['path'], 'office');
      expect(open['entities'], greaterThan(0));
    });

    testWidgets('more info opens at a dashboard UI scale other than 100%', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      manager.open('office');
      seedStates();
      manager.uiScale.value = 1.25;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          // As the kiosk screen sets it: the scale over the layer.
          home: Stack(
            fit: StackFit.expand,
            children: [
              DashboardUiScale(
                manager: manager,
                child: NativeMoreInfoLayer(manager: manager),
              ),
            ],
          ),
        ),
      );
      manager.moreInfo.value = 'light.office_cove_lights';
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Cove lights'), findsOneWidget);
    });

    testWidgets('an on and off light shows one toggle, as Home Assistant '
        'does', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      manager.open('office');
      manager.entities.applyCompressed({
        'a': {
          'light.hall_lamp': {
            's': 'off',
            'a': {
              'friendly_name': 'Hall lamp',
              'supported_color_modes': ['onoff'],
              'color_mode': null,
            },
          },
        },
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Stack(
            fit: StackFit.expand,
            children: [NativeMoreInfoLayer(manager: manager)],
          ),
        ),
      );
      manager.moreInfo.value = 'light.hall_lamp';
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The toggle alone: no power button under it.
      final toggle = find.bySemanticsLabel('Turn on');
      expect(toggle, findsOneWidget);
      final box = tester.getRect(toggle);
      expect(box.height, greaterThan(box.width));
      // A tap on either half turns it the other way.
      await tester.tapAt(box.topCenter + const Offset(0, 20));
      await tester.tapAt(box.bottomCenter - const Offset(0, 20));
      // A swipe down turns it off, a swipe up on.
      await tester.flingFrom(box.center, const Offset(0, 120), 800);
      await tester.flingFrom(box.center, const Offset(0, -120), 800);
      expect(socket.calls, [
        'light.turn_on light.hall_lamp {transition: 2}',
        'light.turn_on light.hall_lamp {transition: 2}',
        'light.turn_on light.hall_lamp {transition: 2}',
      ]);
      manager.entities.applyCompressed({
        'c': {
          'light.hall_lamp': {
            '+': {'s': 'on'},
          },
        },
      });
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Turn off'), findsOneWidget);
      await tester.flingFrom(box.center, const Offset(0, 120), 800);
      expect(
        socket.calls.last,
        'light.turn_off light.hall_lamp {transition: 2}',
      );
    });

    testWidgets('a hold opens more info, with Home Assistant words', (
      tester,
    ) async {
      manager.open('office');
      seedStates();
      manager.words.value = {
        'component.light.services.turn_off.name': 'Apagar',
        'component.light.services.turn_on.fields.color_temp_kelvin.name':
            'Temperatura de color',
      };
      await pumpScreen(tester, const Size(1280, 800));
      await tester.longPressAt(tester.getCenter(find.text('Cove')));
      await tester.pumpAndSettle();
      expect(manager.moreInfo.value, 'light.office_cove_lights');
      expect(find.text('Cove lights'), findsOneWidget);
      expect(find.textContaining('12 minutes ago'), findsOneWidget);
      // The area comes from the light's device.
      expect(find.text('Study'), findsOneWidget);
      expect(find.bySemanticsLabel('Apagar'), findsOneWidget);
      expect(find.bySemanticsLabel('Temperatura de color'), findsOneWidget);
      // Its favorite colors: Home Assistant's defaults, with none saved.
      expect(find.bySemanticsLabel('2700 K'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Apagar'));
      await tester.tap(find.bySemanticsLabel('6500 K'));
      expect(socket.calls, [
        'light.turn_off light.office_cove_lights {transition: 2}',
        'light.turn_on light.office_cove_lights {color_temp_kelvin: 6500, transition: 2}',
      ]);
      // Back, or a tap outside, closes it.
      manager.closeMoreInfo();
      await tester.pumpAndSettle();
      expect(find.text('Cove lights'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Home Assistant words that arrive later redraw the cards', (
      tester,
    ) async {
      manager.open('office');
      seedStates();
      await pumpScreen(tester, const Size(1280, 800));
      expect(find.text('Open, 40%'), findsOneWidget);
      manager.words.value = {
        'component.cover.entity_component._.state.open': 'Abierta',
      };
      await tester.pump();
      expect(find.text('Abierta, 40%'), findsOneWidget);
    });

    testWidgets('a press lights the whole tile, feature rows included', (
      tester,
    ) async {
      manager.open('office');
      seedStates();
      await pumpScreen(tester, const Size(1280, 800));
      final open = tester.getRect(find.bySemanticsLabel('Open').first);
      final ink = find.byWidgetPredicate(
        (w) => w is InkWell && w.onLongPress != null,
      );
      final rects = [
        for (final e in ink.evaluate()) tester.getRect(find.byWidget(e.widget)),
      ];
      expect(rects.any((r) => r.contains(open.center)), isTrue);
    });

    testWidgets('on a short screen the brightness slider lies across', (
      tester,
    ) async {
      manager.open('office');
      seedStates();
      await pumpScreen(tester, const Size(960, 600));
      manager.showMoreInfo('light.office_cove_lights');
      await tester.pumpAndSettle();
      final slider = find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.slider == true &&
            w.properties.label == 'Brightness',
      );
      final box = tester.getRect(slider);
      expect(box.width, greaterThan(box.height * 3));
      await tester.dragFrom(
        box.centerLeft + const Offset(20, 0),
        const Offset(150, 0),
      );
      await tester.pump();
      expect(
        socket.calls.single,
        startsWith('light.turn_on light.office_cove_lights {brightness_pct:'),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('taps, holds and drags give feedback with the theme sound', (
      tester,
    ) async {
      final felt = <String>[];
      manager.onFeedback = (kind, sound) => felt.add('${kind.name} $sound');
      manager.open('office');
      seedStates();
      await pumpScreen(tester, const Size(1280, 800));
      // A tap on a tile runs its toggle with a tap's feedback.
      await tester.tapAt(tester.getCenter(find.text('Cove')));
      expect(felt, ['tap tock']);
      // A drag along its brightness ticks once per tenth crossed.
      felt.clear();
      final slider = find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.slider == true,
      );
      final box = tester.getRect(slider.first);
      // A finger moves in small steps.
      await tester.timedDragFrom(
        box.centerLeft + const Offset(4, 0),
        Offset(box.width * .5, 0),
        const Duration(milliseconds: 400),
      );
      await tester.pump();
      expect(
        felt.where((f) => f == 'tick tock').length,
        greaterThanOrEqualTo(3),
      );
      // The cover's buttons tap.
      felt.clear();
      await tester.tap(find.bySemanticsLabel('Open').first);
      expect(felt, ['tap tock']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Glass theme draws its gradient and white text', (
      tester,
    ) async {
      manager.open('office');
      seedStates();
      manager.themeId.value = 'glass';
      await pumpScreen(tester, const Size(1280, 800));
      // The app here is light: the daytime gradient.
      expect(
        tester.widget<GlassBackground>(find.byType(GlassBackground)).daylight,
        isTrue,
      );
      final name = tester.widget<Text>(find.text('Curtains'));
      expect(name.style?.color, Colors.white);
      // The dialog is glass over a picture of the dashboard, as the cards
      // are over one of the background: nothing reads the screen behind.
      manager.showMoreInfo('cover.office_curtains');
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);
      expect(
        find.descendant(
          of: find.byType(MoreInfoDialog),
          matching: find.byType(GlassBody),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Notebook theme writes by hand on a ruled page', (
      tester,
    ) async {
      manager.open('office');
      seedStates();
      manager.themeId.value = 'notebook';
      await pumpScreen(tester, const Size(1280, 800));
      expect(find.byType(NotebookBackground), findsOneWidget);
      // The cards start after the margin rule, as writing does on paper.
      expect(tester.getTopLeft(find.text('Lights')).dx, greaterThan(64));
      // Every card is an ink outline drawn by hand.
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.foregroundPainter is SketchBoxPainter,
        ),
        findsWidgets,
      );
      // The handwriting face reaches the text inside a tile's own Material.
      final name = tester.renderObject<RenderParagraph>(find.text('Curtains'));
      expect(name.text.style?.fontFamily, 'PatrickHand');
      // Its buttons are ink outlines with small corners.
      final open = tester.widget<Material>(
        find
            .ancestor(
              of: find.bySemanticsLabel('Open').first,
              matching: find.byType(Material),
            )
            .first,
      );
      final shape = open.shape! as RoundedRectangleBorder;
      expect(shape.side.width, 1.4);
      expect(open.color, const Color(0x00000000));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Wood skin cuts its cards from wood on a wooden page', (
      tester,
    ) async {
      manager.open('office');
      seedStates();
      manager.themeId.value = 'wood';
      await pumpScreen(tester, const Size(1280, 800));
      // The app here is light: cards of maple on a page of oak.
      expect(
        tester.widget<WoodBackground>(find.byType(WoodBackground)).dark,
        isFalse,
      );
      final cards = tester.widgetList<WoodBody>(find.byType(WoodBody));
      expect(cards, isNotEmpty);
      // Dark lettering on the pale wood, pressed into it.
      final name = tester.renderObject<RenderParagraph>(find.text('Curtains'));
      expect(cards.every((c) => !c.dark && c.stain == null), isTrue);
      // They lie a little above the page, lower than a dialog does.
      expect(cards.every((c) => c.raised == 1), isTrue);
      // A heading is written on the page in the text color, both styles.
      final heading = tester.widget<Text>(find.text('Covers'));
      expect(heading.style?.color, name.text.style?.color);
      // Each card is cut from its own place on the sheet.
      final seeds = {
        for (final e in find.byType(WoodBody).evaluate()) WoodGrain.maybeOf(e),
      };
      expect(seeds.length, cards.length);
      expect(seeds.contains(null), isFalse);
      expect(name.text.style?.color?.computeLuminance(), lessThan(.1));
      expect(name.text.style?.shadows, hasLength(1));
      // The more info dialog is a panel of the same wood, with no blur.
      manager.showMoreInfo('cover.office_curtains');
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);
      final panel = tester.widget<WoodBody>(
        find.descendant(
          of: find.byType(MoreInfoDialog),
          matching: find.byType(WoodBody),
        ),
      );
      expect(panel.raised, greaterThan(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Wood card of its own color is stained wood', (tester) async {
      final doc = (jsonDecode(jsonEncode(officeDoc())) as Map)
          .cast<String, Object?>();
      final view = (doc['views'] as List).first as Map;
      ((view['sections'] as List).first as Map)['cards'] = [
        {
          'type': 'tile',
          'entity': 'cover.office_curtains',
          'name': 'Stained',
          'background_color': '#1E3A8A',
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      manager.open('office');
      seedStates();
      manager.themeId.value = 'wood';
      await pumpScreen(tester, const Size(1280, 800));
      final card = tester.widget<WoodBody>(
        find.ancestor(
          of: find.text('Stained'),
          matching: find.byType(WoodBody),
        ),
      );
      expect(card.stain, const Color(0xFF1E3A8A));
      // Light lettering on the dark stain, though the app is light, and
      // the wood is still the pale one.
      expect(card.dark, isFalse);
      final name = tester.renderObject<RenderParagraph>(find.text('Stained'));
      expect(name.text.style?.color?.computeLuminance(), greaterThan(.7));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a dashboard wears a skin of its own', (tester) async {
      // Its own skin in place of the one of Settings, which the other
      // dashboards keep wearing (#1883).
      await tester.runAsync(
        () => manager.put({...officeDoc(), 'skin': 'notebook'}),
      );
      manager.open('office');
      seedStates();
      manager.themeId.value = 'wood';
      await pumpScreen(tester, const Size(1280, 800));
      expect(manager.current.value!.skin, 'notebook');
      expect(manager.skinOf(manager.current.value), 'notebook');
      expect(manager.skinOnScreen, 'notebook');
      expect(find.byType(NotebookBackground), findsOneWidget);
      expect(find.byType(WoodBackground), findsNothing);
      expect(find.byType(WoodBody), findsNothing);
      expect(skinsWorn.ids, {'notebook'});
      // The skin of Settings changes under it and it stays as it is.
      manager.themeId.value = 'glass';
      await tester.pump();
      expect(find.byType(NotebookBackground), findsOneWidget);
      expect(find.byType(GlassBackground), findsNothing);
      expect(skinsWorn.ids, {'notebook'});
      // Its more info dialog is drawn in its skin too.
      manager.showMoreInfo('cover.office_curtains');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(MoreInfoDialog),
          matching: find.byType(GlassBody),
        ),
        findsNothing,
      );
      manager.closeMoreInfo();
      await tester.pumpAndSettle();
      // Saved with no skin of its own, it follows Settings again.
      await tester.runAsync(() => manager.put(officeDoc()));
      manager.themeId.value = 'wood';
      await pumpScreen(tester, const Size(1280, 800));
      expect(manager.current.value!.skin, isNull);
      expect(find.byType(NotebookBackground), findsNothing);
      expect(find.byType(WoodBackground), findsOneWidget);
      expect(skinsWorn.ids, {'wood'});
      // A screen that closes wears nothing.
      await tester.pumpWidget(const SizedBox());
      expect(skinsWorn.ids, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('two dashboards up at once each wear their skin', (
      tester,
    ) async {
      // As a start dashboard under the Native Dashboard screensaver's.
      await tester.runAsync(
        () => manager.put({
          ...officeDoc(),
          'id': 'saver',
          'path': 'saver',
          'title': 'Saver',
          'skin': 'notebook',
        }),
      );
      manager.open('office');
      seedStates();
      manager.themeId.value = 'wood';
      final saver = manager.byPath('saver')!;
      final saverView = ValueNotifier<String?>(null);
      addTearDown(saverView.dispose);
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Widget screens({required bool both}) => MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Stack(
          children: [
            NativeDashboardScreen(
              key: const ValueKey('start'),
              manager: manager,
              dashboard: manager.current.value!,
              viewPath: manager.viewPath,
            ),
            if (both)
              NativeDashboardScreen(
                key: const ValueKey('saver'),
                manager: manager,
                dashboard: saver,
                viewPath: saverView,
              ),
          ],
        ),
      );
      await tester.pumpWidget(screens(both: true));
      await tester.pump();
      expect(find.byType(WoodBackground), findsOneWidget);
      expect(find.byType(NotebookBackground), findsOneWidget);
      expect(skinsWorn.ids, {'wood', 'notebook'});
      // The one on top closes: the one under it keeps its skin.
      await tester.pumpWidget(screens(both: false));
      await tester.pump();
      expect(find.byType(WoodBackground), findsOneWidget);
      expect(find.byType(NotebookBackground), findsNothing);
      expect(skinsWorn.ids, {'wood'});
      await tester.pumpWidget(const SizedBox());
      expect(skinsWorn.ids, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a background of its own overrides the theme', (tester) async {
      manager.open('office');
      seedStates();
      manager.themeId.value = 'glass';
      manager.background.value = (kind: 'color', value: '10,20,30');
      await pumpScreen(tester, const Size(1280, 800));
      expect(find.byType(GlassBackground), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == const Color(0xFF0A141E),
        ),
        findsOneWidget,
      );
      // An image that cannot be read leaves the theme's background.
      manager.background.value = (kind: 'image', value: '/nowhere/missing.jpg');
      await tester.pump();
      expect(find.byType(GlassBackground), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    Future<void> pumpEditor(
      WidgetTester tester, {
      Size size = const Size(1400, 1000),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: ListenableBuilder(
            listenable: manager.editor,
            builder: (context, _) => Stack(
              children: [
                NativeDashboardScreen(
                  manager: manager,
                  dashboard: manager.current.value!,
                  viewPath: manager.viewPath,
                  onClose: manager.close,
                  editor: manager.editor.value,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
    }

    List<String> cardOrder() => [
      for (final s in manager.editor.value!.dashboard.views.single.sections)
        for (final c in s.cards) c.entity ?? c.type,
    ];

    testWidgets('edit mode picks cards instead of running them', (
      tester,
    ) async {
      expect(manager.edit('office'), isTrue);
      seedStates();
      await pumpEditor(tester);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Add card'), findsWidgets);
      // A tap picks the tile: no toggle reaches Home Assistant.
      await tester.tapAt(tester.getCenter(find.text('Cove')));
      await tester.pump();
      expect(socket.calls, isEmpty);
      expect(manager.editor.value!.selected, (view: 0, section: 0, card: 2));
      // The toolbar moves it up, then Undo and Redo walk the step.
      final before = cardOrder();
      await tester.tap(find.byTooltip('Move to previous'));
      await tester.pump();
      expect(cardOrder().sublist(0, 3), [
        'heading',
        'light.office_cove_lights',
        'button',
      ]);
      await tester.tap(find.byTooltip('Undo'));
      await tester.pump();
      expect(cardOrder(), before);
      await tester.tap(find.byTooltip('Redo'));
      await tester.pump();
      expect(cardOrder(), isNot(before));
      // Duplicate, then remove the copy.
      await tester.tapAt(tester.getCenter(find.text('Cove')));
      await tester.pump();
      await tester.tap(find.byTooltip('Duplicate'));
      // The copy scrolls into view, clear of the edit bar.
      await tester.pumpAndSettle();
      expect(
        cardOrder().where((c) => c == 'light.office_cove_lights').length,
        2,
      );
      await tester.tap(find.byTooltip('Remove'));
      await tester.pump();
      expect(
        cardOrder().where((c) => c == 'light.office_cove_lights').length,
        1,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('visibility conditions are set per card and dim it', (
      tester,
    ) async {
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      await tester.tapAt(tester.getCenter(find.text('Cove')));
      await tester.pump();
      await tester.tap(find.byTooltip('Card settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Visibility'));
      await tester.pumpAndSettle();
      expect(find.text('Shown when every condition is met.'), findsOneWidget);
      await tester.tap(find.text('Add condition'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kiosk state').last);
      await tester.pumpAndSettle();
      CardAt at() => manager.editor.value!.selected!;
      Map<String, Object?> config() => manager
          .editor
          .value!
          .dashboard
          .views
          .single
          .sections[at().section]
          .cards[at().card]
          .config;
      expect(config()['visibility'], [
        {
          'condition': 'kiosk_state',
          'state': ['timer_running'],
        },
      ]);
      // No timer runs: the card is hidden now, dimmed in edit mode.
      expect(find.text('Hidden now'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove').last);
      await tester.pumpAndSettle();
      expect(config().containsKey('visibility'), isFalse);
      expect(find.text('Hidden now'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a state condition takes a state its list does not name '
        '(issue #1775)', (tester) async {
      manager.words.value = {
        'component.light.entity_component._.state.on': 'On',
        'component.light.entity_component._.state.off': 'Off',
      };
      final doc = officeDoc();
      final view = (doc['views'] as List).first as Map;
      for (final section in view['sections'] as List) {
        for (final card in (section as Map)['cards'] as List) {
          if ((card as Map)['name'] == 'Cove') {
            card['visibility'] = [
              {
                'condition': 'state',
                'entity': 'light.office_cove_lights',
                'state': 'on',
              },
            ];
          }
        }
      }
      await tester.runAsync(() => manager.put(doc));
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      await tester.tapAt(tester.getCenter(find.text('Cove')));
      await tester.pump();
      await tester.tap(find.byTooltip('Card settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Visibility'));
      await tester.pumpAndSettle();
      Map<String, Object?> condition() {
        final at = manager.editor.value!.selected!;
        final card = manager
            .editor
            .value!
            .dashboard
            .views
            .single
            .sections[at.section]
            .cards[at.card];
        return ((card.config['visibility'] as List).single as Map)
            .cast<String, Object?>();
      }

      final list = find.byType(KsDropdown<String>);
      expect(find.descendant(of: list, matching: find.text('On')), findsOne);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(list);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other state').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'dimmed');
      await tester.pumpAndSettle();
      expect(condition()['state'], 'dimmed');
      expect(
        find.descendant(of: list, matching: find.text('Other state')),
        findsOne,
      );
      // A listed state takes the field away again.
      await tester.tap(list);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Off').last);
      await tester.pumpAndSettle();
      expect(condition()['state'], 'off');
      expect(find.byType(TextField), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Preview as shows what the conditions show for others', (
      tester,
    ) async {
      manager.edit('office');
      seedStates();
      manager.people = () => [(id: 'ana', name: 'Ana')];
      final doc = manager.editor.value!.doc;
      final cards =
          (((doc['views'] as List).single as Map)['sections'] as List).first
              as Map;
      ((cards['cards'] as List)[1] as Map)['visibility'] = [
        {
          'condition': 'person_at_kiosk',
          'people': ['ana'],
        },
      ];
      manager.editor.value!.apply(doc);
      await pumpEditor(tester);
      expect(find.text('Hidden now'), findsOneWidget);
      await tester.tap(find.byTooltip('Preview as'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('As it is').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ana').last);
      await tester.pumpAndSettle();
      expect(manager.preview.value?.people, {'ana'});
      await tester.tap(find.text('Done').last);
      await tester.pumpAndSettle();
      // As Ana, the card shows.
      expect(find.text('Hidden now'), findsNothing);
      // Leaving edit mode lets the preview go at once.
      unawaited(manager.finishEditing());
      expect(manager.preview.value, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a new card opens its settings, and Done saves it', (
      tester,
    ) async {
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      // Add card is in the bar's Add menu.
      await tester.tap(
        find.descendant(
          of: find.byType(DashboardEditBar),
          matching: find.byTooltip('Add'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add card').last);
      await tester.pumpAndSettle();
      // The Layout chip narrows the picker to the Heading card.
      await tester.tap(find.text('Layout'));
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Heading'));
      await tester.pumpAndSettle();
      // Its settings are open beside the dashboard.
      expect(find.text('Size'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Desk');
      await tester.pump();
      expect(find.text('Desk'), findsWidgets);
      // One undo step for the whole word.
      expect(manager.editor.value!.canUndo, isTrue);
      await tester.tap(find.text('Done'));
      // Saving writes a file: real time for it, then a pump for what
      // follows it.
      for (
        var i = 0;
        i < 20 &&
            manager
                .byPath('office')!
                .views
                .single
                .sections
                .expand((s) => s.cards)
                .every((c) => c.config['heading'] != 'Desk');
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(manager.editor.value, isNull);
      final saved = manager.byPath('office')!.views.single.sections;
      expect(
        saved.expand((s) => s.cards).any((c) => c.config['heading'] == 'Desk'),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Discard changes asks first and leaves the dashboard as it was',
      (tester) async {
        manager.edit('office');
        seedStates();
        await pumpEditor(tester);
        Finder discard() => find.descendant(
          of: find.byType(DashboardEditBar),
          matching: find.text('Discard'),
        );
        // Nothing to discard yet.
        expect(
          tester
              .widget<TextButton>(
                find.ancestor(of: discard(), matching: find.byType(TextButton)),
              )
              .onPressed,
          isNull,
        );
        final before = manager.byPath('office')!.toJson();
        final e = manager.editor.value!;
        e.apply(removeSection(e.doc, 0, 0));
        await tester.pump();
        await tester.tap(discard());
        await tester.pumpAndSettle();
        // Cancel keeps editing, with the change.
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(manager.editor.value, same(e));
        await tester.tap(discard());
        await tester.pumpAndSettle();
        expect(find.text('Discard changes?'), findsOneWidget);
        expect(
          find.text(
            'Reverts all changes done to the dashboard on this edit '
            'session.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Discard').last);
        await tester.pumpAndSettle();
        expect(manager.editor.value, isNull);
        expect(manager.byPath('office')!.toJson(), before);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('the edit bar floats at the bottom and edits sections', (
      tester,
    ) async {
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      // The bar sits at the bottom of the screen, clear of the top.
      final bar = tester.getRect(find.byType(DashboardEditBar));
      expect(bar.bottom, greaterThan(900));
      int sections() =>
          manager.editor.value!.dashboard.views.single.sections.length;
      final before = sections();
      // Add section makes an empty one and picks it.
      await tester.tap(
        find.descendant(
          of: find.byType(DashboardEditBar),
          matching: find.byTooltip('Add'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add section').last);
      await tester.pumpAndSettle();
      expect(sections(), before + 1);
      expect(manager.editor.value!.selectedSection, before);
      // The tab on its outline opens its settings, where Width widens it.
      expect(find.byTooltip('Drag to reorder'), findsNWidgets(before + 1));
      await tester.tap(find.byTooltip('Section settings').last);
      await tester.pumpAndSettle();
      expect(find.text('Width'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add).last);
      await tester.pump();
      expect(
        manager.editor.value!.dashboard.views.single.sections.last.columnSpan,
        2,
      );
      // Remove asks first, takes it away, and Undo brings it back.
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Remove this section?'), findsOneWidget);
      expect(sections(), before + 1);
      await tester.tap(find.text('Remove').last);
      await tester.pumpAndSettle();
      expect(sections(), before);
      await tester.tap(find.byTooltip('Undo'));
      await tester.pump();
      expect(sections(), before + 1);
      // Undo the added section, then drag the first section by its handle
      // to the bottom of the other column: it stands there, last.
      await tester.tap(find.byTooltip('Undo'));
      await tester.pump();
      List<DashboardSection> shown() =>
          manager.editor.value!.dashboard.views.single.sections;
      final count = shown().length;
      final gesture = await tester.startGesture(
        tester.getCenter(find.byTooltip('Drag to reorder').first),
      );
      await tester.pump();
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveTo(
        tester.getCenter(find.byKey(const ValueKey('column-slot-1'))),
      );
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(shown().length, count);
      expect(shown().last.cards.first.config['heading'], 'Lights');
      expect(shown().last.column, 1);
      // Every section now stands in its own column.
      expect(shown().every((s) => s.column != null), isTrue);
      // A section drag leaves the column widths alone.
      expect(
        ((manager.editor.value!.doc['views'] as List).single
            as Map)['column_widths'],
        isNull,
      );
      // A column's slot adds a section at its bottom.
      await tester.tap(find.byKey(const ValueKey('column-slot-0')));
      await tester.pump();
      expect(shown().length, count + 1);
      expect(shown().last.column, 0);
      // The gap between the columns drags to resize them.
      await tester.drag(
        find.byKey(const ValueKey('column-gap-0')),
        const Offset(120, 0),
      );
      await tester.pump();
      final widths = manager.editor.value!.dashboard.views.single.columnWidths;
      expect(widths.first, greaterThan(.55));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Entities card switch is drawn by the theme and toggles', (
      tester,
    ) async {
      final doc = (jsonDecode(jsonEncode(officeDoc())) as Map)
          .cast<String, Object?>();
      final view = (doc['views'] as List).first as Map;
      ((view['sections'] as List).first as Map)['cards'] = [
        {
          'type': 'entities',
          'entities': ['light.office_cove_lights'],
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      seedStates();
      for (final theme in const [
        'default',
        'glass',
        'notebook',
        'wood',
        'linen',
      ]) {
        manager.themeId.value = theme;
        await pumpScreen(tester, const Size(1280, 800));
        expect(find.byType(Switch), findsNothing, reason: theme);
        expect(find.byType(DashboardSwitch), findsOneWidget, reason: theme);
      }
      await tester.tap(find.byType(DashboardSwitch));
      await tester.pump();
      expect(socket.calls, [
        'light.toggle light.office_cove_lights {transition: 2}',
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Glance, Picture and Badges cards draw their entities', (
      tester,
    ) async {
      final doc = officeDoc();
      final view = (doc['views'] as List).first as Map;
      view['header'] = {
        'cards': [
          {
            'type': 'badges',
            'show_name': true,
            'entities': [
              {'entity': 'light.office_cove_lights', 'name': 'Cove'},
            ],
          },
        ],
      };
      ((view['sections'] as List).first as Map)['cards'] = [
        {
          'type': 'glance',
          'title': 'At a glance',
          'entities': [
            {'entity': 'light.office_cove_lights', 'name': 'Cove glance'},
            {'entity': 'cover.office_curtains', 'name': 'Curtains glance'},
          ],
        },
        {'type': 'picture'},
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      seedStates();
      await pumpScreen(tester, const Size(1280, 800));
      expect(find.text('At a glance'), findsOneWidget);
      expect(find.text('Cove glance'), findsOneWidget);
      expect(find.text('Curtains glance'), findsOneWidget);
      // The badge's name over its state.
      expect(find.text('Cove'), findsOneWidget);
      // A picture with nothing to show yet.
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
      // A tap on an entity of the glance opens its more info.
      await tester.tap(find.text('Cove glance'));
      await tester.pumpAndSettle();
      expect(manager.moreInfo.value, 'light.office_cove_lights');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a badge with no name and no state is a circle', (
      tester,
    ) async {
      Future<void> show(Map<String, Object?> card) async {
        final doc = officeDoc();
        final view = (doc['views'] as List).first as Map;
        view['header'] = {
          'cards': [
            {
              'type': 'badges',
              'entities': [
                {'entity': 'light.office_cove_lights', 'name': 'Zzcove'},
              ],
              ...card,
            },
          ],
        };
        await tester.runAsync(() => manager.put(doc));
        expect(manager.open('office'), isTrue);
        seedStates();
        await pumpScreen(tester, const Size(1280, 800));
      }

      Size chip() => tester.getSize(
        find
            .descendant(
              of: find.byType(BadgesCard),
              matching: find.byType(InkWell),
            )
            .first,
      );
      final icon = find.descendant(
        of: find.byType(BadgesCard),
        matching: find.byType(MdiIcon),
      );

      // A dashboard saved with the state hidden and no name setting keeps
      // its names.
      await show({'show_state': false});
      expect(find.text('Zzcove'), findsOneWidget);
      expect(chip().width, greaterThan(chip().height));

      // Show name off: the icon alone, in a circle.
      await show({'show_state': false, 'show_name': false});
      expect(find.text('Zzcove'), findsNothing);
      expect(icon, findsOneWidget);
      expect(chip().width, chip().height);
      final at = tester.getRect(icon),
          box = tester.getRect(
            find
                .descendant(
                  of: find.byType(BadgesCard),
                  matching: find.byType(InkWell),
                )
                .first,
          );
      expect(at.center.dx, closeTo(box.center.dx, .01));

      // A circle in every skin.
      for (final skin in const ['glass', 'notebook', 'wood', 'linen']) {
        manager.themeId.value = skin;
        await show({'show_state': false, 'show_name': false});
        expect(find.text('Zzcove'), findsNothing, reason: skin);
        expect(chip().width, chip().height, reason: skin);
        expect(tester.takeException(), isNull, reason: skin);
      }
      manager.themeId.value = 'default';

      // A badge's own Show name over the card's.
      await show({
        'show_state': false,
        'show_name': false,
        'entities': [
          {
            'entity': 'light.office_cove_lights',
            'name': 'Zzcove',
            'show_name': true,
          },
        ],
      });
      expect(find.text('Zzcove'), findsOneWidget);

      // Nothing to show leaves the chip empty.
      await show({'show_state': false, 'show_name': false, 'show_icon': false});
      expect(find.text('Zzcove'), findsNothing);
      expect(icon, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a badge draws on its own background color', (tester) async {
      final doc = officeDoc();
      final view = (doc['views'] as List).first as Map;
      view['header'] = {
        'cards': [
          {
            'type': 'badges',
            'show_state': false,
            // A dark card color, which puts light text on the badges
            // that take it.
            'background_color': '#102040',
            'entities': [
              {
                'entity': 'light.office_cove_lights',
                'name': 'Warning',
                'background_color': '#ffeb3b',
              },
              {'entity': 'cover.office_curtains', 'name': 'Plain'},
            ],
          },
        ],
      };
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      seedStates();
      const yellow = Color(0xFFFFEB3B), navy = Color(0xFF102040);
      Color? fillOf(String name) => tester
          .widgetList<DecoratedBox>(
            find.ancestor(
              of: find.text(name),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((b) => b.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.color ?? d.gradient?.colors.last)
          .nonNulls
          .firstOrNull;
      Color inkOf(String name) =>
          tester.widget<Text>(find.text(name)).style!.color!;
      Color? markerOf(String name) => tester
          .widgetList<CustomPaint>(
            find.ancestor(
              of: find.text(name),
              matching: find.byType(CustomPaint),
            ),
          )
          .map((p) => p.painter)
          .whereType<SketchFillPainter>()
          .firstOrNull
          ?.color;

      // The badge in its own color, the other in the card's.
      manager.themeId.value = 'default';
      await pumpScreen(tester, const Size(1280, 800));
      expect(fillOf('Warning'), yellow);
      expect(fillOf('Plain'), navy);
      // Dark text on the yellow one, light on the navy one.
      expect(inkOf('Warning').computeLuminance(), lessThan(.2));
      expect(inkOf('Plain').computeLuminance(), greaterThan(.8));

      // Glass tints the chip with it.
      manager.themeId.value = 'glass';
      await pumpScreen(tester, const Size(1280, 800));
      expect(fillOf('Warning')!.withValues(alpha: 1), yellow);
      expect(fillOf('Plain')!.withValues(alpha: 1), navy);

      // Notebook colors the chip in with a marker, each in its own
      // color, and the text reads on it.
      manager.themeId.value = 'notebook';
      await pumpScreen(tester, const Size(1280, 800));
      expect(markerOf('Warning'), yellow);
      expect(markerOf('Plain'), navy);
      final paper = DashboardTheme.of(
        tester.element(find.text('Warning')),
        id: 'notebook',
      );
      expect(inkOf('Warning'), paper.text);
      expect(inkOf('Plain'), paper.background);
      expect(tester.takeException(), isNull);
    });

    // The window of issue #1813: green closed, amber open, red when it
    // cannot be reached.
    List<Map<String, Object?>> windowRules() => [
      {
        'conditions': [
          {'condition': 'state', 'state': 'off'},
        ],
        'background_color': '#00c853',
      },
      {
        'conditions': [
          {'condition': 'state', 'state': 'on'},
        ],
        'background_color': '#ffab00',
      },
      {
        'conditions': [
          {'condition': 'state', 'state': 'unavailable'},
        ],
        'color': '#ffffff',
        'background_color': '#d50000',
      },
    ];
    void setState(String id, String state) => manager.entities.applyCompressed({
      'a': {
        id: {'s': state, 'a': <String, Object?>{}},
      },
    });
    Color? cardFillOf(WidgetTester tester, String name) => tester
        .widgetList<DecoratedBox>(
          find.ancestor(
            of: find.text(name),
            matching: find.byType(DecoratedBox),
          ),
        )
        .map((b) => b.decoration)
        .whereType<BoxDecoration>()
        .map((d) => d.color ?? d.gradient?.colors.last)
        .nonNulls
        .firstOrNull;

    testWidgets('a card wears the colors its color rules give for its '
        'state (issue #1813)', (tester) async {
      final doc = officeDoc();
      final view = (doc['views'] as List).first as Map;
      ((view['sections'] as List).first as Map)['cards'] = [
        {
          'type': 'tile',
          'entity': 'binary_sensor.window',
          'name': 'Window',
          'color_rules': windowRules(),
        },
        {
          'type': 'tile',
          'entity': 'binary_sensor.door',
          'name': 'Door',
          // Its own colors, which show while no rule is met.
          'color': '#2196f3',
          'background_color': '#101010',
          'color_rules': [
            {
              'conditions': [
                {'condition': 'state', 'state': 'off'},
              ],
              'color': '#00c853',
            },
            {
              // About another entity, named.
              'conditions': [
                {
                  'condition': 'state',
                  'entity': 'binary_sensor.window',
                  'state': 'unavailable',
                },
              ],
              'background_color': '#d50000',
            },
          ],
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      // What the rules read is asked of Home Assistant.
      expect(
        socket.watched,
        containsAll(['binary_sensor.window', 'binary_sensor.door']),
      );
      setState('binary_sensor.window', 'off');
      setState('binary_sensor.door', 'off');
      manager.themeId.value = 'default';
      await pumpScreen(tester, const Size(1280, 800));
      const green = Color(0xFF00C853), amber = Color(0xFFFFAB00);
      const red = Color(0xFFD50000), dark = Color(0xFF101010);
      CardDisc discOf(String name) => tester.widget<CardDisc>(
        find.descendant(
          of: find.ancestor(
            of: find.text(name),
            matching: find.byType(DashboardCardView),
          ),
          matching: find.byType(CardDisc),
        ),
      );
      expect(cardFillOf(tester, 'Window'), green);
      // No rule gives the window an icon color: muted while closed.
      expect(discOf('Window').active, isFalse);
      // The door is closed: the rule's green shows on its icon, though the
      // door is off, over the card's own background.
      expect(cardFillOf(tester, 'Door'), dark);
      expect(discOf('Door').color, green);
      expect(discOf('Door').active, isTrue);

      // The colors follow the state.
      setState('binary_sensor.window', 'on');
      setState('binary_sensor.door', 'on');
      await tester.pump();
      expect(cardFillOf(tester, 'Window'), amber);
      // No rule is met for the open door: its own blue, lit as it is on.
      expect(discOf('Door').color, const Color(0xFF2196F3));
      expect(cardFillOf(tester, 'Door'), dark);

      setState('binary_sensor.window', 'unavailable');
      await tester.pump();
      expect(cardFillOf(tester, 'Window'), red);
      expect(discOf('Window').color, const Color(0xFFFFFFFF));
      expect(discOf('Window').active, isTrue);
      // The door's rule about the window is met too.
      expect(cardFillOf(tester, 'Door'), red);

      // A state none of them names leaves the card as the skin draws it.
      setState('binary_sensor.window', 'unknown');
      await tester.pump();
      final plain = DashboardTheme.of(
        tester.element(find.byType(NativeDashboardScreen)),
        id: 'default',
      );
      expect(cardFillOf(tester, 'Window'), plain.card);
      expect(cardFillOf(tester, 'Door'), dark);
      expect(tester.takeException(), isNull);
    });

    testWidgets('color rules color each row of a card of rows by its own '
        'entity (issue #1813)', (tester) async {
      final doc = officeDoc();
      final view = (doc['views'] as List).first as Map;
      final rules = [
        ...windowRules(),
        {
          'conditions': [
            {'condition': 'state', 'state': 'off'},
          ],
          'color': '#00c853',
        },
      ];
      view['header'] = {
        'cards': [
          {
            'type': 'badges',
            'show_state': false,
            'background_color': '#102040',
            'entities': [
              {'entity': 'binary_sensor.window', 'name': 'Window'},
              {'entity': 'binary_sensor.door', 'name': 'Door'},
              {'entity': 'cover.office_curtains', 'name': 'Curtains'},
            ],
            'color_rules': rules,
          },
        ],
      };
      ((view['sections'] as List).first as Map)['cards'] = [
        {
          'type': 'entities',
          'entities': [
            {'entity': 'binary_sensor.window', 'name': 'Window row'},
            {'entity': 'binary_sensor.door', 'name': 'Door row'},
          ],
          'color_rules': rules,
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      seedStates();
      setState('binary_sensor.window', 'off');
      setState('binary_sensor.door', 'on');
      manager.themeId.value = 'default';
      await pumpScreen(tester, const Size(1280, 800));
      const green = Color(0xFF00C853), amber = Color(0xFFFFAB00);
      const navy = Color(0xFF102040);
      Color iconOf(String name, Type row) => tester
          .widget<MdiIcon>(
            find
                .descendant(
                  of: find
                      .ancestor(of: find.text(name), matching: find.byType(row))
                      .first,
                  matching: find.byType(MdiIcon),
                )
                .first,
          )
          .color!;
      // Each badge by its own entity, and the card's own color where no
      // rule is met: the curtains are open, which no rule names.
      expect(cardFillOf(tester, 'Window'), green);
      expect(cardFillOf(tester, 'Door'), amber);
      expect(cardFillOf(tester, 'Curtains'), navy);
      // The closed window's icon wears the rule's green though it is off.
      expect(iconOf('Window', InkWell), green);
      expect(iconOf('Window row', InkWell), green);
      expect(iconOf('Door row', InkWell), isNot(green));

      setState('binary_sensor.door', 'off');
      setState('binary_sensor.window', 'on');
      await tester.pump();
      expect(cardFillOf(tester, 'Window'), amber);
      expect(cardFillOf(tester, 'Door'), green);
      expect(iconOf('Door row', InkWell), green);
      expect(iconOf('Window row', InkWell), isNot(green));

      // On Wood a badge of a color is a small panel stained with it, and
      // its words read on the stain.
      manager.themeId.value = 'wood';
      await pumpScreen(tester, const Size(1280, 800));
      Color? stainOf(String name) => tester
          .widgetList<WoodBody>(
            find.ancestor(of: find.text(name), matching: find.byType(WoodBody)),
          )
          .firstOrNull
          ?.stain;
      expect(stainOf('Window'), amber);
      expect(stainOf('Door'), green);
      final ink = tester.widget<Text>(find.text('Window')).style!.color!;
      expect(ink.computeLuminance(), lessThan(.2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a color rule gives a card and each row of a card of rows '
        'its icon by state', (tester) async {
      final doc = officeDoc();
      final view = (doc['views'] as List).first as Map;
      const shut = 'mdi:window-closed-variant',
          open = 'mdi:window-open-variant';
      // An icon while closed, an icon and a color while open, and nothing
      // for another state.
      final rules = [
        {
          'conditions': [
            {'condition': 'state', 'state': 'off'},
          ],
          'icon': shut,
        },
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'icon': open,
          'color': '#ffab00',
        },
      ];
      final rows = [
        {'entity': 'binary_sensor.window', 'name': 'Window'},
        // An icon of its own, which shows while no rule is met.
        {'entity': 'binary_sensor.door', 'name': 'Door', 'icon': 'mdi:door'},
      ];
      List<Object?> named(String suffix) => [
        for (final r in rows) {...r, 'name': '${r['name']} $suffix'},
      ];
      view['header'] = {
        'cards': [
          {
            'type': 'badges',
            'show_state': false,
            'entities': [
              ...named('badge'),
              // Its own rule first, then the card's.
              {
                'entity': 'binary_sensor.door',
                'name': 'Own badge',
                'color_rules': [
                  {
                    'conditions': [
                      {'condition': 'state', 'state': 'on'},
                    ],
                    'icon': 'mdi:door-open',
                  },
                ],
              },
            ],
            'color_rules': rules,
          },
        ],
      };
      ((view['sections'] as List).first as Map)['cards'] = [
        {
          'type': 'tile',
          'entity': 'binary_sensor.window',
          'name': 'Window tile',
          'icon': 'mdi:window-maximize',
          'color_rules': rules,
        },
        {
          'type': 'button',
          'entity': 'binary_sensor.door',
          'name': 'Door button',
          'color_rules': rules,
        },
        {
          'type': 'light',
          'entity': 'light.office_cove_lights',
          'name': 'Cove',
          'color_rules': [
            {
              'conditions': [
                {
                  'condition': 'state',
                  'entity': 'binary_sensor.window',
                  'state': 'on',
                },
              ],
              'icon': 'mdi:lightbulb-alert',
            },
          ],
        },
        {'type': 'entities', 'entities': named('row'), 'color_rules': rules},
        {'type': 'glance', 'entities': named('glance'), 'color_rules': rules},
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      seedStates();
      setState('binary_sensor.window', 'off');
      setState('binary_sensor.door', 'unknown');
      manager.themeId.value = 'default';
      await pumpScreen(tester, const Size(1280, 800));
      // The icons drawn in the card, the row or the badge named [name].
      List<String> iconsOf(String name, [Type within = InkWell]) => [
        for (final i in tester.widgetList<MdiIcon>(
          find.descendant(
            of: find
                .ancestor(of: find.text(name), matching: find.byType(within))
                .first,
            matching: find.byType(MdiIcon),
          ),
        ))
          i.name,
      ];
      // The window is closed: the rule's icon in place of the tile's own.
      expect(iconsOf('Window tile', DashboardCardView), contains(shut));
      expect(
        iconsOf('Window tile', DashboardCardView),
        isNot(contains('mdi:window-maximize')),
      );
      // No rule names the door's state: the button draws the entity's.
      expect(iconsOf('Door button', DashboardCardView), isNot(contains(shut)));
      expect(iconsOf('Door button', DashboardCardView), isNot(contains(open)));
      expect(
        iconsOf('Cove', DashboardCardView),
        isNot(contains('mdi:lightbulb-alert')),
      );
      // Each row by its own entity, and a row's own icon while no rule is
      // met.
      for (final kind in ['row', 'glance', 'badge']) {
        expect(iconsOf('Window $kind'), [shut], reason: kind);
        expect(iconsOf('Door $kind'), ['mdi:door'], reason: kind);
      }
      expect(iconsOf('Own badge'), isNot(contains('mdi:door-open')));

      // The icons follow the state.
      setState('binary_sensor.window', 'on');
      setState('binary_sensor.door', 'on');
      await tester.pump();
      expect(iconsOf('Window tile', DashboardCardView), contains(open));
      expect(iconsOf('Door button', DashboardCardView), contains(open));
      // A rule about another entity, on a card with no icon color to rule.
      expect(
        iconsOf('Cove', DashboardCardView),
        contains('mdi:lightbulb-alert'),
      );
      for (final kind in ['row', 'glance', 'badge']) {
        expect(iconsOf('Window $kind'), [open], reason: kind);
        // The rule's icon over the row's own.
        expect(iconsOf('Door $kind'), [open], reason: kind);
      }
      // A badge's own rule before its card's.
      expect(iconsOf('Own badge'), ['mdi:door-open']);

      setState('binary_sensor.door', 'off');
      await tester.pump();
      expect(iconsOf('Door button', DashboardCardView), contains(shut));
      // The badge's own rule is not met: the card's gives the icon.
      expect(iconsOf('Own badge'), [shut]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a color rule can name a color of the skin, on a card and '
        'on a row (issue #1881)', (tester) async {
      final doc = officeDoc();
      final view = (doc['views'] as List).first as Map;
      // On reads as off and off wears the skin's text color.
      final rules = [
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'color': 'disabled',
        },
        {
          'conditions': [
            {'condition': 'state', 'state': 'off'},
          ],
          'color': 'text',
        },
      ];
      ((view['sections'] as List).first as Map)['cards'] = [
        {
          'type': 'tile',
          'entity': 'binary_sensor.window',
          'name': 'Window',
          'color_rules': rules,
        },
        {
          'type': 'entities',
          'entities': [
            {'entity': 'binary_sensor.window', 'name': 'Window row'},
          ],
          'color_rules': [rules.first],
        },
        {
          'type': 'entities',
          'entities': [
            {
              'entity': 'binary_sensor.door',
              'name': 'Door row',
              'color': 'primary',
            },
          ],
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      seedStates();
      setState('binary_sensor.window', 'on');
      setState('binary_sensor.door', 'off');
      Color iconOf(String name, [Type within = InkWell]) => tester
          .widget<MdiIcon>(
            find
                .descendant(
                  of: find
                      .ancestor(
                        of: find.text(name),
                        matching: find.byType(within),
                      )
                      .first,
                  matching: find.byType(MdiIcon),
                )
                .first,
          )
          .color!;
      for (final id in ['default', 'wood']) {
        manager.themeId.value = id;
        setState('binary_sensor.window', 'on');
        setState('binary_sensor.door', 'off');
        await pumpScreen(tester, const Size(1280, 800));
        final t = DashboardTheme.of(
          tester.element(find.text('Window row')),
          id: id,
        );
        // The window is open and looks off: the tile's icon as an off
        // tile's, the row's as the off rows around it.
        expect(
          iconOf('Window', DashboardCardView),
          t.inactive ?? t.muted,
          reason: id,
        );
        expect(iconOf('Window row'), t.muted, reason: id);
        // A row's own color waits for its entity to be on, a skin's too.
        expect(iconOf('Door row'), t.muted, reason: id);

        setState('binary_sensor.window', 'off');
        setState('binary_sensor.door', 'on');
        await tester.pump();
        expect(iconOf('Window', DashboardCardView), t.text, reason: id);
        expect(iconOf('Door row'), t.primary, reason: id);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('Colors and icons by state adds a color or an icon under '
        'the state the card\'s entity has', (tester) async {
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      await tester.tapAt(tester.getCenter(find.text('Cove')));
      await tester.pump();
      await tester.tap(find.byTooltip('Card settings'));
      await tester.pumpAndSettle();
      // A tile draws its entity's icon, so its rules give an icon too.
      expect(find.text('Colors by state'), findsNothing);
      await tester.ensureVisible(find.text('Colors and icons by state'));
      await tester.tap(find.text('Colors and icons by state'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'The first color and the first icon whose conditions are met show.',
        ),
        findsOneWidget,
      );
      CardAt at() => manager.editor.value!.selected!;
      Map<String, Object?> config() => manager
          .editor
          .value!
          .dashboard
          .views
          .single
          .sections[at().section]
          .cards[at().card]
          .config;
      expect(find.text('Add color'), findsNothing);
      await tester.ensureVisible(find.text('Add color or icon'));
      await tester.tap(find.text('Add color or icon'));
      await tester.pumpAndSettle();
      // The cove lights are on.
      expect(config()['color_rules'], [
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
        },
      ]);
      // The icon and the colors a tile's rule can give, and a condition
      // about the card's own entity until it names another.
      final panel = find.byType(CardSettingsPanel);
      final iconField = find.descendant(
        of: panel,
        matching: find.byType(IconField),
      );
      expect(iconField, findsOneWidget);
      // No icon yet: the card's own shows.
      expect(
        find.descendant(of: iconField, matching: find.text('Default')),
        findsOneWidget,
      );
      // An icon picked goes on the rule, and taken away leaves it as it
      // was.
      tester.widget<IconField>(iconField).onChanged('mdi:lightbulb-on');
      await tester.pumpAndSettle();
      expect(config()['color_rules'], [
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'icon': 'mdi:lightbulb-on',
        },
      ]);
      tester.widget<IconField>(iconField).onChanged(null);
      await tester.pumpAndSettle();
      expect((config()['color_rules'] as List).single, {
        'conditions': [
          {'condition': 'state', 'state': 'on'},
        ],
      });
      expect(
        find.descendant(of: panel, matching: find.text('Icon color')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.text('Background color')),
        findsOneWidget,
      );
      expect(find.text("The card's entity"), findsOneWidget);
      // The rule's own Remove, over its condition's, leaves no list behind.
      final remove = find.descendant(
        of: panel,
        matching: find.byTooltip('Remove'),
      );
      expect(remove, findsNWidgets(2));
      await tester.ensureVisible(remove.first);
      await tester.tap(remove.first);
      await tester.pumpAndSettle();
      expect(config().containsKey('color_rules'), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Digital clock and a Clock and weather card hide parts', (
      tester,
    ) async {
      final doc = officeDoc();
      final view = (doc['views'] as List).first as Map;
      ((view['sections'] as List).first as Map)['cards'] = [
        {
          'type': 'clock',
          'title': 'Kitchen time',
          'show_date': true,
          'time_format': '24',
        },
        {
          'type': 'clock-weather',
          'entity': 'weather.home',
          'hide_clock': true,
          'hide_forecast_section': true,
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      seedStates();
      manager.entities.applyCompressed({
        'a': {
          'weather.home': {
            's': 'rainy',
            'a': {'temperature': 21.4, 'temperature_unit': '°C'},
          },
        },
      });
      await pumpScreen(tester, const Size(1280, 800));
      expect(find.text('Kitchen time'), findsOneWidget);
      expect(
        find.textContaining(DateFormat('HH:mm').format(DateTime.now())),
        findsWidgets,
      );
      // With its clock hidden, the weather card shows the temperature now
      // in its place, and no days ahead.
      expect(find.text('21°C'), findsOneWidget);
      // Sizes follow what they show.
      final m = DashboardMetrics.of(ScreenClass.regular);
      DashboardCard card(Map<String, Object?> c) =>
          DashboardCard.fromJson({'type': 'clock', ...c}, 'c/0');
      expect(
        clockHeight(card({'clock_size': 'large'}), m),
        greaterThan(clockHeight(card({}), m)),
      );
      expect(
        clockHeight(card({'show_date': true}), m),
        greaterThan(clockHeight(card({}), m)),
      );
      DashboardCard weather(Map<String, Object?> c) =>
          DashboardCard.fromJson({'type': 'clock-weather', ...c}, 'w/0');
      final all = clockWeatherHeight(weather({}), m);
      expect(
        clockWeatherHeight(weather({'hide_forecast_section': true}), m),
        lessThan(all),
      );
      expect(
        clockWeatherHeight(
          weather({'hide_clock': true, 'hide_weather': true}),
          m,
        ),
        lessThan(all),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Mini media player plays, pauses and opens the library', (
      tester,
    ) async {
      final media = _FakeMedia();
      manager.media = media;
      final opened = <Map<String, Object?>>[];
      manager.runKioskAction = (a) async {
        opened.add(a);
        return const CommandResult.ok();
      };
      final doc = officeDoc();
      final view = (doc['views'] as List).first as Map;
      ((view['sections'] as List).first as Map)['cards'] = [
        {'type': 'mini-media-player'},
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      seedStates();
      await pumpScreen(tester, const Size(1280, 800));
      // Nothing playing yet, and the way into the library.
      expect(find.text('Nothing playing'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Music Library'));
      await tester.pump();
      expect(opened.single['type'], 'music_library');
      media.nowPlaying.value = {
        'title': 'Teardrop',
        'artist': 'Massive Attack',
        'album': 'Mezzanine',
        'playing': true,
        'durationMs': 330000,
        'positionMs': 60000,
        'receivedAt': DateTime.now().millisecondsSinceEpoch,
      };
      await tester.pump();
      expect(find.text('Teardrop'), findsOneWidget);
      expect(find.text('Massive Attack · Mezzanine'), findsOneWidget);
      expect(find.text('Living room'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Pause'));
      await tester.tap(find.bySemanticsLabel('Next track'));
      await tester.pump();
      expect(media.commands, ['pause', 'next']);
      // The volume where the player takes one, and the speaker beside it
      // mutes and unmutes.
      expect(find.bySemanticsLabel('Volume'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Mute'));
      await tester.pump();
      expect(media.muted, isTrue);
      expect(find.bySemanticsLabel('Unmute'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Unmute'));
      await tester.pump();
      expect(media.muted, isFalse);
      media.nowPlaying.value = null;
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Mini media player runs an action of its own anywhere but '
        'its controls', (tester) async {
      final media = _FakeMedia();
      manager.media = media;
      final opened = <Object?>[];
      manager.runKioskAction = (a) async {
        opened.add(a['type']);
        return const CommandResult.ok();
      };
      Future<Rect> show(Map<String, Object> card) async {
        final doc = officeDoc();
        final view = (doc['views'] as List).first as Map;
        ((view['sections'] as List).first as Map)['cards'] = [
          <String, Object>{
            'type': 'mini-media-player',
            'show_library': false,
            ...card,
          },
        ];
        await tester.runAsync(() => manager.put(doc));
        manager.open('office');
        seedStates();
        await pumpScreen(tester, const Size(1280, 800));
        return tester.getRect(find.byType(MiniMediaPlayerCard));
      }

      void plays() => media.nowPlaying.value = {
        'title': 'Teardrop',
        'playing': true,
        'supportedCommands': ['pause'],
      };
      const library = {
        'action': 'navigate',
        'navigation_path': 'ks://music-library',
      };

      // By default the track opens Now Playing, a long press too, and the
      // card's edge does nothing. Nothing playing, neither does the track.
      var card = await show(const {});
      await tester.tap(find.text('Nothing playing'));
      expect(media.nowPlayingShown, 0);
      plays();
      await tester.pump();
      await tester.tap(find.text('Teardrop'));
      await tester.longPress(find.text('Teardrop'));
      expect(media.nowPlayingShown, 2);
      await tester.tapAt(card.topLeft + const Offset(40, 5));
      expect(media.nowPlayingShown, 2);

      // Its own runs with nothing playing, and on the card's edges too.
      media.nowPlaying.value = null;
      card = await show(const {'tap_action': library});
      await tester.tap(
        find.text('Nothing playing'),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(opened, ['music_library']);
      plays();
      await tester.pump();
      await tester.tap(
        find.text('Teardrop'),
        warnIfMissed: false,
      );
      await tester.tapAt(card.topLeft + const Offset(40, 5));
      await tester.tapAt(card.bottomLeft + const Offset(40, -1));
      await tester.pump();
      expect(opened, List.filled(4, 'music_library'));
      expect(media.nowPlayingShown, 2);
      // The controls keep their taps, one with nothing to do included.
      await tester.tap(find.bySemanticsLabel('Pause'));
      await tester.tap(find.bySemanticsLabel('Next track'));
      await tester.tap(find.bySemanticsLabel('Mute'));
      await tester.tap(find.bySemanticsLabel('Volume'));
      await tester.pump();
      expect(media.commands, ['pause']);
      expect(media.muted, isTrue);
      expect(media.volumes, hasLength(1));
      expect(opened, hasLength(4));

      // A hold of its own leaves the tap as it was.
      card = await show(const {'hold_action': library});
      await tester.longPress(
        find.text('Teardrop'),
        warnIfMissed: false,
      );
      await tester.longPressAt(card.topLeft + const Offset(40, 5));
      await tester.pump();
      expect(opened, hasLength(6));
      await tester.tap(
        find.text('Teardrop'),
        warnIfMissed: false,
      );
      expect(media.nowPlayingShown, 3);

      // Nothing turns the tap off.
      await show(const {
        'tap_action': {'action': 'none'},
      });
      await tester.tap(
        find.text('Teardrop'),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(media.nowPlayingShown, 3);
      expect(opened, hasLength(6));

      // A Home Assistant media player opens its more info on a hold.
      await show(const {'entity': 'media_player.den', 'tap_action': library});
      await tester.tap(find.byType(MiniMediaPlayerCard).first);
      await tester.longPress(
        find.text('Nothing playing'),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(manager.moreInfo.value, 'media_player.den');
      manager.closeMoreInfo();
      // Let the volume settle.
      await tester.pumpAndSettle(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Mini media player shows a Home Assistant media player', (
      tester,
    ) async {
      final media = _FakeMedia();
      manager.media = media;
      media.nowPlaying.value = {'title': 'On the kiosk', 'playing': true};
      final doc = officeDoc();
      final view = (doc['views'] as List).first as Map;
      ((view['sections'] as List).first as Map)['cards'] = [
        {'type': 'mini-media-player', 'entity': 'media_player.den'},
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      seedStates();
      // Pause, volume set, mute, previous and next, and play.
      Map<String, Object?> den(String state, {bool mute = true}) => {
        's': state,
        'a': {
          'friendly_name': 'Den speaker',
          'supported_features': 1 | 4 | (mute ? 8 : 0) | 16 | 32 | 16384,
          'media_title': 'Teardrop',
          'media_artist': 'Massive Attack',
          'volume_level': .3,
          'is_volume_muted': false,
        },
      };
      manager.entities.applyCompressed({
        'a': {'media_player.den': den('playing')},
      });
      await pumpScreen(tester, const Size(1280, 800));
      // The entity's track, not the kiosk's, and no way into the library.
      expect(find.text('Teardrop'), findsOneWidget);
      expect(find.text('On the kiosk'), findsNothing);
      expect(find.text('Den speaker'), findsOneWidget);
      expect(find.bySemanticsLabel('Music Library'), findsNothing);
      await tester.tap(find.bySemanticsLabel('Pause'));
      await tester.tap(find.bySemanticsLabel('Next track'));
      await tester.tap(find.bySemanticsLabel('Mute'));
      await tester.pump();
      expect(media.commands, isEmpty);
      expect(socket.calls, [
        'media_player.media_pause media_player.den',
        'media_player.media_next_track media_player.den',
        'media_player.volume_mute media_player.den {is_volume_muted: true}',
      ]);
      // A tap on the track opens its more info.
      await tester.tap(find.text('Teardrop'));
      await tester.pump();
      expect(manager.moreInfo.value, 'media_player.den');
      manager.closeMoreInfo();
      // A player that cannot mute keeps its volume and loses the button.
      manager.entities.applyCompressed({
        'a': {'media_player.den': den('paused', mute: false)},
      });
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Play'), findsOneWidget);
      expect(find.bySemanticsLabel('Volume'), findsOneWidget);
      expect(find.bySemanticsLabel('Mute'), findsNothing);
      // Playing with no title, it goes by its app's name. Idle, it does
      // not, as nothing plays.
      Map<String, Object?> app(String state) => {
        's': state,
        'a': {
          'friendly_name': 'Den speaker',
          'supported_features': 1 | 16384,
          'app_name': 'Spotify',
        },
      };
      manager.entities.applyCompressed({
        'a': {'media_player.den': app('playing')},
      });
      await tester.pump();
      expect(find.text('Spotify'), findsOneWidget);
      expect(find.bySemanticsLabel('Pause'), findsOneWidget);
      manager.entities.applyCompressed({
        'a': {'media_player.den': app('idle')},
      });
      await tester.pump();
      expect(find.text('Spotify'), findsNothing);
      expect(find.text('Nothing playing'), findsOneWidget);
      // Idle with no track, as a Sonos is a while after a station stops,
      // it still takes play and its volume, and nothing else.
      manager.entities.applyCompressed({
        'a': {
          'media_player.den': {
            's': 'idle',
            'a': {
              'friendly_name': 'Den speaker',
              'supported_features': 1 | 4 | 8 | 16 | 32 | 16384,
              'volume_level': .5,
              'is_volume_muted': true,
            },
          },
        },
      });
      await tester.pump();
      expect(find.text('Nothing playing'), findsOneWidget);
      expect(find.bySemanticsLabel('Volume'), findsOneWidget);
      expect(tester.getSemantics(find.bySemanticsLabel('Volume')).value, '50%');
      socket.calls.clear();
      await tester.tap(find.bySemanticsLabel('Next track'));
      await tester.tap(find.bySemanticsLabel('Play'));
      await tester.tap(find.bySemanticsLabel('Unmute'));
      await tester.pump();
      expect(socket.calls, [
        'media_player.media_play media_player.den',
        'media_player.volume_mute media_player.den {is_volume_muted: false}',
      ]);
      // Idle with its track still there, as a Music Assistant player is a
      // while after a pause, it keeps the track and play starts it again.
      manager.entities.applyCompressed({
        'a': {'media_player.den': den('idle')},
      });
      await tester.pump();
      expect(find.text('Teardrop'), findsOneWidget);
      expect(find.text('Nothing playing'), findsNothing);
      socket.calls.clear();
      await tester.tap(find.bySemanticsLabel('Play'));
      await tester.pump();
      expect(socket.calls, ['media_player.media_play media_player.den']);
      // Off, it says nothing plays and takes no play.
      manager.entities.applyCompressed({
        'a': {
          'media_player.den': {
            's': 'off',
            'a': {
              'friendly_name': 'Den speaker',
              'supported_features': 1 | 4 | 16384,
              'volume_level': .5,
            },
          },
        },
      });
      await tester.pump();
      expect(find.text('Nothing playing'), findsOneWidget);
      expect(find.bySemanticsLabel('Volume'), findsNothing);
      socket.calls.clear();
      await tester.tap(find.bySemanticsLabel('Play'));
      await tester.pump();
      expect(socket.calls, isEmpty);
      // None of these players can be turned on or off, so no power button.
      expect(find.bySemanticsLabel('Turn on'), findsNothing);
      expect(find.bySemanticsLabel('Turn off'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Mini media player turns a Home Assistant media player on '
        'and off', (tester) async {
      manager.media = _FakeMedia();
      Future<void> show(Map<String, Object> card) async {
        final doc = officeDoc();
        final view = (doc['views'] as List).first as Map;
        ((view['sections'] as List).first as Map)['cards'] = [
          <String, Object>{'type': 'mini-media-player', ...card},
        ];
        await tester.runAsync(() => manager.put(doc));
      }

      // Turn on 128 and turn off 256, with pause and play.
      void tv(String state, {int power = 128 | 256}) =>
          manager.entities.applyCompressed({
            'a': {
              'media_player.den': {
                's': state,
                'a': {
                  'friendly_name': 'Den TV',
                  'supported_features': 1 | 16384 | power,
                  if (state == 'playing') 'media_title': 'Teardrop',
                },
              },
            },
          });
      await show({'entity': 'media_player.den'});
      expect(manager.open('office'), isTrue);
      seedStates();
      tv('off');
      await pumpScreen(tester, const Size(1280, 800));
      // Off, the button turns it on, in the top right corner of the card.
      expect(find.text('Nothing playing'), findsOneWidget);
      final card = tester.getRect(find.byType(MiniMediaPlayerCard));
      final button = tester.getRect(find.bySemanticsLabel('Turn on'));
      final words = tester.getRect(find.text('Nothing playing'));
      expect(button.left, greaterThan(words.right));
      expect(card.right - button.right, closeTo(button.top - card.top, .5));
      expect(button.center.dy, lessThan(card.center.dy));
      await tester.tap(find.bySemanticsLabel('Turn on'));
      await tester.pump();
      expect(socket.calls, ['media_player.turn_on media_player.den']);
      // On, it turns it off. A tap on it does not open the more info.
      tv('playing');
      await tester.pump();
      socket.calls.clear();
      await tester.tap(find.bySemanticsLabel('Turn off'));
      await tester.pump();
      expect(socket.calls, ['media_player.turn_off media_player.den']);
      expect(manager.moreInfo.value, isNull);
      // In standby it turns on again.
      tv('standby');
      await tester.pump();
      expect(find.bySemanticsLabel('Turn on'), findsOneWidget);
      // A player that only turns off keeps the button while it is off,
      // with nothing to tap.
      tv('off', power: 256);
      await tester.pump();
      socket.calls.clear();
      await tester.tap(find.bySemanticsLabel('Turn on'));
      await tester.pump();
      expect(socket.calls, isEmpty);
      // Power button off in the card's settings, the card has none.
      tv('playing');
      await show({'entity': 'media_player.den', 'show_power': false});
      await pumpScreen(tester, const Size(1280, 800));
      expect(find.text('Teardrop'), findsOneWidget);
      expect(find.bySemanticsLabel('Turn off'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a Markdown card shows what Home Assistant renders and sizes to it',
      (tester) async {
        final doc = officeDoc();
        final view = (doc['views'] as List).first as Map;
        ((view['sections'] as List).first as Map)['cards'] = [
          {
            'type': 'markdown',
            'title': 'Today',
            'content': "Lights are {{ states('light.office_cove_lights') }}",
          },
          // Plain words need no Home Assistant.
          {'type': 'markdown', 'content': 'Just **words**', 'text_only': true},
        ];
        await tester.runAsync(() => manager.put(doc));
        expect(manager.open('office'), isTrue);
        await pumpScreen(tester, const Size(1280, 800));
        expect(socket.templates.keys, [
          "Lights are {{ states('light.office_cove_lights') }}",
        ]);
        expect(find.text('Today'), findsOneWidget);
        bool shows(String words) => find
            .byWidgetPredicate(
              (w) => w is RichText && w.text.toPlainText().contains(words),
            )
            .evaluate()
            .isNotEmpty;
        expect(shows('Just words'), isTrue);
        final before = tester.getSize(find.byType(MarkdownCard).first).height;
        socket.templates.values.single.$1({
          'result': 'Lights are **on**\n\n- Desk\n- Cove\n- Shelf\n- Floor',
        });
        await tester.pump();
        await tester.pump();
        expect(shows('Lights are on'), isTrue);
        expect(shows('Shelf'), isTrue);
        // Measured once drawn: the card grew to its lines.
        final after = tester.getSize(find.byType(MarkdownCard).first).height;
        expect(after, greaterThan(before));
        // An error leaves the last text, and says nothing out of edit mode.
        socket.templates.values.single.$1({
          'error': "UndefinedError: 'x' is undefined",
          'level': 'ERROR',
        });
        await tester.pump();
        expect(shows('Lights are on'), isTrue);
        expect(find.textContaining('UndefinedError'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a Markdown card with a refresh interval asks again for a '
        'template that reads the time', (tester) async {
      const clock = "{{ (as_timestamp(now()) % 60) | int }} s";
      const lights = "{{ states('light.office_cove_lights') }}";
      final doc = officeDoc();
      final view = (doc['views'] as List).first as Map;
      ((view['sections'] as List).first as Map)['cards'] = [
        {'type': 'markdown', 'content': clock, 'refresh_interval': 5},
        {'type': 'markdown', 'content': lights, 'refresh_interval': 5},
        // A template that reads the time on a card with no interval is
        // left to Home Assistant.
        {'type': 'markdown', 'content': '$clock '},
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      socket.connected.value = true;
      addTearDown(() => socket.connected.value = false);
      await pumpScreen(tester, const Size(1280, 800));
      expect(socket.templateAsks, [clock, lights, '$clock ']);
      bool shows(String words) => find
          .byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText().contains(words),
          )
          .evaluate()
          .isNotEmpty;
      // Home Assistant says with each result whether the template reads
      // the time.
      socket.templates[clock]!.$1({
        'result': '12 s',
        'listeners': {
          'all': false,
          'domains': [],
          'entities': [],
          'time': true,
        },
      });
      socket.templates['$clock ']!.$1({
        'result': '12 s',
        'listeners': {
          'all': false,
          'domains': [],
          'entities': [],
          'time': true,
        },
      });
      socket.templates[lights]!.$1({
        'result': 'on',
        'listeners': {
          'all': false,
          'domains': [],
          'entities': ['light.office_cove_lights'],
          'time': false,
        },
      });
      await tester.pump();
      expect(shows('12 s'), isTrue);
      // Not before the interval has passed.
      await tester.pump(const Duration(seconds: 4));
      expect(socket.templateAsks.length, 3);
      await tester.pump(const Duration(seconds: 1));
      // Only the clock template of the card with an interval: the new
      // subscription opens, then the one before it closes.
      expect(socket.templateAsks, [clock, lights, '$clock ', clock]);
      expect(socket.unsubscribed.length, 1);
      expect(socket.templates.containsKey(clock), isTrue);
      socket.templates[clock]!.$1({
        'result': '17 s',
        'listeners': {
          'all': false,
          'domains': [],
          'entities': [],
          'time': true,
        },
      });
      await tester.pump();
      expect(shows('17 s'), isTrue);
      await tester.pump(const Duration(seconds: 5));
      expect(socket.templateAsks.where((t) => t == clock).length, 3);
      // Nothing is asked while Home Assistant cannot be reached.
      socket.connected.value = false;
      await tester.pump(const Duration(seconds: 10));
      expect(socket.templateAsks.where((t) => t == clock).length, 3);
      socket.connected.value = true;
      // A card taken off the screen stops asking.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
      expect(socket.templateAsks.where((t) => t == clock).length, 3);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Template card draws its templates and opens more info', (
      tester,
    ) async {
      final doc = officeDoc();
      final view = (doc['views'] as List).first as Map;
      ((view['sections'] as List).first as Map)['cards'] = [
        {
          'type': 'template',
          'entity': 'light.office_cove_lights',
          'icon': 'mdi:sofa',
          'icon_color': "{{ 'amber' if is_state(entity, 'on') else 'grey' }}",
          'primary': 'Cove',
          'secondary': "{{ states(entity) }}",
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      seedStates();
      await pumpScreen(tester, const Size(1280, 800));
      expect(socket.templates.length, 2);
      expect(find.text('Cove'), findsOneWidget);
      socket.templates["{{ states(entity) }}"]!.$1({'result': 'on'});
      socket.templates["{{ 'amber' if is_state(entity, 'on') else 'grey' }}"]!
          .$1({'result': 'amber'});
      await tester.pump();
      expect(find.text('on'), findsOneWidget);
      await tester.tap(find.text('Cove'));
      await tester.pump();
      expect(manager.moreInfo.value, 'light.office_cove_lights');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a dock with a Navigation card switches views', (tester) async {
      final doc = officeDoc();
      (doc['views'] as List).add({
        'path': 'second',
        'title': 'Second',
        'icon': 'mdi:sofa',
        'sections': <Object?>[],
      });
      doc['docks'] = [
        {
          'id': 'k1',
          'edge': 'left',
          'cards': [
            {'type': 'navigation'},
          ],
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      await pumpScreen(tester, const Size(1280, 800));
      // The dock runs down the left edge and the view starts after it.
      final office = tester.getRect(find.text('Office').first);
      expect(office.left, lessThan(100));
      expect(tester.getRect(find.text('Lights')).left, greaterThan(100));
      await tester.tap(find.text('Second'));
      await tester.pump();
      expect(manager.viewPath.value, 'second');
      expect(find.text('Lights'), findsNothing);
      // On a phone the dock moves to the bottom.
      await pumpScreen(tester, const Size(390, 844));
      expect(tester.getRect(find.text('Second')).top, greaterThan(700));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long view name wraps in a Navigation rail at full size', (
      tester,
    ) async {
      final doc = officeDoc();
      (doc['views'] as List).add({
        'path': 'garden',
        'title': 'Lawn and garden',
        'icon': 'mdi:flower',
        'sections': <Object?>[],
      });
      doc['docks'] = [
        {
          'id': 'k1',
          'edge': 'left',
          'cards': [
            {'type': 'navigation'},
          ],
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      await pumpScreen(tester, const Size(1280, 800));
      // Nothing scales the button down: the name keeps the size of the
      // others and takes a second line.
      expect(
        find.byType(FittedBox).evaluate().where((e) {
          return find
              .descendant(
                of: find.byWidget(e.widget),
                matching: find.text('Lawn and garden'),
              )
              .evaluate()
              .isNotEmpty;
        }),
        isEmpty,
      );
      final long = tester.getRect(find.text('Lawn and garden'));
      final short = tester.getRect(find.text('Office').first);
      expect(long.height, greaterThan(short.height * 1.8));
      // The button below the long one is not overlapped.
      expect(tester.takeException(), isNull);
      // Along a bottom bar on a phone it fits too.
      await pumpScreen(tester, const Size(390, 844));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Navigation card draws its icons at the size it sets', (
      tester,
    ) async {
      final doc = officeDoc();
      doc['docks'] = [
        {
          'id': 'k1',
          'edge': 'left',
          'cards': [
            {'type': 'navigation', 'icon_size': 40},
          ],
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      await pumpScreen(tester, const Size(1280, 800));
      final icon = tester
          .widgetList<MdiIcon>(find.byType(MdiIcon))
          .firstWhere((i) => i.name == 'mdi:view-dashboard-outline');
      expect(icon.size, 40);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a word wider than a narrow rail stays whole', (tester) async {
      final doc = officeDoc();
      (doc['views'] as List).add({
        'path': 'fun',
        'title': 'Entertainment',
        'icon': 'mdi:television',
        'sections': <Object?>[],
      });
      doc['docks'] = [
        {
          'id': 'k1',
          'edge': 'left',
          'size': 60,
          'cards': [
            {'type': 'navigation'},
          ],
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      expect(manager.open('office'), isTrue);
      await pumpScreen(tester, const Size(787, 393));
      // One line, made smaller to fit, rather than broken in two.
      final word = tester.getRect(find.text('Entertainment'));
      final style = tester.widget<Text>(find.text('Entertainment')).style!;
      expect(
        word.height,
        lessThanOrEqualTo(style.fontSize! * style.height! + .5),
      );
      final rail = tester.getRect(
        find
            .ancestor(
              of: find.text('Entertainment'),
              matching: find.byType(InkWell),
            )
            .first,
      );
      expect(word.width, lessThanOrEqualTo(rail.width));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Notebook marks the view on screen with a highlighter', (
      tester,
    ) async {
      final doc = officeDoc();
      doc['docks'] = [
        {
          'id': 'k1',
          'edge': 'left',
          'cards': [
            {'type': 'navigation'},
          ],
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      manager.themeId.value = 'notebook';
      expect(manager.open('office'), isTrue);
      await pumpScreen(tester, const Size(1280, 800));
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is HighlighterPainter,
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('edit mode adds a dock and edits its cards', (tester) async {
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      // Add dock is in the bar's Add menu.
      await tester.tap(
        find.descendant(
          of: find.byType(DashboardEditBar),
          matching: find.byTooltip('Add'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add dock'));
      await tester.pumpAndSettle();
      final editor = manager.editor.value!;
      expect(editor.dashboard.docks.single.edge, 'left');
      expect(editor.dashboard.docks.single.cards.single.type, 'navigation');
      expect(editor.selectedDock, 0);
      // Its settings open: the edge, the width and the order note.
      expect(find.text('Edge'), findsOneWidget);
      expect(find.text('Move earlier'), findsOneWidget);
      // A tap on its card picks it, with the card toolbar.
      await tester.tap(find.byTooltip('Close').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Office').first);
      await tester.pump();
      expect(editor.selected, (view: 0, section: dockSection(0), card: 0));
      // Undo takes the dock away again.
      await tester.tap(find.byTooltip('Undo'));
      await tester.pump();
      expect(manager.editor.value!.dashboard.docks, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a stack opens its cards in the editor and goes back', (
      tester,
    ) async {
      final doc = officeDoc();
      final first = ((doc['views'] as List).first as Map)['sections'] as List;
      final cards = (first.first as Map)['cards'] as List;
      cards.add({
        'type': 'vertical-stack',
        'cards': [
          {'type': 'heading', 'heading': 'Inside'},
        ],
      });
      await tester.runAsync(() => manager.put(doc));
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      final editor = manager.editor.value!;
      editor.select((view: 0, section: 0, card: cards.length - 1));
      await tester.pump();
      await tester.tap(find.byTooltip('Card settings'));
      await tester.pumpAndSettle();
      expect(find.text('Show as one card'), findsOneWidget);
      await tester.tap(find.text('Cards').last);
      await tester.pumpAndSettle();
      // The stack's heading opens in the panel, its own text editable.
      await tester.tap(find.text('Heading · Inside'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Renamed');
      await tester.pump();
      Map<String, Object?> stack() {
        final views = manager.editor.value!.doc['views'] as List;
        final sections = (views.first as Map)['sections'] as List;
        return ((sections.first as Map)['cards'] as List).last
            as Map<String, Object?>;
      }

      expect(((stack()['cards'] as List).single as Map)['heading'], 'Renamed');
      // Back to the stack.
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      expect(find.text('Heading · Renamed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Mini graph sets its colors by value in the editor', (
      tester,
    ) async {
      final doc = officeDoc();
      final first = ((doc['views'] as List).first as Map)['sections'] as List;
      final cards = (first.first as Map)['cards'] as List;
      cards.add({
        'type': 'mini-graph',
        'entities': [
          {'entity': 'light.office_cove_lights'},
        ],
        'color_thresholds': [
          {'value': 0, 'color': '#95a5a6'},
          {'value': 2800, 'color': '#4caf50'},
        ],
      });
      await tester.runAsync(() => manager.put(doc));
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      final editor = manager.editor.value!;
      editor.select((view: 0, section: 0, card: cards.length - 1));
      await tester.pump();
      await tester.tap(find.byTooltip('Card settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Graph'));
      await tester.pumpAndSettle();
      expect(find.text('Colors by value'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '2800'), findsOneWidget);
      List thresholds() {
        final views = manager.editor.value!.doc['views'] as List;
        final sections = (views.first as Map)['sections'] as List;
        final cards = (sections.first as Map)['cards'] as List;
        return (cards.last as Map)['color_thresholds'] as List;
      }

      // A value typed in, then another color added above the highest.
      await tester.enterText(
        find.widgetWithText(TextFormField, '2800'),
        '3000',
      );
      await tester.pump();
      expect((thresholds()[1] as Map)['value'], 3000);
      await tester.ensureVisible(find.text('Add color'));
      await tester.pump();
      await tester.tap(find.text('Add color'));
      await tester.pumpAndSettle();
      expect(thresholds(), hasLength(3));
      expect((thresholds()[2] as Map)['value'], 3001);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Navigation card takes buttons of its own', (tester) async {
      final doc = officeDoc();
      doc['docks'] = [
        {
          'id': 'k1',
          'edge': 'left',
          'cards': [
            {'type': 'navigation'},
          ],
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      final editor = manager.editor.value!;
      editor.select((view: 0, section: dockSection(0), card: 0));
      await tester.pump();
      await tester.tap(find.byTooltip('Card settings'));
      await tester.pumpAndSettle();
      // The view's own button to begin with, then a link added to it.
      expect(find.text('Add button'), findsOneWidget);
      expect(find.text("Use the dashboard's views"), findsNothing);
      await tester.tap(find.text('Add button'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Office').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Link').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Calendar');
      await tester.enterText(find.byType(TextField).last, 'ks://calendar');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final buttons =
          (dockAt(manager.editor.value!.doc, 0)['cards'] as List).single as Map;
      expect(buttons['buttons'], [
        {
          'icon': 'mdi:view-dashboard-outline',
          'name': 'Office',
          'navigation_path': 'main',
        },
        {
          'icon': 'mdi:circle-outline',
          'name': 'Calendar',
          'navigation_path': 'ks://calendar',
        },
      ]);
      // Use the dashboard's views drops them again.
      await tester.tap(find.text("Use the dashboard's views"));
      await tester.pump();
      expect(
        ((dockAt(manager.editor.value!.doc, 0)['cards'] as List).single
            as Map)['buttons'],
        isNull,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets("a Navigation button's badge entities", (tester) async {
      const button = {
        'icon': 'mdi:lightbulb',
        'name': 'Lights',
        'navigation_path': 'main',
      };
      final doc = officeDoc();
      doc['docks'] = [
        {
          'id': 'k1',
          'edge': 'left',
          'cards': [
            {
              'type': 'navigation',
              'buttons': [
                {
                  ...button,
                  'badge_entities': ['light.badge_a', 'light.badge_b'],
                },
              ],
            },
          ],
        },
      ];
      await tester.runAsync(() => manager.put(doc));
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      manager.editor.value!.select((view: 0, section: dockSection(0), card: 0));
      await tester.pump();
      await tester.tap(find.byTooltip('Card settings'));
      await tester.pumpAndSettle();
      Object? saved() =>
          ((dockAt(manager.editor.value!.doc, 0)['cards'] as List).single
              as Map)['buttons'];
      Future<void> open() async {
        await tester.tap(find.widgetWithText(ListTile, 'Lights'));
        await tester.pumpAndSettle();
      }

      await open();
      expect(find.text('Badge entities'), findsOneWidget);
      expect(find.text('light.badge_a'), findsOneWidget);
      final remove = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byTooltip('Remove'),
      );
      await tester.ensureVisible(remove.first);
      await tester.tap(remove.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved(), [
        {
          ...button,
          'badge_entities': ['light.badge_b'],
        },
      ]);
      // The last one takes the badge with it.
      await open();
      await tester.ensureVisible(remove.first);
      await tester.tap(remove.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved(), [button]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long press drags a card into another section', (
      tester,
    ) async {
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      List<DashboardSection> shown() =>
          manager.editor.value!.dashboard.views.single.sections;
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Bright')),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      // Left of the Covers heading: the card lands before it.
      await gesture.moveTo(
        tester.getTopLeft(
              find
                  .ancestor(
                    of: find.text('Covers'),
                    matching: find.byType(DashboardCardView),
                  )
                  .first,
            ) +
            const Offset(8, 8),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(shown()[1].cards.first.config['name'], 'Bright');
      expect(shown()[0].cards.length, 2);
      expect(manager.editor.value!.selected, (view: 0, section: 1, card: 0));
      // Undo puts it back.
      await tester.tap(find.byTooltip('Undo'));
      await tester.pump();
      expect(shown()[0].cards[1].config['name'], 'Bright');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a settings panel lies over the dashboard, not beside it', (
      tester,
    ) async {
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      final before = tester.getSize(find.text('Cove').first);
      final lights = tester.getRect(
        find
            .ancestor(of: find.text('Bright'), matching: find.byType(CardShell))
            .first,
      );
      await tester.tapAt(tester.getCenter(find.text('Cove')));
      await tester.pump();
      await tester.tap(find.byTooltip('Card settings'));
      await tester.pumpAndSettle();
      // The cards keep their size with the panel open.
      expect(
        tester
            .getRect(
              find
                  .ancestor(
                    of: find.text('Bright'),
                    matching: find.byType(CardShell),
                  )
                  .first,
            )
            .width,
        lights.width,
      );
      expect(tester.getSize(find.text('Cove').first), before);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a picked card at the edge keeps its toolbar on screen', (
      tester,
    ) async {
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      // Bright is the first card of the left column.
      await tester.tapAt(tester.getCenter(find.text('Bright')));
      await tester.pump();
      final settings = tester.getRect(find.byTooltip('Card settings'));
      expect(settings.left, greaterThanOrEqualTo(0));
      expect(tester.getRect(find.byTooltip('Remove')).right, lessThan(1400));
      expect(tester.takeException(), isNull);
    });

    testWidgets('edit mode shows the header and footer to add cards to', (
      tester,
    ) async {
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      expect(find.text('Header'), findsOneWidget);
      expect(find.text('Footer'), findsOneWidget);
      // The first Add card slot is the header's.
      await tester.tap(find.text('Add card').first);
      await tester.pumpAndSettle();
      // The Layout chip narrows the picker to the Heading card.
      await tester.tap(find.text('Layout'));
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Heading'));
      await tester.pumpAndSettle();
      final view = manager.editor.value!.dashboard.views.single;
      expect(view.header!.cards.single.type, 'heading');
      expect(manager.editor.value!.selected?.section, headerSection);
      expect(tester.takeException(), isNull);
    });

    testWidgets('View settings sets column widths in numbers', (tester) async {
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      await tester.tap(find.byTooltip('View'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Layout'));
      await tester.pumpAndSettle();
      expect(find.text('50%'), findsNWidgets(2));
      // Column 1 one step wider takes it from column 2.
      Finder stepIn(String label, IconData icon) => find.descendant(
        of: find
            .ancestor(of: find.text(label), matching: find.byType(Row))
            .first,
        matching: find.byIcon(icon),
      );
      await tester.tap(stepIn('Column 1', Icons.add));
      await tester.pump();
      final widths = manager.editor.value!.dashboard.views.single.columnWidths;
      expect((widths[0] * 100).round(), 51);
      expect((widths[1] * 100).round(), 49);
      await tester.tap(find.text('Equal widths'));
      await tester.pump();
      expect(
        manager.editor.value!.dashboard.views.single.columnWidths.first,
        .5,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a number in the settings is typed in place', (tester) async {
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      await tester.tap(find.byTooltip('View'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Layout'));
      await tester.pumpAndSettle();
      List<int> widths() => [
        for (final w
            in manager.editor.value!.dashboard.views.single.columnWidths)
          (w * 100).round(),
      ];
      Finder valueIn(String label, String shown) => find.descendant(
        of: find
            .ancestor(of: find.text(label), matching: find.byType(Row))
            .first,
        matching: find.text(shown),
      );
      // No field until the number is tapped, then one holding the bare
      // number.
      final fields = find.byType(TextField).evaluate().length;
      await tester.tap(valueIn('Column 1', '50%'));
      await tester.pump();
      expect(find.byType(TextField).evaluate().length, fields + 1);
      final field = find.widgetWithText(TextField, '50');
      expect(field, findsOneWidget);
      // Nothing is saved while it is typed, and Done sets it.
      await tester.enterText(field, '7');
      await tester.pump();
      expect(widths(), [50, 50]);
      await tester.enterText(find.widgetWithText(TextField, '7'), '70');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(widths(), [70, 30]);
      expect(find.byType(TextField).evaluate().length, fields);
      expect(find.text('70%'), findsOneWidget);
      // More than its neighbor can give stops at what it can.
      await tester.tap(valueIn('Column 1', '70%'));
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, '70'), '99');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(widths(), [90, 10]);
      // A tap anywhere else sets it too, held to the row's least.
      await tester.tap(valueIn('Column 1', '90%'));
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, '90'), '3');
      await tester.tap(find.text('Column 2'));
      await tester.pump();
      expect(widths(), [10, 90]);
      // An empty field leaves the number as it was.
      await tester.tap(valueIn('Column 1', '10%'));
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, '10'), '');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(widths(), [10, 90]);
      expect(find.text('10%'), findsOneWidget);
      // Past the most a row takes gives the most.
      await tester.tap(valueIn('Max number of sections wide', '2'));
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, '2'), '9');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(manager.editor.value!.dashboard.views.single.maxColumns, 4);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the view menu adds a view and opens its settings', (
      tester,
    ) async {
      manager.edit('office');
      seedStates();
      await pumpEditor(tester);
      List<DashboardView> views() => manager.editor.value!.dashboard.views;
      // The view menu sits in the edit bar even with one view.
      await tester.tap(find.byTooltip('View'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add view'));
      await tester.pumpAndSettle();
      expect(views().length, 2);
      expect(manager.viewPath.value, views().last.path);
      // Its settings are open: a new name and a narrower grid.
      expect(find.text('View settings'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Living');
      await tester.pump();
      expect(views().last.title, 'Living');
      // The column settings are in the Layout group.
      await tester.tap(find.text('Layout'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find
              .ancestor(
                of: find.text('Max number of sections wide'),
                matching: find.byType(Row),
              )
              .first,
          matching: find.byIcon(Icons.remove),
        ),
      );
      await tester.pump();
      expect(views().last.maxColumns, 3);
      // The order of the views is in Dashboard settings, which the bar
      // opens in place of the view's. A view dragged by its handle above
      // the first goes first.
      await tester.tap(find.byTooltip('Dashboard settings'));
      await tester.pumpAndSettle();
      expect(find.text('Dashboard settings'), findsOneWidget);
      expect(find.text('View settings'), findsNothing);
      final order = find.ancestor(
        of: find.text('View order'),
        matching: find.byType(ListView),
      );
      final handles = find.descendant(
        of: order,
        matching: find.byIcon(Icons.drag_indicator),
      );
      expect(handles, findsNWidgets(2));
      final drag = await tester.startGesture(tester.getCenter(handles.last));
      for (var i = 0; i < 8; i++) {
        await drag.moveBy(const Offset(0, -12));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(views().first.title, 'Living');
      // Return when idle starts with the first view and two minutes, and
      // then offers the view and the time.
      Object? back() => manager.editor.value!.doc['idle_return'];
      await tester.tap(find.text('Return to view'));
      await tester.pumpAndSettle();
      expect(find.text('Return after'), findsNothing);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(back(), {'view': views().first.path, 'seconds': 120});
      expect(find.text('Return after'), findsOneWidget);
      expect(find.text('120 s'), findsOneWidget);
      // The view's own settings take the panel back.
      await tester.tap(find.byTooltip('View'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View settings'));
      await tester.pumpAndSettle();
      expect(find.text('Dashboard settings'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller?.text,
        'Living',
      );
      // Remove takes it away.
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Remove this view?'), findsOneWidget);
      await tester.tap(find.text('Remove').last);
      await tester.pumpAndSettle();
      expect(views().length, 1);
      expect(manager.viewPath.value, views().single.path);
      // The view the dashboard went back to is gone, and so is the return.
      expect(back(), isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a narrow screen opens Dashboard settings from the view '
        'menu', (tester) async {
      manager.edit('office');
      seedStates();
      // A phone: the bar is drawn smaller than it is to fit, so it takes
      // no button more.
      await pumpEditor(tester, size: const Size(390, 844));
      expect(find.byTooltip('Dashboard settings'), findsNothing);
      await tester.tap(find.byTooltip('View'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dashboard settings'));
      await tester.pumpAndSettle();
      // The panel is up, with the one group a dashboard of one view has.
      expect(find.text('Dashboard settings'), findsOneWidget);
      expect(find.text('View order'), findsNothing);
      expect(find.text('Return when idle'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    Future<void> pumpCard(
      WidgetTester tester,
      Map<String, Object?> config, {
      double width = 600,
      double height = 280,
    }) async {
      final card = DashboardCard.fromJson(config, 'card');
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (context) => Center(
              child: SizedBox(
                width: width,
                height: height,
                child: DashboardCardView(
                  card: card,
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(context),
                    DashboardMetrics.of(ScreenClass.regular),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('a map opens full screen and closes at the tap', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'person.ana': {
            's': 'home',
            'a': {
              'friendly_name': 'Ana Ruiz',
              'latitude': -0.18,
              'longitude': -78.47,
            },
          },
        },
      });
      await pumpCard(tester, {
        'type': 'map',
        'entities': ['person.ana'],
      });
      expect(find.text('AR'), findsOneWidget);
      // One frame after the tap the full screen map is there: nothing
      // waits to see whether a second tap makes it a double tap.
      await tester.tap(find.byIcon(Icons.fullscreen));
      await tester.pump();
      expect(find.byType(MapView, skipOffstage: false), findsNWidgets(2));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.close), findsOneWidget);
      // It covers the dashboard, which is no longer drawn under it.
      expect(find.byIcon(Icons.fullscreen), findsNothing);
      expect(find.text('AR'), findsOneWidget);
      expect(tester.getSize(find.byType(MapView)), const Size(800, 600));
      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.close), findsNothing);
      expect(find.byIcon(Icons.fullscreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a map zooms on a double tap and pans with a finger', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'person.ana': {
            's': 'home',
            'a': {
              'friendly_name': 'Ana Ruiz',
              'latitude': -0.18,
              'longitude': -78.47,
            },
          },
        },
      });
      await pumpCard(tester, {
        'type': 'map',
        'entities': ['person.ana'],
      });
      final middle = tester.getCenter(find.byType(MapView));
      Offset marker() => tester.getCenter(find.text('AR'));
      expect(marker().dx, closeTo(middle.dx, .01));
      expect(marker().dy, closeTo(middle.dy, .01));
      // One tap moves nothing, however long it is left.
      final spot = middle + const Offset(60, 40);
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 500));
      expect(marker().dx, closeTo(middle.dx, .01));
      expect(find.byIcon(Icons.my_location), findsNothing);
      // Two in a row bring the map one step closer around the spot: the
      // marker ends twice as far from it.
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tapAt(spot);
      await tester.pump();
      expect(marker().dx, closeTo(middle.dx - 60, .01));
      expect(marker().dy, closeTo(middle.dy - 40, .01));
      expect(find.byIcon(Icons.my_location), findsOneWidget);
      // A drag carries the map, and its marker, with the finger.
      final from = marker();
      await tester.dragFrom(
        middle + const Offset(100, 60),
        const Offset(-80, 30),
      );
      await tester.pump();
      expect(marker().dx, lessThan(from.dx - 40));
      expect(marker().dy, greaterThan(from.dy + 5));
      // Recenter puts the marker back in the middle.
      await tester.tap(find.byIcon(Icons.my_location));
      await tester.pump();
      expect(marker().dx, closeTo(middle.dx, .01));
      expect(marker().dy, closeTo(middle.dy, .01));
      expect(find.byIcon(Icons.my_location), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Button card hides its name or its icon (issue #1853)', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'switch.pump': {
            's': 'on',
            'a': {'friendly_name': 'Pump'},
          },
        },
      });
      Map<String, Object?> button([Map<String, Object?> more = const {}]) => {
        'type': 'button',
        'entity': 'switch.pump',
        'tap_action': {'action': 'none'},
        ...more,
      };
      final icon = find.descendant(
        of: find.byType(DashboardCardView),
        matching: find.byType(MdiIcon),
      );
      await pumpCard(tester, button(), width: 160, height: 120);
      expect(find.text('Pump'), findsOneWidget);
      expect(icon, findsOneWidget);
      await pumpCard(tester, button({'show_name': false}), width: 160);
      expect(find.text('Pump'), findsNothing);
      expect(icon, findsOneWidget);
      await pumpCard(tester, button({'show_icon': false}), width: 160);
      expect(find.text('Pump'), findsOneWidget);
      expect(icon, findsNothing);
      // With the state, the name and the icon off, the state alone.
      await pumpCard(
        tester,
        button({'show_name': false, 'show_icon': false, 'show_state': true}),
        width: 160,
      );
      expect(find.text('Pump'), findsNothing);
      expect(icon, findsNothing);
      expect(find.text('On'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Tile card, a Light card and a row of an Entities card '
        'hide their names (issue #1853)', (tester) async {
      manager.entities.applyCompressed({
        'a': {
          'switch.pump': {
            's': 'on',
            'a': {'friendly_name': 'Pump'},
          },
          'light.hall': {
            's': 'on',
            'a': {
              'friendly_name': 'Hall',
              'brightness': 128,
              'supported_color_modes': ['brightness'],
            },
          },
        },
      });
      Map<String, Object?> tile([Map<String, Object?> more = const {}]) => {
        'type': 'tile',
        'entity': 'switch.pump',
        ...more,
      };
      final icon = find.descendant(
        of: find.byType(DashboardCardView),
        matching: find.byType(MdiIcon),
      );
      await pumpCard(tester, tile());
      expect(find.text('Pump'), findsOneWidget);
      final both = tester.getCenter(find.text('On')).dy;
      // Show name off: the icon and the state stay, and the state stands
      // in the middle of the card, where the two lines stood around.
      await pumpCard(tester, tile({'show_name': false}));
      expect(find.text('Pump'), findsNothing);
      expect(find.text('On'), findsOneWidget);
      expect(icon, findsOneWidget);
      expect(tester.getCenter(find.text('On')).dy, lessThan(both));
      expect(
        tester.getCenter(find.text('On')).dy,
        moreOrLessEquals(tester.getCenter(icon).dy, epsilon: 1),
      );
      // A name of its own hides too, and is kept for when it shows again.
      await pumpCard(tester, tile({'name': 'Garden', 'show_name': false}));
      expect(find.text('Garden'), findsNothing);
      expect(find.text('Pump'), findsNothing);
      await pumpCard(tester, tile({'name': 'Garden'}));
      expect(find.text('Garden'), findsOneWidget);
      // A name of no text is no name, as Home Assistant's tile draws
      // `name: ""`, which its editor writes for an emptied Name field.
      for (final name in ['', ' ']) {
        await pumpCard(tester, tile({'name': name}));
        expect(find.text('Pump'), findsNothing, reason: '"$name"');
        expect(find.text('On'), findsOneWidget, reason: '"$name"');
      }
      // A vertical tile, and one with neither its name nor its state.
      await pumpCard(tester, tile({'vertical': true, 'show_name': false}));
      expect(find.text('Pump'), findsNothing);
      expect(find.text('On'), findsOneWidget);
      for (final vertical in [false, true]) {
        await pumpCard(
          tester,
          tile({'vertical': vertical, 'show_name': false, 'hide_state': true}),
        );
        expect(find.text('Pump'), findsNothing);
        expect(find.text('On'), findsNothing);
        expect(icon, findsOneWidget);
      }
      expect(tester.takeException(), isNull);

      // A Light card: its name goes, and its buttons and its slider stay
      // and still say the light's name.
      final slider = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_LightSlider',
      );
      Map<String, Object?> light([Map<String, Object?> more = const {}]) => {
        'type': 'light',
        'entity': 'light.hall',
        ...more,
      };
      await pumpCard(tester, light());
      expect(find.text('Hall'), findsOneWidget);
      expect(slider, findsOneWidget);
      // The power button, by its label.
      Finder button(String label) => find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            w.properties.button == true &&
            w.properties.label == label,
      );
      final power = tester.getCenter(button('Hall'));
      for (final more in <Map<String, Object?>>[
        {'show_name': false},
        {'name': ''},
        {'name': 'Lamp', 'show_name': false},
      ]) {
        await pumpCard(tester, light(more));
        expect(find.text('Hall'), findsNothing, reason: '$more');
        expect(find.text('Lamp'), findsNothing, reason: '$more');
        expect(slider, findsOneWidget, reason: '$more');
        final label = more['name'] == 'Lamp' ? 'Lamp' : 'Hall';
        expect(tester.getCenter(button(label)), power, reason: '$more');
      }
      expect(tester.takeException(), isNull);

      // An Entities card: the row with Show name off draws no name, and
      // the other rows and every switch stay.
      await pumpCard(tester, {
        'type': 'entities',
        'entities': [
          {'entity': 'switch.pump', 'show_name': false},
          {'entity': 'light.hall', 'name': 'Lamp'},
        ],
      });
      expect(find.text('Pump'), findsNothing);
      expect(find.text('Lamp'), findsOneWidget);
      expect(find.byType(DashboardSwitch), findsNWidgets(2));
      await pumpCard(tester, {
        'type': 'entities',
        'entities': [
          {'entity': 'switch.pump', 'name': 'Garden', 'show_name': false},
          {'entity': 'light.hall', 'name': ''},
        ],
      });
      expect(find.text('Garden'), findsNothing);
      expect(find.text('Hall'), findsNothing);
      expect(find.byType(DashboardSwitch), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Statistic card shows its number from Home Assistant', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'sensor.energy_used': {
            's': '1234.5',
            'a': {
              'friendly_name': 'Energy used',
              'unit_of_measurement': 'kWh',
              'state_class': 'total_increasing',
            },
          },
          'sensor.loft_temperature': {
            's': '21.4',
            'a': {
              'friendly_name': 'Loft',
              'unit_of_measurement': '°C',
              'state_class': 'measurement',
            },
          },
        },
      });
      socket.statisticAsks.clear();
      socket.statistics = {'change': 9.774};
      Future<void> show(Map<String, Object?> card) async {
        await pumpCard(tester, card, width: 300, height: 110);
        await tester.pump();
      }

      // With no stat type, a meter that counts up shows its change, over
      // today when it names no period.
      await show({'type': 'statistic', 'entity': 'sensor.energy_used'});
      expect(find.text('Energy used'), findsOneWidget);
      expect(find.text('9.77 kWh', findRichText: true), findsOneWidget);
      expect(socket.statisticAsks.last, {
        'type': 'recorder/statistic_during_period',
        'statistic_id': 'sensor.energy_used',
        'types': ['change'],
        'calendar': {'period': 'day'},
      });
      // A reading shows its average, and the card's own stat type, period,
      // name and unit are what it asks for and shows.
      socket.statistics = {'mean': 20.5};
      await show({'type': 'statistic', 'entity': 'sensor.loft_temperature'});
      expect(socket.statisticAsks.last['types'], ['mean']);
      expect(find.text('20.5 °C', findRichText: true), findsOneWidget);
      socket.statistics = {'max': 1840};
      await show({
        'type': 'statistic',
        'entity': 'sensor.loft_temperature',
        'name': 'Warmest',
        'unit': 'degrees',
        'stat_type': 'max',
        'period': {
          'calendar': {'period': 'month', 'offset': -1},
        },
      });
      expect(socket.statisticAsks.last['types'], ['max']);
      expect(socket.statisticAsks.last['calendar'], {
        'period': 'month',
        'offset': -1,
      });
      expect(find.text('Warmest'), findsOneWidget);
      expect(find.text('1,840 degrees', findRichText: true), findsOneWidget);
      // A tap opens the entity's more info.
      await tester.tap(find.text('Warmest'));
      expect(manager.moreInfo.value, 'sensor.loft_temperature');
      manager.closeMoreInfo();
      // An entity Home Assistant keeps no such statistic for shows a
      // dash and no unit.
      socket.statistics = const {};
      await show({
        'type': 'statistic',
        'entity': 'sensor.loft_temperature',
        'stat_type': 'change',
      });
      expect(find.text('-', findRichText: true), findsOneWidget);
      expect(find.textContaining('°C', findRichText: true), findsNothing);
      // The number is asked for again every five minutes, and one already
      // on screen stays while Home Assistant does not answer.
      socket.statistics = {'min': 3};
      await show({
        'type': 'statistic',
        'entity': 'sensor.loft_temperature',
        'stat_type': 'min',
      });
      expect(find.text('3 °C', findRichText: true), findsOneWidget);
      final asks = socket.statisticAsks.length;
      socket.statistics = null;
      await tester.pump(const Duration(minutes: 5));
      await tester.pump();
      expect(socket.statisticAsks.length, asks + 1);
      expect(find.text('3 °C', findRichText: true), findsOneWidget);
      socket.statistics = {'min': 2.5};
      await tester.pump(const Duration(minutes: 5));
      await tester.pump();
      expect(find.text('2.5 °C', findRichText: true), findsOneWidget);
      // A number too long for a narrow card is drawn smaller, whole and
      // with its unit, inside the card.
      socket.statistics = {'change': 2390432.5};
      await pumpCard(
        tester,
        {
          'type': 'statistic',
          'entity': 'sensor.energy_used',
          'stat_type': 'change',
          'period': {
            'calendar': {'period': 'year', 'offset': -1},
          },
        },
        width: 150,
        height: 110,
      );
      await tester.pump();
      final long = find.text('2,390,432.5 kWh', findRichText: true);
      expect(long, findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(long).didExceedMaxLines,
        isFalse,
      );
      final card = tester.getRect(find.byType(StatisticCard));
      expect(tester.getRect(long).right, lessThanOrEqualTo(card.right - 8));
      expect(tester.getRect(long).left, greaterThanOrEqualTo(card.left + 8));
      final shrunk = tester.getRect(long).height;
      // One that fits keeps its size.
      socket.statistics = {'change': 9.5};
      await pumpCard(
        tester,
        {
          'type': 'statistic',
          'entity': 'sensor.energy_used',
          'stat_type': 'change',
          'period': {
            'calendar': {'period': 'year'},
          },
        },
        width: 150,
        height: 110,
      );
      await tester.pump();
      final short = find.text('9.5 kWh', findRichText: true);
      expect(tester.getRect(short).height, greaterThan(shrunk + 2));
      expect(tester.getRect(short).height, tester.getSize(short).height);
      socket.statistics = const {};
      expect(tester.takeException(), isNull);
    });

    testWidgets('an Image card shows the name and state of its entity', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'sensor.wall_charger': {
            's': 'standby',
            'a': {'friendly_name': 'Wall charger'},
          },
        },
      });
      Map<String, Object?> card([Map<String, Object?> more = const {}]) => {
        'type': 'picture',
        'image': '/local/car.png',
        'entity': 'sensor.wall_charger',
        ...more,
      };
      // Both across the picture's foot: the name at the start and the
      // state at the end.
      await pumpCard(tester, card());
      final shell = tester.getRect(find.byType(PictureCard));
      final name = tester.getRect(find.text('Wall charger'));
      final state = tester.getRect(find.text('Standby'));
      expect(name.left, lessThan(shell.center.dx));
      expect(state.right, greaterThan(shell.center.dx));
      expect(name.bottom, greaterThan(shell.bottom - 40));
      // A tap opens the entity's more info, and so does a hold.
      await tester.tap(find.byType(PictureCard));
      expect(manager.moreInfo.value, 'sensor.wall_charger');
      manager.closeMoreInfo();
      await tester.longPress(find.byType(PictureCard));
      expect(manager.moreInfo.value, 'sensor.wall_charger');
      manager.closeMoreInfo();
      // The state alone sits in the middle, under the card's own name
      // when it shows that.
      await pumpCard(tester, card({'show_name': false}));
      expect(find.text('Wall charger'), findsNothing);
      expect(
        tester.getCenter(find.text('Standby')).dx,
        closeTo(shell.center.dx, .5),
      );
      await pumpCard(tester, card({'show_state': false, 'name': 'Car'}));
      expect(find.text('Standby'), findsNothing);
      expect(
        tester.getCenter(find.text('Car')).dx,
        closeTo(shell.center.dx, .5),
      );
      // Neither shows no band, and the card's own tap action still runs.
      await pumpCard(
        tester,
        card({
          'show_name': false,
          'show_state': false,
          'tap_action': {'action': 'none'},
        }),
      );
      expect(find.text('Standby'), findsNothing);
      await tester.tap(find.byType(PictureCard));
      expect(manager.moreInfo.value, isNull);
      // A picture with no entity has no band and does nothing on a tap,
      // as before.
      await pumpCard(tester, {'type': 'picture', 'image': '/local/car.png'});
      expect(find.text('Standby'), findsNothing);
      await tester.tap(find.byType(PictureCard));
      await tester.longPress(find.byType(PictureCard));
      expect(manager.moreInfo.value, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Picture card shows when its entity was last updated', (
      tester,
    ) async {
      final year = DateTime.now().year;
      double at(int day, int hour, int minute) =>
          DateTime(year, 3, day, hour, minute).millisecondsSinceEpoch / 1000;
      final taken = DateTime(year, 3, 1, 18, 20);
      manager.entities.applyCompressed({
        'a': {
          'camera.gate': {
            's': 'idle',
            'a': {'friendly_name': 'Gate', 'access_token': 'a'},
            'lc': at(2, 9, 0),
            'lu': at(4, 14, 5),
          },
          'image.gate': {
            's': taken.toUtc().toIso8601String(),
            'a': {'friendly_name': 'Gate picture'},
            'lc': at(1, 18, 20),
            'lu': at(4, 14, 5),
          },
        },
      });
      Map<String, Object?> card([Map<String, Object?> more = const {}]) => {
        'type': 'picture',
        'image': '/local/gate.png',
        'entity': 'camera.gate',
        'show_last_updated': true,
        ...more,
      };
      // Off until asked for.
      await pumpCard(tester, card({'show_last_updated': false}));
      expect(find.textContaining('Mar'), findsNothing);
      // The last update, not the last change of the state, on a line under
      // the name.
      await pumpCard(tester, card());
      final time = find.text('Mar 4, 2:05 PM');
      expect(time, findsOneWidget);
      final name = tester.getRect(find.text('Gate'));
      expect(tester.getRect(time).top, greaterThanOrEqualTo(name.bottom));
      expect(tester.getRect(time).left, name.left);
      // An update that leaves the state alone moves it.
      manager.entities.applyCompressed({
        'c': {
          'camera.gate': {
            '+': {
              'lu': at(4, 14, 10),
              'a': {'access_token': 'b'},
            },
          },
        },
      });
      await tester.pump();
      expect(find.text('Mar 4, 2:10 PM'), findsOneWidget);
      // So does a change of state, which comes with `lc` alone.
      manager.entities.applyCompressed({
        'c': {
          'camera.gate': {
            '+': {'s': 'recording', 'lc': at(5, 8, 0)},
          },
        },
      });
      await tester.pump();
      expect(find.text('Mar 5, 8:00 AM'), findsOneWidget);
      // On its own it sits in the middle.
      await pumpCard(tester, card({'show_name': false, 'show_state': false}));
      expect(find.text('Gate'), findsNothing);
      expect(
        tester.getCenter(find.text('Mar 5, 8:00 AM')).dx,
        closeTo(tester.getCenter(find.byType(PictureCard)).dx, .5),
      );
      // An image entity gives the time of its picture.
      await pumpCard(
        tester,
        card({'entity': 'image.gate', 'show_state': false}),
      );
      expect(find.text('Mar 1, 6:20 PM'), findsOneWidget);
      // An unavailable entity has no time, and no empty band.
      manager.entities.applyCompressed({
        'c': {
          'camera.gate': {
            '+': {'s': 'unavailable', 'lc': at(6, 8, 0)},
          },
        },
      });
      await pumpCard(tester, card());
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.textContaining('Mar'), findsNothing);
      await pumpCard(tester, card({'show_name': false, 'show_state': false}));
      expect(find.textContaining('Mar'), findsNothing);
      // The disk cache keeps the time.
      final cached = manager.entities.snapshot(['image.gate']);
      expect((cached['image.gate'] as Map)['lu'], at(4, 14, 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Picture card opens its picture full screen where asked', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'image.robo_map': {
            's': '2026-12-17T10:00:00+00:00',
            'a': {
              'friendly_name': 'Robo Map',
              'entity_picture': '/api/image_proxy/image.robo_map?token=a',
            },
          },
        },
      });
      Finder full() => find.byKey(const ValueKey('picture-close'));
      // A tap, with the action set on the card.
      await pumpCard(tester, {
        'type': 'picture',
        'image_entity': 'image.robo_map',
        'tap_action': {'action': 'fullscreen'},
      });
      expect(full(), findsNothing);
      await tester.tap(find.byType(PictureCard));
      await tester.pumpAndSettle();
      expect(full(), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      // No more info, and nothing sent to Home Assistant.
      expect(manager.moreInfo.value, isNull);
      expect(socket.calls, isEmpty);
      // The button closes it.
      await tester.tap(full());
      await tester.pumpAndSettle();
      expect(full(), findsNothing);
      // A hold can open it too, with the tap left as it was, and back
      // closes it.
      await pumpCard(tester, {
        'type': 'picture',
        'image': '/local/plan.png',
        'hold_action': {'action': 'fullscreen'},
      });
      await tester.tap(find.byType(PictureCard));
      await tester.pumpAndSettle();
      expect(full(), findsNothing);
      await tester.longPress(find.byType(PictureCard));
      await tester.pumpAndSettle();
      expect(full(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(full(), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test('a configuration backup carries the dashboards back', () async {
      final docs = manager.backup();
      expect(docs.map((d) => d['id']), contains('office'));
      final office = docs.firstWhere((d) => d['id'] == 'office');
      // The same id is replaced, and a path another dashboard holds is
      // left out and named.
      final r = await manager.restore([
        {...office, 'title': 'Office again'},
        {...office, 'id': 'other', 'title': 'Clash'},
        'not a dashboard',
      ]);
      expect(r.restored, 1);
      expect(r.skipped, ['Clash']);
      expect(manager.dashboards.value['office']!.title, 'Office again');
      expect(manager.dashboards.value.containsKey('other'), isFalse);
    });

    testWidgets('an Image URL background is fetched again on its interval', (
      tester,
    ) async {
      var seen = false;
      manager.refreshBackgroundEvery(5, seen: () => seen);
      addTearDown(() => manager.refreshBackgroundEvery(0, seen: () => false));
      // Hidden: one step runs so an offstage dashboard preloads the picture
      // behind a screensaver, then further ticks wait until someone sees it.
      await tester.pump(const Duration(minutes: 5));
      expect(manager.backgroundFetch.value, 1);
      await tester.pump(const Duration(minutes: 15));
      expect(manager.backgroundFetch.value, 1);
      // Opening shows the preloaded picture with no wake-time refetch and
      // starts a full interval from wake.
      await tester.pump(const Duration(minutes: 4));
      seen = true;
      expect(manager.open('office'), isTrue);
      expect(manager.backgroundFetch.value, 1);
      await tester.pump(const Duration(minutes: 2));
      expect(manager.backgroundFetch.value, 1);
      await tester.pump(const Duration(minutes: 3));
      expect(manager.backgroundFetch.value, 2);
      // 0 stops it.
      manager.refreshBackgroundEvery(0, seen: () => true);
      await tester.pump(const Duration(minutes: 15));
      manager.backgroundShown();
      expect(manager.backgroundFetch.value, 2);
      manager.close();

      // A start dashboard and the Native Dashboard screensaver also unlock
      // the next preload once shown, with current still null.
      manager.refreshBackgroundEvery(
        5,
        seen: () =>
            manager.current.value != null ||
            manager.home.value != null ||
            manager.screensaver.value != null,
      );
      await tester.pump(const Duration(minutes: 5));
      expect(manager.backgroundFetch.value, 3);
      await tester.pump(const Duration(minutes: 5));
      expect(manager.backgroundFetch.value, 3);
      manager.setHomeLink('ks://dashboard/office');
      expect(manager.current.value, isNull);
      expect(manager.home.value?.path, 'office');
      expect(manager.backgroundFetch.value, 3);
      await tester.pump(const Duration(minutes: 5));
      expect(manager.backgroundFetch.value, 4);
      manager.setHomeLink('');
      expect(manager.home.value, isNull);
      await tester.pump(const Duration(minutes: 5));
      expect(manager.backgroundFetch.value, 5);
      await tester.pump(const Duration(minutes: 5));
      expect(manager.backgroundFetch.value, 5);
      manager.screensaver.value = manager.byPath('office');
      expect(manager.backgroundFetch.value, 5);
      await tester.pump(const Duration(minutes: 5));
      expect(manager.backgroundFetch.value, 6);
      manager.screensaver.value = null;
      manager.refreshBackgroundEvery(0, seen: () => false);

      // Each fetch asks for the address again, under a new cache key.
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (context) => DashboardBackdrop(
              theme: DashboardTheme.of(context),
              own: (kind: 'image', value: 'https://picsum.photos/1280/800'),
              fetch: 3,
            ),
          ),
        ),
      );
      final image = tester.widget<Image>(find.byType(Image)).image;
      expect(image, isA<SizedImage>());
      expect((image as SizedImage).fetchCount, 3);
      expect(image.source, 'https://picsum.photos/1280/800');
    });

    test('cards go inside holders by their rules, at any depth', () {
      expect(fitsInside('vertical-stack', 'tile'), isTrue);
      expect(fitsInside('vertical-stack', 'tabs'), isFalse);
      expect(fitsInside('tabs', 'vertical-stack'), isTrue);
      expect(fitsInside('swipe', 'popup'), isFalse);
      final tabs = <String, Object?>{
        'type': 'tabs',
        'cards': [
          {
            'type': 'vertical-stack',
            'cards': [
              {'type': 'tile', 'entity': 'light.a'},
              {'type': 'tile', 'entity': 'light.b'},
            ],
          },
          {'type': 'popup', 'cards': <Object?>[]},
        ],
      };
      // A stack on a tab counts, a popup inside does not.
      final card = DashboardCard.fromJson(tabs, 't');
      expect(card.stackCards.map((c) => c.type), ['vertical-stack']);
      expect(card.entityIds, containsAll(['light.a', 'light.b']));
      expect(cardInside(tabs, [0, 1])?['entity'], 'light.b');
      expect(cardInside(tabs, [0, 5]), isNull);
      final next = withCardInside(
        tabs,
        [0, 1],
        {'type': 'tile', 'entity': 'light.c'},
      );
      expect(cardInside(next, [0, 1])?['entity'], 'light.c');
      expect(cardInside(next, [0, 0])?['entity'], 'light.a');
    });

    testWidgets('a Swipe card turns its pages and a Tabs card its tabs', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'light.a': {
            's': 'on',
            'a': {'friendly_name': 'Lamp A'},
          },
          'light.b': {
            's': 'off',
            'a': {'friendly_name': 'Lamp B'},
          },
        },
      });
      final m = DashboardMetrics.of(ScreenClass.regular);
      final swipe = {
        'type': 'swipe',
        'cards': [
          {'type': 'tile', 'entity': 'light.a', 'name': 'First'},
          {'type': 'tile', 'entity': 'light.b', 'name': 'Second'},
        ],
      };
      // As tall as its tallest page, with the dots under it.
      final swipeCard = DashboardCard.fromJson(swipe, 's');
      expect(swipeCard.autoHeight, isTrue);
      expect(
        swipeHeight(swipeCard, 600, m),
        greaterThan(stackedHeight(swipeCard.stackCards.first, 600, m)),
      );
      await pumpCard(tester, swipe);
      expect(find.text('First'), findsOneWidget);
      await tester.drag(find.text('First'), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.text('Second'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final tabs = {
        'type': 'tabs',
        'default_tab': 1,
        'cards': [
          {
            'type': 'vertical-stack',
            'tab_name': 'Living',
            'tab_icon': 'mdi:sofa',
            'cards': [
              {'type': 'tile', 'entity': 'light.a', 'name': 'Sofa lamp'},
            ],
          },
          {'type': 'tile', 'entity': 'light.b', 'name': 'Desk lamp'},
        ],
      };
      final tabsCard = DashboardCard.fromJson(tabs, 't');
      expect(
        tabsHeight(tabsCard, 600, m),
        greaterThanOrEqualTo(tabBarHeight(m)),
      );
      await pumpCard(tester, tabs);
      // It opens on its default tab, named by its card when it sets none.
      expect(find.text('Living'), findsOneWidget);
      expect(find.text('Desk lamp'), findsWidgets);
      expect(find.text('Sofa lamp'), findsNothing);
      await tester.tap(find.text('Living'));
      await tester.pumpAndSettle();
      expect(find.text('Sofa lamp'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a looping Swipe card goes round from its last page', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          for (final id in const ['a', 'b', 'c'])
            'light.$id': {
              's': 'on',
              'a': {'friendly_name': 'Lamp $id'},
            },
        },
      });
      Map<String, Object?> swipe({bool loop = true, int? autoplay}) => {
        'type': 'swipe',
        'loop': ?(loop ? true : null),
        'autoplay': ?autoplay,
        'cards': [
          {'type': 'tile', 'entity': 'light.a', 'name': 'First'},
          {'type': 'tile', 'entity': 'light.b', 'name': 'Second'},
          {'type': 'tile', 'entity': 'light.c', 'name': 'Third'},
        ],
      };
      Future<void> drag(String from, double dx) async {
        await tester.dragFrom(tester.getCenter(find.text(from)), Offset(dx, 0));
        await tester.pumpAndSettle();
      }

      // The page a dot is drawn wide for.
      int dot() => tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .toList()
          .indexWhere((c) => c.constraints?.maxWidth == 18);

      // Without it a swipe past either end stays on that page.
      await pumpCard(tester, swipe(loop: false));
      await drag('First', 500);
      expect(find.text('First'), findsOneWidget);
      await drag('First', -500);
      await drag('Second', -500);
      await drag('Third', -500);
      expect(find.text('Third'), findsOneWidget);

      // With it a swipe back from the first page shows the last, and one
      // on from the last shows the first.
      await tester.pumpWidget(const SizedBox());
      await pumpCard(tester, swipe());
      await tester.pumpAndSettle();
      expect(find.text('First'), findsOneWidget);
      expect(dot(), 0);
      await drag('First', 500);
      expect(find.text('Third'), findsOneWidget);
      expect(find.text('First'), findsNothing);
      expect(dot(), 2);
      await drag('Third', -500);
      expect(find.text('First'), findsOneWidget);
      expect(dot(), 0);
      await drag('First', -500);
      await drag('Second', -500);
      await drag('Third', -500);
      expect(find.text('First'), findsOneWidget);
      expect(dot(), 0);

      // A dot turns to its page from wherever the card has got to.
      await tester.tap(
        find
            .ancestor(
              of: find.byType(AnimatedContainer),
              matching: find.byType(GestureDetector),
            )
            .at(2),
      );
      await tester.pumpAndSettle();
      expect(find.text('Third'), findsOneWidget);
      expect(dot(), 2);

      // Turned off in the editor, the card keeps its page and its ends.
      await pumpCard(tester, swipe(loop: false));
      await tester.pumpAndSettle();
      expect(find.text('Third'), findsOneWidget);
      expect(dot(), 2);
      await drag('Third', -500);
      expect(find.text('Third'), findsOneWidget);
      // And back on, it goes round from there.
      await pumpCard(tester, swipe());
      await tester.pumpAndSettle();
      expect(find.text('Third'), findsOneWidget);
      await drag('Third', -500);
      expect(find.text('First'), findsOneWidget);
      expect(dot(), 0);
      expect(tester.takeException(), isNull);

      // Auto advance slides on to the first page as to any other.
      await tester.pumpWidget(const SizedBox());
      await pumpCard(tester, swipe(autoplay: 5));
      await tester.pumpAndSettle();
      for (final name in const ['Second', 'Third', 'First', 'Second']) {
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 200));
        // Both pages show while it slides: it did not jump.
        expect(find.byType(DashboardCardView), findsNWidgets(3));
        await tester.pumpAndSettle();
        expect(find.text(name), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets('a looping Swipe card with one page does not turn', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'light.a': {
            's': 'on',
            'a': {'friendly_name': 'Lamp A'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'swipe',
        'loop': true,
        'cards': [
          {'type': 'tile', 'entity': 'light.a', 'name': 'Only'},
        ],
      });
      final at = tester.getTopLeft(find.text('Only'));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Only')),
      );
      await gesture.moveBy(const Offset(-200, 0));
      await tester.pump();
      expect(tester.getTopLeft(find.text('Only')), at);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Only'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Swipe, Tabs and stack cards follow their cards\' conditions', (
      tester,
    ) async {
      void setTest(String state) => manager.entities.applyCompressed({
        'c': {
          'input_boolean.test': {
            '+': {'s': state},
          },
        },
      });
      manager.entities.applyCompressed({
        'a': {
          'input_boolean.test': {'s': 'on', 'a': {}},
          'light.a': {
            's': 'on',
            'a': {'friendly_name': 'Lamp A'},
          },
          'light.b': {
            's': 'on',
            'a': {'friendly_name': 'Lamp B'},
          },
        },
      });
      const shown = [
        {'condition': 'state', 'entity': 'input_boolean.test', 'state': 'on'},
      ];
      int dots() => tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .length;

      // The pages are as tall as each other, so the card keeps its size
      // when the first one hides: it has to follow it on its own.
      await pumpCard(tester, {
        'type': 'swipe',
        'loop': true,
        'cards': [
          {
            'type': 'tile',
            'entity': 'light.a',
            'name': 'First',
            'visibility': shown,
          },
          {'type': 'tile', 'entity': 'light.b', 'name': 'Second'},
        ],
      });
      expect(find.text('First'), findsOneWidget);
      expect(dots(), 2);
      setTest('off');
      await tester.pumpAndSettle();
      expect(find.text('First'), findsNothing);
      expect(find.text('Second'), findsOneWidget);
      expect(dots(), 0);
      // And back, the first page can be swiped to again.
      setTest('on');
      await tester.pumpAndSettle();
      expect(dots(), 2);
      final on = find.text('Second').evaluate().isEmpty ? 'First' : 'Second';
      await tester.dragFrom(
        tester.getCenter(find.text(on)),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text(on == 'First' ? 'Second' : 'First'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      setTest('on');
      await pumpCard(tester, {
        'type': 'tabs',
        'cards': [
          {
            'type': 'tile',
            'entity': 'light.a',
            'name': 'Sofa lamp',
            'tab_name': 'Living',
            'visibility': shown,
          },
          {
            'type': 'tile',
            'entity': 'light.b',
            'name': 'Desk lamp',
            'tab_name': 'Office',
          },
        ],
      });
      expect(find.text('Living'), findsOneWidget);
      expect(find.text('Sofa lamp'), findsOneWidget);
      setTest('off');
      await tester.pumpAndSettle();
      expect(find.text('Living'), findsNothing);
      expect(find.text('Desk lamp'), findsOneWidget);
      setTest('on');
      await tester.pumpAndSettle();
      expect(find.text('Living'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      setTest('on');
      await pumpCard(tester, {
        'type': 'horizontal-stack',
        'cards': [
          {
            'type': 'tile',
            'entity': 'light.a',
            'name': 'Left',
            'visibility': shown,
          },
          {'type': 'tile', 'entity': 'light.b', 'name': 'Right'},
        ],
      });
      final half = tester.getSize(find.byType(DashboardCardView).last).width;
      setTest('off');
      await tester.pumpAndSettle();
      expect(find.text('Left'), findsNothing);
      // The card left takes the whole row.
      expect(
        tester.getSize(find.byType(DashboardCardView).last).width,
        greaterThan(half * 1.5),
      );
      setTest('on');
      await tester.pumpAndSettle();
      expect(find.text('Left'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a separator draws a line, a titled line or a space', (
      tester,
    ) async {
      final m = DashboardMetrics.of(ScreenClass.regular);
      DashboardCard sep(Map<String, Object?> c) =>
          DashboardCard.fromJson({'type': 'separator', ...c}, 's');
      // Sized to what it draws, with its spacing above and under it.
      expect(separatorHeight(sep({}), m), 8 * 2 + 1);
      expect(separatorHeight(sep({'thickness': 4, 'spacing': 0}), m), 4);
      expect(separatorHeight(sep({'separator_style': 'space'}), m), 24);
      expect(sep({}).autoHeight, isTrue);
      SeparatorLinePainter? line() => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<SeparatorLinePainter>()
          .firstOrNull;
      await pumpCard(tester, {
        'type': 'separator',
        'name': 'Lights',
        'icon': 'mdi:lightbulb',
        'line_style': 'dashed',
        'alignment': 'center',
      });
      expect(find.text('Lights'), findsOneWidget);
      expect(line()?.style, 'dashed');
      await pumpCard(tester, {'type': 'separator', 'orientation': 'vertical'});
      expect(line()?.vertical, isTrue);
      await pumpCard(tester, {'type': 'separator', 'separator_style': 'space'});
      expect(line(), isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Pill slider sets a light by a drag across the card', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'light.office_cove_lights': {
            's': 'on',
            'a': {'brightness': 128, 'friendly_name': 'Cove'},
          },
          'fan.desk': {
            's': 'off',
            'a': {'friendly_name': 'Desk fan'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'pill',
        'entity': 'light.office_cove_lights',
        'button_type': 'slider',
        'sub_button': [
          {'entity': 'fan.desk', 'icon': 'mdi:fan', 'show_name': true},
        ],
      });
      expect(find.text('Cove'), findsOneWidget);
      expect(find.text('Desk fan'), findsOneWidget);
      final level = PillLevel.of(
        manager.entities['light.office_cove_lights'],
        const {},
      );
      expect(level.fraction, closeTo(128 / 255, 1e-9));
      // Dragged across, the light gets one call when the finger lifts.
      final box = tester.getRect(find.byType(PillCard));
      await tester.dragFrom(
        box.centerLeft + const Offset(40, -60),
        const Offset(200, 0),
      );
      await tester.pumpAndSettle();
      expect(
        socket.calls.single,
        startsWith('light.turn_on light.office_cove_lights {brightness_pct:'),
      );
      // A sub-button runs its own entity's toggle.
      await tester.tap(find.text('Desk fan'));
      await tester.pumpAndSettle();
      expect(socket.calls.last, contains('fan.desk'));
      // A number is read only unless the slider can set it.
      expect(
        PillLevel.of(manager.entities['fan.desk'], const {
          'read_only_slider': true,
        }).readOnly,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a slider holds where it was let go until the state arrives', (
      tester,
    ) async {
      void brightness(int b) => manager.entities.applyCompressed({
        'c': {
          'light.desk': {
            '+': {
              'a': {'brightness': b},
            },
          },
        },
      });
      manager.entities.applyCompressed({
        'a': {
          'light.desk': {
            's': 'on',
            'a': {'brightness': 64, 'friendly_name': 'Desk'},
          },
        },
      });

      // A Tile brightness bar.
      await pumpCard(tester, {
        'type': 'tile',
        'entity': 'light.desk',
        'features': [
          {'type': 'light-brightness'},
        ],
      });
      String? shown() => tester
          .widget<Semantics>(
            find.descendant(
              of: find.byType(FeatureSlider),
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.slider == true,
              ),
            ),
          )
          .properties
          .value;
      expect(shown(), '25%');
      final bar = tester.getRect(find.byType(FeatureSlider));
      await tester.dragFrom(
        Offset(bar.left + bar.width * .25, bar.center.dy),
        Offset(bar.width * .5, 0),
      );
      await tester.pump();
      expect(socket.calls.last, contains('brightness_pct: 75'));
      // Lifted before Home Assistant reports it: still where it was let go.
      expect(shown(), '75%');
      brightness(191);
      await tester.pump();
      expect(shown(), '75%');
      // A pick the state never takes lets go after 5 s.
      await tester.tapAt(Offset(bar.left + bar.width * .9, bar.center.dy));
      await tester.pump();
      expect(shown(), '90%');
      await tester.pump(const Duration(seconds: 5));
      expect(shown(), '75%');
      // The state moving anywhere else shows at once.
      await tester.tapAt(Offset(bar.left + bar.width * .9, bar.center.dy));
      await tester.pump();
      brightness(102);
      await tester.pump();
      expect(shown(), '40%');

      // A Pill slider, its fill held the same way.
      brightness(64);
      await pumpCard(tester, {
        'type': 'pill',
        'entity': 'light.desk',
        'button_type': 'slider',
      });
      double fill() =>
          tester
              .widget<TweenAnimationBuilder<double>>(
                find.descendant(
                  of: find.byType(PillCard),
                  matching: find.byType(TweenAnimationBuilder<double>),
                ),
              )
              .tween
              .end ??
          0;
      expect(fill(), closeTo(64 / 255, .01));
      final box = tester.getRect(find.byType(PillCard));
      await tester.dragFrom(
        Offset(box.left + box.width * .25, box.center.dy - 60),
        Offset(box.width * .5, 0),
      );
      await tester.pump();
      expect(socket.calls.last, startsWith('light.turn_on light.desk'));
      expect(fill(), closeTo(.75, .02));
      brightness(191);
      await tester.pumpAndSettle();
      expect(fill(), closeTo(191 / 255, .01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Pill volume slider keeps to its range', (tester) async {
      manager.entities.applyCompressed({
        'a': {
          'media_player.tv': {
            's': 'playing',
            'a': {'friendly_name': 'TV', 'volume_level': .7},
          },
        },
      });
      final tv = manager.entities['media_player.tv'];
      // The whole range unless set.
      var level = PillLevel.of(tv, const {});
      expect(level.fraction, closeTo(.7, 1e-9));
      expect(level.actionFor(1)?['data'], {'volume_level': 1.0});
      // Up to 50%: 70% set elsewhere shows a full card, and the far end
      // sends 0.5.
      level = PillLevel.of(tv, const {'max_value': 50});
      expect(level.fraction, 1.0);
      expect(level.actionFor(1)?['data'], {'volume_level': .5});
      expect(level.actionFor(.5)?['data'], {'volume_level': .25});
      // From 20% to 60% in steps of 5.
      level = PillLevel.of(tv, const {
        'min_value': 20,
        'max_value': 60,
        'step': 5,
      });
      expect(level.actionFor(0)?['data'], {'volume_level': .2});
      expect(level.actionFor(.33)?['data'], {'volume_level': .35});
      // A Max not over Min, or past 100, gives the whole range back.
      expect(
        PillLevel.of(tv, const {'min_value': 60, 'max_value': 40}).max,
        100,
      );
      expect(PillLevel.of(tv, const {'max_value': 400}).max, 100);

      // While dragged the card shows the volume it sets, not how far
      // along the card the finger is.
      await pumpCard(tester, {
        'type': 'pill',
        'entity': 'media_player.tv',
        'button_type': 'slider',
        'max_value': 50,
      });
      final box = tester.getRect(find.byType(PillCard));
      final gesture = await tester.startGesture(
        box.centerLeft + const Offset(10, 0),
      );
      await gesture.moveTo(box.centerRight - const Offset(2, 0));
      await tester.pump();
      expect(find.text('50%'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        socket.calls.last,
        'media_player.volume_set media_player.tv {volume_level: 0.5}',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a popup fits a card that measures itself once drawn', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // A Markdown card whose template renders nothing: before it is
      // drawn its height is a guess from its lines.
      const lines =
          "{% if false %}\n1\n{% endif %}\n{% if false %}\n2\n{% endif %}\n"
          "{% if false %}\n3\n{% endif %}\n{% if false %}\n4\n{% endif %}";
      Map<String, Object?> popup(String hash, bool markdown) => {
        'type': 'popup',
        'hash': hash,
        'cards': [
          {'type': 'heading', 'heading': 'Room'},
          if (markdown)
            {'type': 'markdown', 'content': lines, 'text_only': true},
        ],
      };
      await tester.runAsync(
        () => manager.put({
          'schema': 1,
          'id': 'fit',
          'path': 'fit',
          'title': 'Fit',
          'views': [
            {
              'path': 'main',
              'title': 'Main',
              'sections': [
                {
                  'cards': [popup('plain', false), popup('measured', true)],
                },
              ],
            },
          ],
        }),
      );
      expect(manager.open('fit'), isTrue);
      Future<double> sheet(String hash) async {
        manager.openPopup(hash);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Scaffold(body: NativePopupLayer(manager: manager)),
          ),
        );
        await tester.pumpAndSettle();
        // Its template's empty text arrives.
        for (final t in [...socket.templates.values]) {
          t.$1({'result': ''});
        }
        await tester.pumpAndSettle();
        final h = tester.getSize(find.byType(SingleChildScrollView)).height;
        manager.closePopup();
        await tester.pumpAndSettle();
        return h;
      }

      final plain = await sheet('plain');
      // The first time it opens, the sheet fits the measured card, not the
      // guess, as it does the next time: with no text the card is its
      // padding alone, a gap under the heading.
      final first = await sheet('measured');
      final m = DashboardMetrics.of(ScreenClass.regular);
      expect(first, lessThanOrEqualTo(plain + m.gap + 2 * m.pad));
      expect(await sheet('measured'), first);
      manager.close();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a popup opens over the dashboard from a # link', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      manager.entities.applyCompressed({
        'a': {
          'light.hall': {
            's': 'on',
            'a': {'friendly_name': 'Hall'},
          },
        },
      });
      // A real file write, outside the test's fake clock.
      await tester.runAsync(
        () => manager.put({
          'schema': 1,
          'id': 'pop',
          'path': 'pop',
          'title': 'Pop',
          'views': [
            {
              'path': 'main',
              'title': 'Main',
              'sections': [
                {
                  'cards': [
                    {'type': 'heading', 'heading': 'Top'},
                    {
                      'type': 'popup',
                      'name': 'Lights',
                      'hash': 'lights',
                      'cards': [
                        {
                          'type': 'tile',
                          'entity': 'light.hall',
                          'name': 'Inside',
                        },
                      ],
                    },
                  ],
                },
              ],
            },
            {'path': 'other', 'title': 'Other'},
          ],
        }),
      );
      final d = manager.dashboards.value['pop']!;
      final m = DashboardMetrics.of(ScreenClass.regular);
      // The dashboard leaves it out of its section; the editor shows it.
      expect(
        layoutView(
          d.views.first,
          800,
          m,
          shows: (_) => true,
        ).cards.where((p) => p.card.isPopup),
        isEmpty,
      );
      expect(
        layoutView(d.views.first, 800, m).cards.where((p) => p.card.isPopup),
        hasLength(1),
      );
      expect(manager.open('pop'), isTrue);
      await manager.runAction(const {
        'action': 'navigate',
        'navigation_path': '#lights',
      });
      expect(manager.popup.value?.popupHash, 'lights');
      // Its cards' entities are watched while it is open.
      expect(socket.watched, contains('light.hall'));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: NativePopupLayer(manager: manager)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Inside'), findsOneWidget);
      expect(find.text('Lights'), findsOneWidget);
      // A sheet has no close button. A tap outside it closes it.
      expect(find.byTooltip('Close'), findsNothing);
      await tester.tapAt(const Offset(40, 40));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNull);
      expect(find.text('Inside'), findsNothing);
      // An unknown name opens nothing, and another view closes it.
      expect(manager.openPopup('#nowhere'), isFalse);
      expect(manager.openPopup('lights'), isTrue);
      manager.viewPath.value = 'other';
      expect(manager.popup.value, isNull);
      manager.close();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a popup opens at the bottom, or centered on a dashboard set '
        'that way', (tester) async {
      // [own] is the popup's own position, when it has one.
      Map<String, Object?> doc({bool centered = false, String? own}) => {
        'schema': 1,
        'id': 'place',
        'path': 'place',
        'title': 'Place',
        'popup_position': ?(centered ? 'center' : null),
        'views': [
          {
            'path': 'main',
            'title': 'Main',
            'sections': [
              {
                'cards': [
                  {
                    'type': 'popup',
                    'name': 'Lights',
                    'hash': 'lights',
                    'position': ?own,
                    'cards': [
                      {'type': 'heading', 'heading': 'Inside'},
                    ],
                  },
                ],
              },
            ],
          },
        ],
      };
      // The popup's surface, and the screen it is on.
      final surface = find.descendant(
        of: find.byType(NativePopupLayer),
        matching: find.byType(Material),
      );
      Future<Rect> opened(
        Size screen, {
        required bool centered,
        String? own,
      }) async {
        tester.view.physicalSize = screen;
        tester.view.devicePixelRatio = 1;
        await tester.runAsync(
          () => manager.put(doc(centered: centered, own: own)),
        );
        expect(manager.open('place'), isTrue);
        expect(manager.openPopup('lights'), isTrue);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Scaffold(body: NativePopupLayer(manager: manager)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Inside'), findsOneWidget);
        return tester.getRect(surface.first);
      }

      Future<void> closed() async {
        manager.closePopup();
        await tester.pumpAndSettle();
        manager.close();
      }

      BorderRadiusGeometry corners() =>
          (tester.widget<Material>(surface.first).shape!
                  as RoundedRectangleBorder)
              .borderRadius;
      addTearDown(tester.view.reset);

      // A wall tablet: a sheet against the bottom edge with its top
      // corners round, dragged down by its header to close, with no close
      // button.
      const tablet = Size(1280, 800);
      final sheet = await opened(tablet, centered: false);
      expect(sheet.bottom, tablet.height);
      expect(sheet.width, 760);
      expect(sheet.center.dx, tablet.width / 2);
      expect(corners(), const BorderRadius.vertical(top: Radius.circular(28)));
      expect(find.byTooltip('Close'), findsNothing);
      await tester.drag(find.text('Lights'), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNull);
      await closed();

      // Centered: in the middle of the screen, as wide, with every corner
      // round, and under the same limit on its height.
      final dialog = await opened(tablet, centered: true);
      expect(dialog.center, tablet.center(Offset.zero));
      expect(dialog.width, 760);
      expect(dialog.height, lessThanOrEqualTo(tablet.height * .88));
      expect(corners(), BorderRadius.circular(28));
      // It is not dragged away. Its close button and a tap outside it
      // close it.
      await tester.drag(find.text('Lights'), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNotNull);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNull);
      expect(manager.openPopup('lights'), isTrue);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(40, 40));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNull);
      await closed();

      // It fades in as it grows: partway in it is not all there yet.
      expect(manager.open('place'), isTrue);
      expect(manager.openPopup('lights'), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final fading = tester.widget<Opacity>(
        find.descendant(
          of: find.byType(NativePopupLayer),
          matching: find.byType(Opacity),
        ),
      );
      expect(fading.opacity, inExclusiveRange(0, 1));
      expect(tester.getRect(surface.first).width, lessThan(760));
      await tester.pumpAndSettle();
      expect(tester.getRect(surface.first), dialog);
      await closed();

      // A popup with a position of its own opens there whatever its
      // dashboard says: centered on a dashboard of sheets, and a sheet on a
      // dashboard of centered popups.
      expect(await opened(tablet, centered: false, own: 'center'), dialog);
      expect(corners(), BorderRadius.circular(28));
      await closed();
      expect(await opened(tablet, centered: true, own: 'bottom'), sheet);
      await closed();
      expect(await opened(tablet, centered: true, own: 'center'), dialog);
      await closed();
      expect(await opened(tablet, centered: false, own: 'bottom'), sheet);
      await closed();

      // A phone: the sheet is as wide as the screen, and a centered popup
      // keeps a margin on each side.
      const phone = Size(400, 860);
      final phoneSheet = await opened(phone, centered: false);
      expect(phoneSheet.width, phone.width);
      expect(phoneSheet.bottom, phone.height);
      await closed();
      final phoneDialog = await opened(phone, centered: true);
      expect(phoneDialog.width, phone.width - 32);
      expect(phoneDialog.center, phone.center(Offset.zero));
      await closed();
      expect(tester.takeException(), isNull);
    });

    testWidgets('a gauge draws its value in each style', (tester) async {
      manager.entities.applyCompressed({
        'a': {
          'sensor.power': {
            's': '750',
            'a': {'unit_of_measurement': 'W', 'friendly_name': 'Power'},
          },
        },
      });
      GaugePainter painter() => tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<GaugePainter>()
          .single;
      final segments = [
        {'from': 0, 'color': 'green'},
        {'from': 500, 'color': 'red'},
      ];
      for (final style in gaugeStyles) {
        final config = {
          'type': 'gauge',
          'entity': 'sensor.power',
          'gauge_style': style,
          'min': 0,
          'max': 1000,
          'segments': segments,
        };
        await pumpCard(tester, config);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('750 W', findRichText: true),
          findsOneWidget,
        );
        expect(find.text('Power'), findsOneWidget);
        final p = painter();
        expect(p.style, style);
        expect(p.fraction, closeTo(.75, 1e-9));
        final theme = DashboardTheme.of(tester.element(find.byType(GaugeCard)));
        // The value takes the color of the segment it is in.
        expect(p.color, cardColor(theme, 'red'));
        expect(p.bands, isEmpty);
        expect(tester.takeException(), isNull);
        // Half a section, and a bar as tall as a sensor's card.
        expect(DashboardCard.fromJson(config, 'g').grid, (
          columns: 6,
          rows: style == 'bar' ? 2 : 3,
        ));
      }
      // With a needle the whole track shows its segments.
      await pumpCard(tester, {
        'type': 'gauge',
        'entity': 'sensor.power',
        'needle': true,
        'max': 1000,
        'segments': segments,
      });
      await tester.pumpAndSettle();
      expect(painter().needle, isTrue);
      expect(painter().bands.map((b) => (b.from, b.to)), [(0, .5), (.5, 1)]);
      // A segment's label stands for the value.
      await pumpCard(tester, {
        'type': 'gauge',
        'entity': 'sensor.power',
        'name': 'Load',
        'max': 1000,
        'segments': [
          {'from': 700, 'color': 'red', 'label': 'High'},
        ],
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('High', findRichText: true), findsOneWidget);
      expect(find.textContaining('750', findRichText: true), findsNothing);
      expect(find.text('Load'), findsOneWidget);
      // Home Assistant's older severity reads as segments.
      expect(
        gaugeSegments({
          'severity': {'red': 80, 'green': 0, 'yellow': 40},
        }).map((s) => (s.from, s.color)),
        [(0, 'green'), (40, 'amber'), (80, 'red')],
      );
      expect(gaugeRange({'min': 10, 'max': 5}), (10, 11));
    });

    testWidgets('a mini graph draws its states, legend and history', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'sensor.inside': {
            's': '28.24',
            'a': {'unit_of_measurement': '°C'},
          },
          'sensor.outside': {
            's': '28.1',
            'a': {'unit_of_measurement': '°C'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'mini-graph',
        'name': 'Temperatura',
        'decimals': 1,
        'align_state': 'center',
        'entities': [
          {'entity': 'sensor.inside', 'name': 'Interior', 'color': '#3498db'},
          {'entity': 'sensor.outside', 'name': 'Exterior', 'color': '#c44d56'},
        ],
      });
      expect(find.text('Temperatura'), findsOneWidget);
      expect(find.textContaining('28.2'), findsOneWidget);
      expect(find.text('Interior'), findsOneWidget);
      expect(find.text('Exterior'), findsOneWidget);
      final graph = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<GraphPainter>()
          .single;
      expect(graph.lines.length, 2);
      expect(graph.lines.first.color, const Color(0xFF3498DB));
      expect(graph.lines.first.points.length, greaterThanOrEqualTo(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tile can show its brightness beside its name', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'light.hall': {
            's': 'on',
            'a': {
              'friendly_name': 'Hall',
              'brightness': 128,
              'supported_color_modes': ['brightness'],
            },
          },
        },
      });
      final tile = {
        'type': 'tile',
        'entity': 'light.hall',
        'features': [
          {'type': 'light-brightness'},
        ],
        'features_position': 'inline',
      };
      // One row, as Home Assistant's tile with features_position: inline.
      expect(DashboardCard.fromJson(tile, 'card').grid.rows, 1);
      expect(
        DashboardCard.fromJson({...tile, 'vertical': true}, 'card').grid.rows,
        3,
      );
      await pumpCard(tester, {
        ...tile,
        'grid_options': {'columns': 12},
      });
      final name = tester.getRect(find.text('Hall'));
      final bar = tester.getRect(find.byType(BrightnessFeature));
      // The bar sits to the right of the name, on the same line.
      expect(bar.left, greaterThan(name.right));
      expect((bar.center.dy - name.center.dy).abs(), lessThan(20));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a tile toggles, slides and steps its entity', (tester) async {
      manager.entities.applyCompressed({
        'a': {
          'switch.pump': {
            's': 'off',
            'a': {'friendly_name': 'Pump'},
          },
          'light.desk': {
            's': 'on',
            'a': {
              'friendly_name': 'Desk',
              'brightness': 128,
              'supported_color_modes': ['color_temp'],
              'color_mode': 'color_temp',
              'color_temp_kelvin': 2000,
              'min_color_temp_kelvin': 2000,
              'max_color_temp_kelvin': 6000,
            },
          },
          'cover.blind': {
            's': 'open',
            'a': {
              'friendly_name': 'Blind',
              'supported_features': 15,
              'current_position': 40,
            },
          },
          'cover.gate': {
            's': 'closed',
            'a': {'friendly_name': 'Gate', 'supported_features': 3},
          },
          'media_player.den': {
            's': 'playing',
            'a': {'friendly_name': 'Den', 'volume_level': .3},
          },
          'input_number.level': {
            's': '4',
            'a': {
              'friendly_name': 'Level',
              'min': 0,
              'max': 10,
              'step': .5,
              'unit_of_measurement': 'L',
            },
          },
        },
      });
      Map<String, Object?> tile(String entity, List<Object?> features) => {
        'type': 'tile',
        'entity': entity,
        'features': features,
      };
      Future<void> slide(double fraction) async {
        final bar = tester.getRect(find.byType(FeatureSlider));
        await tester.tapAt(
          Offset(bar.left + bar.width * fraction, bar.center.dy),
        );
      }

      // Toggle: off is the one picked, and on turns it on.
      await pumpCard(
        tester,
        tile('switch.pump', [
          {'type': 'toggle'},
        ]),
      );
      ModeButton toggle(String which) =>
          tester.widget<ModeButton>(find.byKey(ValueKey('toggle-$which')));
      expect(toggle('off').on, isTrue);
      expect(toggle('on').on, isFalse);
      await tester.tap(find.byKey(const ValueKey('toggle-on')));
      expect(socket.calls.last, 'homeassistant.turn_on switch.pump');
      await tester.tap(find.byKey(const ValueKey('toggle-off')));
      expect(socket.calls.last, 'homeassistant.turn_off switch.pump');

      // Three features under the name: a row for each.
      final desk = tile('light.desk', [
        {'type': 'light-brightness'},
        {'type': 'light-color-temp'},
        {'type': 'toggle'},
      ]);
      expect(DashboardCard.fromJson(desk, 'card').grid.rows, 4);
      await pumpCard(tester, desk, height: 320);
      expect(find.byType(FeatureSlider), findsNWidgets(2));
      expect(find.byType(ModeButton), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      // Color temperature: from the light's warmest to its coolest.
      await pumpCard(
        tester,
        tile('light.desk', [
          {'type': 'light-color-temp'},
        ]),
      );
      final temp = tester.widget<FeatureSlider>(find.byType(FeatureSlider));
      expect(temp.gradient, hasLength(7));
      expect(temp.value, 0);
      expect(temp.unset, isFalse);
      await slide(.5);
      expect(
        socket.calls.last,
        'light.turn_on light.desk {color_temp_kelvin: 4000, transition: 2}',
      );

      // Cover position, and a cover that only opens and closes.
      await pumpCard(
        tester,
        tile('cover.blind', [
          {'type': 'cover-position'},
        ]),
      );
      expect(
        tester.widget<FeatureSlider>(find.byType(FeatureSlider)).value,
        closeTo(.4, .001),
      );
      await slide(.75);
      expect(
        socket.calls.last,
        'cover.set_cover_position cover.blind {position: 75}',
      );
      await pumpCard(
        tester,
        tile('cover.gate', [
          {'type': 'cover-position'},
        ]),
      );
      await slide(.9);
      expect(socket.calls.last, 'cover.open_cover cover.gate');
      await slide(.1);
      expect(socket.calls.last, 'cover.close_cover cover.gate');

      // Volume.
      await pumpCard(
        tester,
        tile('media_player.den', [
          {'type': 'media-player-volume-slider'},
        ]),
      );
      await slide(.5);
      expect(
        socket.calls.last,
        'media_player.volume_set media_player.den {volume_level: 0.5}',
      );
      // Kept to 50%: the end of the bar sends 0.5, and 30% stands past
      // the middle of it.
      await pumpCard(
        tester,
        tile('media_player.den', [
          {'type': 'media-player-volume-slider', 'max_value': 50},
        ]),
      );
      expect(
        tester.widget<FeatureSlider>(find.byType(FeatureSlider)).value,
        closeTo(.6, .001),
      );
      await slide(.999);
      expect(
        socket.calls.last,
        'media_player.volume_set media_player.den {volume_level: 0.5}',
      );
      await slide(.5);
      expect(
        socket.calls.last,
        'media_player.volume_set media_player.den {volume_level: 0.25}',
      );
      // Under a range from 10% to 20%, 30% shows a full bar and the bar
      // sets nothing until it is touched.
      final calls = socket.calls.length;
      await pumpCard(
        tester,
        tile('media_player.den', [
          {
            'type': 'media-player-volume-slider',
            'min_value': 10,
            'max_value': 20,
          },
        ]),
      );
      expect(
        tester.widget<FeatureSlider>(find.byType(FeatureSlider)).value,
        1.0,
      );
      expect(socket.calls.length, calls);
      await slide(.001);
      expect(
        socket.calls.last,
        'media_player.volume_set media_player.den {volume_level: 0.1}',
      );

      // Numeric input as a slider, on the number's own steps.
      await pumpCard(
        tester,
        tile('input_number.level', [
          {'type': 'numeric-input', 'style': 'slider'},
        ]),
      );
      await slide(.72);
      expect(
        socket.calls.last,
        'input_number.set_value input_number.level {value: 7}',
      );

      // Numeric input as buttons: a run of taps makes one call.
      await pumpCard(
        tester,
        tile('input_number.level', [
          {'type': 'numeric-input'},
        ]),
      );
      expect(find.text('4 L'), findsOneWidget);
      final before = socket.calls.length;
      await tester.tap(find.byKey(const ValueKey('number-up')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('number-up')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('number-up')));
      await tester.pump();
      expect(find.text('5.5 L'), findsOneWidget);
      expect(socket.calls.length, before);
      await tester.pump(const Duration(seconds: 1));
      expect(socket.calls.length, before + 1);
      expect(
        socket.calls.last,
        'input_number.set_value input_number.level {value: 5.5}',
      );
      // Home Assistant's own value shows again once it settles.
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('4 L'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a thermostat tile picks its mode and steps its target', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'climate.hall': {
            's': 'heat',
            'a': {
              'friendly_name': 'Hall',
              'hvac_modes': ['off', 'heat', 'cool', 'heat_cool'],
              'temperature': 21,
              'target_temp_step': .5,
              'min_temp': 7,
              'max_temp': 22,
            },
          },
        },
      });
      final tile = {
        'type': 'tile',
        'entity': 'climate.hall',
        'features': [
          {'type': 'climate-hvac-modes', 'style': 'icons'},
          {'type': 'target-temperature'},
        ],
      };
      expect(DashboardCard.fromJson(tile, 'card').grid.rows, 3);
      await pumpCard(tester, tile);
      expect(find.byType(ModeButton), findsNWidgets(4));
      expect(
        tester.widget<ModeButton>(find.byKey(const ValueKey('hvac-heat'))).on,
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey('hvac-cool')));
      expect(
        socket.calls.last,
        'climate.set_hvac_mode climate.hall {hvac_mode: cool}',
      );
      // Its own modes only, as a dropdown unless it asks for buttons.
      await pumpCard(tester, {
        ...tile,
        'features': [
          {
            'type': 'climate-hvac-modes',
            'hvac_modes': ['off', 'heat'],
          },
        ],
      });
      expect(find.byType(ModeButton), findsNothing);
      expect(tester.widget<ModeDropdown>(find.byType(ModeDropdown)).modes, [
        'off',
        'heat',
      ]);

      await pumpCard(tester, tile);
      expect(find.text('21.0°'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('temperature-up')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('temperature-up')));
      await tester.pump();
      // It stops at the thermostat's highest.
      await tester.tap(find.byKey(const ValueKey('temperature-up')));
      await tester.pump();
      expect(find.text('22.0°'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(
        socket.calls.last,
        'climate.set_temperature climate.hall {temperature: 22.0}',
      );
      await tester.pump(const Duration(seconds: 5));

      // Heat and cool holds a range: both ends, each with its steps.
      manager.entities.applyCompressed({
        'c': {
          'climate.hall': {
            '+': {
              's': 'heat_cool',
              'a': {
                'temperature': null,
                'target_temp_low': 18,
                'target_temp_high': 21,
              },
            },
          },
        },
      });
      await tester.pump();
      expect(find.text('18.0°'), findsOneWidget);
      expect(find.text('21.0°'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('target_temp_low-down')));
      await tester.pump(const Duration(seconds: 1));
      expect(
        socket.calls.last,
        'climate.set_temperature climate.hall '
        '{target_temp_low: 17.5, target_temp_high: 21.0}',
      );
      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a lock and an alarm tile ask for their code', (tester) async {
      manager.entities.applyCompressed({
        'a': {
          'lock.front': {
            's': 'locked',
            'a': {'friendly_name': 'Front'},
          },
          'alarm_control_panel.home': {
            's': 'disarmed',
            'a': {
              'friendly_name': 'Home',
              // Home, away and night.
              'supported_features': 7,
              'code_format': 'number',
              'code_arm_required': false,
            },
          },
        },
      });
      Future<void> pump(Map<String, Object?> config) async {
        final card = DashboardCard.fromJson(config, 'card');
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Builder(
              builder: (context) => Scaffold(
                body: Stack(
                  children: [
                    Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        width: 600,
                        height: 160,
                        child: DashboardCardView(
                          card: card,
                          scope: CardScope(
                            manager,
                            DashboardTheme.of(context),
                            DashboardMetrics.of(ScreenClass.regular),
                          ),
                        ),
                      ),
                    ),
                    NativeConfirmLayer(manager: manager),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
      }

      // A lock with no code locks and unlocks at the tap.
      await pump({
        'type': 'tile',
        'entity': 'lock.front',
        'features': [
          {'type': 'lock-commands'},
        ],
      });
      ModeButton lock(String service) =>
          tester.widget<ModeButton>(find.byKey(ValueKey('lock-$service')));
      expect(lock('lock').on, isTrue);
      expect(lock('unlock').on, isFalse);
      await tester.tap(find.byKey(const ValueKey('lock-unlock')));
      await tester.pump();
      expect(manager.confirmation.value, isNull);
      expect(socket.calls.last, 'lock.unlock lock.front');

      // One with a code of digits asks on the keypad first.
      manager.entities.applyCompressed({
        'c': {
          'lock.front': {
            '+': {
              'a': {'code_format': r'^\d{4}$'},
            },
          },
        },
      });
      await tester.pump();
      var before = socket.calls.length;
      await tester.tap(find.byKey(const ValueKey('lock-unlock')));
      await tester.pump();
      expect(manager.confirmation.value?.code, 'number');
      expect(socket.calls.length, before);
      for (final k in ['1', '2', '3', '9']) {
        await tester.tap(find.byKey(ValueKey('code-key-$k')));
        await tester.pump();
      }
      // A dot for each digit, never the digits.
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('code-dots'))).data,
        '•' * 4,
      );
      await tester.tap(find.byKey(const ValueKey('code-key-delete')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('code-key-4')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('code-confirm')));
      await tester.pump();
      await tester.pump();
      expect(manager.confirmation.value, isNull);
      expect(socket.calls.last, 'lock.unlock lock.front {code: 1234}');

      // With a default code saved in Home Assistant it asks for none.
      socket.registryOptions = {
        'lock': {'default_code': '9999'},
      };
      await tester.tap(find.byKey(const ValueKey('lock-lock')));
      await tester.pump();
      await tester.pump();
      expect(manager.confirmation.value, isNull);
      expect(socket.calls.last, 'lock.lock lock.front');
      socket.registryOptions = null;

      // An alarm: a button for each mode it has, Disarmed last.
      await pump({
        'type': 'tile',
        'entity': 'alarm_control_panel.home',
        'features': [
          {'type': 'alarm-modes'},
        ],
      });
      expect(find.byType(ModeButton), findsNWidgets(4));
      expect(
        tester
            .widget<ModeButton>(find.byKey(const ValueKey('alarm-disarmed')))
            .on,
        isTrue,
      );
      // It arms with no code, as it says it needs none.
      await tester.tap(find.byKey(const ValueKey('alarm-armed_away')));
      await tester.pump();
      expect(manager.confirmation.value, isNull);
      expect(
        socket.calls.last,
        'alarm_control_panel.alarm_arm_away alarm_control_panel.home',
      );
      // Disarming asks, and leaving the dialog calls nothing.
      before = socket.calls.length;
      await tester.tap(find.byKey(const ValueKey('alarm-disarmed')));
      await tester.pump();
      expect(manager.confirmation.value?.code, 'number');
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump();
      expect(socket.calls.length, before);
      await tester.tap(find.byKey(const ValueKey('alarm-disarmed')));
      await tester.pump();
      for (final k in ['4', '2']) {
        await tester.tap(find.byKey(ValueKey('code-key-$k')));
        await tester.pump();
      }
      await tester.tap(find.byKey(const ValueKey('code-confirm')));
      await tester.pump();
      await tester.pump();
      expect(
        socket.calls.last,
        'alarm_control_panel.alarm_disarm alarm_control_panel.home {code: 42}',
      );

      // Its own modes only.
      await pump({
        'type': 'tile',
        'entity': 'alarm_control_panel.home',
        'features': [
          {
            'type': 'alarm-modes',
            'modes': ['armed_home', 'disarmed'],
          },
        ],
      });
      expect(find.byType(ModeButton), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a fan tile sets the speed with a button for each', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'fan.bedroom': {
            's': 'on',
            'a': {
              'friendly_name': 'Bedroom fan',
              'supported_features': 1,
              'percentage': 33,
              'percentage_step': 33.333333333333336,
            },
          },
        },
      });
      final tile = {
        'type': 'tile',
        'entity': 'fan.bedroom',
        'features': [
          {'type': 'fan-speed'},
        ],
      };
      expect(DashboardCard.fromJson(tile, 'card').grid.rows, 2);
      await pumpCard(tester, tile);
      // Off and the fan's three speeds, the one it runs at picked.
      ModeButton button(int percentage) => tester.widget<ModeButton>(
        find.byKey(ValueKey('fan-speed-$percentage')),
      );
      expect(find.byType(ModeButton), findsNWidgets(4));
      expect(
        [
          for (final p in [0, 33, 66, 100]) button(p).on,
        ],
        [false, true, false, false],
      );
      expect(button(0).icon, 'mdi:fan-off');
      expect(button(100).icon, 'mdi:fan-speed-3');
      // The second of three speeds goes out as 66, rounded down: a fan
      // takes the third for 67.
      await tester.tap(find.byKey(const ValueKey('fan-speed-66')));
      expect(
        socket.calls.last,
        'fan.set_percentage fan.bedroom {percentage: 66}',
      );
      await tester.tap(find.byKey(const ValueKey('fan-speed-0')));
      expect(socket.calls.last, 'fan.turn_off fan.bedroom');

      // Off: the off button is the one picked.
      manager.entities.applyCompressed({
        'c': {
          'fan.bedroom': {
            '+': {'s': 'off'},
          },
        },
      });
      await tester.pump();
      expect(button(0).on, isTrue);
      expect(button(33).on, isFalse);

      // A fan with more than four speeds takes a bar, set to the nearest
      // of its speeds.
      manager.entities.applyCompressed({
        'c': {
          'fan.bedroom': {
            '+': {
              's': 'on',
              'a': {'percentage': 50, 'percentage_step': 10},
            },
          },
        },
      });
      await tester.pump();
      expect(find.byType(ModeButton), findsNothing);
      final bar = tester.getRect(find.byType(FeatureSlider));
      await tester.tapAt(Offset(bar.left + bar.width * .72, bar.center.dy));
      expect(
        socket.calls.last,
        'fan.set_percentage fan.bedroom {percentage: 70}',
      );

      // A fan with six speeds reports 16 at its first and 66 at its
      // fourth. The bar sends the same and not 17 and 67, which the fan
      // takes as its second and its fifth.
      manager.entities.applyCompressed({
        'c': {
          'fan.bedroom': {
            '+': {
              'a': {'percentage': 16, 'percentage_step': 16.666666666666668},
            },
          },
        },
      });
      await tester.pump();
      expect(
        tester.widget<FeatureSlider>(find.byType(FeatureSlider)).value,
        .16,
      );
      for (final (at, percentage) in [
        (.15, 16),
        (.35, 33),
        (.5, 50),
        (.68, 66),
        (.85, 83),
        (1.0, 100),
      ]) {
        await tester.tapAt(
          Offset(bar.left + (bar.width - 1) * at, bar.center.dy),
        );
        expect(
          socket.calls.last,
          'fan.set_percentage fan.bedroom {percentage: $percentage}',
        );
      }

      // A fan in a preset mode, such as an air purifier on auto, is on
      // and reports no speed: none of its buttons is picked.
      manager.entities.applyCompressed({
        'c': {
          'fan.bedroom': {
            '+': {
              'a': {'percentage': null, 'percentage_step': 25},
            },
          },
        },
      });
      await tester.pump();
      expect(find.byType(ModeButton), findsNWidgets(5));
      expect([
        for (final p in [0, 25, 50, 75, 100]) button(p).on,
      ], everyElement(isFalse));
      expect(button(100).icon, 'mdi:fan-plus');

      // A fan that takes no speed is off or on.
      manager.entities.applyCompressed({
        'c': {
          'fan.bedroom': {
            '+': {
              'a': {'supported_features': 0},
            },
          },
        },
      });
      await tester.pump();
      expect(find.byType(ModeButton), findsNWidgets(2));
      expect(button(100).icon, 'mdi:fan');
      expect(button(100).on, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a lock and a battery wear the color of their state', (
      tester,
    ) async {
      EntityState lock(String state) =>
          EntityState(entityId: 'lock.front', state: state);
      EntityState battery(String level) => EntityState(
        entityId: 'sensor.phone_battery',
        state: level,
        attributes: const {'device_class': 'battery'},
      );
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      // In every theme, the ones without Home Assistant's colors too: a
      // lock was one green there, locked or not.
      for (final id in ['default', 'glass', 'notebook', 'wood', 'linen']) {
        final t = DashboardTheme.of(context, id: id);
        final locked = t.domainColor(lock('locked'));
        final unlocked = t.domainColor(lock('unlocked'));
        final moving = t.domainColor(lock('unlocking'));
        expect({locked, unlocked, moving}, hasLength(3), reason: id);
        expect(t.domainColor(lock('jammed')), unlocked, reason: id);
        expect(t.domainColor(lock('locking')), moving, reason: id);
        // A battery: green from 70%, orange from 30% and red under it.
        expect(t.domainColor(battery('100')), locked, reason: id);
        expect(t.domainColor(battery('70')), locked, reason: id);
        expect(t.domainColor(battery('69')), moving, reason: id);
        expect(t.domainColor(battery('30')), moving, reason: id);
        expect(t.domainColor(battery('29')), unlocked, reason: id);
      }
      expect(wearsStateColor(lock('locked')), isTrue);
      expect(wearsStateColor(lock('unavailable')), isFalse);
      expect(wearsStateColor(battery('40')), isTrue);
      expect(wearsStateColor(battery('unavailable')), isFalse);
      // Any other sensor has no color of its own.
      expect(
        wearsStateColor(
          const EntityState(entityId: 'sensor.power', state: '40'),
        ),
        isFalse,
      );
      // Home Assistant's icon for the level.
      expect(batteryIcon(100), 'mdi:battery');
      expect(batteryIcon(96), 'mdi:battery');
      expect(batteryIcon(84), 'mdi:battery-80');
      expect(batteryIcon(45), 'mdi:battery-50');
      expect(batteryIcon(8), 'mdi:battery-10');
      expect(batteryIcon(5), 'mdi:battery-alert-variant-outline');

      // On a tile the battery's icon is the level's, in its color.
      manager.entities.applyCompressed({
        'a': {
          'sensor.phone_battery': {
            's': '18',
            'a': {
              'friendly_name': 'Phone',
              'device_class': 'battery',
              'unit_of_measurement': '%',
            },
          },
          'lock.front': {
            's': 'locked',
            'a': {'friendly_name': 'Front door'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'tile',
        'entity': 'sensor.phone_battery',
      });
      final theme = DashboardTheme.of(context);
      var icon = tester.widget<MdiIcon>(find.byType(MdiIcon));
      expect(icon.name, 'mdi:battery-20');
      expect(icon.color, theme.domainColor(battery('18')));
      expect(icon.color, isNot(theme.domainColor(battery('90'))));

      // In a list a locked lock is green and no longer muted, and the
      // battery is red.
      await pumpCard(tester, {
        'type': 'glance',
        'entities': ['lock.front', 'sensor.phone_battery'],
      });
      final icons = tester.widgetList<MdiIcon>(find.byType(MdiIcon)).toList();
      expect(icons[0].color, theme.domainColor(lock('locked')));
      expect(icons[1].color, theme.domainColor(battery('18')));
      icon = icons[0];
      expect(icon.color, isNot(theme.muted));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a fan sets its speed and its power in more info', (
      tester,
    ) async {
      manager.open('office');
      manager.entities.applyCompressed({
        'a': {
          'fan.bedroom': {
            's': 'on',
            'a': {
              'friendly_name': 'Bedroom fan',
              'supported_features': 1,
              'percentage': 33,
              'percentage_step': 33.333333333333336,
            },
          },
        },
      });
      await pumpScreen(tester, const Size(1280, 800));
      manager.showMoreInfo('fan.bedroom');
      await tester.pumpAndSettle();
      expect(find.text('33%', findRichText: true), findsOneWidget);
      // A touch three quarters up the bar comes to rest on the nearest
      // of the fan's three speeds.
      final bar = tester.getRect(find.bySemanticsLabel('Speed'));
      await tester.tapAt(Offset(bar.center.dx, bar.top + bar.height * .25));
      await tester.pump();
      expect(
        socket.calls.last,
        'fan.set_percentage fan.bedroom {percentage: 66}',
      );
      expect(find.text('66%', findRichText: true), findsOneWidget);
      // The bottom of the bar is off.
      await tester.tapAt(Offset(bar.center.dx, bar.bottom - 4));
      await tester.pump();
      expect(socket.calls.last, 'fan.turn_off fan.bedroom');
      // The power button under it.
      await tester.tap(find.bySemanticsLabel('Turn off'));
      expect(socket.calls.last, 'fan.turn_off fan.bedroom');
      manager.entities.applyCompressed({
        'c': {
          'fan.bedroom': {
            '+': {'s': 'off'},
          },
        },
      });
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Turn on'));
      expect(socket.calls.last, 'fan.turn_on fan.bedroom');
      expect(tester.takeException(), isNull);

      // A fan that takes no speed keeps the big toggle.
      manager.entities.applyCompressed({
        'c': {
          'fan.bedroom': {
            '+': {
              'a': {'supported_features': 0},
            },
          },
        },
      });
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Speed'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a sensor shows the decimals Home Assistant sets for it', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'sensor.soil': {
            's': '41.45',
            'a': {'friendly_name': 'Soil', 'unit_of_measurement': '°F'},
          },
          'sensor.power': {
            's': '1234.5',
            'a': {'friendly_name': 'Power', 'unit_of_measurement': 'W'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'entities',
        'entities': ['sensor.soil', 'sensor.power'],
      });
      // Without a precision, as the state came.
      expect(find.text('41.45 °F'), findsOneWidget);
      expect(find.text('1,234.5 W'), findsOneWidget);
      manager.precisions.value = {'sensor.soil': 1, 'sensor.power': 0};
      await pumpCard(tester, {
        'type': 'entities',
        'entities': ['sensor.soil', 'sensor.power'],
      });
      expect(find.text('41.5 °F'), findsOneWidget);
      expect(find.text('1,235 W'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a mini graph shows min, average and max and colors its '
        'line by value', (tester) async {
      manager.entities.applyCompressed({
        'a': {
          'sensor.grid': {
            's': '2311',
            'a': {'unit_of_measurement': 'W'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'mini-graph',
        'entities': [
          {'entity': 'sensor.grid'},
        ],
        'show': {
          'name': false,
          'icon': false,
          'extrema': true,
          'average': true,
        },
        'color_thresholds': [
          {'value': 2800, 'color': '#4caf50'},
          {'value': 0, 'color': '#95a5a6'},
          {'value': 6500, 'color': '#e74c3c'},
        ],
      });
      expect(find.text('Min'), findsOneWidget);
      expect(find.text('Avg'), findsOneWidget);
      expect(find.text('Max'), findsOneWidget);
      final graph = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<GraphPainter>()
          .single;
      // The thresholds, lowest first, color the line by value.
      expect(
        [for (final (v, _) in graph.lines.single.thresholds) v],
        [0, 2800, 6500],
      );
      // A line of its own color is not colored by value.
      await pumpCard(tester, {
        'type': 'mini-graph',
        'entities': [
          {'entity': 'sensor.grid', 'color': '#3498db'},
        ],
        'color_thresholds': [
          {'value': 0, 'color': '#95a5a6'},
        ],
      });
      expect(
        tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<GraphPainter>()
            .single
            .lines
            .single
            .thresholds,
        isEmpty,
      );
      expect(find.text('Min'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a stack lays its cards out and can frame them as one', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'light.desk': {
            's': 'on',
            'a': {'friendly_name': 'Desk'},
          },
          'light.hall': {
            's': 'off',
            'a': {'friendly_name': 'Hall'},
          },
        },
      });
      final m = DashboardMetrics.of(ScreenClass.regular);
      Map<String, Object?> stack(String type, {bool frame = false}) => {
        'type': type,
        if (frame) 'frame': true,
        'cards': [
          {'type': 'tile', 'entity': 'light.desk'},
          {'type': 'tile', 'entity': 'light.hall'},
          // A stack in a stack is left out.
          {'type': 'vertical-stack', 'cards': <Object?>[]},
        ],
      };
      final vertical = DashboardCard.fromJson(stack('vertical-stack'), 's');
      expect(vertical.stackCards, hasLength(2));
      expect(vertical.entityIds, {'light.desk', 'light.hall'});
      expect(vertical.autoHeight, isTrue);
      // One under the other with a gap, or with none as one card.
      final tile = m.rowHeight;
      expect(cardAutoHeight(vertical, 600, m), tile * 2 + m.gap);
      expect(
        cardAutoHeight(
          DashboardCard.fromJson(stack('vertical-stack', frame: true), 's'),
          600,
          m,
        ),
        tile * 2,
      );
      // Side by side in equal widths, as tall as one.
      final across = stackLayout(
        DashboardCard.fromJson(stack('horizontal-stack'), 's'),
        600,
        m,
      );
      expect(across.height, tile);
      expect(across.cards[1].$2.left, (600 - m.gap) / 2 + m.gap);
      await pumpCard(tester, stack('horizontal-stack', frame: true));
      expect(find.text('Desk'), findsOneWidget);
      expect(find.text('Hall'), findsOneWidget);
      expect(
        tester.getRect(find.text('Hall')).left,
        greaterThan(tester.getRect(find.text('Desk')).right),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a badge wears its own icon color and its own colors by '
        'state', (tester) async {
      manager.entities.applyCompressed({
        'a': {
          'sensor.loft': {
            's': '21.4',
            'a': {'friendly_name': 'Loft', 'unit_of_measurement': '°C'},
          },
          'sensor.gone': {'s': 'unavailable', 'a': <String, Object?>{}},
        },
      });
      setState('binary_sensor.window', 'off');
      setState('binary_sensor.door', 'on');
      const red = Color(0xFFFF0000), green = Color(0xFF00C853);
      const navy = Color(0xFF102040), amber = Color(0xFFFFAB00);
      Map<String, Object?> badges({bool whenOff = false}) => {
        'type': 'badges',
        'show_state': false,
        'color_when_off': ?(whenOff ? true : null),
        'entities': [
          {'entity': 'sensor.loft', 'name': 'Reading', 'color': '#ff0000'},
          {'entity': 'sensor.gone', 'name': 'Gone', 'color': '#ff0000'},
          {'entity': 'binary_sensor.door', 'name': 'Open', 'color': '#ff0000'},
          {
            'entity': 'binary_sensor.window',
            'name': 'Shut',
            'color': '#ff0000',
          },
          // Its own colors while it is off, before the card's.
          {
            'entity': 'binary_sensor.window',
            'name': 'Ruled',
            'color_rules': [
              {
                'conditions': [
                  {'condition': 'state', 'state': 'off'},
                ],
                'color': '#00c853',
                'background_color': '#102040',
              },
            ],
          },
          // And one that asks about another entity.
          {
            'entity': 'sensor.loft',
            'name': 'Follows',
            'color_rules': [
              {
                'conditions': [
                  {
                    'condition': 'state',
                    'entity': 'binary_sensor.door',
                    'state': 'on',
                  },
                ],
                'background_color': '#102040',
              },
            ],
          },
        ],
        // The card's colors, for every badge by its own entity.
        'color_rules': [
          {
            'conditions': [
              {'condition': 'state', 'state': 'on'},
            ],
            'background_color': '#ffab00',
          },
        ],
      };
      Color iconOf(String name) => tester
          .widget<MdiIcon>(
            find
                .descendant(
                  of: find
                      .ancestor(
                        of: find.text(name),
                        matching: find.byType(InkWell),
                      )
                      .first,
                  matching: find.byType(MdiIcon),
                )
                .first,
          )
          .color;
      await pumpCard(tester, badges(), width: 900);
      // A sensor is neither on nor off: its own color shows whatever it
      // reads. One that cannot be reached stays muted.
      expect(iconOf('Reading'), red);
      expect(iconOf('Gone'), isNot(red));
      // An entity that is on or off shows it while on, and off only when
      // the card keeps the colors then.
      expect(iconOf('Open'), red);
      expect(iconOf('Shut'), isNot(red));
      // A badge's own rules color it, and the card's where its own give
      // nothing: the window is off, so the card's rule is not met.
      expect(iconOf('Ruled'), green);
      expect(cardFillOf(tester, 'Ruled'), navy);
      expect(cardFillOf(tester, 'Open'), amber);
      expect(cardFillOf(tester, 'Shut'), isNot(amber));
      // A rule that names another entity follows that one.
      expect(cardFillOf(tester, 'Follows'), navy);
      setState('binary_sensor.door', 'off');
      await tester.pump();
      expect(cardFillOf(tester, 'Follows'), isNot(navy));
      // The window opens: its own rule lets go and the card's takes over.
      setState('binary_sensor.window', 'on');
      await tester.pump();
      expect(iconOf('Ruled'), isNot(green));
      expect(cardFillOf(tester, 'Ruled'), amber);
      expect(iconOf('Shut'), red);
      // Icon colors when off keeps an off entity's own color.
      setState('binary_sensor.window', 'off');
      await pumpCard(tester, badges(whenOff: true), width: 900);
      expect(iconOf('Shut'), red);
      expect(iconOf('Gone'), red);
      // What a badge's own rules read is among what the card watches.
      expect(
        DashboardCard.fromJson(badges(), 'b').entityIds,
        containsAll(['sensor.loft', 'binary_sensor.door']),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Grid card puts its cards in rows of its columns', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          for (final id in ['a', 'b', 'c', 'd', 'e'])
            'light.grid_$id': {
              's': 'on',
              'a': {'friendly_name': 'Lamp ${id.toUpperCase()}'},
            },
        },
      });
      final m = DashboardMetrics.of(ScreenClass.regular);
      Map<String, Object?> grid({int? columns, int count = 5}) => {
        'type': 'grid',
        'columns': ?columns,
        'cards': [
          for (final id in ['a', 'b', 'c', 'd', 'e'].take(count))
            {'type': 'tile', 'entity': 'light.grid_$id'},
          // A grid holds plain cards only, as a stack.
          {'type': 'vertical-stack', 'cards': <Object?>[]},
          {'type': 'grid', 'cards': <Object?>[]},
        ],
      };
      final three = DashboardCard.fromJson(grid(), 'g');
      expect(three.holds, isTrue);
      expect(three.stackCards, hasLength(5));
      expect(three.gridColumns, 3);
      expect(three.autoHeight, isTrue);
      expect(three.entityIds, hasLength(5));
      // Three across by default: five cards make two rows of equal
      // columns with a gap between.
      final tile = m.rowHeight;
      final laid = stackLayout(three, 600, m);
      final w = (600 - 2 * m.gap) / 3;
      expect(laid.height, tile * 2 + m.gap);
      expect(cardAutoHeight(three, 600, m), laid.height);
      expect(laid.cards[0].$2, Rect.fromLTWH(0, 0, w, tile));
      expect(laid.cards[2].$2.left, closeTo(2 * (w + m.gap), .001));
      expect(laid.cards[3].$2, Rect.fromLTWH(0, tile + m.gap, w, tile));
      expect(laid.cards[4].$2.left, closeTo(w + m.gap, .001));
      // Two columns make three rows, and one column is a vertical stack.
      final two = DashboardCard.fromJson(grid(columns: 2), 'g');
      expect(stackLayout(two, 600, m).height, tile * 3 + m.gap * 2);
      expect(stackLayout(two, 600, m).cards[1].$2.width, (600 - m.gap) / 2);
      final one = DashboardCard.fromJson(grid(columns: 1, count: 2), 'g');
      expect(stackLayout(one, 600, m).height, tile * 2 + m.gap);
      // A number out of range is three again.
      expect(DashboardCard.fromJson(grid(columns: 0), 'g').gridColumns, 3);
      expect(DashboardCard.fromJson(grid(columns: 9), 'g').gridColumns, 3);
      // A row is as tall as its tallest card.
      final mixed = DashboardCard.fromJson({
        'type': 'grid',
        'columns': 2,
        'cards': [
          {'type': 'tile', 'entity': 'light.grid_a'},
          {'type': 'sensor', 'entity': 'light.grid_b'},
          {'type': 'tile', 'entity': 'light.grid_c'},
        ],
      }, 'g');
      final rows = stackLayout(mixed, 600, m);
      expect(rows.cards[0].$2.height, rows.cards[1].$2.height);
      expect(rows.cards[0].$2.height, greaterThan(tile));
      expect(rows.cards[2].$2.height, tile);
      // Square cells: every row as tall as a column is wide, whatever its
      // cards. Only true makes them so.
      final square = DashboardCard.fromJson({...grid(), 'square': true}, 'g');
      expect(square.gridSquare, isTrue);
      final squares = stackLayout(square, 600, m);
      for (final (_, at) in squares.cards) {
        expect(at.width, closeTo(w, .001));
        expect(at.height, closeTo(w, .001));
      }
      expect(squares.cards[3].$2.top, closeTo(w + m.gap, .001));
      expect(squares.height, closeTo(w * 2 + m.gap, .001));
      expect(cardAutoHeight(square, 600, m), squares.height);
      for (final not in [false, 'yes', 1, null]) {
        expect(
          DashboardCard.fromJson({...grid(), 'square': not}, 'g').gridSquare,
          isFalse,
          reason: '$not',
        );
      }
      // The key means nothing on another card.
      expect(
        DashboardCard.fromJson({
          'type': 'vertical-stack',
          'square': true,
          'cards': <Object?>[],
        }, 's').gridSquare,
        isFalse,
      );
      // What may go where: a grid inside a tab, a page or a popup, and no
      // holder inside a grid or a grid inside a stack.
      expect(fitsInside('tabs', 'grid'), isTrue);
      expect(fitsInside('swipe', 'grid'), isTrue);
      expect(fitsInside('popup', 'grid'), isTrue);
      expect(fitsInside('grid', 'tile'), isTrue);
      expect(fitsInside('grid', 'vertical-stack'), isFalse);
      expect(fitsInside('grid', 'grid'), isFalse);
      expect(fitsInside('vertical-stack', 'grid'), isFalse);
      expect(newCard('grid'), {'type': 'grid', 'cards': <Object?>[]});

      // Drawn: the first three side by side, the fourth under the first.
      await pumpCard(tester, grid(), height: 2 * tile + m.gap);
      Rect at(String name) => tester.getRect(
        find
            .ancestor(of: find.text(name), matching: find.byType(CardShell))
            .first,
      );
      expect(at('Lamp B').left, greaterThan(at('Lamp A').right));
      expect(at('Lamp C').left, greaterThan(at('Lamp B').right));
      expect(at('Lamp A').top, at('Lamp C').top);
      expect(at('Lamp D').left, at('Lamp A').left);
      expect(at('Lamp D').top, closeTo(at('Lamp A').bottom + m.gap, .01));
      expect(at('Lamp E').left, at('Lamp B').left);
      expect(at('Lamp A').width, closeTo(w, .01));
      expect(at('Lamp A').height, tile);
      // Drawn with square cells.
      await pumpCard(tester, {
        ...grid(),
        'square': true,
      }, height: 2 * w + m.gap);
      expect(at('Lamp A').width, closeTo(w, .01));
      expect(at('Lamp A').height, closeTo(w, .01));
      expect(at('Lamp D').top, closeTo(at('Lamp A').bottom + m.gap, .01));
      // As a tab of a Tabs card, which is what a grid was asked for.
      await pumpCard(tester, {
        'type': 'tabs',
        'cards': [
          {...grid(columns: 2, count: 4), 'tab_name': 'Lamps'},
          {'type': 'tile', 'entity': 'light.grid_e', 'tab_name': 'One'},
        ],
      }, height: 400);
      expect(at('Lamp B').left, greaterThan(at('Lamp A').right));
      expect(at('Lamp C').left, at('Lamp A').left);
      expect(at('Lamp C').top, greaterThan(at('Lamp A').bottom));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Tabs card puts its tabs at the start, in the middle or at '
        'the end', (tester) async {
      manager.entities.applyCompressed({
        'a': {
          'light.tab_a': {
            's': 'on',
            'a': {'friendly_name': 'Lamp A'},
          },
        },
      });
      Map<String, Object?> tabs([Object? alignment, int count = 2]) => {
        'type': 'tabs',
        'alignment': ?alignment,
        'cards': [
          for (var i = 0; i < count; i++)
            {'type': 'tile', 'entity': 'light.tab_a', 'tab_name': 'Tab $i'},
        ],
      };
      Rect tab(int i) => tester.getRect(
        find
            .ancestor(of: find.text('Tab $i'), matching: find.byType(CardShell))
            .first,
      );
      // At the start with nothing set, as before, and with what is no
      // alignment.
      final bar = tabBarHeight(DashboardMetrics.of(ScreenClass.regular));
      for (final start in [null, 'start', 'top', 4]) {
        await pumpCard(tester, tabs(start));
        final card = tester.getRect(find.byType(TabsCard));
        // Each tab is as tall as the row of tabs.
        expect(tab(0).height, bar, reason: '$start');
        expect(tab(1).height, bar, reason: '$start');
        expect(tab(0).top, card.top, reason: '$start');
        expect(tab(0).left, card.left, reason: '$start');
        expect(tab(1).right, lessThan(card.center.dx), reason: '$start');
      }
      await pumpCard(tester, tabs('center'));
      var card = tester.getRect(find.byType(TabsCard));
      expect((tab(0).left + tab(1).right) / 2, closeTo(card.center.dx, .01));
      expect(tab(0).height, bar);
      await pumpCard(tester, tabs('end'));
      card = tester.getRect(find.byType(TabsCard));
      expect(tab(1).height, bar);
      expect(tab(1).right, closeTo(card.right, .01));
      expect(tab(0).left, greaterThan(card.center.dx));
      // A tap still picks the tab.
      await tester.tap(find.text('Tab 1'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // More tabs than fit start at the left edge whatever the alignment
      // and scroll sideways.
      await pumpCard(tester, tabs('center', 14), width: 300);
      card = tester.getRect(find.byType(TabsCard));
      expect(tab(0).left, card.left);
      await tester.drag(find.text('Tab 1'), const Offset(-200, 0));
      await tester.pump();
      expect(tab(1).left, lessThan(card.left));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a clock and weather card lists the days ahead', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'weather.home': {
            's': 'rainy',
            'a': {'temperature': 27, 'temperature_unit': '°C'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.home',
      });
      final now = DateTime.now();
      socket.forecastEvents!({
        'type': 'daily',
        'forecast': [
          for (var i = 0; i < 5; i++)
            {
              'datetime': now.add(Duration(days: i)).toIso8601String(),
              'condition': 'sunny',
              'temperature': 31,
              'templow': 25,
            },
        ],
      });
      await tester.pump();
      // Three days by default, each with its low and its high.
      expect(find.text('31°C'), findsNWidgets(3));
      expect(find.text('25°C'), findsNWidgets(3));
      final digits = '${now.minute}'.padLeft(2, '0');
      expect(find.textContaining(':$digits'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a clock and weather card draws a wide day label whole', (
      tester,
    ) async {
      // A system font size of 130%, where "Mon" and "Wed" are wider than
      // the day column's usual 2.6 times the row's font.
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      manager.entities.applyCompressed({
        'a': {
          'weather.home': {
            's': 'cloudy',
            'a': {'temperature': 34, 'temperature_unit': '°F'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.home',
      });
      // A Monday, a Tuesday and a Wednesday.
      final days = [for (var i = 0; i < 3; i++) DateTime(2030, 1, 7 + i)];
      expect(days.first.weekday, DateTime.monday);
      socket.forecastEvents!({
        'type': 'daily',
        'forecast': [
          for (final (i, day) in days.indexed)
            {
              'datetime': day.toIso8601String(),
              'condition': 'sunny',
              'temperature': 54,
              'templow': 31 + i,
            },
        ],
      });
      await tester.pump();
      final lefts = <double>{}, lows = <double>{};
      for (final (i, day) in days.indexed) {
        final label = find.text(shortWeekdayName(day));
        expect(label, findsOneWidget);
        final drawn = tester.renderObject<RenderParagraph>(label);
        // Every letter is on the one line the row shows.
        expect(drawn.didExceedMaxLines, isFalse, reason: '$day');
        lefts.add(tester.getTopLeft(label).dx);
        lows.add(tester.getTopRight(find.text('${31 + i}°F')).dx);
      }
      // The rows keep their columns: the labels start on one line and the
      // lows end on one.
      expect(lefts, hasLength(1));
      expect(lows, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a clock and weather card draws a wide temperature whole', (
      tester,
    ) async {
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      manager.entities.applyCompressed({
        'a': {
          'weather.home': {
            's': 'sunny',
            'a': {'temperature': 98, 'temperature_unit': '°F'},
          },
        },
      });
      Future<void> pumpAt(double scale, double width) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await pumpCard(tester, {
          'type': 'clock-weather',
          'entity': 'weather.home',
        }, width: width);
        socket.forecastEvents!({
          'type': 'daily',
          'forecast': [
            for (var i = 0; i < 3; i++)
              {
                'datetime': DateTime(2030, 1, 7 + i).toIso8601String(),
                'condition': 'sunny',
                'temperature': 100,
                'templow': -10,
              },
          ],
        });
        await tester.pump();
      }

      // A system font size of 130% on a narrow card, where "-10°F" and
      // "100°F" are wider than the temperature columns' usual 2.9 times
      // the row's font.
      await pumpAt(1.3, 260);
      for (final shown in ['-10°F', '100°F']) {
        expect(find.text(shown), findsNWidgets(3));
        for (final drawn in tester.renderObjectList<RenderParagraph>(
          find.text(shown),
        )) {
          expect(drawn.didExceedMaxLines, isFalse, reason: shown);
        }
      }
      expect(tester.takeException(), isNull);
      // With no room for wider columns the bar keeps its place and the
      // row stays inside the card.
      await pumpAt(1.5, 200);
      expect(find.text('100°F'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a clock and weather card lists a twice daily forecast', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'weather.knyc': {
            's': 'sunny',
            'a': {'temperature': 27, 'temperature_unit': '°C'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.knyc',
      });
      // The National Weather Service has no daily forecast: Home Assistant
      // refuses that subscription, and the twice daily one is opened.
      expect(socket.halfDayEvents, isEmpty);
      socket.forecastRefused!(
        'The weather entity does not support forecast type: daily',
        forecastNotSupported,
      );
      expect(socket.halfDayEvents, hasLength(1));
      // Refused again as the connection comes back: still the one.
      socket.forecastRefused!(
        'The weather entity does not support forecast type: daily',
        forecastNotSupported,
      );
      expect(socket.halfDayEvents, hasLength(1));
      final now = DateTime.now();
      String at(int days, int hour) => DateTime(
        now.year,
        now.month,
        now.day + days,
        hour,
      ).toUtc().toIso8601String();
      Map<String, Object?> half(int days, bool daytime, int temperature) => {
        'datetime': at(days, daytime ? 6 : 18),
        'is_daytime': daytime,
        'condition': daytime ? 'sunny' : 'clear-night',
        'temperature': temperature,
      };
      socket.halfDayEvents.values.single({
        'type': 'twice_daily',
        'forecast': [
          // The evening: what is left of today is its night.
          half(0, false, 11),
          half(1, true, 21),
          half(1, false, 13),
          half(2, true, 22),
          half(2, false, 14),
        ],
      });
      await tester.pump();
      for (final shown in ['11°C', '21°C', '13°C', '22°C', '14°C']) {
        expect(find.text(shown), findsOneWidget, reason: shown);
      }
      for (var i = 0; i < 3; i++) {
        expect(
          find.text(shortWeekdayName(now.add(Duration(days: i)))),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);

      // A daily forecast after all, as from an entity that was not ready
      // the first time: the twice daily subscription ends.
      final half0 = socket.halfDayEvents.keys.single;
      socket.forecastEvents!({
        'type': 'daily',
        'forecast': [
          {
            'datetime': now.toIso8601String(),
            'condition': 'sunny',
            'temperature': 31,
            'templow': 25,
          },
        ],
      });
      await tester.pump();
      expect(socket.unsubscribed, contains(half0));
      expect(find.text('31°C'), findsOneWidget);
      expect(find.text('21°C'), findsNothing);
    });

    testWidgets('a clock and weather card lists an hourly forecast as days', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'weather.openweathermap': {
            's': 'cloudy',
            'a': {'temperature': 9, 'temperature_unit': '°C'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.openweathermap',
      });
      // OpenWeatherMap's free forecast is hourly alone: Home Assistant
      // refuses the daily subscription and then the twice daily one.
      const refusal = 'The weather entity does not support forecast type';
      socket.forecastRefused!(refusal, forecastNotSupported);
      final half = socket.halfDayEvents.keys.single;
      expect(socket.hourlyEvents, isEmpty);
      socket.foldedRefused[half]!(refusal, forecastNotSupported);
      expect(socket.unsubscribed, contains(half));
      final hourly = socket.hourlyEvents.keys.single;
      // Refused again as the connection comes back: the hourly one stays.
      socket.forecastRefused!(refusal, forecastNotSupported);
      expect(socket.halfDayEvents, hasLength(1));
      expect(socket.hourlyEvents, hasLength(1));
      final now = DateTime.now();
      Map<String, Object?> hour(int days, int hour, int temperature) => {
        'datetime': DateTime(
          now.year,
          now.month,
          now.day + days,
          hour,
        ).toUtc().toIso8601String(),
        'condition': 'cloudy',
        'temperature': temperature,
      };
      socket.hourlyEvents[hourly]!({
        'type': 'hourly',
        'forecast': [
          hour(1, 3, 12),
          hour(1, 9, 16),
          hour(1, 15, 23),
          hour(1, 21, 14),
          hour(2, 3, 11),
          hour(2, 15, 24),
        ],
      });
      await tester.pump();
      for (final shown in ['12°C', '23°C', '11°C', '24°C']) {
        expect(find.text(shown), findsOneWidget, reason: shown);
      }
      expect(find.text('16°C'), findsNothing);
      for (var i = 1; i < 3; i++) {
        expect(
          find.text(shortWeekdayName(now.add(Duration(days: i)))),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);

      // An entity with no forecast at all has every one refused: nothing
      // stays open, so the next reconnect starts over.
      socket.foldedRefused[hourly]!(refusal, forecastNotSupported);
      expect(socket.unsubscribed, contains(hourly));
      socket.forecastRefused!(refusal, forecastNotSupported);
      expect(socket.halfDayEvents, hasLength(2));
      expect(socket.askedAgain, isEmpty);
    });

    // Home Assistant answers before its weather entities are loaded after a
    // restart, and the card kept no forecast or an old one (issue #2271).
    testWidgets('a clock and weather card asks again for the forecast of an '
        'entity that is not loaded yet', (tester) async {
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.late',
      });
      // With no weather integration loaded, Home Assistant does not know
      // the command either.
      socket.forecastRefused!('Unknown command.', 'unknown_command');
      socket.forecastRefused!(
        'Weather entity not found: weather.late',
        'invalid_entity_id',
      );
      expect(socket.askedAgain, [
        socket.forecastHandle,
        socket.forecastHandle,
      ]);
      expect(socket.halfDayEvents, isEmpty);
      expect(socket.hourlyEvents, isEmpty);
      List<String> warnings() => [
        for (final e in manager.log.recent)
          if (e.message.contains('no forecast for weather.late')) e.message,
      ];
      expect(warnings(), hasLength(1));

      // Loaded, with a twice daily forecast only.
      socket.forecastRefused!(
        'The weather entity does not support forecast type: daily',
        forecastNotSupported,
      );
      final half = socket.halfDayEvents.keys.single;
      // Home Assistant restarts: that one is asked for again too, and the
      // hourly one is not opened in its place.
      socket.foldedRefused[half]!(
        'Weather entity not found: weather.late',
        'invalid_entity_id',
      );
      expect(socket.askedAgain.last, half);
      expect(socket.hourlyEvents, isEmpty);
      expect(socket.unsubscribed, isNot(contains(half)));
      expect(warnings(), hasLength(1));

      manager.entities.applyCompressed({
        'a': {
          'weather.late': {
            's': 'sunny',
            'a': {'temperature': 27, 'temperature_unit': '°C'},
          },
        },
      });
      socket.forecastEvents!({
        'type': 'daily',
        'forecast': [
          {
            'datetime': DateTime.now().toIso8601String(),
            'condition': 'sunny',
            'temperature': 31,
            'templow': 11,
          },
        ],
      });
      await tester.pump();
      expect(find.text('31°C'), findsOneWidget);
      expect(find.text('11°C'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Refused once more after it arrived, as after another restart: the
      // log says so again.
      socket.forecastRefused!(
        'Weather entity not found: weather.late',
        'invalid_entity_id',
      );
      expect(warnings(), hasLength(2));
    });

    testWidgets('a clock and weather card names the day of a date', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'weather.home': {
            's': 'sunny',
            'a': {'temperature': 27, 'temperature_unit': '°C'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.home',
      });
      // Open-Meteo stamps each day at midnight UTC, which west of UTC is
      // the evening before in local time (issue #1823).
      final now = DateTime.now();
      socket.forecastEvents!({
        'type': 'daily',
        'forecast': [
          for (var i = 0; i < 3; i++)
            {
              'datetime': DateTime.utc(
                now.year,
                now.month,
                now.day + i,
              ).toIso8601String(),
              'condition': 'sunny',
              'temperature': 31,
              'templow': 25,
            },
        ],
      });
      await tester.pump();
      for (var i = -1; i < 3; i++) {
        expect(
          find.text(shortWeekdayName(now.add(Duration(days: i)))),
          i < 0 ? findsNothing : findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a narrow clock and weather card fits its rows', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'weather.home': {
            's': 'sunny',
            'a': {'temperature': 27, 'temperature_unit': '°C'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.home',
      }, width: 220);
      final now = DateTime.now();
      socket.forecastEvents!({
        'forecast': [
          for (var i = 0; i < 3; i++)
            {
              'datetime': now.add(Duration(days: i)).toIso8601String(),
              'condition': 'sunny',
              'temperature': 31,
              'templow': 25,
            },
        ],
      });
      await tester.pump();
      expect(find.text('31°C'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a digital clock writes its own time and date', (
      tester,
    ) async {
      // #2116.
      await pumpCard(tester, {
        'type': 'clock',
        'time_format': 'custom',
        'time_pattern': "'Hour' H",
        'show_date': true,
        'date_format': 'custom',
        'date_pattern': "'Day' d",
      });
      final now = DateTime.now();
      expect(find.text('Hour ${now.hour}', findRichText: true), findsOneWidget);
      expect(find.text('Day ${now.day}'), findsOneWidget);
      await pumpCard(tester, {
        'type': 'clock',
        'show_date': true,
        'date_format': 'short',
      });
      expect(find.text(shortDate(DateTime.now())), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a digital clock lines up its title, time and date', (
      tester,
    ) async {
      // Centered until set, then on the card's left or right edge with
      // the title, the time and the date on the same one (#1884).
      const title = 'Kitchen time';
      final time = find.byWidgetPredicate(
        (w) =>
            w is RichText &&
            RegExp(r'^\d\d:\d\d$').hasMatch(w.text.toPlainText()),
      );
      Future<List<Rect>> lines(String? alignment) async {
        await pumpCard(tester, {
          'type': 'clock',
          'title': title,
          'time_format': '24',
          'show_date': true,
          'alignment': ?alignment,
        });
        expect(time, findsOneWidget);
        final card = tester.getRect(find.byType(DashboardCardView));
        final date = find.text(fullDate(DateTime.now()));
        expect(date, findsOneWidget);
        expect(tester.takeException(), isNull);
        return [
          card,
          tester.getRect(find.text(title)),
          tester.getRect(time),
          tester.getRect(date),
        ];
      }

      // A card of words keeps the metrics' pad from its sides.
      final inset = DashboardMetrics.of(ScreenClass.regular).pad;
      for (final alignment in [null, 'center']) {
        final [card, ...rows] = await lines(alignment);
        for (final r in rows) {
          expect(r.center.dx, moreOrLessEquals(card.center.dx, epsilon: 1));
        }
      }
      final [card, ...left] = await lines('start');
      for (final r in left) {
        expect(r.left, moreOrLessEquals(card.left + inset, epsilon: 1));
      }
      final [_, ...right] = await lines('end');
      for (final r in right) {
        expect(r.right, moreOrLessEquals(card.right - inset, epsilon: 1));
      }
      // A time too wide for its card is made smaller and still starts at
      // the edge.
      await pumpCard(tester, {
        'type': 'clock',
        'clock_size': 'large',
        'time_format': '24',
        'show_seconds': true,
        'alignment': 'start',
      }, width: 120);
      final wide = find.byWidgetPredicate(
        (w) =>
            w is RichText &&
            RegExp(r'^\d\d:\d\d:\d\d$').hasMatch(w.text.toPlainText()),
      );
      final narrow = tester.getRect(find.byType(DashboardCardView));
      expect(
        tester.getRect(wide).left,
        moreOrLessEquals(narrow.left + inset, epsilon: 1),
      );
      expect(tester.getRect(wide).right, lessThanOrEqualTo(narrow.right));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a digital clock draws in its font and font weight', (
      tester,
    ) async {
      // The skin's font and a light time until set, then one of the Clock
      // screensaver's fonts and weights (#2055).
      const title = 'Kitchen time';
      TextStyle styleOf(bool Function(String) matches) {
        final found = find.byWidgetPredicate(
          (w) => w is RichText && matches(w.text.toPlainText()),
        );
        expect(found, findsOneWidget);
        return tester.widget<RichText>(found).text.style!;
      }

      Future<List<TextStyle>> styles({String? font, String? weight}) async {
        await pumpCard(tester, {
          'type': 'clock',
          'title': title,
          'time_format': '24',
          'show_date': true,
          'font': ?font,
          'font_weight': ?weight,
        });
        expect(tester.takeException(), isNull);
        final date = fullDate(DateTime.now());
        return [
          styleOf((t) => t == title),
          styleOf(RegExp(r'^\d\d:\d\d$').hasMatch),
          styleOf((t) => t == date),
        ];
      }

      // As it was drawn before the keys: no family of the card's own, a
      // light time and a medium date.
      final [plainTitle, plainTime, plainDate] = await styles();
      expect(plainTime.fontWeight, FontWeight.w300);
      expect(plainTime.fontVariations, isNull);
      expect(plainDate.fontWeight, FontWeight.w500);
      for (final values in [
        (font: 'default', weight: 'default'),
        (font: 'comic', weight: 'heavy'),
      ]) {
        final [t, time, date] = await styles(
          font: values.font,
          weight: values.weight,
        );
        expect(t.fontFamily, plainTitle.fontFamily);
        expect(time.fontFamily, plainTime.fontFamily);
        expect(time.fontWeight, FontWeight.w300);
        expect(date.fontFamily, plainDate.fontFamily);
        expect(date.fontWeight, FontWeight.w500);
      }

      // A weight is the time's. The date follows a heavier one and keeps
      // its own under a lighter one.
      for (final (name, weight, dateWeight) in [
        ('light', FontWeight.w300, FontWeight.w500),
        ('regular', FontWeight.w400, FontWeight.w500),
        ('medium', FontWeight.w500, FontWeight.w500),
        ('bold', FontWeight.w700, FontWeight.w700),
        ('black', FontWeight.w900, FontWeight.w900),
      ]) {
        final [t, time, date] = await styles(weight: name);
        expect(time.fontWeight, weight, reason: name);
        expect(date.fontWeight, dateWeight, reason: name);
        expect(t.fontWeight, plainTitle.fontWeight, reason: name);
        expect(time.fontFamily, plainTime.fontFamily, reason: name);
      }

      // A font is the title's, the time's and the date's.
      for (final (name, family) in [
        ('rubik', 'Rubik'),
        ('oswald', 'Oswald'),
        ('roboto_slab', 'RobotoSlab'),
        ('serif', 'serif'),
        ('lcd', 'DSEG14'),
        // Android's default family by name, where no family would leave
        // the skin's.
        ('system', 'sans-serif'),
      ]) {
        final all = await styles(font: name);
        for (final style in all) {
          expect(style.fontFamily, family, reason: name);
        }
        expect(all[1].fontWeight, FontWeight.w300, reason: name);
        expect(all[1].fontVariations, isNull, reason: name);
      }

      // Nunito is heavy until a weight says otherwise, and Inter takes its
      // cut for large type, both as on the Clock screensaver.
      expect((await styles(font: 'nunito'))[1].fontWeight, FontWeight.w700);
      expect(
        (await styles(font: 'nunito', weight: 'light'))[1].fontWeight,
        FontWeight.w300,
      );
      final [_, inter, interDate] = await styles(font: 'inter', weight: 'bold');
      expect(inter.fontFamily, 'Inter');
      expect(inter.fontVariations, const [
        FontVariation('opsz', 32),
        FontVariation('wght', 700),
      ]);
      expect(interDate.fontVariations, isNull);
      expect(interDate.fontWeight, FontWeight.w700);

      // A heavy time too wide for its card is made smaller, not cut.
      await pumpCard(tester, {
        'type': 'clock',
        'clock_size': 'large',
        'time_format': '24',
        'show_seconds': true,
        'font': 'roboto_slab',
        'font_weight': 'black',
      }, width: 120);
      final wide = find.byWidgetPredicate(
        (w) =>
            w is RichText &&
            RegExp(r'^\d\d:\d\d:\d\d$').hasMatch(w.text.toPlainText()),
      );
      final narrow = tester.getRect(find.byType(DashboardCardView));
      expect(tester.getRect(wide).left, greaterThanOrEqualTo(narrow.left));
      expect(tester.getRect(wide).right, lessThanOrEqualTo(narrow.right));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a clock and weather card follows its clock options', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'weather.home': {
            's': 'rainy',
            'a': {'temperature': 26.6, 'temperature_unit': '°C'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.home',
        'time_format': '24',
        'show_current': true,
      });
      final now = DateTime.now();
      final h24 = DateFormat('HH:mm').format(now);
      expect(find.textContaining(h24), findsOneWidget);
      // The weather now under the clock, in Home Assistant's words.
      expect(find.text('Rainy · 27°C'), findsOneWidget);
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.home',
        'time_format': '12',
      });
      final h12 = DateFormat('h:mm a').format(DateTime.now());
      expect(find.text(h12, findRichText: true), findsOneWidget);
      expect(find.text('Rainy · 27°C'), findsNothing);
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.home',
        'time_format': '12',
        'hide_am_pm': true,
      });
      final bare = DateFormat('h:mm').format(DateTime.now());
      expect(find.text(bare, findRichText: true), findsOneWidget);
      // Seconds, small and high after the minutes, only when asked
      // (#1797).
      final twoDigits = find.byWidgetPredicate(
        (w) => w is Text && RegExp(r'^\d\d$').hasMatch(w.data ?? ''),
      );
      expect(twoDigits, findsNothing);
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.home',
        'time_format': '24',
        'show_seconds': true,
      });
      expect(twoDigits, findsOneWidget);
      // A card without its clock shows no seconds.
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.home',
        'hide_clock': true,
        'show_seconds': true,
      });
      expect(twoDigits, findsNothing);
      // Nor the weather now a second time: the temperature and the
      // weather in words are in the clock's place, and show_current kept
      // from when the card had its clock adds no line under them (#1886).
      await pumpCard(tester, {
        'type': 'clock-weather',
        'entity': 'weather.home',
        'hide_clock': true,
        'show_current': true,
      });
      expect(find.text('27°C'), findsOneWidget);
      expect(find.text('Rainy'), findsOneWidget);
      expect(find.text('Rainy · 27°C'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Timers card lists, steers and starts the kiosk\'s timers', (
      tester,
    ) async {
      final timers = _FakeTimers();
      manager.timers = timers;
      addTearDown(() => manager.timers = null);
      // None yet: the quick timers, and the plus for any length.
      await pumpCard(tester, {'type': 'timers'});
      expect(find.text('No timers'), findsNothing);
      for (final label in ['1 min', '5 min', '10 min', '15 min']) {
        expect(find.text(label), findsOneWidget);
      }
      await tester.tap(find.text('5 min'));
      await tester.pump();
      expect(timers.started, [300]);
      // The plus sets one of any length on the card: five minutes to
      // begin with, a minute more and ten more.
      await tester.tap(find.bySemanticsLabel('Set a timer'));
      await tester.pump();
      expect(find.text('5:00'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('+1 min'));
      await tester.tap(find.text('+10 min'));
      await tester.pump();
      expect(find.text('16:00'), findsOneWidget);
      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(timers.started, [300, 960]);
      expect(find.text('16:00'), findsNothing);
      // A finished one first, then the running ones by when they end and
      // the paused one last.
      final now = DateTime.now().millisecondsSinceEpoch;
      VoiceTimer timer(
        String id,
        String name,
        int seconds, {
        bool active = true,
        bool finished = false,
      }) => VoiceTimer(
        id: id,
        name: name,
        totalSeconds: seconds,
        startedAt: now,
        active: active,
        finished: finished,
        duration: 600,
      );
      timers.running.value = [
        timer('oven', 'Oven', 1500, active: false),
        timer('pasta', 'Pasta', 420),
      ];
      timers.finished.value = [timer('tea', 'Tea', 0, finished: true)];
      await tester.pump();
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(find.text("Time's up"), findsOneWidget);
      expect(top('Tea'), lessThan(top('Pasta')));
      expect(top('Pasta'), lessThan(top('Oven · Paused')));
      expect(find.text('7:00'), findsOneWidget);
      // Dismiss, a minute more, pause, resume and cancel.
      await tester.tap(find.text('Dismiss'));
      await tester.tap(find.bySemanticsLabel('+1 min'));
      await tester.tap(find.bySemanticsLabel('Pause'));
      await tester.tap(find.bySemanticsLabel('Resume'));
      await tester.tap(find.bySemanticsLabel('Cancel timer').last);
      await tester.pump();
      expect(timers.actions, [
        'tea dismiss',
        'pasta pause',
        'oven resume',
        'oven cancel',
      ]);
      expect(timers.set.single.$1, 'pasta');
      expect(timers.set.single.$2, inInclusiveRange(479, 480));
      // Its own quick timers, and none: then it says there are none.
      timers.running.value = const [];
      timers.finished.value = const [];
      await pumpCard(tester, {
        'type': 'timers',
        'title': 'Kitchen',
        'quick_timers': [3, 60],
      });
      expect(find.text('Kitchen'), findsOneWidget);
      expect(find.text('3 min'), findsOneWidget);
      expect(find.text('1 h'), findsOneWidget);
      await pumpCard(tester, {'type': 'timers', 'quick_timers': false});
      expect(find.text('No timers'), findsOneWidget);
      // The keypad takes digits from the right: 1, 3, 0 is a minute and a
      // half.
      await pumpCard(tester, {
        'type': 'timers',
        'timer_input': 'keypad',
      }, height: 560);
      await tester.tap(find.bySemanticsLabel('Set a timer'));
      await tester.pump();
      for (final key in ['1', '3', '0']) {
        await tester.tap(find.text(key));
      }
      await tester.tap(find.bySemanticsLabel('Delete'));
      await tester.tap(find.text('0'));
      await tester.pump();
      expect(find.text('Start'), findsOneWidget);
      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(timers.started.last, 90);
      // Every style, in rows and in tiles, lists them with their controls.
      timers.running.value = [
        timer('oven', 'Oven', 4000, active: false),
        timer('pasta', 'Pasta', 420),
      ];
      timers.finished.value = [timer('tea', 'Tea', 0, finished: true)];
      for (final style in ['bar', 'fill', 'ring', 'flip']) {
        for (final layout in ['horizontal', 'vertical']) {
          await pumpCard(tester, {
            'type': 'timers',
            'style': style,
            'layout': layout,
          }, height: 560);
          expect(find.text('Dismiss'), findsOneWidget, reason: style);
          expect(find.bySemanticsLabel('Pause'), findsOneWidget);
          expect(find.bySemanticsLabel('Resume'), findsOneWidget);
          expect(find.bySemanticsLabel('Cancel timer'), findsNWidgets(2));
          expect(tester.takeException(), isNull, reason: '$style $layout');
        }
      }
      timers.running.value = const [];
      timers.finished.value = const [];
      // Without native Voice Satellite nothing can be started here.
      timers.canStart = false;
      await pumpCard(tester, {'type': 'timers'});
      expect(find.text('1 min'), findsNothing);
      expect(find.bySemanticsLabel('Set a timer'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Timers card with a blank title has no header', (
      tester,
    ) async {
      final timers = _FakeTimers();
      manager.timers = timers;
      addTearDown(() => manager.timers = null);
      final clock = find.byWidgetPredicate(
        (w) => w is MdiIcon && w.name == 'mdi:timer-outline',
      );
      final plus = find.bySemanticsLabel('Set a timer');
      final cross = find.bySemanticsLabel('Cancel');
      for (final width in [170.0, 196.0, 400.0, 900.0]) {
        for (final quick in <Object?>[
          null,
          false,
          [1, 2, 3, 5, 10, 60],
        ]) {
          for (final input in ['buttons', 'keypad']) {
            final why = '$width $quick $input';
            final config = {
              'type': 'timers',
              'title': ' ',
              'quick_timers': ?quick,
              'timer_input': input,
            };
            await pumpCard(tester, config, width: width, height: 700);
            final chips = quick == false
                ? 0
                : quick is List
                ? quick.length
                : 4;
            expect(find.text('Timers'), findsNothing, reason: why);
            // One on each quick timer and none in a header.
            expect(clock, findsNWidgets(chips), reason: why);
            expect(plus, findsOneWidget, reason: why);
            // The new timer has its own cross.
            await tester.tap(plus);
            await tester.pump();
            expect(find.text('Start'), findsOneWidget, reason: why);
            expect(plus, findsNothing, reason: why);
            await tester.tap(cross);
            await tester.pump();
            expect(find.text('Start'), findsNothing, reason: why);
            expect(plus, findsOneWidget, reason: why);
            expect(tester.takeException(), isNull, reason: why);
          }
        }
      }
      // With a title the header has the icon, the plus and the cross.
      await pumpCard(tester, {'type': 'timers', 'title': 'Kitchen'});
      expect(find.text('Kitchen'), findsOneWidget);
      expect(clock, findsNWidgets(5));
      expect(plus, findsOneWidget);
      await tester.tap(plus);
      await tester.pumpAndSettle();
      expect(cross, findsOneWidget);
      // The height the view guesses before the card has drawn.
      final m = DashboardMetrics.of(ScreenClass.regular);
      double guess(String title) => TimersSizes(m).estimate(
        DashboardCard.fromJson({'type': 'timers', 'title': title}, 'g'),
      );
      expect(guess('Kitchen') - guess(''), m.disc + m.gap);
    });

    testWidgets('a narrow Timers card keeps its words and buttons whole', (
      tester,
    ) async {
      final timers = _FakeTimers();
      manager.timers = timers;
      addTearDown(() => manager.timers = null);
      final now = DateTime.now().millisecondsSinceEpoch;
      VoiceTimer timer(
        String id,
        int seconds, {
        bool active = true,
        bool finished = false,
      }) => VoiceTimer(
        id: id,
        name: id,
        totalSeconds: seconds,
        startedAt: now,
        active: active,
        finished: finished,
        duration: 7200,
      );
      final running = [timer('Pasta', 444), timer('Oven', 4335, active: false)];
      final finished = [timer('Tea', 0, finished: true)];
      // How much of its size a text is drawn at.
      double scaleOf(Finder text) =>
          tester.getRect(text).height / tester.getSize(text).height;
      // The least that is still easy to read.
      final readable = greaterThan(.7);

      // Every timer shows its time and its name and has its buttons, inside
      // the card.
      for (final width in [150.0, 170.0, 196.0, 240.0, 280.0, 398.0, 700.0]) {
        for (final style in ['bar', 'fill', 'ring', 'flip']) {
          for (final layout in ['horizontal', 'vertical']) {
            final why = '$width $style $layout';
            timers.running.value = running;
            timers.finished.value = finished;
            await pumpCard(
              tester,
              {'type': 'timers', 'style': style, 'layout': layout},
              width: width,
              height: 1100,
            );
            expect(tester.takeException(), isNull, reason: why);
            final card = tester.getRect(find.byType(DashboardCardView));
            final parts = [
              find.textContaining('Tea'),
              find.textContaining('Oven'),
              find.text('Dismiss'),
              find.bySemanticsLabel('+1 min'),
              find.bySemanticsLabel('Pause'),
              find.bySemanticsLabel('Resume'),
              find.bySemanticsLabel('Cancel timer').first,
              find.bySemanticsLabel('Cancel timer').last,
              if (style != 'flip') find.text('1:12:15'),
            ];
            for (final part in parts) {
              expect(part, findsOneWidget, reason: '$why $part');
              final r = tester.getRect(part);
              expect(r.left, greaterThanOrEqualTo(card.left), reason: why);
              expect(r.right, lessThanOrEqualTo(card.right), reason: why);
              expect(r.width, greaterThan(20), reason: '$why $part');
            }
            // The time never runs under the buttons beside it.
            if (style != 'flip') {
              final time = tester.getRect(find.text('1:12:15'));
              final resume = tester.getRect(find.bySemanticsLabel('Resume'));
              expect(time.overlaps(resume), isFalse, reason: why);
            }
          }
        }
      }

      // The buttons under a timer work.
      timers.running.value = [timer('Pasta', 444)];
      timers.finished.value = const [];
      await pumpCard(tester, {'type': 'timers'}, width: 196, height: 700);
      await tester.tap(find.bySemanticsLabel('Pause'));
      await tester.tap(find.bySemanticsLabel('Cancel timer'));
      await tester.tap(find.bySemanticsLabel('+1 min'));
      expect(timers.actions, ['Pasta pause', 'Pasta cancel']);
      expect(timers.set.single.$1, 'Pasta');

      // Quick timers keep a size to read, in as many lines as it takes.
      timers.running.value = const [];
      for (final width in [150.0, 196.0, 240.0, 280.0, 398.0]) {
        for (final title in ['', 'Kitchen']) {
          for (final quick in [
            [1, 5, 10, 15],
            [5, 90],
            [1, 2, 3, 5, 10, 60, 90],
          ]) {
            final why = '$width $title $quick';
            await pumpCard(
              tester,
              {'type': 'timers', 'title': title, 'quick_timers': quick},
              width: width,
              height: 700,
            );
            for (final minutes in quick) {
              final label = find.text(minutes == 60 ? '1 h' : '$minutes min');
              expect(label, findsOneWidget, reason: why);
              expect(scaleOf(label), readable, reason: '$why $minutes');
            }
            expect(tester.takeException(), isNull, reason: why);
          }
        }
      }
      // Four of them on a half width card are two lines of two, with labels
      // short enough for the wide letters of a test.
      await pumpCard(
        tester,
        {
          'type': 'timers',
          'quick_timers': [60, 120, 180, 240],
        },
        width: 196,
        height: 400,
      );
      double y(String text) => tester.getCenter(find.text(text)).dy;
      expect(y('1 h'), y('2 h'));
      expect(y('3 h'), y('4 h'));
      expect(y('3 h'), greaterThan(y('2 h')));
      await tester.tap(find.text('3 h'));
      expect(timers.started, [10800]);

      // So does what sets a timer, whose amounts lose the minutes where
      // the words do not fit. A screen reader still says them.
      for (final title in ['', 'Kitchen']) {
        await pumpCard(
          tester,
          {'type': 'timers', 'title': title},
          width: 196,
          height: 700,
        );
        await tester.tap(find.bySemanticsLabel('Set a timer'));
        await tester.pumpAndSettle();
        for (final label in ['5:00', '+5', '+10', '+30', 'Start']) {
          expect(scaleOf(find.text(label)), readable, reason: '$title $label');
        }
        await tester.tap(find.bySemanticsLabel('+10 min'));
        await tester.pump();
        expect(find.text('15:00'), findsOneWidget);
        await pumpCard(
          tester,
          {'type': 'timers', 'title': title, 'timer_input': 'keypad'},
          width: 196,
          height: 700,
        );
        for (final label in ['Start', 'Clear']) {
          expect(scaleOf(find.text(label)), readable, reason: '$title $label');
        }
        expect(tester.takeException(), isNull, reason: title);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a card measures itself again once its settings change', (
      tester,
    ) async {
      // Its settings key the height the view lays it out by: a new key
      // needs a report even when the card stands as tall as before, as
      // after clearing a Timers card's title.
      final told = <double>[];
      Future<void> pump(Object measure) => tester.pumpWidget(
        Center(
          child: ReportHeight(
            measure: measure,
            onHeight: told.add,
            child: const SizedBox(width: 100, height: 120),
          ),
        ),
      );
      await pump((1, 600));
      await pump((1, 600));
      expect(told, [120]);
      await pump((2, 600));
      expect(told, [120, 120]);
    });

    testWidgets('a cover card shows the buttons the cover supports', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          // A curtain that opens and closes (1 + 2) and sets its position
          // (4), fully open.
          'cover.curtain': {
            's': 'open',
            'a': {
              'friendly_name': 'Curtain',
              'device_class': 'curtain',
              'supported_features': 7,
              'current_position': 100,
            },
          },
        },
      });
      await pumpCard(tester, {
        'type': 'cover',
        'entity': 'cover.curtain',
        'show_buttons_control': true,
        'show_position_control': true,
      });
      expect(find.text('Curtain'), findsOneWidget);
      // No stop: the cover does not support it. Open does nothing on a
      // fully open curtain, close closes it.
      final icons = tester
          .widgetList<MdiIcon>(find.byType(MdiIcon))
          .map((i) => i.name)
          .toList();
      expect(icons, contains('mdi:arrow-expand-horizontal'));
      expect(icons, contains('mdi:arrow-collapse-horizontal'));
      expect(icons, isNot(contains('mdi:stop')));
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is MdiIcon && w.name == 'mdi:arrow-expand-horizontal',
        ),
      );
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is MdiIcon && w.name == 'mdi:arrow-collapse-horizontal',
        ),
      );
      await tester.pump();
      expect(socket.calls, ['cover.close_cover cover.curtain']);
      // The mode button passes to the position slider.
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is MdiIcon && w.name == 'mdi:arrow-up-down',
        ),
      );
      await tester.pump();
      expect(find.byType(FeatureSlider), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    group('a vacuum', () {
      // Start, state, clean spot, locate, fan speed, return home, stop and
      // pause, as a template vacuum with every action reports them.
      const all = 13884;
      void vacuums() => manager.entities.applyCompressed({
        'a': {
          'vacuum.robo': {
            's': 'docked',
            'a': {
              'friendly_name': 'Robo',
              'supported_features': all,
              'fan_speed': 'standard',
              'fan_speed_list': ['quiet', 'standard', 'turbo'],
            },
          },
          'vacuum.busy': {
            's': 'cleaning',
            'a': {
              'friendly_name': 'Busy',
              'supported_features': all,
              'battery_level': 54,
            },
          },
          // Starts, stops and returns, and nothing else.
          'vacuum.plain': {
            's': 'error',
            'a': {'friendly_name': 'Plain', 'supported_features': 8216},
          },
          'sensor.robo_battery': {
            's': '78',
            'a': {'device_class': 'battery', 'unit_of_measurement': '%'},
          },
        },
      });
      List<String> buttons(WidgetTester tester) => [
        for (final m in tester.widgetList<Material>(
          find.byWidgetPredicate(
            (w) => w is Material && '${w.key}'.contains('vacuum-'),
          ),
        ))
          '${(m.key! as ValueKey).value}'.substring(7),
      ];
      Finder button(String service) => find.byKey(ValueKey('vacuum-$service'));
      final metrics = DashboardMetrics.of(ScreenClass.regular);
      double heightOf(Map<String, Object?> config) =>
          vacuumHeight(DashboardCard.fromJson(config, 'card'), metrics);

      test('counts as on while it works, by Home Assistant\'s rule', () {
        EntityState at(String state) =>
            EntityState(entityId: 'vacuum.x', state: state);
        for (final state in ['cleaning', 'returning', 'error']) {
          expect(entityIsActive(at(state)), isTrue, reason: state);
        }
        for (final state in ['docked', 'idle', 'paused', 'unavailable']) {
          expect(entityIsActive(at(state)), isFalse, reason: state);
        }
        expect(domainIcon(at('docked')), 'mdi:robot-vacuum');
      });

      test('shows the commands it supports, of those asked for', () {
        vacuums();
        final robo = manager.entities['vacuum.robo'];
        final busy = manager.entities['vacuum.busy'];
        final plain = manager.entities['vacuum.plain'];
        List<String> services(EntityState? s, [Object? wanted]) => [
          for (final c in vacuumCommands(s, wanted))
            '${c.service}${c.enabled ? '' : ' off'}',
        ];
        // Docked: nothing to stop and nowhere to return to.
        expect(services(robo), [
          'start',
          'stop off',
          'clean_spot',
          'locate',
          'return_to_base off',
        ]);
        // Start is Pause while it cleans.
        expect(services(busy), [
          'pause',
          'stop',
          'clean_spot',
          'locate',
          'return_to_base',
        ]);
        expect(services(plain), ['start', 'stop', 'return_to_base']);
        // In Home Assistant's order, whatever the list's.
        expect(services(busy, ['return_home', 'start_pause']), [
          'pause',
          'return_to_base',
        ]);
        expect(services(busy, const <Object?>[]), isEmpty);
        // Before the vacuum is known, all of them, none to tap.
        expect(vacuumCommands(null).map((c) => c.enabled), everyElement(false));
        expect(vacuumCommands(null), hasLength(6));
        expect(vacuumFanSpeeds(robo), ['quiet', 'standard', 'turbo']);
        expect(vacuumFanSpeeds(plain), isEmpty);
        expect(vacuumBattery(busy, null), 54);
        expect(
          vacuumBattery(robo, manager.entities['sensor.robo_battery']),
          78,
        );
        expect(vacuumBattery(robo, null), isNull);
      });

      testWidgets('card runs its commands', (tester) async {
        vacuums();
        await pumpCard(tester, {'type': 'vacuum', 'entity': 'vacuum.robo'});
        expect(find.text('Robo'), findsOneWidget);
        expect(find.text('Docked'), findsOneWidget);
        expect(buttons(tester), [
          'start',
          'stop',
          'clean_spot',
          'locate',
          'return_to_base',
        ]);
        // Stop and Return to dock do nothing on a docked vacuum.
        await tester.tap(button('stop'));
        await tester.tap(button('return_to_base'));
        await tester.tap(button('start'));
        await tester.tap(button('locate'));
        await tester.pump();
        expect(socket.calls, [
          'vacuum.start vacuum.robo',
          'vacuum.locate vacuum.robo',
        ]);
        socket.calls.clear();
        await pumpCard(tester, {
          'type': 'vacuum',
          'entity': 'vacuum.busy',
          'commands': ['start_pause', 'return_home'],
        });
        expect(buttons(tester), ['pause', 'return_to_base']);
        // Its own battery level follows the state.
        expect(find.text('Cleaning · 54%'), findsOneWidget);
        await tester.tap(button('pause'));
        await tester.tap(button('return_to_base'));
        await tester.pump();
        expect(socket.calls, [
          'vacuum.pause vacuum.busy',
          'vacuum.return_to_base vacuum.busy',
        ]);
        expect(tester.takeException(), isNull);
      });

      testWidgets('card fits each layout at the height it asks for', (
        tester,
      ) async {
        vacuums();
        for (final layout in vacuumLayouts) {
          for (final entity in ['vacuum.robo', 'vacuum.plain']) {
            for (final extras in [false, true]) {
              for (final width in [150.0, 190.0, 400.0]) {
                final config = <String, Object?>{
                  'type': 'vacuum',
                  'entity': entity,
                  'layout': layout,
                  if (extras) ...{
                    'show_fan_speed': true,
                    'battery_entity': 'sensor.robo_battery',
                  } else ...{
                    'commands': const <String>[],
                    'secondary_info': 'none',
                  },
                };
                await pumpCard(
                  tester,
                  config,
                  width: width,
                  height: heightOf(config),
                );
                expect(
                  tester.takeException(),
                  isNull,
                  reason: '$layout $entity $extras $width',
                );
              }
            }
          }
        }
        // A compact card is one row of the grid, a large one the tallest.
        expect(
          heightOf({'type': 'vacuum', 'layout': 'compact'}),
          metrics.rowHeight,
        );
        expect(
          heightOf({'type': 'vacuum', 'layout': 'large'}),
          greaterThan(heightOf({'type': 'vacuum', 'layout': 'vertical'})),
        );
        // No row for the buttons once the card lists none.
        expect(
          heightOf({'type': 'vacuum', 'commands': const <String>[]}),
          metrics.rowHeight,
        );
      });

      testWidgets('compact card leaves out the buttons that do not fit', (
        tester,
      ) async {
        vacuums();
        final config = {
          'type': 'vacuum',
          'entity': 'vacuum.robo',
          'layout': 'compact',
          'battery_entity': 'sensor.robo_battery',
        };
        await pumpCard(tester, config, width: 420, height: metrics.rowHeight);
        expect(buttons(tester), hasLength(5));
        expect(find.text('Docked · 78%'), findsOneWidget);
        // Narrower, they narrow before any is left out.
        await pumpCard(tester, config, width: 340, height: metrics.rowHeight);
        expect(buttons(tester), hasLength(5));
        expect(tester.getSize(button('start')).width, lessThan(34));
        await pumpCard(tester, config, width: 190, height: metrics.rowHeight);
        expect(buttons(tester), ['start', 'stop']);
        expect(find.text('Robo'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('card sets the fan speed, from a row or a large card', (
        tester,
      ) async {
        vacuums();
        for (final layout in ['horizontal', 'large']) {
          final config = {
            'type': 'vacuum',
            'entity': 'vacuum.robo',
            'layout': layout,
            'show_fan_speed': true,
            'battery_entity': 'sensor.robo_battery',
          };
          await pumpCard(tester, config, height: heightOf(config));
          expect(find.text('Standard'), findsOneWidget, reason: layout);
          // A large card has the battery on its top line.
          expect(
            find.byKey(const ValueKey('vacuum-battery')),
            layout == 'large' ? findsOneWidget : findsNothing,
          );
          await tester.tap(find.byKey(const ValueKey('vacuum-fan-speed')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Turbo').last);
          await tester.pumpAndSettle();
          expect(
            socket.calls.last,
            'vacuum.set_fan_speed vacuum.robo {fan_speed: turbo}',
            reason: layout,
          );
        }
        // A vacuum with no speeds shows no row for them.
        await pumpCard(tester, {
          'type': 'vacuum',
          'entity': 'vacuum.plain',
          'show_fan_speed': true,
        });
        expect(find.byKey(const ValueKey('vacuum-fan-speed')), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('card moves its icon only while the vacuum works', (
        tester,
      ) async {
        vacuums();
        void state(String s) => manager.entities.applyCompressed({
          'c': {
            'vacuum.robo': {
              '+': {'s': s},
            },
          },
        });
        bool moving() => tester.binding.transientCallbackCount > 0;
        final config = {
          'type': 'vacuum',
          'entity': 'vacuum.robo',
          'icon_animation': true,
        };
        await pumpCard(tester, config);
        expect(moving(), isFalse);
        // Cleaning, back to its dock, and at work again: the icon starts
        // over each time.
        for (final (s, moves) in [
          ('cleaning', true),
          ('returning', true),
          ('docked', false),
          ('cleaning', true),
          ('paused', false),
        ]) {
          state(s);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          expect(moving(), moves, reason: s);
          expect(tester.takeException(), isNull, reason: s);
        }
        // Still without the switch, whatever the vacuum does.
        state('cleaning');
        await pumpCard(tester, {'type': 'vacuum', 'entity': 'vacuum.robo'});
        await tester.pump(const Duration(milliseconds: 400));
        expect(moving(), isFalse);
      });

      testWidgets('card cleans the rooms picked, in the order picked', (
        tester,
      ) async {
        vacuums();
        // One that cleans by area too (16384).
        manager.entities.applyCompressed({
          'a': {
            'vacuum.rooms': {
              's': 'docked',
              'a': {'friendly_name': 'Rooms', 'supported_features': 30268},
            },
          },
        });
        final areas = socket.areas;
        addTearDown(() {
          socket.areas = areas;
          socket.registryOptions = null;
        });
        socket.areas = [
          {'area_id': 'kitchen', 'name': 'Kitchen', 'icon': 'mdi:stove'},
          {'area_id': 'office', 'name': 'Study'},
          {'area_id': 'garage', 'name': 'Garage'},
        ];
        socket.registryOptions = {
          'vacuum': {
            'area_mapping': {
              'office': ['3'],
              'kitchen': ['1', '2'],
            },
          },
        };
        // Only a vacuum that cleans by area has the button.
        await pumpCard(tester, {'type': 'vacuum', 'entity': 'vacuum.robo'});
        expect(buttons(tester), isNot(contains('clean_area')));
        await pumpCard(tester, {'type': 'vacuum', 'entity': 'vacuum.rooms'});
        expect(buttons(tester), contains('clean_area'));
        await tester.tap(button('clean_area'));
        await tester.pumpAndSettle();
        // The rooms mapped to it, in Home Assistant's order, and nothing
        // to start yet.
        expect(find.text('Clean rooms'), findsOneWidget);
        expect(find.text('Kitchen'), findsOneWidget);
        expect(find.text('Study'), findsOneWidget);
        expect(find.text('Garage'), findsNothing);
        expect(
          tester.getTopLeft(find.text('Kitchen')).dx,
          lessThan(tester.getTopLeft(find.text('Study')).dx),
        );
        final start = find.byKey(const ValueKey('vacuum-rooms-start'));
        expect(tester.widget<FilledButton>(start).onPressed, isNull);
        expect(socket.calls, isEmpty);
        // The study first, then the kitchen: each shows its place.
        await tester.tap(find.text('Study'));
        await tester.tap(find.text('Kitchen'));
        await tester.pump();
        expect(find.text('Start cleaning (2)'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('vacuum-room-office')),
            matching: find.text('1'),
          ),
          findsOneWidget,
        );
        await tester.tap(start);
        await tester.pumpAndSettle();
        expect(socket.calls, [
          'vacuum.clean_area vacuum.rooms '
              '{cleaning_area_id: [office, kitchen]}',
        ]);
        expect(find.text('Clean rooms'), findsNothing);
        // Cancel starts nothing, and a room tapped twice is not picked.
        socket.calls.clear();
        await tester.tap(button('clean_area'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Kitchen'));
        await tester.tap(find.text('Kitchen'));
        await tester.pump();
        expect(tester.widget<FilledButton>(start).onPressed, isNull);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(socket.calls, isEmpty);
        // A vacuum with no room mapped says so.
        socket.registryOptions = null;
        await tester.tap(button('clean_area'));
        await tester.pumpAndSettle();
        expect(find.textContaining('No rooms are set up'), findsOneWidget);
        expect(tester.widget<FilledButton>(start).onPressed, isNull);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('card shows its entities, and a battery that charges', (
        tester,
      ) async {
        vacuums();
        manager.entities.applyCompressed({
          'a': {
            'sensor.robo_progress': {
              's': '45',
              'a': {
                'friendly_name': 'Robo Cleaning progress',
                'unit_of_measurement': '%',
              },
            },
            'sensor.robo_room': {
              's': 'Kitchen',
              'a': {'friendly_name': 'Robo Current room'},
            },
            'binary_sensor.robo_charging': {
              's': 'on',
              'a': {
                'friendly_name': 'Robo Charging',
                'device_class': 'battery_charging',
              },
            },
          },
        });
        Map<String, Object?> config(String layout) => {
          'type': 'vacuum',
          'entity': 'vacuum.robo',
          'layout': layout,
          'battery_entity': 'sensor.robo_battery',
          'show_fan_speed': true,
          'entities': [
            'sensor.robo_progress',
            {'entity': 'sensor.robo_room', 'name': 'Room'},
            'binary_sensor.robo_charging',
          ],
        };
        List<String> icons() => [
          for (final i in tester.widgetList<MdiIcon>(find.byType(MdiIcon)))
            i.name,
        ];
        for (final layout in ['horizontal', 'vertical', 'large']) {
          for (final width in [190.0, 400.0]) {
            final c = config(layout);
            await pumpCard(tester, c, width: width, height: heightOf(c));
            expect(tester.takeException(), isNull, reason: '$layout $width');
          }
          // Each a reading over its name, the name its row gives first.
          expect(find.text('45 %'), findsOneWidget, reason: layout);
          expect(find.text('Kitchen'), findsOneWidget, reason: layout);
          expect(find.text('Room'), findsOneWidget, reason: layout);
          // Taller by their line and the gap before it.
          expect(
            heightOf(config(layout)),
            greaterThan(heightOf({...config(layout), 'entities': null})),
            reason: layout,
          );
        }
        // On a large card the battery shows that it charges.
        expect(icons(), contains('mdi:battery-charging-80'));
        manager.entities.applyCompressed({
          'c': {
            'binary_sensor.robo_charging': {
              '+': {'s': 'off'},
            },
          },
        });
        await tester.pump();
        expect(icons(), contains('mdi:battery-80'));
        expect(icons(), isNot(contains('mdi:battery-charging-80')));
        // A reading follows its entity.
        manager.entities.applyCompressed({
          'c': {
            'sensor.robo_progress': {
              '+': {'s': '80'},
            },
          },
        });
        await tester.pump();
        expect(find.text('80 %'), findsOneWidget);
        // A compact card has no room for them, and is one row as before.
        await pumpCard(
          tester,
          config('compact'),
          height: heightOf(config('compact')),
        );
        expect(find.text('Room'), findsNothing);
        expect(heightOf(config('compact')), metrics.rowHeight);
        // No more than four show.
        expect(
          vacuumEntities(
            DashboardCard.fromJson({
              'type': 'vacuum',
              'entities': [for (var i = 0; i < 6; i++) 'sensor.s$i'],
            }, 'card'),
          ),
          hasLength(4),
        );
        expect(batteryChargingIcon(3), 'mdi:battery-charging-outline');
        expect(batteryChargingIcon(100), 'mdi:battery-charging-100');
        expect(tester.takeException(), isNull);
      });

      testWidgets('tile shows the Vacuum commands feature', (tester) async {
        vacuums();
        await pumpCard(tester, {
          'type': 'tile',
          'entity': 'vacuum.busy',
          'features': [
            {
              'type': 'vacuum-commands',
              'commands': ['start_pause', 'stop'],
            },
          ],
        });
        expect(buttons(tester), ['pause', 'stop']);
        await tester.tap(button('stop'));
        await tester.pump();
        expect(socket.calls, ['vacuum.stop vacuum.busy']);
        // All it supports unless the feature lists any.
        await pumpCard(tester, {
          'type': 'tile',
          'entity': 'vacuum.plain',
          'features': [
            {'type': 'vacuum-commands'},
          ],
        });
        expect(buttons(tester), ['start', 'stop', 'return_to_base']);
        expect(tester.takeException(), isNull);
      });

      test(
        'starts at a toggle, and returns to its dock from cleaning',
        () async {
          vacuums();
          Future<String> toggled(String entity) async {
            socket.calls.clear();
            await manager.runAction({'action': 'toggle'}, entity: entity);
            return socket.calls.single;
          }

          expect(await toggled('vacuum.robo'), 'vacuum.start vacuum.robo');
          expect(await toggled('vacuum.plain'), 'vacuum.start vacuum.plain');
          expect(
            await toggled('vacuum.busy'),
            'vacuum.return_to_base vacuum.busy',
          );
          // One that cannot return stops.
          manager.entities.applyCompressed({
            'a': {
              'vacuum.old': {
                's': 'cleaning',
                'a': {'supported_features': 8200},
              },
            },
          });
          expect(await toggled('vacuum.old'), 'vacuum.stop vacuum.old');
        },
      );
    });

    testWidgets('an inverted position slider fills as the cover closes', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          // A shutter a quarter open, and one that only says it is closed.
          'cover.shutter': {
            's': 'open',
            'a': {
              'friendly_name': 'Shutter',
              'device_class': 'shutter',
              'supported_features': 15,
              'current_position': 25,
            },
          },
          'cover.blind': {
            's': 'closed',
            'a': {'friendly_name': 'Blind', 'supported_features': 15},
          },
        },
      });
      Map<String, Object?> card(String entity, {bool? invert}) => {
        'type': 'cover',
        'entity': entity,
        'show_position_control': true,
        'invert_position': ?invert,
      };
      FeatureSlider slider() =>
          tester.widget<FeatureSlider>(find.byType(FeatureSlider));
      Future<void> slide(double fraction) async {
        final bar = tester.getRect(find.byType(FeatureSlider));
        await tester.tapAt(
          Offset(bar.left + bar.width * fraction, bar.center.dy),
        );
        await tester.pump();
      }

      // Not set: the slider fills as the cover opens, as it always did.
      await pumpCard(tester, card('cover.shutter'));
      expect(slider().value, closeTo(.25, .001));
      expect(slider().describe, isNull);

      // Inverted: three quarters covered is three quarters full, and a
      // screen reader still hears the position.
      await pumpCard(tester, card('cover.shutter', invert: true));
      expect(slider().value, closeTo(.75, .001));
      expect(slider().describe!(.75), '25%');
      // A tap a fifth of the way along covers a fifth of the window.
      await slide(.2);
      expect(
        socket.calls.last,
        'cover.set_cover_position cover.shutter {position: 80}',
      );

      // A closed cover with no position is a full slider.
      await pumpCard(tester, card('cover.blind', invert: true));
      expect(slider().value, 1);
      await pumpCard(tester, card('cover.blind', invert: false));
      expect(slider().value, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a cover\'s Open and Close buttons ask first where set, and '
        'Stop never does', (tester) async {
      manager.entities.applyCompressed({
        'a': {
          // A garage door half way, so each button has work to do.
          'cover.garage': {
            's': 'open',
            'a': {
              'friendly_name': 'Garage',
              'device_class': 'garage',
              'supported_features': 15,
              'current_position': 50,
            },
          },
        },
      });
      Future<void> press(String icon) async {
        await tester.tap(
          find.byWidgetPredicate((w) => w is MdiIcon && w.name == icon),
        );
        await tester.pump();
      }

      Future<void> answer(bool yes) async {
        manager.answerConfirmation(yes);
        await tester.pump();
        await tester.pump();
      }

      // The buttons of a Tile's feature and of a Cover card, each with the
      // `confirmation` given.
      final holders = <String, Map<String, Object?> Function(Object? ask)>{
        'tile': (ask) => {
          'type': 'tile',
          'entity': 'cover.garage',
          'features': [
            {'type': 'cover-open-close', 'confirmation': ?ask},
          ],
        },
        'cover': (ask) => {
          'type': 'cover',
          'entity': 'cover.garage',
          'show_buttons_control': true,
          'confirmation': ?ask,
        },
      };
      for (final MapEntry(key: holder, value: card) in holders.entries) {
        // Nothing set: every button runs at once, as it always did.
        socket.calls.clear();
        await pumpCard(tester, card(null));
        await press('mdi:arrow-up');
        expect(manager.confirmation.value, isNull, reason: holder);
        expect(socket.calls, ['cover.open_cover cover.garage'], reason: holder);
        await press('mdi:arrow-down');
        expect(manager.confirmation.value, isNull, reason: holder);
        expect(socket.calls.last, 'cover.close_cover cover.garage');

        // Both ask, with the question typed. Cancel runs nothing.
        socket.calls.clear();
        await pumpCard(
          tester,
          card({'open': true, 'close': true, 'text': 'Move the garage door?'}),
        );
        await press('mdi:arrow-up');
        expect(
          manager.confirmation.value?.text,
          'Move the garage door?',
          reason: holder,
        );
        expect(socket.calls, isEmpty, reason: holder);
        await answer(false);
        expect(manager.confirmation.value, isNull);
        expect(socket.calls, isEmpty, reason: holder);
        // Confirm runs it.
        await press('mdi:arrow-up');
        await answer(true);
        expect(socket.calls, ['cover.open_cover cover.garage'], reason: holder);
        await press('mdi:arrow-down');
        expect(manager.confirmation.value?.text, 'Move the garage door?');
        expect(socket.calls, hasLength(1), reason: holder);
        await answer(true);
        expect(socket.calls.last, 'cover.close_cover cover.garage');
        // Stop never asks.
        await press('mdi:stop');
        expect(manager.confirmation.value, isNull, reason: holder);
        expect(socket.calls.last, 'cover.stop_cover cover.garage');

        // Close alone, with no question of its own: Open runs at once and
        // Close asks the question every action asks.
        socket.calls.clear();
        await pumpCard(tester, card({'close': true}));
        await press('mdi:arrow-up');
        expect(manager.confirmation.value, isNull, reason: holder);
        expect(socket.calls, ['cover.open_cover cover.garage'], reason: holder);
        await press('mdi:arrow-down');
        expect(manager.confirmation.value, isNotNull, reason: holder);
        expect(manager.confirmation.value!.text, isNull);
        expect(manager.confirmation.value!.code, isNull);
        await answer(false);
        expect(socket.calls, hasLength(1), reason: holder);

        // Open alone.
        socket.calls.clear();
        await pumpCard(tester, card({'open': true}));
        await press('mdi:arrow-down');
        expect(manager.confirmation.value, isNull, reason: holder);
        expect(socket.calls, ['cover.close_cover cover.garage']);
        await press('mdi:arrow-up');
        expect(manager.confirmation.value, isNotNull, reason: holder);
        await answer(false);
        expect(socket.calls, hasLength(1), reason: holder);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a camera card shows its picture and its name', (tester) async {
      manager.cameraSnapshot = (id) =>
          (uri: Uri.parse('http://ha.local/api/camera_proxy/$id'), token: 't');
      manager.entities.applyCompressed({
        'a': {
          'camera.door': {
            's': 'streaming',
            'a': {'friendly_name': 'Door'},
          },
        },
      });
      await pumpCard(tester, {
        'type': 'picture-entity',
        'entity': 'camera.door',
        'show_state': false,
      });
      final image = tester.widget<Image>(find.byType(Image));
      final provider = image.image as SizedImage;
      expect(
        provider.source,
        startsWith('http://ha.local/api/camera_proxy/camera.door'),
      );
      expect(provider.headers, {'Authorization': 'Bearer t'});
      // Decoded at the size it is drawn. Home Assistant is asked for a
      // still of that size, not the camera's own.
      final box = tester.getSize(find.byType(CardPicture));
      final ratio = tester.view.devicePixelRatio;
      expect(provider.width, (box.width * ratio).ceil());
      expect(provider.height, (box.height * ratio).ceil());
      final asked = Uri.parse(provider.source).queryParameters;
      expect(asked['width'], '${provider.width}');
      expect(asked['height'], '${provider.height}');
      expect(find.text('Door'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a camera card serving an animated GIF fetches unresized and refreshes once a minute',
      (tester) async {
        final gif = base64Decode(
          'R0lGODlhQABAAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACg'
          'AAACwAAAAAQABAAAAIaQABCBxIsKDBgwgTKlzIsKHDhxAjSpxIsaLFixgzatzIsaPH'
          'jyBDihxJsqTJkyhTqlzJsqXLlzBjypxJs6bNmzhz6tzJs6fPn0CDCh1KtKjRo0iTKl'
          '3KtKnTp1CjSp1KtarVq1izagUQEAAh+QQBCgABACwAAAAAQABAAIEAgP8AAAAAAAAA'
          'AAAIaQABCBxIsKDBgwgTKlzIsKHDhxAjSpxIsaLFixgzatzIsaPHjyBDihxJsqTJky'
          'hTqlzJsqXLlzBjypxJs6bNmzhz6tzJs6fPn0CDCh1KtKjRo0iTKl3KtKnTp1CjSp1K'
          'tarVq1izagUQEAA7',
        );
        final prevFetch = SizedImage.fetch;
        final asked = <String>[];
        SizedImage.fetch = (url, headers) async {
          asked.add(url);
          return gif;
        };
        addTearDown(() {
          SizedImage.fetch = prevFetch;
          SizedImage.resetAnimationState();
          PaintingBinding.instance.imageCache.clear();
        });
        manager.cameraSnapshot = (id) => (
          uri: Uri.parse('http://ha.local/api/camera_proxy/$id'),
          token: 't',
        );
        manager.entities.applyCompressed({
          'a': {
            'camera.radar': {
              's': 'idle',
              'a': {'friendly_name': 'Radar'},
            },
          },
        });
        await pumpCard(tester, {
          'type': 'picture-entity',
          'entity': 'camera.radar',
          'show_state': false,
        });
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
        expect(asked, ['http://ha.local/api/camera_proxy/camera.radar?ks=1']);

        // Five 10-second ticks pass without cutting the animation loop short.
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(seconds: 10));
        }
        expect(asked, ['http://ha.local/api/camera_proxy/camera.radar?ks=1']);

        // At 60 seconds the animated camera refreshes, still without width/height.
        await tester.pump(const Duration(seconds: 10));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
        expect(asked, [
          'http://ha.local/api/camera_proxy/camera.radar?ks=1',
          'http://ha.local/api/camera_proxy/camera.radar?ks=2',
        ]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a vertical tile stacks its icon over its name', (
      tester,
    ) async {
      manager.entities.applyCompressed({
        'a': {
          'light.desk': {'s': 'on', 'a': <String, Object?>{}},
        },
      });
      await pumpCard(tester, {
        'type': 'tile',
        'entity': 'light.desk',
        'name': 'Desk',
        'vertical': true,
        'hide_state': true,
      });
      final name = tester.getRect(find.text('Desk'));
      final disc = tester.getRect(find.byType(CardDisc));
      expect(name.top, greaterThan(disc.bottom));
      expect(find.text('On'), findsNothing);
      // Centered across the card, not on its widest line at the left.
      final card = tester.getRect(find.byType(DashboardCardView));
      expect(disc.center.dx, moreOrLessEquals(card.center.dx, epsilon: 1));
      expect(name.center.dx, moreOrLessEquals(card.center.dx, epsilon: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a climate entity steps its target and sends it once', (
      tester,
    ) async {
      manager.open('office');
      manager.entities.applyCompressed({
        'a': {
          'climate.office': {
            's': 'heat',
            'a': {
              'friendly_name': 'Office heat',
              'temperature': 21.0,
              'current_temperature': 19.5,
              'target_temp_step': 0.5,
              'hvac_modes': ['off', 'heat'],
            },
          },
        },
      });
      await pumpScreen(tester, const Size(1280, 800));
      manager.showMoreInfo('climate.office');
      await tester.pumpAndSettle();
      expect(find.text('21.0°'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(find.text('22.0°'), findsOneWidget);
      expect(socket.calls, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      expect(socket.calls, [
        'climate.set_temperature climate.office {temperature: 22.0}',
      ]);
      await tester.tap(find.text('Off'));
      expect(
        socket.calls.last,
        'climate.set_hvac_mode climate.office {hvac_mode: off}',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a climate entity with a range steps the target picked', (
      tester,
    ) async {
      manager.open('office');
      manager.entities.applyCompressed({
        'a': {
          'climate.office': {
            's': 'heat_cool',
            'a': {
              'friendly_name': 'Office',
              'target_temp_low': 20.0,
              'target_temp_high': 24.0,
              'current_temperature': 22.5,
              'target_temp_step': 0.5,
              'hvac_modes': ['off', 'heat_cool'],
            },
          },
        },
      });
      await pumpScreen(tester, const Size(1280, 800));
      manager.showMoreInfo('climate.office');
      await tester.pumpAndSettle();
      expect(find.text('20.0°'), findsOneWidget);
      expect(find.text('24.0°'), findsOneWidget);
      expect(find.text('Lower target temperature'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(find.text('20.5°'), findsOneWidget);
      // The high target takes the steps once tapped, and both ends go to
      // Home Assistant in one call.
      await tester.tap(find.text('24.0°'));
      await tester.pump();
      expect(find.text('Upper target temperature'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.add));
      await tester.pump();
      expect(find.text('25.0°'), findsOneWidget);
      expect(socket.calls, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      expect(socket.calls, [
        'climate.set_temperature climate.office '
            '{target_temp_low: 20.5, target_temp_high: 25.0}',
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a climate entity shows preset, fan and swing modes in more info when '
      'supported',
      (tester) async {
        manager.open('office');
        manager.words.value = {
          'component.climate.services.set_fan_mode.fields.fan_mode.name':
              'Fan speed',
          'component.climate.entity_component._.state_attributes.fan_mode.state.quiet':
              'Quiet mode',
        };
        // supported_features 57 = 1 (target) + 8 (fan) + 16 (preset) + 32 (swing);
        // bit 512 (horizontal swing) is off even though an attribute is present.
        manager.entities.applyCompressed({
          'a': {
            'climate.office': {
              's': 'cool',
              'a': {
                'friendly_name': 'Office heat pump',
                'temperature': 22.0,
                'current_temperature': 24.0,
                'target_temp_step': 0.5,
                'supported_features': 57,
                'hvac_modes': ['off', 'cool', 'heat'],
                'preset_modes': ['none', 'eco', 'comfort'],
                'preset_mode': 'none',
                'fan_modes': [
                  'auto',
                  'low',
                  'medium',
                  'high',
                  'quiet',
                  'Very High',
                ],
                'fan_mode': 'quiet',
                'swing_modes': ['off', 'vertical', 'both'],
                'swing_mode': 'off',
                'swing_horizontal_modes': ['off', 'on'],
                'swing_horizontal_mode': 'off',
              },
            },
          },
        });
        await pumpScreen(tester, const Size(1280, 800));
        manager.showMoreInfo('climate.office');
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('climate-preset_mode')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('climate-fan_mode')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('climate-swing_mode')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('climate-swing_horizontal_mode')),
          findsNothing,
        );
        expect(find.text('Fan speed'), findsOneWidget);
        expect(find.text('Quiet mode'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('climate-fan_mode')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Very High').last);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('climate-preset_mode')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Eco').last);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('climate-swing_mode')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Vertical').last);
        await tester.pumpAndSettle();

        expect(socket.calls, [
          'climate.set_fan_mode climate.office {fan_mode: Very High}',
          'climate.set_preset_mode climate.office {preset_mode: eco}',
          'climate.set_swing_mode climate.office {swing_mode: vertical}',
        ]);

        // Enabling horizontal swing (bit 512 -> 569) reveals its dropdown too.
        manager.entities.applyCompressed({
          'c': {
            'climate.office': {
              '+': {
                'a': {'supported_features': 569},
              },
            },
          },
        });
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('climate-swing_horizontal_mode')),
          findsOneWidget,
        );
        expect(find.text('Horizontal swing mode'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('climate-swing_horizontal_mode')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('On').last);
        await tester.pumpAndSettle();
        expect(
          socket.calls.last,
          'climate.set_swing_horizontal_mode climate.office '
          '{swing_horizontal_mode: on}',
        );
        expect(tester.takeException(), isNull);
      },
    );

    for (final size in const [
      Size(787, 393),
      Size(393, 787),
      Size(390, 844),
      Size(1280, 800),
    ]) {
      testWidgets('more info fits at $size', (tester) async {
        manager.open('office');
        seedStates();
        manager.entities.applyCompressed({
          'a': {
            'climate.office_ac': {
              's': 'cool',
              'a': {
                'friendly_name': 'Office AC',
                'temperature': 22.0,
                'current_temperature': 24.5,
                'hvac_modes': ['off', 'heat_cool', 'heat', 'cool', 'dry'],
                'preset_modes': ['none', 'eco'],
                'preset_mode': 'none',
                'fan_modes': [
                  'auto',
                  'low',
                  'medium',
                  'high',
                  'quiet',
                  'Very High',
                ],
                'fan_mode': 'auto',
                'swing_modes': ['off', 'on'],
                'swing_mode': 'off',
                'swing_horizontal_modes': ['off', 'on'],
                'swing_horizontal_mode': 'off',
              },
              'lc':
                  DateTime.now()
                      .subtract(const Duration(minutes: 5))
                      .millisecondsSinceEpoch /
                  1000,
            },
          },
        });
        await pumpScreen(tester, size);
        for (final id in [
          'light.office_cove_lights',
          'cover.office_curtains',
          'climate.office_ac',
        ]) {
          manager.showMoreInfo(id);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$id at $size');
        }
        // Even with every climate mode row present, the dialog fits without
        // scrolling and a 6-item dropdown menu opens on screen without
        // clipping off the bottom on Echo Show 5 (787x393 and 393x787).
        final fan = find.byKey(const ValueKey('climate-fan_mode'));
        final preset = find.byKey(const ValueKey('climate-preset_mode'));
        expect(
          Scrollable.of(tester.element(fan)).position.maxScrollExtent,
          0,
          reason: 'climate dialog scroll at $size',
        );
        if (size == const Size(787, 393)) {
          expect(
            tester.getCenter(preset).dy,
            closeTo(tester.getCenter(fan).dy, .1),
          );
        }
        socket.calls.clear();
        await tester.tap(fan);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Very High').last);
        await tester.pumpAndSettle();
        expect(socket.calls, [
          'climate.set_fan_mode climate.office_ac {fan_mode: Very High}',
        ]);
      });
    }

    void seedPeople() => manager.entities.applyCompressed({
      'a': {
        'person.ana': {
          's': 'home',
          'a': {
            'friendly_name': 'Ana Ruiz',
            'latitude': -0.18,
            'longitude': -78.47,
            'gps_accuracy': 12,
          },
        },
        // Home by a router: it says no position.
        'person.luis': {
          's': 'not_home',
          'a': {'friendly_name': 'Luis Mora'},
        },
        'device_tracker.car': {
          's': 'not_home',
          'a': {
            'friendly_name': 'Family car',
            'latitude': -0.21,
            'longitude': -78.49,
          },
        },
        'sensor.beacon': {
          's': '4',
          'a': {
            'friendly_name': 'Beacon',
            'latitude': -0.21,
            'longitude': -78.49,
          },
        },
      },
    });

    Finder moreInfoMap() => find.descendant(
      of: find.byType(MoreInfoDialog),
      matching: find.byType(MapView),
    );

    testWidgets('more info shows a person with a position on a map', (
      tester,
    ) async {
      manager.open('office');
      seedPeople();
      await pumpScreen(tester, const Size(1280, 800));
      manager.showMoreInfo('person.ana');
      await tester.pumpAndSettle();
      // The map takes the place of the state shown large, across the
      // dialog, with the person in its middle.
      expect(moreInfoMap(), findsOneWidget);
      expect(tester.getSize(moreInfoMap()), const Size(404, 280));
      final middle = tester.getCenter(moreInfoMap());
      expect(tester.getCenter(find.text('AR')).dx, closeTo(middle.dx, .01));
      expect(tester.getCenter(find.text('AR')).dy, closeTo(middle.dy, .01));
      expect(
        find.descendant(
          of: find.byType(MoreInfoDialog),
          matching: find.textContaining('Home'),
        ),
        findsOneWidget,
      );
      // A tap on the marker leaves the dialog as it is.
      await tester.tap(find.text('AR'));
      await tester.pumpAndSettle();
      expect(manager.moreInfo.value, 'person.ana');
      expect(moreInfoMap(), findsOneWidget);
      // The map follows the person.
      manager.entities.applyCompressed({
        'c': {
          'person.ana': {
            '+': {
              's': 'not_home',
              'a': {'latitude': -0.25, 'longitude': -78.52},
            },
          },
        },
      });
      await tester.pumpAndSettle();
      expect(tester.getCenter(find.text('AR')).dx, closeTo(middle.dx, .01));
      expect(tester.getCenter(find.text('AR')).dy, closeTo(middle.dy, .01));
      // Full screen, the marker opens nothing either, and the close button
      // goes back to the dialog.
      await tester.tap(find.byIcon(Icons.fullscreen));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(MapView)), const Size(1280, 800));
      await tester.tap(find.text('AR'));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(MapView)), const Size(1280, 800));
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(manager.moreInfo.value, 'person.ana');
      expect(moreInfoMap(), findsOneWidget);
      expect(tester.takeException(), isNull);

      // A tracker with a position has the map too.
      manager.showMoreInfo('device_tracker.car');
      await tester.pumpAndSettle();
      expect(moreInfoMap(), findsOneWidget);
      expect(find.text('FC'), findsOneWidget);
      // A person with none keeps the state, and so does an entity of
      // another kind that has one.
      for (final id in ['person.luis', 'sensor.beacon']) {
        manager.showMoreInfo(id);
        await tester.pumpAndSettle();
        expect(find.byType(MoreInfoDialog), findsOneWidget);
        expect(moreInfoMap(), findsNothing, reason: id);
      }
      expect(tester.takeException(), isNull);
    });

    for (final size in const [Size(787, 393), Size(390, 844)]) {
      testWidgets('more info with a map fits at $size', (tester) async {
        manager.open('office');
        seedPeople();
        await pumpScreen(tester, size);
        manager.showMoreInfo('person.ana');
        await tester.pumpAndSettle();
        expect(tester.getSize(moreInfoMap()).height, moreInfoMapHeight(size));
        // Nothing to scroll: a drag on the map is the map's own.
        final position = Scrollable.of(tester.element(moreInfoMap())).position;
        expect(position.maxScrollExtent, 0);
        expect(tester.takeException(), isNull);
      });
    }

    void seedDials() => manager.entities.applyCompressed({
      'a': {
        'light.office_cove_lights': {
          's': 'on',
          'a': {
            'friendly_name': 'Cove',
            'brightness': 204,
            'supported_color_modes': ['brightness'],
          },
        },
        'climate.office': {
          's': 'heat',
          'a': {
            'friendly_name': 'Office',
            'temperature': 21.0,
            'current_temperature': 19.5,
            'target_temp_step': 0.5,
            'min_temp': 7,
            'max_temp': 35,
            'hvac_action': 'heating',
            'hvac_modes': ['off', 'heat'],
          },
        },
      },
    });

    testWidgets('the light card dims along its slider and runs its buttons', (
      tester,
    ) async {
      final doc = (jsonDecode(jsonEncode(dialsDoc())) as Map)
          .cast<String, Object?>();
      final cards =
          ((((doc['views'] as List).first as Map)['sections'] as List).first
                  as Map)['cards']
              as List;
      cards[0] = <String, Object?>{
        ...(cards[0] as Map).cast<String, Object?>(),
        'toggle_entity': 'switch.adaptive',
        'scenes': [
          {'entity': 'scene.read', 'name': 'Read'},
        ],
      };
      // The card is the first of the view, so its power button stands in
      // the corner the dashboard's close button floats over.
      doc['close_button'] = false;
      await tester.runAsync(() => manager.put(doc));
      manager.open('dials');
      seedDials();
      manager.entities.applyCompressed({
        'a': {
          'switch.adaptive': {'s': 'on', 'a': <String, Object?>{}},
          'scene.read': {'s': '2026-12-01T10:00:00', 'a': <String, Object?>{}},
          'light.office_cove_lights': {
            's': 'on',
            'a': {
              'friendly_name': 'Cove',
              'brightness': 204,
              'supported_color_modes': ['color_temp', 'hs'],
              'color_temp_kelvin': 3000,
              'min_color_temp_kelvin': 2000,
              'max_color_temp_kelvin': 6500,
            },
          },
        },
      });
      await pumpScreen(tester, const Size(1280, 1000));
      expect(find.text('Cove'), findsOneWidget);
      expect(find.text('80%'), findsOneWidget);
      // A drag to the middle of the slider sets half.
      final slider = find
          .byWidgetPredicate(
            (w) => w is Semantics && w.properties.slider == true,
          )
          .first;
      final box = tester.getRect(slider);
      final gesture = await tester.startGesture(
        box.centerLeft + const Offset(20, 0),
      );
      await tester.pump();
      await gesture.moveTo(box.center);
      await tester.pump();
      expect(find.text('50%'), findsOneWidget);
      await gesture.up();
      await tester.pump();
      // The power button, the extra button and a scene.
      await tester.tap(find.bySemanticsLabel('Cove').last);
      await tester.tap(find.text('Read'));
      await tester.pump();
      expect(socket.calls, [
        'light.turn_on light.office_cove_lights {brightness_pct: 50, transition: 2}',
        'light.toggle light.office_cove_lights {transition: 2}',
        'scene.turn_on scene.read',
      ]);
      // The color temperature button turns the slider warm to cool, and a
      // tap at its middle sets the middle of the light's range.
      socket.calls.clear();
      await tester.tap(find.bySemanticsLabel('Color temperature'));
      await tester.pump();
      await tester.tapAt(tester.getRect(slider).center);
      await tester.pump();
      expect(socket.calls, [
        'light.turn_on light.office_cove_lights {color_temp_kelvin: 4250, transition: 2}',
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a light card with no slider is one row, its buttons kept', (
      tester,
    ) async {
      for (final skin in ['default', 'glass', 'notebook', 'wood', 'linen']) {
        for (final scenes in [false, true]) {
          final doc = (jsonDecode(jsonEncode(dialsDoc())) as Map)
              .cast<String, Object?>();
          final cards =
              ((((doc['views'] as List).first as Map)['sections'] as List).first
                      as Map)['cards']
                  as List;
          cards[0] = <String, Object?>{
            'type': 'light',
            'entity': 'light.office_cove_lights',
            'show_slider': false,
            if (scenes)
              'scenes': [
                {'entity': 'scene.read', 'name': 'Read'},
              ],
          };
          doc['close_button'] = false;
          doc['skin'] = skin;
          await tester.runAsync(() => manager.put(doc));
          manager.open('dials');
          seedDials();
          manager.entities.applyCompressed({
            'a': {
              'scene.read': {
                's': '2026-12-01T10:00:00',
                'a': <String, Object?>{},
              },
              'light.office_cove_lights': {
                's': 'on',
                'a': {
                  'friendly_name': 'Cove',
                  'brightness': 204,
                  'supported_color_modes': ['color_temp', 'hs'],
                  'color_temp_kelvin': 3000,
                },
              },
            },
          });
          await pumpScreen(tester, const Size(1280, 1000));
          final reason = '$skin, scenes $scenes';
          final card = find.byType(LightCard);
          expect(find.text('Cove'), findsOneWidget, reason: reason);
          expect(find.text('80%'), findsNothing, reason: reason);
          expect(
            find.descendant(
              of: card,
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.slider == true,
              ),
            ),
            findsNothing,
            reason: reason,
          );
          expect(
            find.bySemanticsLabel('Color temperature'),
            findsNothing,
            reason: reason,
          );
          expect(find.text('Read'), scenes ? findsOneWidget : findsNothing);
          final box = tester.getRect(card);
          final power = tester.getRect(find.bySemanticsLabel('Cove').last);
          if (scenes) {
            expect(box.height, greaterThan(56), reason: reason);
          } else {
            // As tall as a tile, its button in the middle.
            expect(box.height, 56, reason: reason);
            expect(power.center.dy, closeTo(box.center.dy, .6), reason: reason);
          }
          socket.calls.clear();
          await tester.tapAt(power.center);
          await tester.pump();
          expect(socket.calls, [
            'light.toggle light.office_cove_lights {transition: 2}',
          ], reason: reason);
          expect(tester.takeException(), isNull, reason: reason);
        }
      }
    });

    testWidgets('a compact thermostat steps and sets its fan and swing', (
      tester,
    ) async {
      final doc = (jsonDecode(jsonEncode(dialsDoc())) as Map)
          .cast<String, Object?>();
      final cards =
          ((((doc['views'] as List).first as Map)['sections'] as List).first
                  as Map)['cards']
              as List;
      cards[1] = <String, Object?>{
        'type': 'thermostat',
        'entity': 'climate.office',
        'layout': 'compact',
        'features': [
          {'type': 'climate-fan-modes', 'style': 'icons'},
          {'type': 'climate-swing-modes'},
          {'type': 'climate-swing-horizontal-modes'},
          {
            'type': 'climate-hvac-modes',
            'style': 'icons',
            'hvac_modes': ['cool'],
          },
        ],
      };
      await tester.runAsync(() => manager.put(doc));
      manager.open('dials');
      seedDials();
      manager.entities.applyCompressed({
        'a': {
          'climate.office': {
            's': 'cool',
            'a': {
              'friendly_name': 'Office',
              'temperature': 21.0,
              'current_temperature': 24.5,
              'target_temp_step': 0.5,
              'hvac_modes': ['off', 'cool'],
              'fan_modes': ['auto', 'low', 'high'],
              'fan_mode': 'auto',
              'swing_modes': ['on', 'off'],
              'swing_mode': 'off',
            },
          },
        },
      });
      await pumpScreen(tester, const Size(1280, 1000));
      // One row: the name, the target between minus and plus.
      expect(find.text('Office'), findsOneWidget);
      expect(find.text('21.0°'), findsOneWidget);
      // A fan mode row with Home Assistant's icons, a swing mode dropdown
      // and no horizontal swing row, which this thermostat does not have.
      // The HVAC row holds only the modes the card chose.
      expect(find.bySemanticsLabel('Cool'), findsOneWidget);
      expect(find.bySemanticsLabel('Off'), findsNothing);
      // The swing mode's dropdown, under its name.
      expect(find.text('Swing mode'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Low'));
      await tester.tap(find.text('Off'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('On').last);
      await tester.pumpAndSettle();
      expect(socket.calls, [
        'climate.set_fan_mode climate.office {fan_mode: low}',
        'climate.set_swing_mode climate.office {swing_mode: on}',
      ]);
      expect(
        NativeDashboard.fromJson(
          doc,
        ).views.single.sections.single.cards[1].grid.rows,
        5,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('an entity list names its entities for the editors', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      manager.entities.applyCompressed({
        'a': {
          'lock.front': {
            's': 'locked',
            'a': {'friendly_name': 'Front Door'},
          },
        },
      });
      final rows = cardSettings(
        context,
        {
          'type': 'glance',
          'entities': ['lock.front', 'sensor.gone'],
        },
        h24: false,
        manager: manager,
      ).expand((g) => g.rows);
      expect(rows.firstWhere((r) => r.id == 'entities').options, [
        ('lock.front', 'Front Door'),
        ('sensor.gone', 'sensor.gone'),
      ]);
      // A Glance card's entities take icons of their own, a graph's lines
      // do not.
      expect(rows.firstWhere((r) => r.id == 'entities').rowIcons, isTrue);
      final graph = cardSettings(
        context,
        {
          'type': 'mini-graph',
          'entities': ['sensor.gone'],
        },
        h24: false,
      ).expand((g) => g.rows).firstWhere((r) => r.id == 'entities');
      expect(graph.toJson()['rowIcons'], false);
    });

    testWidgets('a climate mode feature picks its style and its modes', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      manager.entities.applyCompressed({
        'a': {
          'climate.office': {
            's': 'cool',
            'a': {
              'hvac_modes': ['off', 'cool', 'dry'],
            },
          },
        },
      });
      final card = {
        'type': 'thermostat',
        'entity': 'climate.office',
        'features': [
          {'type': 'climate-hvac-modes'},
        ],
      };
      final rows = cardSettings(
        context,
        card,
        h24: false,
        manager: manager,
      ).expand((g) => g.rows);
      SettingRow row(String id) => rows.firstWhere((r) => r.id == id);
      // Under the feature's switch, a dropdown by default, every mode the
      // entity has.
      expect(
        row('style:climate-hvac-modes').parent,
        'feature:climate-hvac-modes',
      );
      expect(
        row('modes:climate-hvac-modes').parent,
        'feature:climate-hvac-modes',
      );
      expect(row('style:climate-hvac-modes').value, 'dropdown');
      expect(row('modes:climate-hvac-modes').value, ['off', 'cool', 'dry']);
      final icons = row('style:climate-hvac-modes').apply!('icons');
      expect((icons['features'] as List).single, {
        'type': 'climate-hvac-modes',
        'style': 'icons',
      });
      final some = row('modes:climate-hvac-modes').apply!(['cool', 'dry']);
      expect(((some['features'] as List).single as Map)['hvac_modes'], [
        'cool',
        'dry',
      ]);
      // All of them again follows the entity's own list.
      final all = row('modes:climate-hvac-modes').apply!([
        'off',
        'cool',
        'dry',
      ]);
      expect(
        ((all['features'] as List).single as Map).containsKey('hvac_modes'),
        isFalse,
      );
      // A feature turned on takes its place in the card's order.
      final fan = row('feature:climate-fan-modes').apply!(true);
      final swing = cardSettings(context, fan, h24: false)
          .expand((g) => g.rows)
          .firstWhere((r) => r.id == 'feature:climate-swing-modes')
          .apply!(true);
      final hvacOff = cardSettings(context, swing, h24: false)
          .expand((g) => g.rows)
          .firstWhere((r) => r.id == 'feature:climate-hvac-modes')
          .apply!(false);
      final hvacOn = cardSettings(context, hvacOff, h24: false)
          .expand((g) => g.rows)
          .firstWhere((r) => r.id == 'feature:climate-hvac-modes')
          .apply!(true);
      expect(
        [for (final f in hvacOn['features'] as List) (f as Map)['type']],
        ['climate-hvac-modes', 'climate-fan-modes', 'climate-swing-modes'],
      );
    });

    testWidgets('the thermostat card steps, shows what it does and sets modes', (
      tester,
    ) async {
      await tester.runAsync(() => manager.put(dialsDoc()));
      manager.open('dials');
      seedDials();
      manager.words.value = {
        'component.climate.entity_component._.state_attributes.hvac_action.state.heating':
            'Calentando',
      };
      await pumpScreen(tester, const Size(1280, 1000));
      final card = find.byType(ThermostatCard);
      expect(
        find.descendant(of: card, matching: find.text('Calentando')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('21.0°')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('19.5°')),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(of: card, matching: find.byIcon(Icons.add)),
      );
      await tester.pump();
      expect(
        find.descendant(of: card, matching: find.text('21.5°')),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 1));
      // The HVAC modes are a dropdown unless the card asks for buttons.
      await tester.tap(
        find.descendant(of: card, matching: find.byType(ModeDropdown)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Off').last);
      await tester.pumpAndSettle();
      expect(socket.calls, [
        'climate.set_temperature climate.office {temperature: 21.5}',
        'climate.set_hvac_mode climate.office {hvac_mode: off}',
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a thermostat step that reaches nothing shows the target again',
      (tester) async {
        await tester.runAsync(() => manager.put(dialsDoc()));
        manager.open('dials');
        seedDials();
        socket.reachable = false;
        await pumpScreen(tester, const Size(1280, 1000));
        final card = find.byType(ThermostatCard);
        await tester.tap(
          find.descendant(of: card, matching: find.byIcon(Icons.add)),
        );
        await tester.pump();
        expect(
          find.descendant(of: card, matching: find.text('21.5°')),
          findsOneWidget,
        );
        // Sent after a moment, and not answered: Home Assistant's 21.0°
        // shows again rather than a target it never got.
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(
          find.descendant(of: card, matching: find.text('21.0°')),
          findsOneWidget,
        );
        expect(manager.haUnreachable.value, isTrue);
      },
    );

    // A thermostat in heat and cool: no single target, a low and a high.
    void seedRange() => manager.entities.applyCompressed({
      'a': {
        'climate.office': {
          's': 'heat_cool',
          'a': {
            'friendly_name': 'Office',
            'temperature': null,
            'target_temp_low': 20.0,
            'target_temp_high': 24.0,
            'current_temperature': 22.5,
            'target_temp_step': 0.5,
            'min_temp': 7,
            'max_temp': 35,
            'hvac_action': 'idle',
            'hvac_modes': ['off', 'heat', 'cool', 'heat_cool'],
          },
        },
      },
    });

    testWidgets('the thermostat card holds a low and a high target', (
      tester,
    ) async {
      await tester.runAsync(() => manager.put(dialsDoc()));
      manager.open('dials');
      seedDials();
      seedRange();
      await pumpScreen(tester, const Size(1280, 1000));
      final card = find.byType(ThermostatCard);
      Finder shown(String text) =>
          find.descendant(of: card, matching: find.text(text));
      final plus = find.descendant(of: card, matching: find.byIcon(Icons.add));
      final minus = find.descendant(
        of: card,
        matching: find.byIcon(Icons.remove),
      );
      expect(shown('20.0°'), findsOneWidget);
      expect(shown('24.0°'), findsOneWidget);
      expect(shown('22.5°'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Lower target temperature 20.0°'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel('Upper target temperature 24.0°'),
        findsOneWidget,
      );
      // The steps move the low target to begin with, and both go to Home
      // Assistant.
      await tester.tap(plus);
      await tester.pump();
      expect(shown('20.5°'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      // A tap on the high target gives it the steps.
      await tester.tap(shown('24.0°'));
      await tester.pump();
      await tester.tap(minus);
      await tester.pump();
      expect(shown('23.5°'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(socket.calls, [
        'climate.set_temperature climate.office '
            '{target_temp_low: 20.5, target_temp_high: 24.0}',
        'climate.set_temperature climate.office '
            '{target_temp_low: 20.5, target_temp_high: 23.5}',
      ]);
      // The low target stops at the high one.
      socket.calls.clear();
      await tester.tap(shown('20.5°'));
      await tester.pump();
      for (var i = 0; i < 9; i++) {
        await tester.tap(plus);
        await tester.pump();
      }
      expect(shown('23.5°'), findsNWidgets(2));
      await tester.pump(const Duration(seconds: 1));
      expect(socket.calls, [
        'climate.set_temperature climate.office '
            '{target_temp_low: 23.5, target_temp_high: 23.5}',
      ]);
      // A touch on the ring moves the nearer target, here the high one to
      // 28°, three quarters of the way from 7° to 35°.
      socket.calls.clear();
      final dial = tester.getRect(
        find.descendant(
          of: card,
          matching: find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is DialPainter,
          ),
        ),
      );
      final angle = (135 + 270 * .75) * math.pi / 180;
      await tester.tapAt(
        dial.center +
            Offset(math.cos(angle), math.sin(angle)) * (dial.width / 2 - 12),
      );
      await tester.pump(const Duration(milliseconds: 10));
      expect(socket.calls, [
        'climate.set_temperature climate.office '
            '{target_temp_low: 23.5, target_temp_high: 28.0}',
      ]);
      expect(tester.takeException(), isNull);
    });

    // A compact card with no features is one row of the grid tall, and one
    // with a dropdown has a taller row than one with buttons.
    for (final size in const [Size(787, 393), Size(1280, 1000)]) {
      for (final features in const [
        <Map<String, Object?>>[],
        [
          {'type': 'climate-hvac-modes'},
        ],
        [
          {'type': 'climate-hvac-modes'},
          {'type': 'climate-fan-modes', 'style': 'icons'},
        ],
      ]) {
        testWidgets(
          'a compact thermostat with ${features.length} features fits at $size',
          (tester) async {
            final doc = (jsonDecode(jsonEncode(dialsDoc())) as Map)
                .cast<String, Object?>();
            final cards =
                ((((doc['views'] as List).first as Map)['sections'] as List)
                            .first
                        as Map)['cards']
                    as List;
            cards[1] = <String, Object?>{
              'type': 'thermostat',
              'entity': 'climate.office',
              'layout': 'compact',
              'features': features,
            };
            await tester.runAsync(() => manager.put(doc));
            manager.open('dials');
            seedDials();
            manager.entities.applyCompressed({
              'a': {
                'climate.office': {
                  's': 'heat',
                  'a': {
                    'friendly_name': 'Office',
                    'temperature': 21.0,
                    'current_temperature': 19.5,
                    'hvac_modes': ['off', 'heat'],
                    'fan_modes': ['auto', 'low'],
                    'fan_mode': 'auto',
                  },
                },
              },
            });
            await pumpScreen(tester, size);
            expect(tester.takeException(), isNull);
            if (features.isEmpty) {
              // Its one row sits in the middle of the card.
              final card = tester.getRect(find.byType(ThermostatCard));
              final minus = tester.getRect(
                find.descendant(
                  of: find.byType(ThermostatCard),
                  matching: find.byIcon(Icons.remove),
                ),
              );
              expect(minus.center.dy, closeTo(card.center.dy, .01));
            }
          },
        );
      }
    }

    testWidgets('a compact thermostat holds a low and a high target', (
      tester,
    ) async {
      final doc = (jsonDecode(jsonEncode(dialsDoc())) as Map)
          .cast<String, Object?>();
      final cards =
          ((((doc['views'] as List).first as Map)['sections'] as List).first
                  as Map)['cards']
              as List;
      cards[1] = <String, Object?>{
        'type': 'thermostat',
        'entity': 'climate.office',
        'layout': 'compact',
        'features': [
          {'type': 'climate-hvac-modes', 'style': 'icons'},
        ],
      };
      await tester.runAsync(() => manager.put(doc));
      manager.open('dials');
      seedDials();
      seedRange();
      await pumpScreen(tester, const Size(1280, 1000));
      final card = find.byType(ThermostatCard);
      Finder shown(String text) =>
          find.descendant(of: card, matching: find.text(text));
      expect(shown('20.0°'), findsOneWidget);
      expect(shown('24.0°'), findsOneWidget);
      await tester.tap(shown('24.0°'));
      await tester.pump();
      await tester.tap(
        find.descendant(of: card, matching: find.byIcon(Icons.add)),
      );
      await tester.pump();
      expect(shown('24.5°'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(socket.calls, [
        'climate.set_temperature climate.office '
            '{target_temp_low: 20.0, target_temp_high: 24.5}',
      ]);
      expect(tester.takeException(), isNull);
    });

    for (final size in const [
      Size(787, 393),
      Size(390, 844),
      Size(1280, 800),
    ]) {
      testWidgets('a thermostat with a range fits at $size', (tester) async {
        await tester.runAsync(() => manager.put(dialsDoc()));
        manager.open('dials');
        seedDials();
        seedRange();
        await pumpScreen(tester, size);
        expect(find.byType(ThermostatCard), findsOneWidget);
        manager.showMoreInfo('climate.office');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }

    for (final size in const [
      Size(787, 393),
      Size(390, 844),
      Size(1280, 800),
    ]) {
      testWidgets('the dial cards fit at $size', (tester) async {
        await tester.runAsync(() => manager.put(dialsDoc()));
        manager.open('dials');
        seedDials();
        await pumpScreen(tester, size);
        expect(find.byType(LightCard), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('fits an Echo Show 5 and a phone', (tester) async {
      manager.open('office');
      for (final size in const [Size(787, 393), Size(390, 844)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Stack(
              children: [
                NativeDashboardScreen(
                  manager: manager,
                  dashboard: manager.current.value!,
                  viewPath: manager.viewPath,
                  onClose: manager.close,
                ),
              ],
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$size');
      }
      tester.view.reset();
    });

    testWidgets(
      'a vector card draws, eases, reads plugin data and takes touches',
      (tester) async {
        const red = Color(0xFFFF0000), green = Color(0xFF00FF00);
        final card = PluginCard.fromManifest(
          'fans',
          {'key': 'dial', 'name': 'Dial'},
          {
            'type': 'vector',
            'view_box': [100, 100],
            'channels': {
              'lvl': {'follow': '=card.level', 'duration': 400},
              'spin': {
                'period': 1000,
                'from': 0,
                'to': 360,
                'while': '=card.active',
              },
            },
            'ops': [
              {
                'type': 'group',
                'rotate': '=anim.spin',
                'origin': [50, 50],
                'ops': [
                  {
                    'type': 'circle',
                    'cx': 50,
                    'cy': 50,
                    'r': '=10 + anim.lvl * 30',
                    'fill': '#ff0000',
                  },
                ],
              },
              {
                'type': 'repeat',
                'items': '=data.dots',
                'as': 'd',
                'ops': [
                  {
                    'type': 'circle',
                    'cx': '=d.x',
                    'cy': 10,
                    // Drawn each frame, as it reads a channel.
                    'r': '=2 + anim.lvl * 0',
                    'fill': '#00ff00',
                  },
                ],
              },
              // Still: recorded once and played back each frame.
              {
                'type': 'rect',
                'x': 0,
                'y': 0,
                'w': 100,
                'h': 4,
                'fill': '#0000ff',
              },
              {
                'type': 'hit',
                'x': 0,
                'y': 0,
                'w': 20,
                'h': 20,
                'tap': {
                  'action': 'perform-action',
                  'perform_action': 'light.turn_off',
                  'target': {'entity_id': '=entity.id'},
                },
              },
              {
                'type': 'hit',
                'name': 'level',
                'x': 0,
                'y': 80,
                'w': 100,
                'h': 20,
                'drag': {
                  'axis': 'x',
                  'min': 0,
                  'max': 100,
                  'step': 10,
                  'on_change': {
                    'action': 'perform-action',
                    'perform_action': 'light.turn_on',
                    'target': {'entity_id': '=entity.id'},
                    'data': {'brightness_pct': '=value'},
                  },
                },
              },
            ],
          },
        )!;
        dashboardPluginCards.replaceAll({card.type: card});
        addTearDown(() => dashboardPluginCards.replaceAll(const {}));
        pluginCardData.set('fans', {
          'dots': [
            {'x': 20},
            {'x': 80},
          ],
        });
        addTearDown(() => pluginCardData.set('fans', const {}));
        manager.entities.applyCompressed({
          'a': {
            'light.desk': {
              's': 'on',
              'a': {'brightness': 128},
            },
          },
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Builder(
              builder: (c) => Center(
                child: SizedBox(
                  width: 300,
                  height: 300,
                  child: DashboardCardView(
                    card: DashboardCard.fromJson({
                      'type': card.type,
                      'entity': 'light.desk',
                    }, 'card'),
                    scope: CardScope(
                      manager,
                      DashboardTheme.of(c),
                      DashboardMetrics.of(ScreenClass.regular),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final drawing = find.descendant(
          of: find.byType(VectorView),
          matching: find.byType(CustomPaint),
        );
        // Half way, a radius of 25, and the plugin's two dots.
        expect(
          tester.renderObject(drawing),
          paints
            ..path(
              color: red,
              includes: [const Offset(50, 74)],
              excludes: [const Offset(50, 76)],
            )
            ..path(color: green, includes: [const Offset(20, 10)])
            ..path(color: green, includes: [const Offset(80, 10)])
            ..something((method, _) => method == #drawPicture),
        );
        // Full brightness eases the ring out to 40.
        manager.entities.applyCompressed({
          'c': {
            'light.desk': {
              '+': {
                'a': {'brightness': 255},
              },
            },
          },
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(
          tester.renderObject(drawing),
          paints..path(color: red, excludes: [const Offset(50, 89)]),
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          tester.renderObject(drawing),
          paints..path(color: red, includes: [const Offset(50, 89)]),
        );
        // New data from the plugin draws at once.
        pluginCardData.set('fans', {
          'dots': [
            {'x': 50},
          ],
        });
        await tester.pump();
        expect(
          tester.renderObject(drawing),
          paints
            ..path(color: red)
            ..path(color: green, includes: [const Offset(50, 10)]),
        );
        // The view box is 300 pixels wide here: 3 to a unit.
        final box = tester.getRect(drawing);
        final scale = math.min(box.width, box.height) / 100;
        Offset at(double x, double y) => Offset(
          box.left + (box.width - 100 * scale) / 2 + x * scale,
          box.top + (box.height - 100 * scale) / 2 + y * scale,
        );
        await tester.tapAt(at(10, 10));
        expect(socket.calls.last, 'light.turn_off light.desk {transition: 2}');
        await tester.dragFrom(at(5, 90), Offset(66 * scale, 0));
        await tester.pump();
        expect(
          socket.calls.last,
          'light.turn_on light.desk {brightness_pct: 70.0, transition: 2}',
        );
        // Where the drawing has no hit, the card takes the tap.
        final before = socket.calls.length;
        await tester.tapAt(at(50, 50));
        expect(socket.calls.length, before + 1);
        expect(socket.calls.last, 'light.toggle light.desk {transition: 2}');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 3));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a vector scrollable group clips hits, flings, halts on touch and keeps its offset',
      (tester) async {
        const thumbColor = Color(0xFF00AAFF);
        final card = PluginCard.fromManifest(
          'lists',
          {'key': 'queue', 'name': 'Queue'},
          {
            'type': 'vector',
            'view_box': [100, 100],
            'ops': [
              // Drawn before the group: reads input.rows as 0 from frame 1.
              {
                'type': 'circle',
                'cx': 96,
                'cy': '=20 + input.rows * 0.5',
                'r': 2,
                'fill': '#00aaff',
              },
              {
                'type': 'hit',
                'x': 0,
                'y': 0,
                'w': 90,
                'h': 20,
                'tap': {
                  'action': 'perform-action',
                  'perform_action': 'script.header',
                },
              },
              {
                'type': 'group',
                'name': 'rows',
                'clip': {'x': 0, 'y': 20, 'w': 90, 'h': 60},
                'scroll': {'axis': 'y', 'height': '=len(data.items) * 20'},
                'ops': [
                  {
                    'type': 'repeat',
                    'items': '=data.items',
                    'as': 'row',
                    'ops': [
                      {
                        'type': 'rect',
                        'x': 0,
                        'y': '=20 + index * 20',
                        'w': 90,
                        'h': 18,
                        'fill': '#334455',
                      },
                      {
                        'type': 'hit',
                        'x': 0,
                        'y': '=20 + index * 20',
                        'w': 90,
                        'h': 20,
                        'tap': {
                          'action': 'perform-action',
                          'perform_action': 'script.pick',
                          'data': {'row': '=row'},
                        },
                      },
                    ],
                  },
                ],
              },
            ],
          },
        )!;
        dashboardPluginCards.replaceAll({card.type: card});
        addTearDown(() => dashboardPluginCards.replaceAll(const {}));
        pluginCardData.set('lists', {
          'items': [for (var i = 0; i < 10; i++) 'r$i'],
        });
        addTearDown(() => pluginCardData.set('lists', const {}));
        manager.entities.applyCompressed({
          'a': {
            'light.desk': {'s': 'on', 'a': const {}},
          },
        });

        var sidewaysDragged = 0.0;
        final parentScroll = ScrollController();
        addTearDown(parentScroll.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: GestureDetector(
              onHorizontalDragUpdate: (d) => sidewaysDragged += d.delta.dx,
              child: SingleChildScrollView(
                controller: parentScroll,
                child: Column(
                  children: [
                    Builder(
                      builder: (c) => SizedBox(
                        width: 300,
                        height: 300,
                        child: DashboardCardView(
                          card: DashboardCard.fromJson({
                            'type': card.type,
                            'entity': 'light.desk',
                          }, 'card'),
                          scope: CardScope(
                            manager,
                            DashboardTheme.of(c),
                            DashboardMetrics.of(ScreenClass.regular),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 600),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final drawing = find.descendant(
          of: find.byType(VectorView),
          matching: find.byType(CustomPaint),
        );
        final box = tester.getRect(drawing);
        final scale = math.min(box.width, box.height) / 100;
        Offset at(double x, double y) => Offset(
          box.left + (box.width - 100 * scale) / 2 + x * scale,
          box.top + (box.height - 100 * scale) / 2 + y * scale,
        );

        // Initial input.rows is 0 even for ops declared before the group.
        expect(
          tester.renderObject(drawing),
          paints..path(color: thumbColor, includes: [const Offset(96, 20)]),
        );

        // Row 0 inside the clip takes taps; row 3 (y: 80..100, below the
        // 20..80 clip) does not intercept taps outside the clip.
        await tester.tapAt(at(40, 30));
        expect(socket.calls.last, 'script.pick {row: r0}');
        await tester.tapAt(at(40, 90));
        expect(socket.calls.last, 'light.toggle light.desk {transition: 2}');

        // Dragging up scrolls the list (and not the parent scroll view).
        // TestGesture's initial slop consumes ~20 px, so dragging up by
        // (40 * scale + 20) px moves the list by ~40 view-box units.
        await tester.dragFrom(at(40, 70), Offset(0, -(40 * scale + 20)));
        await tester.pump();
        expect(parentScroll.offset, 0);

        // The offset stays past 2 seconds (no hit.drag reset timer).
        await tester.pump(const Duration(seconds: 4));
        // Row 0 is now scrolled up into y: -20..0 (above clip) and row 1
        // into y: 0..20 (the header): tapping the header hits the header,
        // not the scrolled-out row 1!
        await tester.tapAt(at(40, 10));
        expect(socket.calls.last, 'script.header');
        // Tapping at y: 30 inside the viewport now hits row 2 (60 - 40 = 20..40).
        await tester.tapAt(at(40, 30));
        expect(socket.calls.last, 'script.pick {row: r2}');

        // Horizontal swipes across a vertical scroll group still reach the
        // parent horizontal drag recognizer.
        await tester.dragFrom(at(70, 50), const Offset(-80, 0));
        await tester.pump();
        expect(sidewaysDragged, lessThan(-30));

        // Flinging coasts over subsequent frames, and touching down mid-fling
        // halts momentum without firing a row tap or the card tap.
        pluginCardData.set('lists', {
          'items': [for (var i = 0; i < 30; i++) 'r$i'],
        });
        await tester.pump();
        final callsBeforeFling = socket.calls.length;
        await tester.flingFrom(at(40, 70), const Offset(0, -120), 1200);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        // Tap while still coasting: halts the fling and runs no action.
        await tester.tapAt(at(40, 50));
        await tester.pump();
        expect(socket.calls.length, callsBeforeFling);
        // After halting, further frames do not advance the fling.
        await tester.tapAt(at(40, 50));
        await tester.pump();
        final pickedAfterHalt = socket.calls.last;
        await tester.pump(const Duration(milliseconds: 500));
        await tester.tapAt(at(40, 50));
        await tester.pump();
        expect(socket.calls.last, pickedAfterHalt);

        // When data shrinks so content fits the clip, the offset clamps to 0
        // and vertical drags pass through to the parent scroll view.
        pluginCardData.set('lists', {
          'items': ['r0', 'r1'],
        });
        await tester.pump();
        await tester.pump();
        expect(
          tester.renderObject(drawing),
          paints..path(color: thumbColor, includes: [const Offset(96, 20)]),
        );
        await tester.tapAt(at(40, 30));
        expect(socket.calls.last, 'script.pick {row: r0}');
        await tester.dragFrom(at(40, 50), const Offset(0, -120));
        await tester.pump();
        expect(parentScroll.offset, greaterThan(50));
      },
    );

    testWidgets(
      'a vector hit with relative drag moves from value without jumping',
      (tester) async {
        const barColor = Color(0xFFFF8800);
        final card = PluginCard.fromManifest(
          'fans',
          {'key': 'jog', 'name': 'Jog'},
          {
            'type': 'vector',
            'view_box': [100, 100],
            'ops': [
              {
                'type': 'rect',
                'x': 0,
                'y': 0,
                'w': '=input.jog ?? (card.level * 100)',
                'h': 10,
                'fill': '#ff8800',
              },
              {
                'type': 'hit',
                'name': 'jog',
                'x': 0,
                'y': 20,
                'w': 100,
                'h': 30,
                'drag': {
                  'axis': 'x',
                  'mode': 'relative',
                  'value': '=card.level * 100',
                  'min': 0,
                  'max': 100,
                  'step': 5,
                  'on_change': {
                    'action': 'perform-action',
                    'perform_action': 'light.turn_on',
                    'target': {'entity_id': '=entity.id'},
                    'data': {'brightness_pct': '=value'},
                  },
                },
              },
              {
                'type': 'hit',
                'name': 'nudge',
                'x': 0,
                'y': 60,
                'w': 100,
                'h': 30,
                'drag': {
                  'axis': 'y',
                  'mode': 'relative',
                  'value': 40,
                  'min': 0,
                  'max': 100,
                  'scale': -1,
                  'step': 1,
                  'on_change': {
                    'action': 'perform-action',
                    'perform_action': 'input_number.set_value',
                    'data': {'value': '=value'},
                  },
                },
              },
            ],
          },
        )!;
        dashboardPluginCards.replaceAll({card.type: card});
        addTearDown(() => dashboardPluginCards.replaceAll(const {}));
        manager.entities.applyCompressed({
          'a': {
            'light.desk': {
              's': 'on',
              'a': {'brightness': 128},
            },
          },
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Builder(
              builder: (c) => Center(
                child: SizedBox(
                  width: 300,
                  height: 300,
                  child: DashboardCardView(
                    card: DashboardCard.fromJson({
                      'type': card.type,
                      'entity': 'light.desk',
                    }, 'card'),
                    scope: CardScope(
                      manager,
                      DashboardTheme.of(c),
                      DashboardMetrics.of(ScreenClass.regular),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final drawing = find.descendant(
          of: find.byType(VectorView),
          matching: find.byType(CustomPaint),
        );
        final box = tester.getRect(drawing);
        final scale = math.min(box.width, box.height) / 100;
        Offset at(double x, double y) => Offset(
          box.left + (box.width - 100 * scale) / 2 + x * scale,
          box.top + (box.height - 100 * scale) / 2 + y * scale,
        );

        // Touching near x=5 (which would jump to ~5% in absolute mode) and
        // dragging right by 20 view-box units (+20 px slop) nudges ~50% -> 70%.
        final g = await tester.startGesture(at(5, 35));
        await g.moveBy(const Offset(20, 0));
        await tester.pump();
        // Right after crossing touch slop, the bar is still at ~50, not 5.
        expect(
          tester.renderObject(drawing),
          paints..path(
            color: barColor,
            includes: [const Offset(45, 5)],
            excludes: [const Offset(55, 5)],
          ),
        );
        // Dragging remains live even after the finger moves outside the hit's
        // y: 20..50 rect.
        await g.moveBy(Offset(20 * scale, 80));
        await tester.pump();
        await g.up();
        await tester.pump();
        expect(
          socket.calls.last,
          'light.turn_on light.desk {brightness_pct: 70.0, transition: 2}',
        );

        // Explicit scale: -1 on axis: 'y' adds +25 when the finger moves up
        // 25 view-box units past touch slop.
        await tester.dragFrom(at(50, 75), Offset(0, -(25 * scale + 20)));
        await tester.pump();
        expect(socket.calls.last, 'input_number.set_value {value: 65.0}');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 3));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a card action asks for a text, a date or a time first', (
      tester,
    ) async {
      final card = PluginCard.fromManifest(
        'lists',
        {'key': 'todo', 'name': 'To-do'},
        {
          'type': 'column',
          'children': [
            {
              'type': 'repeat',
              'items': '=data.items',
              'template': {
                'type': 'row',
                'children': [
                  // A plain action runs at once, as before.
                  {
                    'type': 'text',
                    'text': '="check " + item.uid',
                    'tap': {
                      'action': 'perform-action',
                      'perform_action': 'todo.update_item',
                      'target': {'entity_id': '=config.entity'},
                      'data': {'item': '=item.uid', 'status': 'completed'},
                    },
                  },
                  {
                    'type': 'text',
                    'text': '="due " + item.uid',
                    'tap': {
                      'action': 'perform-action',
                      'perform_action': 'todo.update_item',
                      'target': {'entity_id': '=config.entity'},
                      'data': {'item': '=item.uid', 'due_date': '=value'},
                      'input': {
                        'type': 'date',
                        'title': '="Due date of " + item.summary',
                        'value': '=item.due',
                        'clear': true,
                      },
                    },
                    'hold': {
                      'action': 'navigate',
                      'navigation_path':
                          '="ks://plugin/lists/rename/" + item.uid + "/" + encode(value)',
                      'input': {'type': 'text', 'value': '=item.summary'},
                    },
                  },
                ],
              },
            },
            {
              'type': 'vector',
              'view_box': [100, 20],
              'height': 20,
              'ops': [
                {
                  'type': 'hit',
                  'x': 0,
                  'y': 0,
                  'w': 100,
                  'h': 20,
                  'tap': {
                    'action': 'perform-action',
                    'perform_action': 'todo.add_item',
                    'target': {'entity_id': '=config.entity'},
                    'data': {'item': '=value'},
                    'input': {'type': 'text', 'placeholder': 'New item'},
                  },
                },
              ],
            },
          ],
        },
      )!;
      dashboardPluginCards.replaceAll({card.type: card});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      pluginCardData.set('lists', {
        'items': [
          {'uid': 'a1', 'summary': 'Hook for dustpan', 'due': '2026-01-08'},
          {'uid': 'b2', 'summary': 'Green gobbler', 'due': null},
        ],
      });
      addTearDown(() => pluginCardData.set('lists', const {}));
      // A link to a command of the plugin runs it with the link's parts
      // after the command, not as a gesture, which carries none.
      final ran = <Map<String, Object?>>[];
      final gestures = <Map<String, Object?>>[];
      manager.runKioskAction = (a) async {
        gestures.add(a);
        return const CommandResult.ok();
      };
      commands.register(
        Command(
          name: 'runPluginCommand',
          description: '',
          handler: (p) async {
            ran.add(Map.of(p));
            return const CommandResult.ok();
          },
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (c) => Center(
              child: SizedBox(
                width: 400,
                height: 300,
                child: DashboardCardView(
                  card: DashboardCard.fromJson({
                    'type': card.type,
                    'entity': 'todo.chores',
                  }, 'card'),
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(c),
                    DashboardMetrics.of(ScreenClass.regular),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      socket.calls.clear();
      await tester.tap(find.text('check a1'));
      await tester.pump();
      expect(manager.confirmation.value, isNull);
      expect(socket.calls.single, contains('todo.update_item todo.chores'));
      expect(socket.calls.single, contains('status: completed'));
      socket.calls.clear();
      // A date: asked with the row's own title and day, run with the day
      // picked as `value`.
      await tester.tap(find.text('due a1'));
      await tester.pump();
      var question = manager.confirmation.value!;
      expect(question.text, 'Due date of Hook for dustpan');
      expect(question.input!.type, 'date');
      expect(question.input!.value, '2026-01-08');
      expect(question.input!.clear, isTrue);
      expect(socket.calls, isEmpty);
      manager.answerConfirmation(true, question, '2026-12-20');
      await tester.pump();
      expect(
        socket.calls.single,
        'todo.update_item todo.chores {item: a1, due_date: 2026-12-20}',
      );
      socket.calls.clear();
      // Cleared: the action runs with a `value` of null.
      await tester.tap(find.text('due b2'));
      await tester.pump();
      question = manager.confirmation.value!;
      expect(question.input!.value, isNull);
      manager.answerConfirmation(true, question);
      await tester.pump();
      expect(
        socket.calls.single,
        'todo.update_item todo.chores {item: b2, due_date: null}',
      );
      socket.calls.clear();
      // Left: nothing runs.
      await tester.tap(find.text('due b2'));
      await tester.pump();
      manager.answerConfirmation(false);
      await tester.pump();
      expect(socket.calls, isEmpty);
      // A text on a hold, sent to the plugin's own code as part of a link.
      await tester.longPress(find.text('due a1'));
      await tester.pump();
      question = manager.confirmation.value!;
      expect(question.input!.isText, isTrue);
      expect(question.input!.value, 'Hook for dustpan');
      manager.answerConfirmation(true, question, 'Hooks/2 for dustpan?');
      await tester.pump();
      expect(ran.single, {
        'id': 'lists',
        'command': 'rename',
        'args': ['a1', 'Hooks/2 for dustpan?'],
      });
      expect(gestures, isEmpty);
      // A place to touch in a drawing asks too.
      await tester.tap(find.byType(VectorView));
      await tester.pump();
      question = manager.confirmation.value!;
      expect(question.input!.placeholder, 'New item');
      manager.answerConfirmation(true, question, 'Buy hooks');
      await tester.pump();
      expect(
        socket.calls.single,
        'todo.add_item todo.chores {item: Buy hooks}',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a hidden block takes no gap and no room in a row, a column '
        'or a repeat', (tester) async {
      Map<String, Object?> cell(String name, {Object? visible, int? flex}) => {
        'type': 'box',
        'width': 20,
        'height': 20,
        'visible': ?visible,
        'flex': ?flex,
        'child': {'type': 'text', 'text': name, 'size': 10},
      };
      final card = PluginCard.fromManifest(
        'gaps',
        {'key': 'gaps', 'name': 'Gaps'},
        {
          'type': 'column',
          'gap': 10,
          'align': 'start',
          'children': [
            cell('first', visible: '=data.first'),
            cell('a'),
            cell('b', visible: '=data.show'),
            cell('c'),
            {
              'type': 'row',
              'gap': 10,
              'fill': true,
              'children': [
                cell('r1', visible: '=data.show'),
                cell('r2'),
                cell('r3', visible: '=data.show', flex: 1),
                cell('r4'),
              ],
            },
            {
              'type': 'repeat',
              'items': '=data.items',
              'gap': 10,
              'template': {
                'type': 'row',
                'visible': '=item.on',
                'children': [
                  {'type': 'text', 'text': '=item.name', 'size': 10},
                ],
              },
            },
          ],
        },
      )!;
      dashboardPluginCards.replaceAll({card.type: card});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      addTearDown(() => pluginCardData.set('gaps', const {}));
      void publish({required bool show}) => pluginCardData.set('gaps', {
        'first': false,
        'show': show,
        'items': [
          {'name': 'x', 'on': true},
          {'name': 'y', 'on': show},
          {'name': 'z', 'on': true},
        ],
      });
      publish(show: true);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Builder(
            builder: (c) => Center(
              child: SizedBox(
                width: 300,
                height: 400,
                child: DashboardCardView(
                  card: DashboardCard.fromJson({'type': card.type}, 'card'),
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(c, id: 'default'),
                    DashboardMetrics.of(ScreenClass.regular),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      double down(String from, String to) =>
          tester.getCenter(find.text(to)).dy -
          tester.getCenter(find.text(from)).dy;
      double across(String from, String to) =>
          tester.getCenter(find.text(to)).dx -
          tester.getCenter(find.text(from)).dx;
      final rowLeft = tester.getCenter(find.text('r1')).dx;
      final rowRight = tester.getCenter(find.text('r4')).dx;

      // Everything shows: a gap between each two.
      expect(down('a', 'b'), 30);
      expect(down('b', 'c'), 30);
      expect(across('r1', 'r2'), 30);
      expect(rowRight - rowLeft, greaterThan(100));
      expect(down('x', 'y'), down('y', 'z'));
      final step = down('x', 'y');

      // Hidden: the ones after move up by the block and its gap, a hidden
      // first child leaves no gap and a hidden child with `flex` no room.
      publish(show: false);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.text('b'), findsNothing);
      expect(find.text('first'), findsNothing);
      expect(down('a', 'c'), 30);
      expect(tester.getCenter(find.text('r2')).dx, rowLeft);
      expect(across('r2', 'r4'), 30);
      expect(find.text('y'), findsNothing);
      expect(down('x', 'z'), step);
    });

    testWidgets('a checkbox block is drawn by the skin and runs its action', (
      tester,
    ) async {
      final card = PluginCard.fromManifest(
        'lists',
        {'key': 'checks', 'name': 'Checks'},
        {
          'type': 'column',
          'gap': 12,
          'children': [
            {
              'type': 'repeat',
              'items': '=data.items',
              'gap': 12,
              'template': {
                'type': 'row',
                'gap': 12,
                'children': [
                  {
                    'type': 'checkbox',
                    'value': '=item.status == "completed"',
                    'size': 28,
                    'on_change': {
                      'action': 'perform-action',
                      'perform_action': 'todo.update_item',
                      'target': {'entity_id': '=config.entity'},
                      'data': {
                        'item': '=item.uid',
                        'status': '=value ? "completed" : "needs_action"',
                      },
                    },
                  },
                  {'type': 'text', 'text': '=item.summary'},
                ],
              },
            },
            // With no action of its own it only shows, and the touch
            // goes to the block's tap.
            {
              'type': 'checkbox',
              'value': true,
              'color': 'red',
              'tap': {
                'action': 'perform-action',
                'perform_action': 'todo.remove_completed_items',
                'target': {'entity_id': '=config.entity'},
              },
            },
          ],
        },
      )!;
      dashboardPluginCards.replaceAll({card.type: card});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      pluginCardData.set('lists', {
        'items': [
          {
            'uid': 'a1',
            'summary': 'Hook for dustpan',
            'status': 'needs_action',
          },
          {'uid': 'b2', 'summary': 'Green gobbler', 'status': 'completed'},
        ],
      });
      addTearDown(() => pluginCardData.set('lists', const {}));
      // Set KS_CHECKBOX_REVIEW_DIR to keep a picture of it in each skin.
      final review = Platform.environment['KS_CHECKBOX_REVIEW_DIR'];
      if (review != null) {
        await tester.runAsync(() async {
          await (FontLoader(
            'Rubik',
          )..addFont(rootBundle.load('assets/fonts/Rubik.ttf'))).load();
        });
      }
      final key = GlobalKey();
      for (final skin in const [
        'default',
        'glass',
        'notebook',
        'wood',
        'linen',
      ]) {
        for (final brightness in Brightness.values) {
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildTheme(brightness),
              home: Builder(
                builder: (c) {
                  final t = DashboardTheme.of(c, id: skin);
                  return RepaintBoundary(
                    key: key,
                    child: ColoredBox(
                      color: t.background,
                      child: Center(
                        child: SizedBox(
                          width: 300,
                          height: 170,
                          child: DashboardCardView(
                            card: DashboardCard.fromJson({
                              'type': card.type,
                              'entity': 'todo.chores',
                            }, 'card'),
                            scope: CardScope(
                              manager,
                              t,
                              DashboardMetrics.of(ScreenClass.regular),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          );
          await tester.pump(const Duration(seconds: 1));
          expect(tester.takeException(), isNull, reason: skin);
          final boxes = find.byType(DashboardCheckbox);
          expect(boxes, findsNWidgets(3));
          expect(tester.getSize(boxes.first), const Size(28, 28));
          expect(
            tester.getSemantics(boxes.at(1)),
            matchesSemantics(
              hasCheckedState: true,
              isChecked: true,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true,
            ),
          );
          if (review != null) {
            await tester.runAsync(() async {
              final image =
                  await (key.currentContext!.findRenderObject()!
                          as RenderRepaintBoundary)
                      .toImage(pixelRatio: 2);
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                '$review/$skin-${brightness.name}.png',
              ).writeAsBytes(data!.buffer.asUint8List());
              image.dispose();
            });
          }
        }
      }
      socket.calls.clear();
      final boxes = find.byType(DashboardCheckbox);
      // Ticked: its action runs with the new value.
      await tester.tap(boxes.first);
      await tester.pump();
      expect(
        socket.calls.single,
        'todo.update_item todo.chores {item: a1, status: completed}',
      );
      await tester.tap(boxes.at(1));
      await tester.pump();
      expect(
        socket.calls.last,
        'todo.update_item todo.chores {item: b2, status: needs_action}',
      );
      // New data ticks the box.
      pluginCardData.set('lists', {
        'items': [
          {'uid': 'a1', 'summary': 'Hook for dustpan', 'status': 'completed'},
        ],
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.widget<DashboardCheckbox>(boxes.first).value, isTrue);
      // The one with no action leaves the touch to its block.
      await tester.tap(boxes.last);
      await tester.pump();
      expect(socket.calls.last, 'todo.remove_completed_items todo.chores');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a texture card shows its renderer surface and feeds it', (
      tester,
    ) async {
      final host = _FakeTextures();
      cardTextureHost = host;
      addTearDown(() => cardTextureHost = null);
      final card = PluginCard.fromManifest(
        'clocks',
        {'key': 'clock', 'name': 'Clock'},
        {
          'type': 'texture',
          'renderer': 'face',
          'touch': true,
          'args': {'level': '=card.level', 'accent': '=skin.primary'},
        },
      )!;
      dashboardPluginCards.replaceAll({card.type: card});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      addTearDown(() => setPluginCardRenderers('clocks', const []));
      manager.entities.applyCompressed({
        'a': {
          'light.desk': {
            's': 'on',
            'a': {'brightness': 255},
          },
        },
      });
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      var shown = true;
      late StateSetter setShown;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: StatefulBuilder(
            builder: (c, set) {
              setShown = set;
              return TickerMode(
                enabled: shown,
                child: Center(
                  child: SizedBox(
                    width: 200,
                    height: 100,
                    child: DashboardCardView(
                      card: DashboardCard.fromJson({
                        'type': card.type,
                        'entity': 'light.desk',
                      }, 'card'),
                      scope: CardScope(
                        manager,
                        DashboardTheme.of(c),
                        DashboardMetrics.of(ScreenClass.regular),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();
      // Nothing until the plugin publishes the renderer.
      expect(host.calls, isEmpty);
      setPluginCardRenderers('clocks', ['face']);
      await tester.pump();
      await tester.pump();
      final create = host.calls.single;
      expect(create, startsWith('create clocks face '));
      expect(create, contains('{level: 1.0, accent: #'));
      expect(find.byType(Texture), findsOneWidget);
      // The card's size in pixels, at the screen's density.
      final px = RegExp(r'face (\d+)x(\d+) ').firstMatch(create)!;
      final box = tester.getSize(find.byType(Texture));
      expect(int.parse(px[1]!), (box.width * 2).round());
      expect(int.parse(px[2]!), (box.height * 2).round());
      // State the args read reaches the renderer.
      manager.entities.applyCompressed({
        'c': {
          'light.desk': {
            '+': {
              'a': {'brightness': 0},
              's': 'off',
            },
          },
        },
      });
      await tester.pump();
      expect(host.calls.last, startsWith('args 7 {level: 0'));
      await tester.tapAt(tester.getCenter(find.byType(Texture)));
      expect(host.calls.where((c) => c.startsWith('touch 7 ')), hasLength(2));
      setShown(() => shown = false);
      await tester.pump();
      expect(host.calls.last, 'visible 7 false');
      setShown(() => shown = true);
      await tester.pump();
      expect(host.calls.last, 'visible 7 true');
      // The renderer goes away: so does the surface.
      setPluginCardRenderers('clocks', const []);
      await tester.pump();
      expect(host.calls.last, 'dispose 7');
      expect(find.byType(Texture), findsNothing);
      setPluginCardRenderers('clocks', ['face']);
      await tester.pump();
      await tester.pump();
      expect(find.byType(Texture), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(host.calls.last, 'dispose 8');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a plugin card groups its settings', (tester) async {
      Map<String, Object?> setting(String key, [Object? group]) => {
        'key': key,
        'type': 'text',
        'name': key,
        'group': ?group,
      };
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      List<(String, String, List<String>)> groupsOf(
        List<Map<String, Object?>> settings,
      ) {
        final card = PluginCard.fromManifest('charts', {
          'key': 'series',
          'name': 'Series',
          'settings': settings,
        }, const {})!;
        dashboardPluginCards.replaceAll({card.type: card});
        return [
          for (final g in cardSettings(
            context,
            newCard(card.type),
            h24: false,
            manager: manager,
          ))
            if (g.key.startsWith('plugin'))
              (g.key, g.title, [for (final r in g.rows) r.id]),
        ];
      }

      String shown(List<(String, String, List<String>)> groups) =>
          groups.map((g) => '${g.$1}|${g.$2}|${g.$3.join(',')}').join('\n');

      // In the order their first settings come, with a group's settings
      // together wherever they are and the rest under the card's name.
      expect(
        shown(
          groupsOf([
            setting('entity', 'Data source'),
            setting('color', 'Chart style'),
            setting('note'),
            setting('attribute', ' Data source '),
            setting('caption', 'Series'),
          ]),
        ),
        'plugin:Data source|Data source|entity,attribute\n'
        'plugin:Chart style|Chart style|color\n'
        'plugin|Series|note,caption',
      );
      // One without groups is as it was.
      expect(
        shown(groupsOf([setting('entity'), setting('color', '')])),
        'plugin|Series|entity,color',
      );
      expect(shown(groupsOf([])), '');
      // A setting stores its value on the card alone, not its group.
      groupsOf([setting('color', 'Chart style')]);
      final card = newCard('plugin:charts/series');
      final row = cardSettings(
        context,
        card,
        h24: false,
        manager: manager,
      ).firstWhere((g) => g.title == 'Chart style').rows.single;
      expect(row.apply!('red'), {...card, 'color': 'red'});
    });

    testWidgets('a plugin card is picked, set and drawn from its template', (
      tester,
    ) async {
      final card = PluginCard.fromManifest(
        'fans',
        {
          'key': 'fan',
          'name': 'Fan',
          'description': 'A fan that spins',
          'icon': 'mdi:fan',
          'group': 'controls',
          'size': {'columns': 6, 'rows': 2},
          'settings': [
            {
              'key': 'entity',
              'type': 'entity',
              'name': 'Fan entity',
              'domains': ['fan'],
            },
            {
              'key': 'label',
              'type': 'text',
              'name': 'Label',
              'default': 'Breeze',
            },
            {
              'key': 'speed',
              'type': 'number',
              'name': 'Speed',
              'min': 0,
              'max': 720,
              'step': 30,
              'default': 240,
            },
          ],
        },
        {
          'type': 'column',
          'children': [
            {'type': 'text', 'text': '=config.label + " " + config.speed'},
            {'type': 'text', 'text': '=card.name + ": " + card.state'},
          ],
        },
      )!;
      dashboardPluginCards.replaceAll({card.type: card});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      expect(card.type, 'plugin:fans/fan');
      // Added at the size it asks for, and through the remote's edit too.
      final added = newCard(card.type);
      expect(added['grid_options'], {'columns': 6, 'rows': 2});
      final doc = officeDoc();
      final r = applyDashboardOp(doc, 'card.add', {
        'view': 0,
        'section': 0,
        'type': card.type,
      });
      expect(r.doc['views'], isNotNull);
      expect(
        () => applyDashboardOp(doc, 'card.add', {
          'view': 0,
          'section': 0,
          'type': 'plugin:fans/gone',
        }),
        throwsFormatException,
      );
      manager.entities.applyCompressed({
        'a': {
          'fan.desk': {
            's': 'on',
            'a': {'friendly_name': 'Desk Fan', 'percentage': 50},
          },
        },
      });
      late BuildContext context;
      Future<void> draw(Map<String, Object?> config) => tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (c) {
              context = c;
              return Center(
                child: SizedBox(
                  width: 300,
                  height: 200,
                  child: DashboardCardView(
                    card: DashboardCard.fromJson(config, 'card'),
                    scope: CardScope(
                      manager,
                      DashboardTheme.of(c),
                      DashboardMetrics.of(ScreenClass.regular),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await draw(added);
      await tester.pump();
      // Its settings at their defaults until set.
      expect(find.text('Breeze 240'), findsOneWidget);
      final groups = cardSettings(context, added, h24: false, manager: manager);
      final group = groups.firstWhere((g) => g.key == 'plugin');
      expect(group.title, 'Fan');
      expect([for (final r in group.rows) r.kind], ['entity', 'text', 'step']);
      expect(group.rows[2].step, 30);
      // Plugin cards get the actions, visibility and size every card has.
      expect(
        groups.map((g) => g.key),
        containsAll(['actions', 'visibility', 'size']),
      );
      expect(
        groups.expand((g) => g.rows).where((r) => r.id == 'name'),
        isEmpty,
      );
      var set = group.rows[0].apply!('fan.desk');
      set = cardSettings(
        context,
        set,
        h24: false,
        manager: manager,
      ).firstWhere((g) => g.key == 'plugin').rows[2].apply!(480);
      expect(set['entity'], 'fan.desk');
      expect(set['speed'], 480);
      await draw(set);
      await tester.pump();
      expect(find.text('Breeze 480'), findsOneWidget);
      expect(find.text('Desk Fan: On'), findsOneWidget);
      expect(socket.watched, contains('fan.desk'));
      // A card whose plugin is gone shows its type, as an unknown card does.
      dashboardPluginCards.replaceAll(const {});
      await draw(set);
      expect(find.text('plugin:fans/fan'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a plugin card with auto rows is as tall as what it draws', (
      tester,
    ) async {
      final card = PluginCard.fromManifest(
        'doors',
        {
          'key': 'details',
          'name': 'Door details',
          'size': {'columns': 12, 'rows': 'auto'},
        },
        {
          'type': 'column',
          'align': 'stretch',
          'children': [
            {
              'type': 'repeat',
              'items': '=data.doors.rows',
              'template': {
                'type': 'box',
                'height': 40,
                'child': {'type': 'text', 'text': '=item'},
              },
            },
          ],
        },
      )!;
      expect(card.autoRows, isTrue);
      expect(card.rows, isNull);
      dashboardPluginCards.replaceAll({card.type: card});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      addTearDown(() => pluginCardData.set('doors', const {}));
      // Added sized to its content, at the width it asks for.
      final added = newCard(card.type);
      expect(added['grid_options'], {'columns': 12});
      final placed = DashboardCard.fromJson(added, 'card');
      expect(placed.autoHeight, isTrue);
      // Rows of its own on the dashboard win, and a plugin card that does
      // not ask for auto rows keeps its rows.
      expect(
        DashboardCard.fromJson(withGrid(added, 12, 3), 'card').autoHeight,
        isFalse,
      );
      expect(DashboardCard.fitsContent('plugin:doors/other'), isFalse);
      final m = DashboardMetrics.of(ScreenClass.regular);
      // Two rows until it has drawn.
      expect(cardAutoHeight(placed, 300, m), 2 * m.rowHeight + m.gap);
      pluginCardData.set('doors', {
        'doors': {
          'rows': ['Front', 'Garage', 'Porch'],
        },
      });
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (c) {
              context = c;
              return Center(
                child: SizedBox(
                  width: 300,
                  height: 100,
                  child: DashboardCardView(
                    card: placed,
                    scope: CardScope(manager, DashboardTheme.of(c), m),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Garage'), findsOneWidget);
      // Three rows of 40, whatever room the view gave it at first.
      expect(measuredCardHeights.of(placed, 300), 120);
      expect(cardAutoHeight(placed, 300, m), 120);
      expect(stackedHeight(placed, 300, m), 120);
      // It follows what the plugin publishes.
      var laidOutAgain = 0;
      void count() => laidOutAgain++;
      measuredCardHeights.addListener(count);
      addTearDown(() => measuredCardHeights.removeListener(count));
      pluginCardData.set('doors', {
        'doors': {
          'rows': ['Front', 'Garage', 'Porch', 'Patio', 'Cellar'],
        },
      });
      await tester.pump();
      await tester.pump();
      expect(cardAutoHeight(placed, 300, m), 200);
      expect(laidOutAgain, 1);
      // The editors offer Fit to content for it, and Rows once it is off.
      final size = cardSettings(
        context,
        added,
        h24: false,
      ).firstWhere((g) => g.key == 'size').rows;
      final fit = size.firstWhere((r) => r.id == 'fit');
      expect(fit.value, isTrue);
      expect(size.any((r) => r.id == 'rows'), isFalse);
      final fixed = fit.apply!(false);
      expect(DashboardCard.fromJson(fixed, 'card').autoHeight, isFalse);
      expect(
        cardSettings(
          context,
          fixed,
          h24: false,
        ).firstWhere((g) => g.key == 'size').rows.any((r) => r.id == 'rows'),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a plugin card keeps rows of its own, counts them and opens its popup',
      (tester) async {
        // A Door card without code: its doors are rows on the card, its
        // template counts and lists them, and its details are its popup.
        final card = PluginCard.fromManifest(
          'doors',
          {
            'key': 'door',
            'name': 'Door',
            'icon': 'mdi:door',
            'popup': {'template': 'cards/details.json', 'name': 'Doors'},
            'settings': [
              {
                'key': 'doors',
                'type': 'list',
                'name': 'Doors',
                'addTitle': 'Add door',
                'maxItems': 3,
                'row': {
                  'title': 'label',
                  'subtitle': ['contact', 'lock'],
                },
                'fields': [
                  {'key': 'label', 'title': 'Name', 'type': 'string'},
                  {
                    'key': 'contact',
                    'title': 'Sensor',
                    'type': 'entity',
                    'domains': ['binary_sensor'],
                  },
                  {
                    'key': 'lock',
                    'title': 'Lock',
                    'type': 'entity',
                    'domains': ['lock'],
                  },
                ],
              },
            ],
          },
          {
            'type': 'column',
            'let': {
              'open': "=filter(config.doors, d => state(d.contact) == 'on')",
              'unlocked':
                  "=filter(config.doors, d => state(d.lock) == 'unlocked')",
            },
            'children': [
              {
                'type': 'text',
                'text':
                    "=len(open) + ' open, ' + len(unlocked) + ' unlocked: ' + join(map(open, d => d.label), ' and ')",
              },
              // A block of its own opens the popup too.
              {
                'type': 'text',
                'text': 'Details',
                'tap': {'action': 'popup'},
              },
            ],
          },
          popupTemplate: {
            'type': 'column',
            'let': {
              'unlocked':
                  "=map(filter(config.doors, d => state(d.lock) == 'unlocked'), d => d.lock)",
            },
            'children': [
              {
                'type': 'repeat',
                'items': '=config.doors',
                'as': 'door',
                'template': {
                  'type': 'box',
                  'height': 40,
                  'child': {
                    'type': 'text',
                    'text': "=door.label + ': ' + state(door.lock)",
                  },
                },
              },
              {
                'type': 'box',
                'height': 40,
                'tap': {
                  'action': 'perform-action',
                  'perform_action': 'lock.lock',
                  'target': {'entity_id': '=unlocked'},
                  'confirmation': {
                    'text': "='Lock ' + len(unlocked) + ' doors?'",
                  },
                },
                'child': {'type': 'text', 'text': 'Lock all'},
              },
              // The popup's own card has no popup to open.
              {
                'type': 'box',
                'height': 40,
                'tap': {'action': 'popup'},
                'child': {'type': 'text', 'text': 'Again'},
              },
            ],
          },
        )!;
        expect(card.popup!.name, 'Doors');
        expect(card.popup!.icon, 'mdi:door');
        dashboardPluginCards.replaceAll({card.type: card});
        addTearDown(() => dashboardPluginCards.replaceAll(const {}));
        manager.entities.applyCompressed({
          'a': {
            'binary_sensor.front': {'s': 'on'},
            'binary_sensor.garage': {'s': 'off'},
            'lock.front': {'s': 'unlocked'},
            'lock.garage': {'s': 'unlocked'},
            'lock.porch': {'s': 'locked'},
          },
        });
        final config = <String, Object?>{
          'type': card.type,
          'doors': [
            {
              'label': 'Front',
              'contact': 'binary_sensor.front',
              'lock': 'lock.front',
            },
            {
              'label': 'Garage',
              'contact': 'binary_sensor.garage',
              'lock': 'lock.garage',
            },
            {'label': 'Porch', 'contact': '', 'lock': 'lock.porch'},
          ],
        };
        late BuildContext context;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (c) {
                  context = c;
                  return Stack(
                    children: [
                      Align(
                        alignment: Alignment.topLeft,
                        child: SizedBox(
                          width: 400,
                          height: 100,
                          child: DashboardCardView(
                            card: DashboardCard.fromJson(config, 'card'),
                            scope: CardScope(
                              manager,
                              DashboardTheme.of(c),
                              DashboardMetrics.of(ScreenClass.regular),
                            ),
                          ),
                        ),
                      ),
                      NativePopupLayer(manager: manager),
                      NativeConfirmLayer(manager: manager),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('1 open, 2 unlocked: Front'), findsOneWidget);
        // The card follows the entities its rows name.
        expect(
          socket.watched,
          containsAll(['binary_sensor.garage', 'lock.porch']),
        );
        manager.entities.applyCompressed({
          'c': {
            'binary_sensor.garage': {
              '+': {'s': 'on'},
            },
          },
        });
        await tester.pump();
        expect(
          find.text('2 open, 2 unlocked: Front and Garage'),
          findsOneWidget,
        );
        // The settings: one list row with the fields, kept to its rules.
        final row = cardSettings(
          context,
          config,
          h24: false,
        ).firstWhere((g) => g.key == 'plugin').rows.single;
        expect(row.kind, 'list');
        expect(row.toJson()['list'], containsPair('addTitle', 'Add door'));
        expect((row.toJson()['list'] as Map)['title'], 'Doors');
        expect((row.value as List), hasLength(3));
        final four = row.apply!([
          {'label': 'A', 'lock': 'lock.a', 'other': 1},
          'junk',
          {'label': 'B'},
          {'label': 'C'},
          {'label': 'D'},
        ]);
        expect(four['doors'], [
          {'label': 'A', 'lock': 'lock.a'},
          {'label': 'B'},
          {'label': 'C'},
        ]);
        expect(row.apply!(const []).containsKey('doors'), isFalse);
        // Default opens the card's popup, and says so.
        final tap = cardSettings(context, config, h24: false)
            .firstWhere((g) => g.key == 'actions')
            .rows
            .firstWhere((r) => r.id == 'tap_action');
        expect(tap.options.first.$2, contains('Popup'));
        await tester.tap(find.text('2 open, 2 unlocked: Front and Garage'));
        await tester.pumpAndSettle();
        expect(manager.popup.value?.name, 'Doors');
        expect(find.text('Front: unlocked'), findsOneWidget);
        expect(find.text('Porch: locked'), findsOneWidget);
        // It is as tall as what it draws: five rows of 40.
        final inner = manager.popup.value!.stackCards.single;
        expect(inner.autoHeight, isTrue);
        final sheetWidth = tester.getSize(find.text('Lock all')).width;
        expect(sheetWidth, greaterThan(0));
        expect(
          tester
              .getSize(
                find
                    .ancestor(
                      of: find.text('Lock all'),
                      matching: find.byType(DashboardCardView),
                    )
                    .first,
              )
              .height,
          200,
        );
        // Lock all asks with the count, then locks the unlocked ones.
        await tester.tap(find.text('Lock all'));
        await tester.pump();
        expect(find.text('Lock 2 doors?'), findsOneWidget);
        expect(socket.calls, isEmpty);
        await tester.tap(find.text('Confirm'));
        await tester.pump();
        expect(socket.calls.single, 'lock.lock [lock.front, lock.garage]');
        // The popup's card opens no popup of its own.
        final before = manager.popup.value;
        await tester.tap(find.text('Again'));
        await tester.pump();
        expect(manager.popup.value, same(before));
        manager.closePopup();
        // A card whose plugin brings no popup opens none.
        expect(manager.openCardPopup({'type': 'plugin:doors/other'}), isFalse);
        expect(manager.openCardPopup(config), isTrue);
        manager.closePopup();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Details'));
        await tester.pumpAndSettle();
        expect(manager.popup.value?.name, 'Doors');
        expect(find.text('Porch: locked'), findsOneWidget);
        manager.closePopup();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets("the kiosk's card settings edit a plugin card's rows", (
      tester,
    ) async {
      final card = PluginCard.fromManifest(
        'doors',
        {
          'key': 'door',
          'name': 'Door',
          'settings': [
            {
              'key': 'doors',
              'type': 'list',
              'name': 'Doors',
              'addTitle': 'Add door',
              'row': {'title': 'label'},
              'fields': [
                {'key': 'label', 'title': 'Name', 'type': 'string'},
                {
                  'key': 'lock',
                  'title': 'Lock',
                  'type': 'entity',
                  'domains': ['lock'],
                },
              ],
            },
          ],
        },
        {'type': 'text', 'text': '=len(config.doors)'},
      )!;
      dashboardPluginCards.replaceAll({card.type: card});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      final editor = DashboardEditor({
        'schema': 1,
        'id': 'doors',
        'path': 'doors',
        'title': 'Doors',
        'views': [
          {
            'path': 'main',
            'title': 'Main',
            'sections': [
              {
                'cards': [
                  {
                    'type': card.type,
                    'doors': [
                      {'label': 'Front', 'lock': 'lock.front'},
                      {'label': 'Garage', 'lock': 'lock.garage'},
                    ],
                  },
                ],
              },
            ],
          },
        ],
      });
      addTearDown(editor.dispose);
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (c) => Align(
                alignment: Alignment.topRight,
                child: SizedBox(
                  width: 420,
                  child: CardSettingsPanel(
                    editor: editor,
                    at: (view: 0, section: 0, card: 0),
                    scope: CardScope(
                      manager,
                      DashboardTheme.of(c),
                      DashboardMetrics.of(ScreenClass.regular),
                    ),
                    onClose: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The rows by their names, and the button that adds one.
      expect(find.text('Front'), findsOneWidget);
      expect(find.text('Garage'), findsOneWidget);
      expect(find.text('Add door'), findsOneWidget);
      // A row opens the editor of its fields, and Delete takes it away.
      await tester.tap(find.text('Garage'));
      await tester.pumpAndSettle();
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Lock'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      Object? doors() => editor
          .dashboard
          .views
          .first
          .sections
          .first
          .cards
          .first
          .config['doors'];
      expect(doors(), [
        {'label': 'Front', 'lock': 'lock.front'},
      ]);
      expect(find.text('Garage'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a row of an Entities card has Show name in its dialog '
        '(issue #1853)', (tester) async {
      manager.entities.applyCompressed({
        'a': {
          'switch.pump': {
            's': 'on',
            'a': {'friendly_name': 'Pump'},
          },
        },
      });
      Future<DashboardEditor> open(Map<String, Object?> card) async {
        final editor = DashboardEditor({
          'schema': 1,
          'id': 'rows',
          'path': 'rows',
          'title': 'Rows',
          'views': [
            {
              'path': 'main',
              'title': 'Main',
              'sections': [
                {
                  'cards': [card],
                },
              ],
            },
          ],
        });
        addTearDown(editor.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Scaffold(
              body: Builder(
                builder: (c) => Align(
                  alignment: Alignment.topRight,
                  child: SizedBox(
                    width: 420,
                    child: CardSettingsPanel(
                      key: ValueKey(card['type']),
                      editor: editor,
                      at: (view: 0, section: 0, card: 0),
                      scope: CardScope(
                        manager,
                        DashboardTheme.of(c),
                        DashboardMetrics.of(ScreenClass.regular),
                      ),
                      onClose: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // The Entities group, opened if it is not.
        if (find.text('Garden').evaluate().isEmpty) {
          await tester.tap(find.text('Entities').last);
          await tester.pumpAndSettle();
        }
        return editor;
      }

      Object? rows(DashboardEditor editor) => editor
          .dashboard
          .views
          .first
          .sections
          .first
          .cards
          .first
          .config['entities'];
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var editor = await open({
        'type': 'entities',
        'entities': [
          {'entity': 'switch.pump', 'name': 'Garden'},
        ],
      });
      await tester.tap(find.text('Garden'));
      await tester.pumpAndSettle();
      expect(find.text('Edit entity'), findsOneWidget);
      final shown = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(Switch),
      );
      expect(find.text('Show name'), findsOneWidget);
      expect(tester.widget<Switch>(shown).value, isTrue);
      // Off hides the name and keeps it.
      await tester.tap(shown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(rows(editor), [
        {'entity': 'switch.pump', 'name': 'Garden', 'show_name': false},
      ]);
      // On again leaves the row as it was.
      await tester.tap(find.text('Garden'));
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(shown).value, isFalse);
      await tester.tap(shown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(rows(editor), [
        {'entity': 'switch.pump', 'name': 'Garden'},
      ]);
      // A Glance card's entities have no such switch: the card has one.
      editor = await open({
        'type': 'glance',
        'entities': [
          {'entity': 'switch.pump', 'name': 'Garden'},
        ],
      });
      await tester.tap(find.text('Garden'));
      await tester.pumpAndSettle();
      expect(find.text('Edit entity'), findsOneWidget);
      expect(shown, findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(rows(editor), [
        {'entity': 'switch.pump', 'name': 'Garden'},
      ]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('plugins hear where their cards are placed and shown', (
      tester,
    ) async {
      final card = PluginCard.fromManifest(
        'meters',
        {'key': 'meter', 'name': 'Meter'},
        {'type': 'text', 'text': 'Meter'},
      )!;
      dashboardPluginCards.replaceAll({card.type: card});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      ({int placed, int shown})? now() =>
          pluginCardPresence.state.value['plugin:meters/meter'];
      // Placed: in a section, in a dock and in a popup.
      await tester.runAsync(
        () => manager.put({
          'schema': 1,
          'id': 'meters',
          'path': 'meters',
          'title': 'Meters',
          'views': [
            {
              'path': 'main',
              'title': 'Main',
              'sections': [
                {
                  'cards': [
                    {'type': card.type},
                    {
                      'type': 'popup',
                      'hash': 'more',
                      'cards': [
                        {'type': card.type},
                      ],
                    },
                  ],
                },
              ],
            },
          ],
          'docks': [
            {
              'edge': 'bottom',
              'cards': [
                {'type': card.type},
              ],
            },
          ],
        }),
      );
      addTearDown(() => tester.runAsync(() => manager.delete('meters')));
      expect(now(), (placed: 3, shown: 0));
      // Shown while it draws on screen: not on a view kept out of sight,
      // not in an editor's preview, and no more once it goes.
      Future<void> draw({bool ticking = true, bool preview = false}) =>
          tester.pumpWidget(
            MaterialApp(
              theme: buildTheme(Brightness.light),
              home: Builder(
                builder: (c) => TickerMode(
                  enabled: ticking,
                  child: SizedBox(
                    width: 300,
                    height: 200,
                    child: DashboardCardView(
                      card: DashboardCard.fromJson({'type': card.type}, 'card'),
                      scope: CardScope(
                        manager,
                        DashboardTheme.of(c),
                        DashboardMetrics.of(ScreenClass.regular),
                        preview: preview,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
      await draw();
      expect(now()?.shown, 1);
      await draw(ticking: false);
      expect(now()?.shown, 0);
      await draw();
      expect(now()?.shown, 1);
      await tester.pumpWidget(const SizedBox());
      expect(now()?.shown, 0);
      await draw(preview: true);
      expect(now()?.shown, 0);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets('edit mode and the log name an expression that does not work', (
      tester,
    ) async {
      PluginCard make(String key, String monitors, String row) =>
          PluginCard.fromManifest(
            'uptime',
            {'key': key, 'name': 'Uptime'},
            {
              'type': 'column',
              'let': {'monitors': monitors},
              'children': [
                {'type': 'text', 'text': 'Monitors'},
                {
                  'type': 'repeat',
                  'items': '=[1, 2, 3]',
                  'template': {'type': 'text', 'text': row},
                },
              ],
            },
          )!;
      // The language has lists and no maps. The row's sum has no end.
      final broken = make('broken', '=data.uptime ?? {}', '=item +');
      final fine = make('fine', '=data.uptime ?? []', "='Row ' + item");
      dashboardPluginCards.replaceAll({broken.type: broken, fine.type: fine});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      Future<void> draw(
        PluginCard card, {
        bool preview = false,
        double height = 200,
        bool again = true,
      }) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Builder(
              builder: (c) => SizedBox(
                width: 300,
                height: height,
                child: DashboardCardView(
                  card: DashboardCard.fromJson({'type': card.type}, 'card'),
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(c),
                    DashboardMetrics.of(ScreenClass.regular),
                    preview: preview,
                  ),
                ),
              ),
            ),
          ),
        );
        // The log has what failed once the card has drawn.
        if (again) await tester.pump();
      }

      final said = find.textContaining('=data.uptime ?? {}');
      List<String> logged() => [
        for (final entry in manager.log.recent)
          if (entry.message.contains('does not work')) entry.message,
      ];
      // On the dashboard the card draws what it can and says nothing.
      await draw(broken);
      expect(find.text('Monitors'), findsOneWidget);
      expect(said, findsNothing);
      // The log has each expression once, with the card it is on, however
      // many rows and draws it failed in.
      await draw(broken);
      expect(logged(), hasLength(2));
      expect(
        logged().first,
        allOf(
          contains('plugin:uptime/broken'),
          contains('=data.uptime ?? {}'),
          contains('Unexpected "{"'),
        ),
      );
      expect(logged().last, contains('=item + (Ends too soon)'));
      // Edit mode shows the first of them over the card, with why.
      await draw(broken, preview: true);
      expect(said, findsOneWidget);
      expect(
        tester.widget<Text>(said).data,
        '=data.uptime ?? {}\nUnexpected "{"',
      );
      expect(logged(), hasLength(2));
      // It is there in the card's first draw, which is all an editor's
      // preview picture gets. On a card too short for all of it the
      // expression is the line that stays.
      await draw(broken, preview: true, height: 48, again: false);
      expect(said, findsOneWidget);
      expect(
        tester.getTopLeft(said).dy,
        greaterThanOrEqualTo(tester.getTopLeft(find.byType(CardShell)).dy),
      );
      // A template that works shows nothing there and logs nothing.
      await draw(fine, preview: true);
      expect(find.text('Row 2'), findsOneWidget);
      expect(find.textContaining('Unexpected'), findsNothing);
      expect(logged(), hasLength(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a plugin card shows and steers the kiosk\'s player', (
      tester,
    ) async {
      final media = _FakeMedia();
      manager.media = media;
      Map<String, Object?> button(String label, Map<String, Object?> tap) => {
        'type': 'box',
        'tap': tap,
        'children': [
          {'type': 'text', 'text': label},
        ],
      };
      final card = PluginCard.fromManifest(
        'posters',
        {'key': 'poster', 'name': 'Poster'},
        {
          'type': 'column',
          'children': [
            {'type': 'text', 'text': '=player.title ?? "Nothing playing"'},
            {'type': 'text', 'text': '=player.state'},
            {
              'type': 'text',
              'text':
                  '=player.active ? player.artist + " on " + player.name : ""',
            },
            {
              'type': 'text',
              'text': '="Volume " + round(player.volume * 100)',
              'visible': '=player.volume != null',
            },
            {'type': 'text', 'text': '=player.artwork ?? "No artwork"'},
            {
              'type': 'text',
              'text': '=round(player.position) + " of " + player.duration',
              'visible': '=player.active',
            },
            button('Play or pause', {
              'action': 'player',
              'command': 'play_pause',
            }),
            button('Half', {
              'action': 'player',
              'command': 'volume',
              'volume': '=player.volume / 2',
            }),
            button('Open', {'action': 'player', 'command': 'now_playing'}),
          ],
        },
      )!;
      dashboardPluginCards.replaceAll({card.type: card});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (c) => Center(
              child: SizedBox(
                width: 400,
                height: 600,
                child: DashboardCardView(
                  card: DashboardCard.fromJson({'type': card.type}, 'card'),
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(c),
                    DashboardMetrics.of(ScreenClass.regular),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Nothing playing'), findsOneWidget);
      expect(find.text('idle'), findsOneWidget);
      expect(find.text('No artwork'), findsOneWidget);
      expect(find.textContaining('Volume'), findsNothing);
      // The card follows the player as a track starts.
      media.nowPlaying.value = {
        'title': 'Teardrop',
        'artist': 'Massive Attack',
        'artworkUrl': 'https://ma.local/art.jpg',
        'playing': false,
        'durationMs': 330000,
        'positionMs': 60000,
        'receivedAt': DateTime.now().millisecondsSinceEpoch,
      };
      await tester.pump();
      expect(find.text('Teardrop'), findsOneWidget);
      expect(find.text('paused'), findsOneWidget);
      expect(find.text('Massive Attack on Living room'), findsOneWidget);
      expect(find.text('Volume 40'), findsOneWidget);
      expect(find.text('player:https://ma.local/art.jpg'), findsOneWidget);
      expect(find.text('60 of 330'), findsOneWidget);
      await tester.tap(find.text('Play or pause'));
      await tester.tap(find.text('Half'));
      await tester.tap(find.text('Open'));
      await tester.pump();
      expect(media.commands, ['play']);
      expect(media.volumes, [20]);
      expect(media.nowPlayingShown, 1);
      // While it plays, the position moves on each second.
      media.nowPlaying.value = {
        ...media.nowPlaying.value!,
        'playing': true,
        'receivedAt': DateTime.now().millisecondsSinceEpoch,
      };
      await tester.pump();
      expect(find.text('playing'), findsOneWidget);
      await tester.tap(find.text('Play or pause'));
      await tester.pump();
      expect(media.commands, ['play', 'pause']);
      media.nowPlaying.value = null;
      await tester.pump();
      expect(find.text('Nothing playing'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a plugin card lists the kiosk\'s calendars (issue #1899)', (
      tester,
    ) async {
      final card = PluginCard.fromManifest(
        'trash',
        {'key': 'trash', 'name': 'Trash'},
        {
          'type': 'column',
          'children': [
            {'type': 'text', 'text': '="Calendars " + len(calendars)'},
            {
              'type': 'repeat',
              'items': '=calendars',
              'template': {
                'type': 'text',
                'text':
                    '=item.name + " " + item.entity + " " + item.color + " " + '
                    '(item.person ?? "nobody") + (item.hidden ? " hidden" : "")',
              },
            },
          ],
        },
      )!;
      dashboardPluginCards.replaceAll({card.type: card});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      Future<void> draw() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Builder(
              builder: (c) => Center(
                child: SizedBox(
                  width: 400,
                  height: 600,
                  child: DashboardCardView(
                    card: DashboardCard.fromJson({'type': card.type}, 'card'),
                    scope: CardScope(
                      manager,
                      DashboardTheme.of(c),
                      DashboardMetrics.of(ScreenClass.regular),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
      }

      // A kiosk without the calendars lists none.
      await draw();
      expect(find.text('Calendars 0'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      final calendar = _FakeTemplateCalendar();
      manager.calendar = calendar;
      await draw();
      expect(find.text('Calendars 2'), findsOneWidget);
      expect(find.text('Sam calendar.sam #c0613a person.sam'), findsOneWidget);
      expect(find.text('Home calendar.home #488284 nobody'), findsOneWidget);
      // The card follows a chip hidden on the kiosk.
      calendar.hidden = {'calendar.home'};
      calendar.changed();
      await tester.pump();
      expect(
        find.text('Home calendar.home #488284 nobody hidden'),
        findsOneWidget,
      );
      // And a calendar taken off the list.
      calendar.calendars = [calendar.calendars.first];
      calendar.changed();
      await tester.pump();
      expect(find.text('Calendars 1'), findsOneWidget);
      expect(find.textContaining('Home'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a plugin card lists the kiosk\'s to-do lists', (tester) async {
      final card = PluginCard.fromManifest(
        'chores',
        {'key': 'chores', 'name': 'Chores'},
        {
          'type': 'column',
          'children': [
            {'type': 'text', 'text': '="Lists " + len(todo_lists)'},
            // The example of docs/dashboard-cards.md in the plugins repo.
            {
              'type': 'repeat',
              'items': '=filter(todo_lists, l => !l.hidden)',
              'template': {
                'type': 'row',
                'gap': 8,
                'tap': {
                  'action': 'navigate',
                  'navigation_path': "='ks://todo/' + item.entity",
                },
                'children': [
                  {
                    'type': 'icon',
                    'icon': '=item.icon',
                    'color': '=item.color',
                  },
                  {'type': 'text', 'text': '="Row " + item.name', 'flex': 1},
                  {'type': 'text', 'text': "=item.open ?? ''"},
                ],
              },
            },
            {
              'type': 'repeat',
              'items': '=todo_lists',
              'template': {
                'type': 'text',
                'text':
                    '=item.name + " " + item.entity + " " + item.color + " " + '
                    'item.icon + " " + (item.person ?? "nobody") + " " + '
                    'item.open + (item.hidden ? " hidden" : "")',
              },
            },
          ],
        },
      )!;
      dashboardPluginCards.replaceAll({card.type: card});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      Future<void> draw() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Builder(
              builder: (c) => Center(
                child: SizedBox(
                  width: 400,
                  height: 600,
                  child: DashboardCardView(
                    card: DashboardCard.fromJson({'type': card.type}, 'card'),
                    scope: CardScope(
                      manager,
                      DashboardTheme.of(c),
                      DashboardMetrics.of(ScreenClass.regular),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
      }

      // A kiosk without the lists has none.
      await draw();
      expect(find.text('Lists 0'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      final todo = _FakeTemplateTodo();
      manager.todo = todo;
      addTearDown(() => manager.todo = null);
      await draw();
      expect(find.text('Lists 2'), findsOneWidget);
      expect(
        find.text('Leo todo.leo #4c6fa5 mdi:format-list-checks person.leo 3'),
        findsOneWidget,
      );
      expect(
        find.text('Groceries todo.groceries #488284 mdi:cart-outline nobody 9'),
        findsOneWidget,
      );
      expect(find.text('Row Leo'), findsOneWidget);
      expect(find.text('Row Groceries'), findsOneWidget);
      expect(find.text('9'), findsOneWidget);
      // The card keeps the lists read from Home Assistant, with no items.
      expect(todo.watching.values.single, isEmpty);
      // It follows the count of open items and a list hidden on the kiosk.
      todo.all = [
        todo.all.first,
        const TodoList(
          entity: 'todo.groceries',
          name: 'Groceries',
          color: '72,130,132',
          icon: 'mdi:cart-outline',
          hiddenHere: true,
          open: 8,
        ),
      ];
      todo.changed();
      await tester.pump();
      expect(
        find.text(
          'Groceries todo.groceries #488284 mdi:cart-outline nobody 8 hidden',
        ),
        findsOneWidget,
      );
      expect(find.text('Row Groceries'), findsNothing);
      // A card off the screen lets go of the lists.
      await tester.pumpWidget(const SizedBox());
      expect(todo.watching, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a plugin card lists the player\'s queue and plays from it', (
      tester,
    ) async {
      final media = _FakeMedia();
      manager.media = media;
      final card = PluginCard.fromManifest(
        'posters',
        {'key': 'queue', 'name': 'Queue'},
        {
          'type': 'column',
          'children': [
            {'type': 'text', 'text': '="Up next " + player.up_next'},
            {
              'type': 'repeat',
              'items': '=player.queue',
              'template': {
                'type': 'box',
                'tap': {
                  'action': 'player',
                  'command': 'play_item',
                  'id': '=item.id',
                },
                'children': [
                  {
                    'type': 'text',
                    'text':
                        '=(item.current ? "> " : "") + item.title + " " + '
                        'item.duration + " " + (item.artwork ?? "-")',
                  },
                ],
              },
            },
          ],
        },
      )!;
      dashboardPluginCards.replaceAll({card.type: card});
      addTearDown(() => dashboardPluginCards.replaceAll(const {}));
      Future<void> draw(bool shown) => tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (c) => shown
                ? SizedBox(
                    width: 400,
                    height: 600,
                    child: DashboardCardView(
                      card: DashboardCard.fromJson({'type': card.type}, 'card'),
                      scope: CardScope(
                        manager,
                        DashboardTheme.of(c),
                        DashboardMetrics.of(ScreenClass.regular),
                      ),
                    ),
                  )
                : const SizedBox(),
          ),
        ),
      );
      await draw(true);
      await tester.pump();
      // Reading the queue keeps it fetched while the card shows.
      expect(media.queueHolders, hasLength(1));
      expect(find.text('Up next 0'), findsOneWidget);
      media.queue.value = [
        {'id': 'a', 'title': 'Before', 'played': true, 'current': false},
        {
          'id': 'b',
          'title': 'Teardrop',
          'durationMs': 330000,
          'artworkUrl': 'https://ma.local/b.jpg',
          'current': true,
        },
        {'id': 'c', 'title': 'Angel', 'durationMs': 380000, 'current': false},
      ];
      media.queueUpNext.value = 1;
      await tester.pump();
      // From the playing item on.
      expect(find.text('Up next 1'), findsOneWidget);
      expect(find.textContaining('Before'), findsNothing);
      expect(
        find.text('> Teardrop 330 player:https://ma.local/b.jpg'),
        findsOneWidget,
      );
      expect(find.text('Angel 380 -'), findsOneWidget);
      await tester.tap(find.text('Angel 380 -'));
      await tester.pump();
      expect(media.playedItems, ['c']);
      await draw(false);
      expect(media.queueHolders, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a skin draws a built-in card from its template', (
      tester,
    ) async {
      final template = <String, Object?>{
        'type': 'column',
        'children': [
          {'type': 'text', 'text': '=card.name'},
          {'type': 'text', 'text': '="Level " + round(card.level * 100) + "%"'},
          {
            'type': 'text',
            'text': '="Outside " + state("sensor.outside") + "°"',
            'visible': '=state("sensor.outside") != null',
          },
          {
            'type': 'text',
            'text': 'Warm',
            'tap': {
              'action': 'perform-action',
              'perform_action': 'light.turn_on',
              'target': {'entity_id': '=entity.id'},
              'data': {'kelvin': '=200 * 10 + 700'},
            },
          },
          {
            'type': 'progress',
            'value': '=card.level',
            'width': 120,
            'animate': 200,
          },
          {
            'type': 'icon',
            'icon': '=card.icon',
            'spin': {'speed': 180, 'while': '=card.active'},
          },
        ],
      };
      dashboardSkins.replaceAll({
        'plugin:lab/neon': parseSkin(
          'Neon',
          const {},
          image: (name) => name,
          font: (_) => null,
          cards: {'tile': template},
        ),
      });
      addTearDown(() => dashboardSkins.replaceAll(const {}));
      manager.entities.applyCompressed({
        'a': {
          'light.desk': {
            's': 'on',
            'a': {'brightness': 128, 'friendly_name': 'Desk'},
          },
        },
      });
      final card = DashboardCard.fromJson({
        'type': 'tile',
        'entity': 'light.desk',
      }, 'card');
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (context) => Center(
              child: SizedBox(
                width: 300,
                height: 280,
                child: DashboardCardView(
                  card: card,
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(context, id: 'plugin:lab/neon'),
                    DashboardMetrics.of(ScreenClass.regular),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Desk'), findsOneWidget);
      expect(find.text('Level 50%'), findsOneWidget);
      expect(find.text('Outside 12°'), findsNothing);
      // An entity the template reads is subscribed while the card shows.
      await tester.pump();
      expect(socket.watched, contains('sensor.outside'));
      manager.entities.applyCompressed({
        'a': {
          'sensor.outside': {'s': '12', 'a': <String, Object?>{}},
          'light.desk': {
            's': 'on',
            'a': {'brightness': 255, 'friendly_name': 'Desk'},
          },
        },
      });
      await tester.pump();
      expect(find.text('Outside 12°'), findsOneWidget);
      expect(find.text('Level 100%'), findsOneWidget);
      // Its actions work their expressions out first.
      await tester.tap(find.text('Warm'));
      expect(
        socket.calls.last,
        'light.turn_on light.desk {kelvin: 2700, transition: 2}',
      );
      // The card's own tap stays where the template sets none.
      await tester.tap(find.text('Desk'));
      expect(socket.calls.last, 'light.toggle light.desk {transition: 2}');
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(socket.watched, isNot(contains('sensor.outside')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a stack in a row takes its size and lays out', (tester) async {
      dashboardSkins.replaceAll({
        'plugin:lab/disc': parseSkin(
          'Disc',
          const {},
          image: (name) => name,
          font: (_) => null,
          cards: {
            'tile': {
              'type': 'row',
              'children': [
                {
                  'type': 'stack',
                  'width': 42,
                  'height': 42,
                  'children': [
                    {'type': 'icon', 'icon': '=card.icon'},
                  ],
                },
                {'type': 'text', 'text': '=card.name'},
              ],
            },
          },
        ),
      });
      addTearDown(() => dashboardSkins.replaceAll(const {}));
      manager.entities.applyCompressed({
        'a': {
          'light.desk': {
            's': 'on',
            'a': {'friendly_name': 'Desk'},
          },
        },
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (context) => Center(
              child: SizedBox(
                width: 300,
                height: 100,
                child: DashboardCardView(
                  card: DashboardCard.fromJson({
                    'type': 'tile',
                    'entity': 'light.desk',
                  }, 'card'),
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(context, id: 'plugin:lab/disc'),
                    DashboardMetrics.of(ScreenClass.regular),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Desk'), findsOneWidget);
      expect(tester.getSize(find.byType(Stack).last), const Size(42, 42));
    });

    test('names with marks or in other scripts keep working', () async {
      final made = <String, String>{};
      for (final name in [
        'Salón',
        'Küche',
        'Гостиная',
        'Вітальня',
        '客厅',
        '客厅',
      ]) {
        final r = await commands.execute('dashboardCreate', {'title': name});
        expect(r.ok, isTrue, reason: name);
        made['${(r.data as Map)['path']}'] = name;
      }
      expect(
        made.keys,
        containsAll(['salon', 'kueche', 'gostinaya', 'vitalnya']),
      );
      // Two Chinese names, two free paths.
      expect(made.keys.where((p) => p.startsWith('dashboard')), hasLength(2));
      for (final MapEntry(key: path, value: name) in made.entries) {
        final d = manager.byPath(path)!;
        expect(d.title, name);
        expect(dashboardPathPattern.hasMatch(path), isTrue);
        expect(manager.open(path), isTrue);
      }
    });

    test('usage counts the dashboards and their card kinds', () {
      final names = <String>[];
      manager.onActivity = names.add;
      final u = manager.usage();
      expect(u['dashboards'], 1);
      expect(u['views'], greaterThan(0));
      expect(u['cards'], greaterThan(0));
      expect(u['card_types'], contains('heading'));
      expect(u['shared'], isFalse);
      // Opening counts, and a remote editor's changes count once per
      // session.
      manager.open('office');
      manager.noteRemoteEdit('office');
      manager.noteRemoteEdit('office');
      expect(names, [
        'native_dashboard_opens',
        'native_dashboard_edits_remote',
      ]);
    });

    testWidgets('a tap that reaches nothing shows Home Assistant is gone', (
      tester,
    ) async {
      Future<void> pill({required bool network}) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Scaffold(
              body: HaUnreachablePill(manager: manager, network: network),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      double shown() =>
          tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;

      await pill(network: true);
      expect(shown(), 0);
      // A toggle with no connection says so at once.
      socket.reachable = false;
      await manager.runAction({'action': 'toggle'}, entity: 'light.desk');
      await tester.pumpAndSettle();
      expect(shown(), 1);
      expect(find.text('Home Assistant unreachable'), findsOneWidget);
      // Back: the pill goes.
      socket.connected.value = true;
      await tester.pumpAndSettle();
      expect(shown(), 0);
      // With no network the dashboard over the kiosk says that instead,
      // and the start dashboard leaves it to the kiosk's own pill.
      manager.networkUp.value = false;
      await tester.pumpAndSettle();
      expect(shown(), 1);
      expect(find.text('Network connection lost'), findsOneWidget);
      await pill(network: false);
      expect(shown(), 0);
      manager.networkUp.value = true;
    });

    testWidgets('a skin card look keeps its tap through a pressed look', (
      tester,
    ) async {
      dashboardSkins.replaceAll({
        'plugin:lab/press': parseSkin(
          'Press',
          const {
            'material': {
              'fill': '#1c1c1c',
              'pressed': {'opacity': 0.85},
            },
          },
          image: (n) => n,
          font: (_) => null,
          cards: {
            'tile': {
              'type': 'stack',
              'children': [
                {'type': 'text', 'text': '=card.name'},
              ],
            },
          },
        ),
      });
      addTearDown(() => dashboardSkins.replaceAll(const {}));
      manager.entities.applyCompressed({
        'a': {
          'light.desk': {
            's': 'off',
            'a': {'friendly_name': 'Desk'},
          },
        },
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Builder(
            builder: (context) => Center(
              child: SizedBox(
                width: 200,
                height: 120,
                child: DashboardCardView(
                  card: DashboardCard.fromJson({
                    'type': 'tile',
                    'entity': 'light.desk',
                  }, 'card'),
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(context, id: 'plugin:lab/press'),
                    DashboardMetrics.of(ScreenClass.regular),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // A frame between down and up, as on a device, draws the pressed
      // look while the finger is down.
      final touch = await tester.startGesture(
        tester.getCenter(find.text('Desk')),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await touch.up();
      await tester.pump();
      expect(socket.calls, ['light.toggle light.desk {transition: 2}']);
    });

    testWidgets('a template that reads views follows the open view', (
      tester,
    ) async {
      dashboardSkins.replaceAll({
        'plugin:lab/tabs': parseSkin(
          'Tabs',
          const {},
          image: (name) => name,
          font: (_) => null,
          cards: {
            'tile': {
              'type': 'repeat',
              'items': '=views',
              'direction': 'row',
              'template': {
                'type': 'text',
                'text': "=item.current ? '[' + item.title + ']' : item.title",
              },
            },
          },
        ),
      });
      addTearDown(() => dashboardSkins.replaceAll(const {}));
      final dashboard = NativeDashboard.fromJson({
        'schema': 1,
        'id': 'home',
        'title': 'Home',
        'path': 'home',
        'views': [
          {'path': 'one', 'title': 'One', 'sections': <Object>[]},
          {'path': 'two', 'title': 'Two', 'sections': <Object>[]},
        ],
      });
      final view = ValueNotifier<String?>(null);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Builder(
            builder: (context) => Center(
              child: SizedBox(
                width: 300,
                height: 100,
                child: DashboardCardView(
                  card: DashboardCard.fromJson({'type': 'tile'}, 'card'),
                  scope: CardScope(
                    manager,
                    DashboardTheme.of(context, id: 'plugin:lab/tabs'),
                    DashboardMetrics.of(ScreenClass.regular),
                  ).on(dashboard, view),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // No view picked yet is the first.
      expect(find.text('[One]'), findsOneWidget);
      view.value = 'two';
      await tester.pump();
      expect(find.text('One'), findsOneWidget);
      expect(find.text('[Two]'), findsOneWidget);
    });

    testWidgets('a text block with items shows the names that fit and counts '
        'the rest', (tester) async {
      // The test font draws every character as wide as the text's size,
      // so a 10 pixel text fits its width in tens.
      Future<void> draw(
        double width,
        Map<String, Object?> block, {
        bool row = false,
      }) async {
        final text = {'type': 'text', 'size': 10, ...block};
        dashboardSkins.replaceAll({
          'plugin:lab/fit': parseSkin(
            'Fit',
            const {},
            image: (name) => name,
            font: (_) => null,
            cards: {
              'tile': row
                  ? {
                      'type': 'row',
                      'shell': false,
                      'children': [text],
                    }
                  : {...text, 'shell': false},
            },
          ),
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Builder(
              builder: (context) => Center(
                child: SizedBox(
                  width: width,
                  height: 100,
                  child: DashboardCardView(
                    card: DashboardCard.fromJson({'type': 'tile'}, 'card'),
                    scope: CardScope(
                      manager,
                      DashboardTheme.of(context, id: 'plugin:lab/fit'),
                      DashboardMetrics.of(ScreenClass.regular),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
      }

      addTearDown(() => dashboardSkins.replaceAll(const {}));
      const doors = {
        'items': ['Garage', 'Patio', 'Kitchen', 'Basement'],
      };
      RenderParagraph paragraph(String words) => tester.renderObject(
        find.descendant(of: find.text(words), matching: find.byType(RichText)),
      );
      // Every name fits: no count.
      await draw(600, doors);
      expect(find.text('Garage, Patio, Kitchen, Basement'), findsOneWidget);
      // A width that just holds [words], measured as the block draws them.
      final style = paragraph('Garage, Patio, Kitchen, Basement').text.style;
      double room(String words) {
        final painter = TextPainter(
          text: TextSpan(text: words, style: style),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        final width = painter.width;
        painter.dispose();
        return width.ceilToDouble() + 1;
      }

      // The card gets narrower and the count follows.
      await draw(room('Garage, Patio +2'), doors);
      expect(find.text('Garage, Patio +2'), findsOneWidget);
      // What is drawn fits: the text's own ellipsis cuts nothing.
      expect(paragraph('Garage, Patio +2').didExceedMaxLines, isFalse);
      await draw(room('Garage +3'), doors);
      expect(find.text('Garage +3'), findsOneWidget);
      // Not even one name fits: it is cut and the count stays whole.
      await draw(room('Gar\u2026 +3'), doors);
      expect(find.text('Gar\u2026 +3'), findsOneWidget);
      expect(paragraph('Gar\u2026 +3').didExceedMaxLines, isFalse);
      // No room for any of it: the count covers every name.
      await draw(room('+4'), doors);
      expect(find.text('+4'), findsOneWidget);
      // And wider again.
      await draw(600, doors);
      expect(find.text('Garage, Patio, Kitchen, Basement'), findsOneWidget);

      // More lines hold more names.
      await draw(room('Garage, Patio +2'), {...doors, 'max_lines': 2});
      expect(find.text('Garage, Patio +2'), findsNothing);
      expect(find.textContaining('Garage, Patio, Kitchen'), findsOneWidget);
      await draw(room('Garage, Patio +2'), {...doors, 'max_lines': 4});
      expect(find.text('Garage, Patio, Kitchen, Basement'), findsOneWidget);
      expect(
        paragraph('Garage, Patio, Kitchen, Basement').didExceedMaxLines,
        isFalse,
      );

      // The template writes the count and the separator.
      await draw(room('Garage and 3 more'), {
        ...doors,
        'more': "='and ' + rest + ' more'",
      });
      expect(find.text('Garage and 3 more'), findsOneWidget);
      await draw(room('Garage / Patio +2'), {...doors, 'separator': ' / '});
      expect(find.text('Garage / Patio +2'), findsOneWidget);

      // The names can come from an expression, and empty ones are left out.
      await draw(room('Garage, Patio +2'), {
        'items': "=map(['Garage', '', 'Patio', 'Kitchen', 'Basement'], d => d)",
      });
      expect(find.text('Garage, Patio +2'), findsOneWidget);

      // One name has nothing to count and is cut as any text.
      await draw(room('Gar'), {
        'items': ['Garage'],
      });
      expect(find.text('Garage'), findsOneWidget);
      expect(paragraph('Garage').didExceedMaxLines, isTrue);

      // With no names the block draws its text.
      await draw(300, {'items': <Object>[], 'text': 'All closed'});
      expect(find.text('All closed'), findsOneWidget);

      // A row gives a block without flex no end to its width: all show.
      await draw(room('Garage +3'), doors, row: true);
      expect(find.text('Garage, Patio, Kitchen, Basement'), findsOneWidget);
      tester.takeException();
    });

    test('a fitted list settles on names that fit with their count', () {
      String fit(List<String> names, int room, {String sep = ', '}) =>
          fitListText(
            names,
            separator: sep,
            more: (rest) => '+$rest',
            fits: (words) => words.length <= room,
          );
      expect(fit(const [], 10), '');
      expect(fit(const ['Garage'], 3), 'Garage');
      expect(fit(const ['Garage', 'Patio'], 13), 'Garage, Patio');
      expect(fit(const ['Garage', 'Patio'], 12), 'Garage +1');
      expect(fit(const ['Garage', 'Patio'], 8), 'Gara\u2026 +1');
      expect(fit(const ['Garage', 'Patio'], 4), '+2');
      // A cut never ends in a space before the ellipsis.
      expect(fit(const ['Back door', 'Patio'], 9), 'Back\u2026 +1');
      // A list longer than the most names tried still counts every name.
      final many = [for (var i = 0; i < 80; i++) 'D'];
      expect(fit(many, 1000, sep: ''), '${'D' * fitListMost} +30');
      expect(fit(many, 6, sep: ''), 'DD +78');
      // The count is asked for once per number of names left out.
      final asked = <int>[];
      fitListText(
        many,
        separator: '',
        more: (rest) {
          asked.add(rest);
          return '+$rest';
        },
        fits: (words) => words.length <= 6,
      );
      expect(asked.toSet().length, asked.length);
    });
  });
  test('an entity picture is read from its attributes', () {
    expect(
      entityPictureOf(
        const EntityState(
          entityId: 'person.ana',
          state: 'home',
          attributes: {'entity_picture': '/api/image/serve/abc/512x512'},
        ),
      ),
      '/api/image/serve/abc/512x512',
    );
    expect(
      entityPictureOf(
        const EntityState(
          entityId: 'person.ben',
          state: 'home',
          attributes: {'entity_picture': ' '},
        ),
      ),
      isNull,
    );
    expect(entityPictureOf(null), isNull);
  });

  test('an input select picks its options', () {
    const dishwasher = EntityState(
      entityId: 'input_select.dishwasher_program',
      state: 'Eco',
      attributes: {
        'options': ['Eco', 'Intensive', 'Quick'],
      },
    );
    expect(isSelectEntity(dishwasher), isTrue);
    expect(selectOptions(dishwasher), ['Eco', 'Intensive', 'Quick']);
    expect(
      isSelectEntity(const EntityState(entityId: 'select.mode', state: 'a')),
      isTrue,
    );
    expect(
      isSelectEntity(const EntityState(entityId: 'sensor.mode', state: 'a')),
      isFalse,
    );
    // A tile offers Select options, and a tap opens more info.
    expect(tileFeaturesFor('input_select.dishwasher_program'), [
      'select-options',
    ]);
    expect(tileFeaturesFor('select.mode'), ['select-options']);
    expect(
      defaultTapKind('tile', 'input_select.dishwasher_program'),
      'more-info',
    );
    // A Clock and weather card opens the weather's more info.
    expect(defaultTapKind('clock-weather', 'weather.home'), 'more-info');
    expect(defaultHoldKind('clock-weather', 'weather.home'), 'more-info');
  });

  test('a badge shows while its conditions are met', () {
    final card = DashboardCard.fromJson({
      'type': 'badges',
      'entities': [
        {
          'entity': 'cover.garage',
          'visibility': [
            {'condition': 'state', 'entity': 'cover.garage', 'state': 'open'},
          ],
        },
        {
          'entity': 'sensor.nws',
          'visibility': [
            {'condition': 'numeric_state', 'entity': 'sensor.nws', 'above': 0},
          ],
        },
      ],
    }, 'b');
    // What its badges read is watched, and their conditions change it.
    expect(card.innerVisibilityLists.length, 2);
    final view = DashboardView.fromJson({
      'path': 'v',
      'sections': [
        {
          'cards': [card.config],
        },
      ],
    }, 0);
    expect(view.entityIds, containsAll(['cover.garage', 'sensor.nws']));
    expect(view.visibilityLists, hasLength(4));
    bool none(Object? v) => v == null;
    bool garage(Object? v) => v == null || '$v'.contains('cover.garage');
    // The editor shows every badge.
    expect(card.shownBadges(null), hasLength(2));
    expect(card.shownBadges(garage).single['entity'], 'cover.garage');
    // With none to show, the card takes no room.
    expect(card.showsWith(none), isFalse);
    expect(card.showsWith(garage), isTrue);
    expect(card.showsWith(null), isTrue);
    final m = DashboardMetrics.of(ScreenClass.regular);
    expect(
      badgesHeight(card, 400, m, shows: garage),
      lessThanOrEqualTo(badgesHeight(card, 400, m)),
    );
    // Badges with no name and no state are circles, and far more of them
    // fit on a line.
    DashboardCard eight(Map<String, Object?> more) => DashboardCard.fromJson({
      'type': 'badges',
      'entities': [
        for (var i = 0; i < 8; i++) {'entity': 'person.p$i'},
      ],
      ...more,
    }, 'p');
    final oneLine = badgeHeight(m) + 4;
    expect(badgesHeight(eight({}), 500, m), greaterThan(oneLine));
    expect(
      badgesHeight(eight({'show_state': false}), 500, m),
      greaterThan(oneLine),
    );
    expect(
      badgesHeight(eight({'show_state': false, 'show_name': false}), 500, m),
      oneLine,
    );
    // A card with no badges keeps its place in the editor's layout.
    final empty = DashboardCard.fromJson({'type': 'badges'}, 'e');
    expect(empty.showsWith(none), isTrue);
  });
}

class _FakeMedia implements DashboardMedia {
  @override
  bool get grouped => false;
  @override
  Future<List<GroupSpeaker>?> readSpeakers() async => null;
  @override
  Future<void> setSpeakerVolume(String id, int percent) async {}
  @override
  final ValueNotifier<Map<String, Object?>?> nowPlaying = ValueNotifier(null);
  final commands = <String>[];

  @override
  String get playerName => 'Living room';
  @override
  bool get volumeAvailable => true;
  @override
  int? get volumeLevel => 40;
  @override
  Future<void> control(String command) async => commands.add(command);
  final volumes = <int>[];
  @override
  Future<void> setVolume(int percent) async => volumes.add(percent);
  @override
  bool muted = false;
  @override
  Future<void> toggleMute() async => muted = !muted;
  @override
  Future<void> setMuted(bool on) async => muted = on;
  @override
  Future<Uint8List?> artwork(String url) async => null;
  @override
  bool get libraryAvailable => true;
  int nowPlayingShown = 0;
  @override
  Future<void> showNowPlaying() async => nowPlayingShown++;
  @override
  final ValueNotifier<List<Map<String, Object?>>> queue = ValueNotifier(
    const [],
  );
  @override
  final ValueNotifier<int> queueUpNext = ValueNotifier(0);
  final queueHolders = <Object>{};
  @override
  void holdQueue(Object holder) => queueHolders.add(holder);
  @override
  void releaseQueue(Object holder) => queueHolders.remove(holder);
  final playedItems = <String>[];
  @override
  Future<bool> playQueueItem(String id) async {
    playedItems.add(id);
    return true;
  }

  @override
  bool get queueAvailable => true;
  @override
  Future<({List<Map<String, Object?>> items, int upNext})> readQueue() async =>
      (items: queue.value, upNext: queueUpNext.value);
}

class _FakeTextures implements CardTextureHost {
  final calls = <String>[];
  int _next = 7;

  @override
  Future<int?> create(
    String plugin,
    String key,
    int width,
    int height,
    double density,
    Map<String, Object?> args,
  ) async {
    calls.add('create $plugin $key ${width}x$height $density $args');
    return _next++;
  }

  @override
  void resize(int texture, int width, int height) =>
      calls.add('resize $texture ${width}x$height');
  @override
  void args(int texture, Map<String, Object?> args) =>
      calls.add('args $texture $args');
  @override
  void visible(int texture, bool visible) =>
      calls.add('visible $texture $visible');
  @override
  void touch(int texture, int action, double x, double y) =>
      calls.add('touch $texture $action');
  @override
  void dispose(int texture) => calls.add('dispose $texture');
}

class _FakeTimers implements DashboardTimers {
  @override
  final ValueNotifier<List<VoiceTimer>> running = ValueNotifier(const []);
  @override
  final ValueNotifier<List<VoiceTimer>> finished = ValueNotifier(const []);
  @override
  bool get enabled => true;
  @override
  bool canStart = true;
  @override
  bool canEdit(VoiceTimer timer) => !timer.finished;
  final started = <int>[];
  @override
  Future<String?> start(int seconds) async {
    started.add(seconds);
    return null;
  }

  final actions = <String>[];
  @override
  void control(String id, String action) => actions.add('$id $action');
  final set = <(String, int)>[];
  @override
  void setRemaining(String id, int seconds) => set.add((id, seconds));
}

/// The calendars of Settings > Calendar as a plugin card's template reads
/// them, Home with no person.
class _FakeTemplateTodo extends ChangeNotifier implements DashboardTodo {
  @override
  Listenable get changes => this;

  @override
  List<TodoList> all = const [
    TodoList(
      entity: 'todo.leo',
      name: 'Leo',
      color: '76,111,165',
      person: 'person.leo',
      open: 3,
    ),
    TodoList(
      entity: 'todo.groceries',
      name: 'Groceries',
      color: '72,130,132',
      icon: 'mdi:cart-outline',
      open: 9,
    ),
    TodoList(entity: 'todo.work', name: 'Work', color: '0,0,0', on: false),
  ];

  final watching = <Object, Set<String>?>{};

  @override
  void watch(Object holder, {Set<String>? entities}) =>
      watching[holder] = entities;

  @override
  void unwatch(Object holder) => watching.remove(holder);

  void changed() => notifyListeners();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTemplateCalendar extends ChangeNotifier
    implements DashboardCalendar {
  @override
  Listenable get changes => this;

  @override
  List<CalendarSource> calendars = const [
    CalendarSource(
      entity: 'calendar.sam',
      name: 'Sam',
      color: '192,97,58',
      person: 'person.sam',
    ),
    CalendarSource(entity: 'calendar.home', name: 'Home', color: '72,130,132'),
  ];

  @override
  Set<String> hidden = const {};

  @override
  List<CalendarEvent> get events => const [];

  @override
  bool get clock24h => false;

  @override
  ({String url, Map<String, String> headers})? picture(String entity) => null;

  @override
  void watch(Object holder, DateTime from, DateTime to) {}

  @override
  void unwatch(Object holder) {}

  void changed() => notifyListeners();
}
