import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_fields.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_popup.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/native_dashboard/popup_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/popup_geometry.dart';
import 'package:kiosk_satellite/ui/theme.dart';

/// A popup's size, place, look and header (#2056): the keys a Popup card
/// takes, the same keys a dashboard takes for all its popups, and where
/// the sheet ends up on every screen the app runs on.

/// The screens the app runs on: phones both ways up, an Echo Spot, an
/// Echo Show 5 and 8, tablets both ways up and a large wall panel.
const _screens = <String, Size>{
  'small phone': Size(360, 640),
  'phone': Size(400, 860),
  'phone on its side': Size(860, 400),
  'Echo Spot': Size(480, 480),
  'Echo Show 5': Size(960, 480),
  'Echo Show 8': Size(1280, 800),
  'tablet upright': Size(800, 1280),
  'large panel': Size(1920, 1200),
};

class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  final calls = <String>[];

  /// Where each template's results go, by template.
  final templates = <String, void Function(Map)>{};

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {}

  @override
  Future<Map?> call(
    Map<String, Object?> message, {
    Duration timeout = const Duration(seconds: 15),
  }) async => null;

  @override
  int subscribe(
    Map<String, Object?> message,
    void Function(Map) onEvent, {
    void Function(String error)? onError,
  }) {
    if (message['type'] == 'render_template') {
      templates['${message['template']}'] = onEvent;
    }
    return 1;
  }

  @override
  void unsubscribe(int handle) {}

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
    return true;
  }
}

DashboardCard _popup([Map<String, Object?> own = const {}]) =>
    DashboardCard.fromJson({'type': 'popup', 'name': 'Lights', ...own}, 'p');

NativeDashboard _dashboard([Map<String, Object?> own = const {}]) =>
    NativeDashboard.fromJson({
      'schema': 1,
      'id': 'd',
      'path': 'd',
      'views': [
        {'path': 'home', 'title': 'Home', 'sections': <Object?>[]},
      ],
      ...own,
    });

PopupLook _look([
  Map<String, Object?> card = const {},
  Map<String, Object?> dashboard = const {},
]) => PopupLook.of(_popup(card), _dashboard(dashboard));

PopupGeometry _geometry(
  Size screen, [
  Map<String, Object?> card = const {},
  Map<String, Object?> dashboard = const {},
]) => popupGeometry(
  _look(card, dashboard),
  screen,
  phone: screen.width < 600,
  round: 28,
);

