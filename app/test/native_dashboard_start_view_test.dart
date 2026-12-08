import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_socket.dart';
import 'package:kiosk_satellite/managers/native_dashboards/native_dashboard_manager.dart';

Map<String, Object?> _view(String path, [List<Object?>? visibility]) => {
  'path': path,
  'title': path.toUpperCase(),
  'visibility': ?visibility,
  'sections': [
    {
      'cards': [
        {'type': 'heading', 'heading': path},
      ],
    },
  ],
};

/// A dashboard whose first view shows only on the kiosk `other`.
Map<String, Object?> kioskDoc() => {
  'schema': 1,
  'id': 'nd',
  'path': 'nd',
  'title': 'ND',
  'views': [
    _view('a', [
      {
        'condition': 'this_kiosk',
        'kiosks': ['other'],
      },
    ]),
    _view('b'),
  ],
};

/// A dashboard whose first view shows only while guests are home.
Map<String, Object?> guestsDoc() => {
  'schema': 1,
  'id': 'guests',
  'path': 'guests',
  'title': 'Guests',
  'views': [
    _view('a', [
      {'condition': 'state', 'entity': 'input_boolean.guests', 'state': 'on'},
    ]),
    _view('b'),
  ],
};

Map<String, Object?> _guests(String state) => {
  'input_boolean.guests': {'s': state, 'a': <String, Object?>{}},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late _FakeSocket socket;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('native-dashboards-start');
  });
  tearDown(() => dir.delete(recursive: true));

  Future<NativeDashboardManager> start({String kiosk = 'here'}) async {
    final log = Logger();
    socket = _FakeSocket(log);
    final manager = NativeDashboardManager(
      EventBus(),
      CommandRegistry(log),
      log,
      baseUrl: () => '',
      token: () => '',
      language: () => 'en',
      directory: () async => dir,
      socket: socket,
    )..kioskId = kiosk;
    await manager.init();
    return manager;
  }

  test(
    'a dashboard opens on its first view that shows on this kiosk',
    () async {
      final manager = await start();
      await manager.put(kioskDoc());
      expect(manager.open('nd'), isTrue);
      expect(manager.viewPath.value, 'b');
      // A link that names the view still reaches it.
      expect(manager.open('nd', view: 'a'), isTrue);
      expect(manager.viewPath.value, 'a');
      manager.close();

      final other = await start(kiosk: 'other');
      expect(other.open('nd'), isTrue);
      expect(other.viewPath.value, 'a');
    },
  );

  test('a dashboard on screen keeps Home Assistant connected with no '
      'entity on it', () async {
    final manager = await start();
    await manager.put(kioskDoc());
    expect(socket.keptOpen, isFalse);
    expect(manager.open('nd'), isTrue);
    expect(socket.watched, isEmpty);
    expect(socket.keptOpen, isTrue);
    manager.close();
    expect(socket.keptOpen, isFalse);
    // The start dashboard too.
    manager.setHomeLink('ks://dashboard/nd');
    expect(socket.keptOpen, isTrue);
  });

  test('the screensaver keeps its dashboard live while it shows', () async {
    final manager = await start();
    final doc = guestsDoc();
    ((doc['views'] as List)[1] as Map)['sections'] = [
      {
        'cards': [
          {'type': 'tile', 'entity': 'light.porch'},
        ],
      },
    ];
    await manager.put(doc);
    expect(socket.keptOpen, isFalse);
    manager.screensaverViewPath.value = 'b';
    manager.screensaver.value = manager.byPath('guests');
    expect(socket.watched, contains('light.porch'));
    expect(socket.keptOpen, isTrue);
    manager.screensaver.value = null;
    expect(socket.watched, isNot(contains('light.porch')));
    expect(socket.keptOpen, isFalse);
  });

  test('the start dashboard skips a first view hidden on this kiosk', () async {
    final manager = await start();
    await manager.put(kioskDoc());
    manager.setHomeLink('ks://dashboard/nd');
    expect(manager.home.value?.id, 'nd');
    expect(manager.homeViewPath.value, 'b');
    // Saved again, it stays where it is.
    await manager.put(kioskDoc());
    expect(manager.homeViewPath.value, 'b');

    // The same after a restart, with the dashboard read from disk.
    final again = await start();
    again.setHomeLink('ks://dashboard/nd');
    expect(again.homeViewPath.value, 'b');
  });

  test('a dashboard with every view hidden opens on its first', () async {
    final manager = await start();
    final doc = kioskDoc();
    (doc['views'] as List)[1] = _view('b', [
      {
        'condition': 'this_kiosk',
        'kiosks': ['other'],
      },
    ]);
    await manager.put(doc);
    expect(manager.open('nd'), isTrue);
    expect(manager.viewPath.value, 'a');
  });

  test('the view it opens on waits for Home Assistant\'s states', () async {
    final manager = await start();
    await manager.put(guestsDoc());
    expect(manager.open('guests'), isTrue);
    // Nothing known of the entity yet: the first view does not show.
    expect(manager.viewPath.value, 'b');
    // The entity is asked for though no card reads it.
    expect(socket.watched, contains('input_boolean.guests'));

    manager.applyEntities({'a': _guests('on')});
    expect(manager.viewPath.value, 'a');
    // Settled: a later change leaves the view on screen alone.
    manager.applyEntities({
      'c': {
        'input_boolean.guests': {
          '+': {'s': 'off'},
        },
      },
    });
    expect(manager.viewPath.value, 'a');
    // Opened again, the state it last heard may be old: Home Assistant's
    // answer picks the view.
    manager.close();
    expect(manager.open('guests'), isTrue);
    expect(manager.viewPath.value, 'b');
    manager.applyEntities({'a': _guests('on')});
    expect(manager.viewPath.value, 'a');
  });

  test('states Home Assistant keeps sending pick the view at once', () async {
    final manager = await start();
    final doc = guestsDoc();
    // A card on the second view reads the entity too.
    ((doc['views'] as List)[1] as Map)['sections'] = [
      {
        'cards': [
          {'type': 'tile', 'entity': 'input_boolean.guests'},
        ],
      },
    ];
    await manager.put(doc);
    manager.setHomeLink('ks://dashboard/guests');
    socket.connected.value = true;
    manager.applyEntities({'a': _guests('on')});
    expect(manager.homeViewPath.value, 'a');
    // Sent to a view that is gone, it starts over with what it knows.
    await manager.runAction({
      'action': 'navigate',
      'navigation_path': 'missing',
    });
    expect(manager.homeViewPath.value, 'a');
    manager.applyEntities({
      'c': {
        'input_boolean.guests': {
          '+': {'s': 'off'},
        },
      },
    });
    expect(manager.homeViewPath.value, 'a');
  });

  test('a view someone went to is not replaced by the pick', () async {
    final manager = await start();
    final doc = guestsDoc();
    (doc['views'] as List).add(_view('c'));
    await manager.put(doc);
    expect(manager.open('guests'), isTrue);
    expect(manager.viewPath.value, 'b');
    expect(manager.open('guests', view: 'c'), isTrue);
    manager.applyEntities({'a': _guests('on')});
    expect(manager.viewPath.value, 'c');
  });

  test('the states kept from the last run pick the first frame', () async {
    final first = await start();
    await first.put(guestsDoc());
    first.setHomeLink('ks://dashboard/guests');
    first.applyEntities({'a': _guests('on')});
    expect(first.homeViewPath.value, 'a');
    await first.saveStateCache();

    final manager = await start();
    manager.setHomeLink('ks://dashboard/guests');
    expect(manager.homeViewPath.value, 'a');
    // Guests left while the app was closed.
    manager.applyEntities({'a': _guests('off')});
    expect(manager.homeViewPath.value, 'b');
  });
}

class _FakeSocket extends DashboardHaSocket {
  _FakeSocket(Logger log)
    : super(baseUrl: () => '', token: () => '', log: log, onEntities: (_) {});

  Set<String> watched = const {};

  @override
  void watch(Set<String> ids, {bool keepOpen = false}) {
    watched = ids;
    keptOpen = keepOpen;
  }

  /// Whether the last watch kept the connection open with no entity.
  bool keptOpen = false;
}