void main() {
  group('a popup\'s keys', () {
    test('a length is pixels or a percent of the screen', () {
      expect(PopupLength.parse(860)!.of(1280), 860);
      expect(PopupLength.parse('860')!.of(1280), 860);
      expect(PopupLength.parse('860px')!.of(1280), 860);
      expect(PopupLength.parse('70%')!.of(1280), 896);
      expect(PopupLength.parse(' 70 % ')!.of(1000), 700);
      expect(PopupLength.parse('12.5%')!.of(800), 100);
      // More than the whole screen is the whole screen.
      expect(PopupLength.parse('250%')!.of(800), 800);
      for (final wrong in [null, 0, -4, '', '0', 'wide', '70 percent', true]) {
        expect(PopupLength.parse(wrong), isNull, reason: '$wrong');
      }
      // Pixels are kept as a number and a percent as text.
      expect(PopupLength.parse('860')!.stored, 860);
      expect(PopupLength.parse('70%')!.stored, '70%');
      expect(PopupLength.parse('70%')!.shown, '70%');
      expect(PopupLength.parse(320)!.shown, '320');
    });

    test('a popup with no keys opens as it always did', () {
      final look = _look();
      expect(look.position, 'bottom');
      expect(look.atTap, isFalse);
      expect(look.width, isNull);
      expect(look.height, isNull);
      expect(look.full, isFalse);
      expect(look.maxHeight, isNull);
      expect(look.margins, isEmpty);
      expect(look.radius, isNull);
      expect(look.background, isNull);
      expect(look.dim, isNull);
      expect(look.blur, 0);
      expect(look.header, isTrue);
      expect(look.closeButton, isNull);
      expect(look.closeOnBackdrop, isTrue);
    });

    test('a popup takes its own keys over its dashboard\'s', () {
      const all = <String, Object?>{
        'popup_position': 'center',
        'popup_width': 860,
        'popup_height': 'full',
        'popup_max_height': '92%',
        'popup_margins': {'top': 56, 'left': 24},
        'popup_radius': 32,
        'popup_background_color': '#141415',
        'popup_backdrop': {'dim': 0.6, 'blur': 8},
        'popup_close_button': false,
        'popup_close_on_backdrop': false,
      };
      // With none of its own it takes every one of the dashboard's.
      final theirs = _look(const {}, all);
      expect(theirs.position, 'center');
      expect(theirs.width, const PopupLength.pixels(860));
      expect(theirs.full, isTrue);
      expect(theirs.maxHeight, const PopupLength.percent(92));
      expect(theirs.margins, {'top': 56.0, 'left': 24.0});
      expect(theirs.radius, 32);
      expect(theirs.background, '#141415');
      expect(theirs.dim, 0.6);
      expect(theirs.blur, 8);
      expect(theirs.closeButton, isFalse);
      expect(theirs.closeOnBackdrop, isFalse);
      // Its own go over them, each key on its own. A margin's sides and
      // the backdrop's dim and blur are each their own too.
      final own = _look(const {
        'position': 'bottom-right',
        'width': 320,
        'height': 'content',
        'margins': {'right': 16, 'bottom': 96, 'top': 8},
        'backdrop': {'dim': 0.2},
        'close_on_backdrop': true,
      }, all);
      expect(own.position, 'bottom-right');
      expect(own.width, const PopupLength.pixels(320));
      expect(own.full, isFalse);
      expect(own.height, isNull);
      expect(own.maxHeight, const PopupLength.percent(92));
      expect(own.margins, {
        'top': 8.0,
        'left': 24.0,
        'bottom': 96.0,
        'right': 16.0,
      });
      expect(own.dim, 0.2);
      expect(own.blur, 8);
      expect(own.closeButton, isFalse);
      expect(own.closeOnBackdrop, isTrue);
      // What does not read as a value is none of its own.
      final wrong = _look(const {
        'position': 'middle',
        'width': 'wide',
        'height': true,
        'margins': 'none',
        'radius': -4,
        'backdrop': 7,
        'close_button': 'yes',
      }, all);
      expect(wrong.position, 'center');
      expect(wrong.width, const PopupLength.pixels(860));
      expect(wrong.full, isTrue);
      expect(wrong.margins, {'top': 56.0, 'left': 24.0});
      expect(wrong.radius, 32);
      expect(wrong.dim, 0.6);
      expect(wrong.closeButton, isFalse);
      // The header, the subtitle and where it opens are the card's alone.
      expect(_look(const {'show_header': false}).header, isFalse);
      expect(_look(const {'anchor': 'tap'}).atTap, isTrue);
      expect(_look(const {'anchor': 'card'}).atTap, isFalse);
      // Numbers past their most stop there.
      final most = _look(const {
        'radius': 500,
        'backdrop': {'dim': 4, 'blur': 500},
      });
      expect(most.radius, popupRadiusMost);
      expect(most.dim, 1);
      expect(most.blur, popupBlurMost);
    });

    test('the code editor takes the keys and refuses what they do not', () {
      List<String> problems(
        Map<String, Object?> card, [
        Map<String, Object?> more = const {},
      ]) => [
        for (final issue in checkDashboardCode(CodeScope.dashboard, {
          'title': 'D',
          ...more,
          'views': [
            {
              'path': 'home',
              'title': 'Home',
              'sections': [
                {
                  'cards': [
                    {'type': 'popup', 'name': 'Lights', ...card},
                  ],
                },
              ],
            },
          ],
        }))
          '${issue.code} ${issue.args['key'] ?? ''}'.trim(),
      ];
      // The issue's two popups, with the app's names for their keys.
      expect(
        problems(
          const {
            'hash': 'flur',
            'width': 860,
            'height': 'full',
            'max_height': '92%',
            'margins': {'top': 56},
            'radius': 32,
            'background_color': '#141415',
            'backdrop': {'dim': 0.6, 'blur': 8},
            'show_header': true,
            'subtitle': "{{ states('light.flur') }}",
            'entity': 'light.flur',
            'sub_button': [
              {
                'icon': 'mdi:power',
                'tap_action': {'action': 'toggle', 'entity': 'light.flur'},
              },
            ],
            'close_button': true,
            'close_on_backdrop': true,
            'auto_close': 120000,
          },
          const {
            'popup_position': 'top-left',
            'popup_width': '70%',
            'popup_height': 420,
            'popup_max_height': 600,
            'popup_margins': {'left': 0},
            'popup_radius': 0,
            'popup_background_color': 'red',
            'popup_backdrop': {'blur': 4},
            'popup_close_button': false,
            'popup_close_on_backdrop': false,
          },
        ),
        isEmpty,
      );
      expect(
        problems(const {
          'hash': 'more',
          'position': 'bottom-right',
          'margins': {'right': 16, 'bottom': 96},
          'width': 320,
          'height': 'content',
          'anchor': 'tap',
          'show_header': false,
          'backdrop': {'dim': 0.2},
        }),
        isEmpty,
      );
      // What they do not take is said.
      expect(problems(const {'position': 'middle'}), ['unknownValue position']);
      expect(problems(const {'width': 'wide'}), ['unknownValue width']);
      expect(problems(const {'width': 'full'}), ['unknownValue width']);
      expect(problems(const {'height': 'tall'}), ['unknownValue height']);
      expect(problems(const {'width': 0}), ['tooSmall width']);
      expect(problems(const {'radius': 500}), ['outOfRange radius']);
      expect(
        problems(const {
          'backdrop': {'dim': 60},
        }),
        ['outOfRange dim'],
      );
      expect(
        problems(const {
          'margins': {'start': 4},
        }),
        ['unknownKey start'],
      );
      expect(problems(const {'anchor': 'card'}), ['unknownValue anchor']);
      expect(problems(const {}, const {'popup_anchor': 'tap'}), [
        'unknownKey popup_anchor',
      ]);
    });
  });

  group('where a popup stands', () {
    test('with no keys it is the sheet or the dialog it always was', () {
      const tablet = Size(1280, 800);
      final sheet = _geometry(tablet);
      expect(sheet.rect(tablet, 300), const Rect.fromLTWH(260, 500, 760, 300));
      expect(sheet.maxHeight, 800 * .88);
      expect(sheet.height, isNull);
      expect(
        sheet.corners,
        const BorderRadius.vertical(top: Radius.circular(28)),
      );
      expect(sheet.entry, PopupEntry.up);
      expect(sheet.dragged, isTrue);
      expect(sheet.reachesBottom, isTrue);
      final dialog = _geometry(tablet, const {'position': 'center'});
      expect(dialog.rect(tablet, 300), const Rect.fromLTWH(260, 250, 760, 300));
      expect(dialog.maxHeight, 800 * .88);
      expect(dialog.corners, BorderRadius.circular(28));
      expect(dialog.entry, PopupEntry.grow);
      expect(dialog.dragged, isFalse);
      // A phone: the sheet is as wide as the screen and a dialog keeps a
      // margin.
      const phone = Size(400, 860);
      expect(
        _geometry(phone).rect(phone, 300),
        const Rect.fromLTWH(0, 560, 400, 300),
      );
      expect(
        _geometry(phone, const {'position': 'center'}).rect(phone, 300),
        const Rect.fromLTWH(16, 280, 368, 300),
      );
    });

    test('each position puts it against its edge or its corner', () {
      const tablet = Size(1280, 800);
      Rect at(String position) => _geometry(tablet, {
        'position': position,
        'width': 320,
      }).rect(tablet, 200);
      // A sheet against the top, as the one at the bottom is.
      expect(at('top'), const Rect.fromLTWH(480, 0, 320, 200));
      expect(at('bottom'), const Rect.fromLTWH(480, 600, 320, 200));
      // The rest stand free of the edges.
      expect(at('center'), const Rect.fromLTWH(480, 300, 320, 200));
      expect(at('left'), const Rect.fromLTWH(16, 300, 320, 200));
      expect(at('right'), const Rect.fromLTWH(944, 300, 320, 200));
      expect(at('top-left'), const Rect.fromLTWH(16, 16, 320, 200));
      expect(at('top-right'), const Rect.fromLTWH(944, 16, 320, 200));
      expect(at('bottom-left'), const Rect.fromLTWH(16, 584, 320, 200));
      expect(at('bottom-right'), const Rect.fromLTWH(944, 584, 320, 200));
      // How each comes in, and which is dragged away.
      PopupGeometry g(String position) =>
          _geometry(tablet, {'position': position});
      expect(g('top').entry, PopupEntry.down);
      expect(g('left').entry, PopupEntry.fromLeft);
      expect(g('right').entry, PopupEntry.fromRight);
      expect(g('top-right').entry, PopupEntry.grow);
      expect(
        [
          for (final p in popupPositions)
            if (g(p).dragged) p,
        ],
        ['bottom'],
      );
      // The sheet at the top has its lower corners round.
      expect(
        g('top').corners,
        const BorderRadius.vertical(bottom: Radius.circular(28)),
      );
      expect(g('top').reachesTop, isTrue);
      expect(g('left').corners, BorderRadius.circular(28));
    });

    test('its size is pixels, a percent or the most it may be', () {
      const tablet = Size(1280, 800);
      expect(_geometry(tablet, const {'width': 860}).width, 860);
      expect(_geometry(tablet, const {'width': '70%'}).width, 896);
      // As tall as its cards until it says.
      expect(_geometry(tablet).height, isNull);
      expect(_geometry(tablet, const {'height': 'content'}).height, isNull);
      expect(_geometry(tablet, const {'height': 420}).height, 420);
      expect(_geometry(tablet, const {'height': '50%'}).height, 400);
      // Full is the most it may be: 88 % of the screen, or its own most.
      expect(_geometry(tablet, const {'height': 'full'}).height, 800 * .88);
      final tall = _geometry(tablet, const {
        'height': 'full',
        'max_height': '92%',
      });
      expect(tall.height, 736);
      expect(tall.rect(tablet, 100), const Rect.fromLTWH(260, 64, 760, 736));
      // A height past the most stops there, and so does its cards'.
      expect(_geometry(tablet, const {'height': 5000}).height, 800 * .88);
      expect(_geometry(tablet).rect(tablet, 5000).height, 800 * .88);
      // The issue's wall panel: a full sheet with 56 px kept free over it.
      final panel = _geometry(tablet, const {
        'width': 860,
        'height': 'full',
        'max_height': '100%',
        'margins': {'top': 56},
      });
      expect(panel.rect(tablet, 100), const Rect.fromLTWH(210, 56, 860, 744));
    });

    test('margins keep room from the edges and lift a sheet off its edge', () {
      const tablet = Size(1280, 800);
      // The issue's menu over a bottom dock.
      final menu = _geometry(tablet, const {
        'position': 'bottom-right',
        'margins': {'right': 16, 'bottom': 96},
        'width': 320,
      });
      expect(menu.rect(tablet, 240), const Rect.fromLTWH(944, 464, 320, 240));
      expect(menu.corners, BorderRadius.circular(28));
      // A sheet with room under it no longer touches the edge: every
      // corner is round, and it is still dragged down.
      final lifted = _geometry(tablet, const {
        'margins': {'bottom': 96},
      });
      expect(lifted.rect(tablet, 300).bottom, 800 - 96);
      expect(lifted.corners, BorderRadius.circular(28));
      expect(lifted.reachesBottom, isFalse);
      expect(lifted.dragged, isTrue);
      // A popup against a side with no margin there is a drawer: its
      // corners on that side are square.
      final drawer = _geometry(tablet, const {
        'position': 'right',
        'width': 360,
        'height': 'full',
        'max_height': '100%',
        'margins': {'right': 0, 'top': 0, 'bottom': 0},
      });
      expect(drawer.rect(tablet, 100), const Rect.fromLTWH(920, 0, 360, 800));
      expect(
        drawer.corners,
        const BorderRadius.horizontal(left: Radius.circular(28)),
      );
      // Its own radius, 0 for square.
      expect(
        _geometry(tablet, const {'position': 'center', 'radius': 12}).corners,
        BorderRadius.circular(12),
      );
      expect(
        _geometry(tablet, const {'position': 'center', 'radius': 0}).corners,
        BorderRadius.zero,
      );
    });

    test('it stays on the screen whatever it is given, on every screen', () {
      const looks = <Map<String, Object?>>[
        {},
        {'width': 860},
        {'width': '70%', 'height': 'full'},
        {'width': 5000, 'height': 5000, 'max_height': 5000},
        {'width': 1, 'height': 1, 'max_height': 1},
        {
          'height': 'full',
          'max_height': '92%',
          'margins': {'top': 56},
        },
        {
          'width': 320,
          'margins': {'right': 16, 'bottom': 96},
        },
        {
          'margins': {'top': 900, 'bottom': 900, 'left': 900, 'right': 900},
        },
        {
          'margins': {'top': 0, 'bottom': 0, 'left': 0, 'right': 0},
          'max_height': '100%',
          'height': 'full',
          'width': '100%',
        },
      ];
      for (final MapEntry(key: name, value: screen) in _screens.entries) {
        final whole = Offset.zero & screen;
        for (final position in popupPositions) {
          for (final look in looks) {
            final g = _geometry(screen, {...look, 'position': position});
            final why = '$name $position $look';
            for (final tall in [40.0, 300.0, 5000.0]) {
              final r = g.rect(screen, tall);
              expect(r.left, greaterThanOrEqualTo(-.01), reason: why);
              expect(r.top, greaterThanOrEqualTo(-.01), reason: why);
              expect(
                r.right,
                lessThanOrEqualTo(whole.right + .01),
                reason: why,
              );
              expect(
                r.bottom,
                lessThanOrEqualTo(whole.bottom + .01),
                reason: why,
              );
            }
            // Wide and tall enough to read and to close, whatever the
            // margins and sizes ask for.
            expect(
              g.width,
              greaterThanOrEqualTo(screen.width < 200 ? screen.width : 200),
              reason: why,
            );
            expect(g.maxHeight, greaterThanOrEqualTo(120), reason: why);
            expect(g.maxHeight, lessThanOrEqualTo(screen.height), reason: why);
            if (g.height case final h?) {
              expect(h, lessThanOrEqualTo(g.maxHeight), reason: why);
            }
          }
        }
      }
    });

    test('next to the card that opened it, where there is room', () {
      const tablet = Size(1280, 800);
      PopupGeometry at(Rect card, Offset touch, {Size screen = tablet}) =>
          popupGeometry(
            _look(const {'anchor': 'tap', 'width': 320}),
            screen,
            phone: screen.width < 600,
            round: 28,
            anchor: card,
            touch: touch,
          );
      // A button of a bar along the bottom: over the bar, centered on the
      // touch.
      const bar = Rect.fromLTWH(0, 720, 1280, 80);
      final over = at(bar, const Offset(1100, 760));
      final r = over.rect(tablet, 240);
      expect(r.bottom, bar.top - popupAnchorGap);
      expect(r.center.dx, 1100);
      expect(r.height, 240);
      expect(over.entry, PopupEntry.grow);
      expect(over.dragged, isFalse);
      expect(over.corners, BorderRadius.circular(28));
      // It grows up to the room over the bar and no further.
      expect(over.maxHeight, lessThanOrEqualTo(bar.top - popupAnchorGap - 16));
      // Near the screen's side it stays on the screen.
      final edge = at(bar, const Offset(1270, 760)).rect(tablet, 240);
      expect(edge.right, 1280 - 16);
      // A card near the top: under it.
      const tile = Rect.fromLTWH(40, 40, 300, 60);
      final under = at(tile, const Offset(100, 70)).rect(tablet, 240);
      expect(under.top, tile.bottom + popupAnchorGap);
      expect(under.left, 16);
      // A rail down the side has no room over or under it: beside it,
      // level with the touch.
      const rail = Rect.fromLTWH(0, 0, 88, 800);
      final beside = at(rail, const Offset(44, 700)).rect(tablet, 240);
      expect(beside.left, rail.right + popupAnchorGap);
      expect(beside.bottom, lessThanOrEqualTo(800 - 16));
      expect(beside.center.dy, greaterThan(500));
      // A card that fills the screen: over it, on the screen still.
      final onTop = at(Offset.zero & tablet, const Offset(640, 400));
      final whole = onTop.rect(tablet, 240);
      expect((Offset.zero & tablet).contains(whole.topLeft), isTrue);
      expect(whole.bottom, lessThanOrEqualTo(800));
      // On every screen it stays on the screen, wherever the touch was.
      for (final MapEntry(key: name, value: screen) in _screens.entries) {
        for (final fx in [0.0, .5, 1.0]) {
          for (final fy in [0.0, .5, 1.0]) {
            final touch = Offset(screen.width * fx, screen.height * fy);
            final card = Rect.fromCenter(
              center: touch,
              width: 120,
              height: 60,
            ).intersect(Offset.zero & screen);
            final g = at(card, touch, screen: screen);
            for (final tall in [40.0, 5000.0]) {
              final rect = g.rect(screen, tall);
              final why = '$name $touch $tall';
              expect(rect.left, greaterThanOrEqualTo(-.01), reason: why);
              expect(rect.top, greaterThanOrEqualTo(-.01), reason: why);
              expect(
                rect.right,
                lessThanOrEqualTo(screen.width + .01),
                reason: why,
              );
              expect(
                rect.bottom,
                lessThanOrEqualTo(screen.height + .01),
                reason: why,
              );
            }
          }
        }
      }
      // With nothing touched, such as a popup opened by a link, it opens
      // at its position.
      final none = popupGeometry(
        _look(const {'anchor': 'tap', 'position': 'center'}),
        tablet,
        phone: false,
        round: 28,
      );
      expect(none.alignment, Alignment.center);
    });
  });

  group('the sheet', () {
    late Directory dir;
    late NativeDashboardManager manager;
    late _FakeSocket socket;

    setUpAll(() async {
      final font = FontLoader('Rubik')
        ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
      await font.load();
    });

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('native-dashboards-popup');
      final log = Logger();
      socket = _FakeSocket(log);
      manager = NativeDashboardManager(
        EventBus(),
        CommandRegistry(log),
        log,
        baseUrl: () => '',
        token: () => '',
        language: () => 'en',
        directory: () async => dir,
        socket: socket,
      );
      await manager.init();
      forgetPopupAnchor();
    });

    tearDown(() async {
      await dir.delete(recursive: true);
    });

    /// A dashboard with one popup of [own] keys and [cards] tiles, a
    /// button that opens it and a bar along the bottom with another.
    Map<String, Object?> doc(
      Map<String, Object?> own, {
      Map<String, Object?> dashboard = const {},
      int cards = 2,
    }) => {
      'schema': 1,
      'id': 'pop',
      'path': 'pop',
      'title': 'Pop',
      ...dashboard,
      'docks': [
        {
          'id': 'bar',
          'edge': 'bottom',
          'cards': [
            {
              'type': 'pill',
              'button_type': 'name',
              'name': 'More',
              'icon': 'mdi:dots-horizontal',
              'tap_action': {
                'action': 'navigate',
                'navigation_path': '#lights',
              },
            },
          ],
        },
      ],
      'views': [
        {
          'path': 'main',
          'title': 'Main',
          'sections': [
            {
              'cards': [
                {
                  'type': 'pill',
                  'button_type': 'name',
                  'name': 'Open',
                  'tap_action': {
                    'action': 'navigate',
                    'navigation_path': '#lights',
                  },
                },
                {
                  'type': 'popup',
                  'name': 'Lights',
                  'hash': 'lights',
                  ...own,
                  'cards': [
                    for (var i = 0; i < cards; i++)
                      {
                        'type': 'tile',
                        'entity': 'light.l$i',
                        'name': 'Light $i',
                      },
                    {'type': 'heading', 'heading': 'On the sheet'},
                  ],
                },
              ],
            },
          ],
        },
      ],
    };

    // The popup's surface.
    final surface = find.descendant(
      of: find.byType(NativePopupLayer),
      matching: find.byType(Material),
    );

    // The popup's own close button. The dashboard under it has one too.
    final close = find.descendant(
      of: find.byType(NativePopupLayer),
      matching: find.byTooltip('Close'),
    );

    Future<void> show(
      WidgetTester tester,
      Size screen,
      Map<String, Object?> own, {
      Map<String, Object?> dashboard = const {},
      int cards = 2,
      bool open = true,
      Brightness brightness = Brightness.light,
    }) async {
      tester.view.physicalSize = screen;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(
        () => manager.put(doc(own, dashboard: dashboard, cards: cards)),
      );
      expect(manager.open('pop'), isTrue);
      if (open) expect(manager.openPopup('lights'), isTrue);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(brightness),
          home: Stack(
            children: [
              NativeDashboardScreen(
                manager: manager,
                dashboard: manager.current.value!,
                viewPath: manager.viewPath,
                onClose: manager.close,
              ),
              NativePopupLayer(manager: manager),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> closed(WidgetTester tester) async {
      manager.closePopup();
      await tester.pumpAndSettle();
      manager.close();
    }

    BorderRadiusGeometry corners(WidgetTester tester) =>
        (tester.widget<Material>(surface.first).shape!
                as RoundedRectangleBorder)
            .borderRadius;

    testWidgets('opens at its size and place, with its corners and color', (
      tester,
    ) async {
      const tablet = Size(1280, 800);
      // A full sheet 860 wide with 56 px kept free over it.
      await show(tester, tablet, const {
        'width': 860,
        'height': 'full',
        'max_height': '100%',
        'margins': {'top': 56},
        'radius': 32,
        'background_color': '#141415',
      });
      expect(
        tester.getRect(surface.first),
        const Rect.fromLTWH(210, 56, 860, 744),
      );
      expect(
        corners(tester),
        const BorderRadius.vertical(top: Radius.circular(32)),
      );
      expect(
        tester.widget<Material>(surface.first).color,
        const Color(0xFF141415),
      );
      // Its cards stay at its top.
      expect(tester.getRect(find.text('Light 0')).top, lessThan(200));
      await closed(tester);

      // A menu in the lower right corner over the bar, as tall as its
      // cards.
      await show(tester, tablet, const {
        'position': 'bottom-right',
        'margins': {'right': 16, 'bottom': 96},
        'width': 320,
      });
      final menu = tester.getRect(surface.first);
      expect(menu.right, 1280 - 16);
      expect(menu.bottom, 800 - 96);
      expect(menu.width, 320);
      expect(menu.height, lessThan(400));
      expect(corners(tester), BorderRadius.circular(28));
      await closed(tester);

      // A fixed height in pixels, and one as a percent.
      await show(tester, tablet, const {'position': 'center', 'height': 420});
      expect(tester.getRect(surface.first).height, 420);
      await closed(tester);
      await show(tester, tablet, const {'position': 'center', 'height': '50%'});
      expect(tester.getRect(surface.first).height, 400);
      await closed(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('takes its dashboard\'s keys until it has its own', (
      tester,
    ) async {
      const tablet = Size(1280, 800);
      const all = <String, Object?>{
        'popup_position': 'top-left',
        'popup_width': 400,
        'popup_radius': 8,
      };
      await show(tester, tablet, const {}, dashboard: all);
      final theirs = tester.getRect(surface.first);
      expect(theirs.topLeft, const Offset(16, 16));
      expect(theirs.width, 400);
      expect(corners(tester), BorderRadius.circular(8));
      await closed(tester);
      await show(tester, tablet, const {
        'position': 'bottom',
        'width': 600,
      }, dashboard: all);
      final own = tester.getRect(surface.first);
      expect(own.bottom, 800);
      expect(own.width, 600);
      // The radius is still the dashboard's.
      expect(
        corners(tester),
        const BorderRadius.vertical(top: Radius.circular(8)),
      );
      await closed(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('slides in from its edge or fades in', (tester) async {
      const tablet = Size(1280, 800);
      Future<Rect> partway(String position) async {
        await show(tester, tablet, {'position': position, 'width': 320});
        final settled = tester.getRect(surface.first);
        manager.closePopup();
        await tester.pumpAndSettle();
        expect(manager.openPopup('lights'), isTrue);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        final moving = tester.getRect(surface.first);
        await tester.pumpAndSettle();
        expect(tester.getRect(surface.first), settled);
        await closed(tester);
        return moving.shift(-settled.topLeft);
      }

      expect((await partway('bottom')).top, greaterThan(0));
      expect((await partway('top')).top, lessThan(0));
      expect((await partway('left')).left, lessThan(0));
      expect((await partway('right')).left, greaterThan(0));
      // A popup that stands free grows into its place.
      expect((await partway('bottom-right')).width, lessThan(320));
      expect(tester.takeException(), isNull);
    });

    testWidgets('closes by its handle, its close button or a tap outside', (
      tester,
    ) async {
      const tablet = Size(1280, 800);
      // A sheet at the bottom: a handle and no close button.
      await show(tester, tablet, const {});
      expect(close, findsNothing);
      await tester.drag(find.text('Lights'), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNull);
      await closed(tester);

      // Every other position has a close button and is not dragged away.
      for (final position in popupPositions.where((p) => p != 'bottom')) {
        await show(tester, tablet, {'position': position});
        expect(close, findsOneWidget, reason: position);
        await tester.drag(find.text('Lights'), const Offset(0, 200));
        await tester.pumpAndSettle();
        expect(manager.popup.value, isNotNull, reason: position);
        await tester.tap(close);
        await tester.pumpAndSettle();
        expect(manager.popup.value, isNull, reason: position);
        await closed(tester);
      }

      // Its own close button: on a sheet, and off a dialog.
      await show(tester, tablet, const {'close_button': true});
      expect(close, findsOneWidget);
      await closed(tester);
      await show(tester, tablet, const {
        'position': 'center',
        'close_button': false,
      });
      expect(close, findsNothing);
      // With nothing else to close it by, a tap outside still does.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNull);
      await closed(tester);

      // A tap outside closes it until it says otherwise.
      await show(tester, tablet, const {
        'position': 'center',
        'close_on_backdrop': false,
      });
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNotNull);
      // The dashboard under it is not pressed either.
      expect(find.text('Light 0'), findsOneWidget);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNull);
      await closed(tester);

      // A sheet that a tap outside does not close keeps its handle.
      await show(tester, tablet, const {'close_on_backdrop': false});
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNotNull);
      await tester.drag(find.text('Lights'), const Offset(0, 200));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNull);
      await closed(tester);

      // The dashboard sets both for its popups.
      await show(
        tester,
        tablet,
        const {'position': 'center'},
        dashboard: const {
          'popup_close_on_backdrop': false,
          'popup_close_button': true,
        },
      );
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNotNull);
      expect(close, findsOneWidget);
      await closed(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hides its header, and keeps a handle on a sheet', (
      tester,
    ) async {
      const tablet = Size(1280, 800);
      await show(tester, tablet, const {'position': 'center'});
      final withHeader =
          tester.getRect(find.text('Light 0')).top -
          tester.getRect(surface.first).top;
      await closed(tester);
      // No header: no name and no close button, and the cards start at
      // the sheet's top.
      await show(tester, tablet, const {
        'position': 'center',
        'show_header': false,
        'sub_button': [
          {'entity': 'light.l0', 'name': 'Sub', 'show_name': true},
        ],
      });
      expect(find.text('Lights'), findsNothing);
      expect(find.text('Sub'), findsNothing);
      expect(close, findsNothing);
      final bare =
          tester.getRect(find.text('Light 0')).top -
          tester.getRect(surface.first).top;
      expect(bare, lessThan(withHeader));
      // A tap outside closes it.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNull);
      await closed(tester);

      // A sheet at the bottom is still dragged down, by its handle.
      await show(tester, tablet, const {'show_header': false});
      expect(find.text('Lights'), findsNothing);
      final sheet = tester.getRect(surface.first);
      await tester.dragFrom(
        Offset(sheet.center.dx, sheet.top + 10),
        const Offset(0, 200),
      );
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNull);
      await closed(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('its header shows a subtitle and sub-buttons', (tester) async {
      const tablet = Size(1280, 800);
      manager.entities.applyCompressed({
        'a': {
          'light.hall': {
            's': 'on',
            'a': {'friendly_name': 'Hall'},
          },
          'light.l0': {
            's': 'off',
            'a': {'friendly_name': 'Desk'},
          },
        },
      });
      const template = "{{ states('sensor.count') }} lights on";
      await show(tester, tablet, const {
        'entity': 'light.hall',
        'subtitle': template,
        'sub_button': [
          {'entity': 'light.l0', 'name': 'Desk lamp', 'show_name': true},
          {
            'icon': 'mdi:power',
            'tap_action': {
              'action': 'perform-action',
              'perform_action': 'light.turn_off',
              'target': {'entity_id': 'light.hall'},
            },
          },
        ],
      });
      // The subtitle is what Home Assistant renders, in place of the
      // entity's state.
      expect(socket.templates.keys, [template]);
      expect(find.text('On'), findsNothing);
      socket.templates[template]!({'result': '3 lights on'});
      await tester.pump();
      expect(find.text('3 lights on'), findsOneWidget);
      // Its sub-buttons stand right of the name, in the header.
      final name = tester.getRect(find.text('Lights'));
      final sub = tester.getRect(find.text('Desk lamp'));
      expect(sub.left, greaterThan(name.right));
      expect((sub.center.dy - name.center.dy).abs(), lessThan(24));
      // Each runs its own tap: an entity's toggles it.
      await tester.tap(find.text('Desk lamp'));
      await tester.pump();
      expect(socket.calls, ['light.toggle light.l0 {transition: 2}']);
      await closed(tester);

      // The popup's own transition is the one its header's lights take.
      socket.calls.clear();
      await show(tester, tablet, const {
        'entity': 'light.hall',
        'transition': 4,
        'sub_button': [
          {'entity': 'light.l0', 'name': 'Desk lamp', 'show_name': true},
        ],
      });
      await tester.tap(find.text('Desk lamp'));
      await tester.pump();
      expect(socket.calls, ['light.toggle light.l0 {transition: 4}']);
      await closed(tester);

      // With no subtitle the line is the entity's state, as before.
      await show(tester, tablet, const {'entity': 'light.hall'});
      expect(find.text('On'), findsOneWidget);
      await closed(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('its sub-buttons scroll in a narrow header', (tester) async {
      // Five named sub-buttons in a menu 240 wide: the name keeps half of
      // the header and the buttons scroll in the other half.
      await show(tester, const Size(360, 640), {
        'position': 'center',
        'width': 240,
        'sub_button': [
          for (var i = 0; i < 5; i++)
            {'entity': 'light.l$i', 'name': 'Button $i', 'show_name': true},
        ],
      });
      final sheet = tester.getRect(surface.first);
      expect(sheet.width, 240);
      final name = tester.getRect(find.text('Lights'));
      expect(name.left, greaterThanOrEqualTo(sheet.left));
      expect(name.width, greaterThan(20));
      expect(tester.takeException(), isNull);
      await closed(tester);
    });

    testWidgets('dims and blurs the page behind it', (tester) async {
      const tablet = Size(1280, 800);
      Color shade() => tester
          .widget<ColoredBox>(
            find
                .descendant(
                  of: find.byType(NativePopupLayer),
                  matching: find.byType(ColoredBox),
                )
                .first,
          )
          .color;
      final blurs = find.descendant(
        of: find.byType(NativePopupLayer),
        matching: find.byType(BackdropFilter),
      );
      // The skin's dim, and no blur, until it says.
      await show(tester, tablet, const {});
      expect(shade().a, closeTo(.45, .01));
      expect(blurs, findsNothing);
      await closed(tester);
      // Its own dim, and none at all.
      await show(tester, tablet, const {
        'backdrop': {'dim': 0.2},
      });
      expect(shade().a, closeTo(.2, .01));
      await closed(tester);
      await show(tester, tablet, const {
        'backdrop': {'dim': 0},
      });
      expect(shade().a, 0);
      await closed(tester);
      // A blur where the device can afford it: none on one with about
      // 1 GB of memory, or whose memory is not known.
      await show(tester, tablet, const {
        'backdrop': {'blur': 8},
      });
      expect(blurs, findsNothing);
      await closed(tester);
      manager.memoryGiB = 1;
      await show(tester, tablet, const {
        'backdrop': {'blur': 8},
      });
      expect(blurs, findsNothing);
      await closed(tester);
      manager.memoryGiB = 8;
      await show(tester, tablet, const {
        'backdrop': {'blur': 8},
      });
      expect(blurs, findsOneWidget);
      expect(
        tester.widget<BackdropFilter>(blurs).filter,
        ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
      );
      await closed(tester);
      // The dashboard's blur, for a popup with none.
      await show(
        tester,
        tablet,
        const {},
        dashboard: const {
          'popup_backdrop': {'blur': 4},
        },
      );
      expect(blurs, findsOneWidget);
      await closed(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('opens next to the card tapped to open it', (tester) async {
      const tablet = Size(1280, 800);
      await show(tester, tablet, const {
        'anchor': 'tap',
        'width': 320,
        'show_header': false,
      }, open: false);
      // The button of the bar along the bottom: the popup opens over the
      // bar, centered on the tap.
      final more = tester.getRect(find.text('More'));
      await tester.tapAt(more.center);
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNotNull);
      final menu = tester.getRect(surface.first);
      expect(menu.width, 320);
      expect(menu.bottom, lessThan(more.top));
      expect(menu.center.dx, closeTo(more.center.dx.clamp(176, 1104), .5));
      // A tap outside closes it.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(manager.popup.value, isNull);

      // The button in the view near the top: the popup opens under it.
      final open = tester.getRect(find.text('Open'));
      await tester.tapAt(open.center);
      await tester.pumpAndSettle();
      final under = tester.getRect(surface.first);
      expect(under.top, greaterThan(open.bottom));
      expect(under.top, lessThan(open.bottom + 80));
      manager.closePopup();
      await tester.pumpAndSettle();

      // Opened by nothing that was touched, long after the last touch, it
      // opens at its position.
      forgetPopupAnchor();
      expect(manager.openPopup('lights'), isTrue);
      await tester.pumpAndSettle();
      expect(tester.getRect(surface.first).bottom, 800);
      await closed(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits every screen at every position, long or short', (
      tester,
    ) async {
      const looks = <Map<String, Object?>>[
        {},
        {'height': 'full'},
        {'width': '70%', 'height': '60%', 'show_header': false},
        {
          'width': 320,
          'margins': {'right': 16, 'bottom': 96},
        },
        {
          'height': 'full',
          'max_height': '100%',
          'margins': {'top': 56},
          'entity': 'light.l0',
          'subtitle': 'Three lights on in the hall and the kitchen',
          'close_button': true,
          'sub_button': [
            {'entity': 'light.l0', 'name': 'First', 'show_name': true},
            {'entity': 'light.l1', 'name': 'Second', 'show_name': true},
            {'icon': 'mdi:power'},
          ],
        },
      ];
      for (final MapEntry(key: name, value: screen) in _screens.entries) {
        for (final position in popupPositions) {
          for (final look in looks) {
            // A few cards, and more than any screen holds.
            for (final cards in [1, 24]) {
              final why = '$name $position $look $cards';
              await show(tester, screen, {
                ...look,
                'position': position,
              }, cards: cards);
              expect(tester.takeException(), isNull, reason: why);
              final r = tester.getRect(surface.first);
              expect(r.left, greaterThanOrEqualTo(-.01), reason: why);
              expect(r.top, greaterThanOrEqualTo(-.01), reason: why);
              expect(
                r.right,
                lessThanOrEqualTo(screen.width + .01),
                reason: why,
              );
              expect(
                r.bottom,
                lessThanOrEqualTo(screen.height + .01),
                reason: why,
              );
              // Its first card is on the sheet, under its header.
              final first = tester.getRect(find.text('Light 0'));
              expect(first.top, greaterThanOrEqualTo(r.top), reason: why);
              expect(first.left, greaterThanOrEqualTo(r.left), reason: why);
              expect(first.right, lessThanOrEqualTo(r.right), reason: why);
              await closed(tester);
            }
          }
        }
      }
    });

    testWidgets('draws on every skin, in both themes', (tester) async {
      const tablet = Size(1280, 800);
      const looks = <Map<String, Object?>>[
        {},
        {'position': 'top', 'radius': 12},
        {'position': 'center', 'background_color': '#f4efe6'},
        {'position': 'center', 'background_color': '#14141580'},
        {
          'position': 'bottom-right',
          'width': 320,
          'show_header': false,
          'margins': {'right': 16, 'bottom': 96},
        },
        {
          'position': 'right',
          'height': 'full',
          'max_height': '100%',
          'margins': {'top': 0, 'right': 0, 'bottom': 0},
          'entity': 'light.l0',
          'subtitle': 'Two lights on',
          'sub_button': [
            {'entity': 'light.l1', 'name': 'Sub', 'show_name': true},
          ],
          'backdrop': {'dim': 0.2, 'blur': 8},
        },
      ];
      manager.memoryGiB = 8;
      for (final skin in ['default', 'glass', 'notebook', 'wood', 'linen']) {
        for (final brightness in Brightness.values) {
          for (final look in looks) {
            final why = '$skin $brightness $look';
            await show(
              tester,
              tablet,
              look,
              dashboard: {'skin': skin},
              brightness: brightness,
            );
            expect(tester.takeException(), isNull, reason: why);
            expect(manager.skinOnScreen, skin, reason: why);
            final r = tester.getRect(surface.first);
            expect(
              (Offset.zero & tablet).contains(r.topLeft),
              isTrue,
              reason: why,
            );
            expect(r.right, lessThanOrEqualTo(1280.01), reason: why);
            expect(r.bottom, lessThanOrEqualTo(800.01), reason: why);
            // Its corners are the popup's own, and each skin's own with
            // none: 6 on Notebook, 20 on Wood, else 28. Notebook keeps
            // its own whatever the popup sets, since its sheet is drawn
            // in a box of ink with square corners.
            final round = switch (look['radius']) {
              final num own when skin != 'notebook' => own.toDouble(),
              _ => switch (skin) {
                'notebook' => 6.0,
                'wood' => 20.0,
                _ => 28.0,
              },
            };
            final corner = (corners(tester) as BorderRadius);
            expect(
              {
                corner.topLeft.x,
                corner.topRight.x,
                corner.bottomLeft.x,
                corner.bottomRight.x,
              }.difference({0.0}),
              {round},
              reason: why,
            );
            expect(find.text('Light 0'), findsOneWidget, reason: why);
            await closed(tester);
          }
        }
      }
    });

    testWidgets('draws in the dark theme and on a card color of its own', (
      tester,
    ) async {
      await show(tester, const Size(1280, 800), const {
        'position': 'center',
        'background_color': '#f5f5f5',
      }, brightness: Brightness.dark);
      // A light sheet on the dark theme writes its header in dark ink.
      final name = tester.widget<Text>(find.text('Lights'));
      expect(name.style!.color!.computeLuminance(), lessThan(.4));
      expect(
        tester.widget<Material>(surface.first).color,
        const Color(0xFFF5F5F5),
      );
      // So do its cards: a heading, which writes on the sheet itself, and
      // a tile, whose box is a shade away from the sheet.
      final heading = tester.widget<Text>(find.text('On the sheet'));
      expect(heading.style!.color!.computeLuminance(), lessThan(.4));
      final tile = tester.widget<Text>(find.text('Light 0'));
      expect(tile.style!.color!.computeLuminance(), lessThan(.4));
      await closed(tester);
      expect(tester.takeException(), isNull);
    });

    group('named with its dashboard', () {
      /// A second dashboard with a popup of the same card id and link.
      Map<String, Object?> door({Map<String, Object?> own = const {}}) => {
        'schema': 1,
        'id': 'door',
        'path': 'door',
        'title': 'Door',
        'popup_width': 400,
        'popup_position': 'top-left',
        'views': [
          {'path': 'main', 'title': 'Main', 'sections': <Object?>[]},
          {
            'path': 'yard',
            'title': 'Yard',
            'sections': [
              {
                'cards': [
                  {
                    'type': 'popup',
                    'name': 'Entrance',
                    'hash': '#entrance',
                    ...own,
                    'cards': [
                      {
                        'type': 'pill',
                        'button_type': 'name',
                        'name': 'Go to yard',
                        'tap_action': {
                          'action': 'navigate',
                          'navigation_path': 'yard',
                        },
                      },
                      {
                        'type': 'pill',
                        'button_type': 'name',
                        'name': 'Other popup',
                        'tap_action': {
                          'action': 'navigate',
                          'navigation_path': '#Other',
                        },
                      },
                    ],
                  },
                  {
                    'type': 'popup',
                    'name': 'Other',
                    'cards': [
                      {'type': 'heading', 'heading': 'The other one'},
                    ],
                  },
                ],
              },
            ],
          },
        ],
      };

      Future<void> withDoor(
        WidgetTester tester, {
        Map<String, Object?> own = const {},
      }) async {
        await tester.runAsync(() => manager.put(door(own: own)));
        await show(tester, const Size(1280, 800), const {}, open: false);
      }

      testWidgets('opens over another dashboard with its own look', (
        tester,
      ) async {
        await withDoor(tester);
        expect(manager.openPopupLink('door#entrance'), isNull);
        await tester.pumpAndSettle();
        expect(find.text('Go to yard'), findsOneWidget);
        final r = tester.getRect(surface.first);
        expect(r.topLeft, const Offset(16, 16));
        expect(r.width, 400);
        // The dashboard on screen stays.
        expect(manager.current.value!.path, 'pop');
        expect(manager.dashboardOnScreen!.path, 'door');
        await closed(tester);
        expect(manager.dashboardOnScreen, isNull);
      });

      testWidgets('opens with no native dashboard on screen', (tester) async {
        await withDoor(tester);
        manager.close();
        expect(manager.openPopupLink(' Door#entrance '), isNull);
        await tester.pumpAndSettle();
        expect(manager.popup.value!.name, 'Entrance');
        expect(manager.current.value, isNull);
        await closed(tester);
      });

      testWidgets('stays while the view under it changes, one a tap opened '
          'closes', (tester) async {
        await withDoor(tester);
        expect(manager.openPopup('lights'), isTrue);
        manager.viewPath.value = 'elsewhere';
        expect(manager.popup.value, isNull);

        expect(manager.openPopupLink('door#entrance'), isNull);
        manager.viewPath.value = 'main';
        manager.close();
        expect(manager.popup.value, isNotNull);
        manager.open('pop');
        expect(manager.popup.value, isNotNull);
        manager.closePopup();

        // The next popup a tap opens belongs to its view again.
        expect(manager.openPopup('lights'), isTrue);
        manager.close();
        expect(manager.popup.value, isNull);
        await tester.pumpAndSettle();
      });

      Future<void> go(String path) =>
          manager.runAction({'action': 'navigate', 'navigation_path': path});

      testWidgets('a card opens one of another dashboard, which closes with '
          'the view under it (#2267)', (tester) async {
        await withDoor(tester);
        await go('ks://dashboard/door#entrance');
        await tester.pumpAndSettle();
        expect(find.text('Go to yard'), findsOneWidget);
        expect(manager.current.value!.path, 'pop');
        expect(manager.dashboardOnScreen!.path, 'door');
        manager.viewPath.value = 'elsewhere';
        expect(manager.popup.value, isNull);
        expect(manager.dashboardOnScreen!.path, 'pop');

        // One Home Assistant opens afterwards belongs to no view again.
        expect(manager.openPopupLink('door#entrance'), isNull);
        manager.viewPath.value = 'main';
        expect(manager.popup.value, isNotNull);
        manager.closePopup();
        await tester.pumpAndSettle();
        manager.close();
      });

      testWidgets('a card\'s link that opens nothing says why (#2267)', (
        tester,
      ) async {
        await withDoor(tester);
        final said = <String>[];
        final sub = manager.bus.on<GestureActionCompleted>().listen(
          (e) => said.add('${e.ok} ${e.action['path']}: ${e.error}'),
        );
        await go('ks://dashboard/gone#entrance');
        await go('ks://dashboard/door#gone');
        await tester.pump();
        expect(manager.popup.value, isNull);
        expect(said, [
          'false gone#entrance: no dashboard gone',
          'false door#gone: no popup #gone on door',
        ]);
        await tester.runAsync(sub.cancel);
        manager.close();
      });

      testWidgets('the role decides which dashboards a card reaches (#2267)', (
        tester,
      ) async {
        await withDoor(tester);
        final said = <String?>[];
        final sub = manager.bus.on<GestureActionCompleted>().listen(
          (e) => said.add(e.error),
        );
        manager.allowsDashboard = (path) => path != 'door';
        await go('ks://dashboard/door#entrance');
        expect(manager.popup.value, isNull);
        await go('ks://dashboard/door');
        await go('ks://dashboard/door/yard');
        expect(manager.current.value!.path, 'pop');
        // A view of a popup's own dashboard is another dashboard too.
        expect(manager.openPopupLink('door#entrance'), isNull);
        await go('yard');
        expect(manager.current.value!.path, 'pop');
        expect(manager.popup.value, isNotNull);
        manager.closePopup();
        await tester.pump();
        expect(said, List.filled(4, 'Not allowed for the active role'));

        // The dashboard on screen is never another one.
        manager.allowsDashboard = (_) => false;
        await go('ks://dashboard/pop#lights');
        expect(manager.popup.value, isNotNull);
        manager.closePopup();
        manager.allowsDashboard = null;
        await go('ks://dashboard/door/yard');
        expect(manager.current.value!.path, 'door');
        await tester.runAsync(sub.cancel);
        await tester.pumpAndSettle();
        manager.close();
      });

      testWidgets('asked for again it starts its auto close over', (
        tester,
      ) async {
        await withDoor(tester, own: const {'auto_close': 10000});
        expect(manager.openPopupLink('door#entrance'), isNull);
        await tester.pump();
        await tester.pump(const Duration(seconds: 7));
        expect(manager.openPopupLink('door#entrance'), isNull);
        await tester.pump(const Duration(seconds: 7));
        expect(manager.popup.value, isNotNull);
        await tester.pump(const Duration(seconds: 4));
        expect(manager.popup.value, isNull);
        await tester.pumpAndSettle();
        manager.close();
      });

      testWidgets('its links go to its own dashboard and close it', (
        tester,
      ) async {
        await withDoor(tester);
        expect(manager.openPopupLink('door#entrance'), isNull);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Other popup'));
        await tester.pumpAndSettle();
        expect(find.text('The other one'), findsOneWidget);

        expect(manager.openPopupLink('door#entrance'), isNull);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Go to yard'));
        await tester.pumpAndSettle();
        expect(manager.popup.value, isNull);
        expect(manager.current.value!.path, 'door');
        expect(manager.viewPath.value, 'yard');
        manager.close();
      });

      testWidgets('a page of the kiosk closes it and an action does not', (
        tester,
      ) async {
        await withDoor(tester);
        final ran = <Object?>[];
        manager.runKioskAction = (a) async {
          ran.add(a['type']);
          return const CommandResult.ok();
        };
        expect(manager.openPopupLink('door#entrance'), isNull);
        await manager.runAction({
          'action': 'navigate',
          'navigation_path': 'ks://hold',
        });
        expect(manager.popup.value, isNotNull);
        await manager.runAction({
          'action': 'navigate',
          'navigation_path': 'ks://calendar',
        });
        expect(manager.popup.value, isNull);
        expect(ran, ['hold_mode', 'calendar']);
        await tester.pumpAndSettle();
        manager.close();
      });

      testWidgets('the commands open and close it and say what is wrong', (
        tester,
      ) async {
        await withDoor(tester);
        final commands = manager.commands;
        Future<String?> open(String popup) async =>
            (await commands.execute('openNativePopup', {'popup': popup})).error;
        // The dashboard is always named, with no search through the rest.
        for (final wrong in ['', '#entrance', 'entrance', 'door', 'door#']) {
          expect(await open(wrong), contains('home#entrance'), reason: wrong);
        }
        expect(await open('gone#entrance'), 'no dashboard gone');
        expect(await open('pop#entrance'), 'no popup #entrance on pop');
        expect(manager.popup.value, isNull);

        expect(await open('door#entrance'), isNull);
        expect(manager.popup.value, isNotNull);
        for (var i = 0; i < 2; i++) {
          final r = await commands.execute('closeNativePopup', const {});
          expect(r.ok, isTrue);
          expect(manager.popup.value, isNull);
        }
        await tester.pumpAndSettle();
        manager.close();
      });
    });
  });
}
