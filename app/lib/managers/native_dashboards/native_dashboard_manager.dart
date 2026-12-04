import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/command_registry.dart';
import '../../core/manager.dart';
import '../kiosk/kiosk_link.dart';
import 'dashboard_model.dart';
import 'dashboard_socket.dart';
import 'entity_store.dart';

/// Native Dashboards: Home Assistant dashboards Kiosk Satellite draws itself,
/// with no WebView. This manager keeps the stored dashboards, the one that is
/// open, the entity states its cards read and the Home Assistant connection
/// that feeds them.
///
/// A dashboard opens over the kiosk with `ks://dashboard/<path>/<view>` or
/// the `openNativeDashboard` command.
class NativeDashboardManager extends Manager {
  NativeDashboardManager(
    super.bus,
    super.commands,
    super.log, {
    required String Function() baseUrl,
    required String Function() token,
    required String Function() language,
    Future<Directory> Function()? directory,
    DashboardHaSocket? socket,
  }) : _directory = directory ?? _defaultDirectory {
    this.socket =
        socket ??
        DashboardHaSocket(
          baseUrl: baseUrl,
          token: token,
          log: log,
          language: language,
          onEntities: _onEntities,
          onTranslations: (words) => this.words.value = words,
        );
  }

  static Future<Directory> _defaultDirectory() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/dashboards');

  final Future<Directory> Function() _directory;
  late final DashboardHaSocket socket;

  @override
  String get name => 'dashboards';

  /// Every stored dashboard, by id.
  final dashboards = ValueNotifier<Map<String, NativeDashboard>>(const {});

  /// The dashboard on screen, or null when none is open.
  final current = ValueNotifier<NativeDashboard?>(null);

  /// The path of the view on screen.
  final viewPath = ValueNotifier<String?>(null);

  final entities = EntityStore();

  /// Home Assistant's state words in the app's language.
  final words = ValueNotifier<Map<String, String>>(const {});

  /// Runs a `ks://` link's action the way a dashboard link does: set by
  /// the container to GesturesManager.runGestureAction.
  Future<CommandResult> Function(Map<String, Object?> action)? runKioskAction;

  /// When the open command ran, for the first-frame and first-state timings.
  Stopwatch? openedAt;
  bool _firstStateLogged = false;

  Directory? _dir;
  Map<String, Object?> _stateCache = {};
  Timer? _cacheWrite;

  @override
  Future<void> init() async {
    _registerCommands();
    try {
      _dir = await _directory();
      await _dir!.create(recursive: true);
      await _load();
      final cache = File('${_dir!.path}/state_cache.json');
      if (await cache.exists()) {
        final raw = jsonDecode(await cache.readAsString());
        if (raw is Map) _stateCache = raw.cast<String, Object?>();
      }
    } catch (e) {
      log.warn(name, 'Could not read the stored dashboards: $e');
    }
    current.addListener(_follow);
    viewPath.addListener(_follow);
  }

  Future<void> _load() async {
    final found = <String, NativeDashboard>{};
    await for (final entry in _dir!.list()) {
      if (entry is! File || !entry.path.endsWith('.dashboard.json')) continue;
      try {
        final raw = jsonDecode(await entry.readAsString());
        final d = NativeDashboard.fromJson(
          (raw as Map).cast<String, Object?>(),
        );
        found[d.id] = d;
      } catch (e) {
        log.warn(name, 'Skipped ${entry.uri.pathSegments.last}: $e');
      }
    }
    dashboards.value = Map.unmodifiable(found);
  }

  NativeDashboard? byPath(String path) {
    for (final d in dashboards.value.values) {
      if (d.path == path) return d;
    }
    return null;
  }

  /// Shows [path] over the kiosk, on [view] or its first view.
  bool open(String path, {String? view}) {
    final d = byPath(path);
    if (d == null) return false;
    openedAt = Stopwatch()..start();
    _firstStateLogged = false;
    viewPath.value = d.view(view).path;
    current.value = d;
    return true;
  }

  void close() {
    current.value = null;
    openedAt = null;
  }

  /// Saves [doc], replacing the dashboard with the same id. Refuses a path
  /// another dashboard has.
  Future<NativeDashboard> put(Map<String, Object?> doc) async {
    final d = NativeDashboard.fromJson(doc);
    final clash = byPath(d.path);
    if (clash != null && clash.id != d.id) {
      throw FormatException('another dashboard has the path ${d.path}');
    }
    final file = File('${_dir!.path}/${_fileName(d.id)}');
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(d.toJson()));
    await temp.rename(file.path);
    dashboards.value = Map.unmodifiable({...dashboards.value, d.id: d});
    if (current.value?.id == d.id) {
      current.value = d;
      if (!d.views.any((v) => v.path == viewPath.value)) {
        viewPath.value = d.views.first.path;
      }
    }
    return d;
  }

  Future<bool> delete(String id) async {
    final d = dashboards.value[id];
    if (d == null) return false;
    final file = File('${_dir!.path}/${_fileName(id)}');
    if (await file.exists()) await file.delete();
    dashboards.value = Map.unmodifiable({...dashboards.value}..remove(id));
    if (current.value?.id == id) close();
    return true;
  }

  static String _fileName(String id) =>
      '${id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.dashboard.json';

  /// The entities of the view on screen, painted from the cache first, then
  /// subscribed live.
  void _follow() {
    final d = current.value;
    if (d == null) {
      socket.watch(const {});
      return;
    }
    final ids = d.view(viewPath.value).entityIds;
    entities.seed({
      for (final id in ids)
        if (_stateCache[id] != null) id: _stateCache[id],
    });
    socket.watch(ids);
  }

  void _onEntities(Map event) {
    entities.applyCompressed(event);
    final opened = openedAt;
    if (!_firstStateLogged && opened != null && event['a'] is Map) {
      _firstStateLogged = true;
      log.info(
        name,
        'Live states for ${current.value?.title} arrived ${opened.elapsedMilliseconds} ms after it opened',
      );
    }
    _cacheWrite ??= Timer(const Duration(seconds: 5), _writeCache);
  }

  Future<void> _writeCache() async {
    _cacheWrite = null;
    final dir = _dir;
    final d = current.value;
    if (dir == null || d == null) return;
    _stateCache = {
      ..._stateCache,
      ...entities.snapshot(d.view(viewPath.value).entityIds),
    };
    try {
      final file = File('${dir.path}/state_cache.json');
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(jsonEncode(_stateCache));
      await temp.rename(file.path);
    } catch (e) {
      log.warn(name, 'Could not save the dashboard state cache: $e');
    }
  }

  /// A Home Assistant state word in the app's language: "On", "Closed".
  String stateWord(String domain, String state, {String? deviceClass}) {
    final w = words.value;
    if (deviceClass != null) {
      final byClass =
          w['component.$domain.entity_component.$deviceClass.state.$state'];
      if (byClass != null) return byClass;
    }
    return w['component.$domain.entity_component._.state.$state'] ??
        (state.isEmpty
            ? state
            : state[0].toUpperCase() + state.substring(1).replaceAll('_', ' '));
  }

  /// Runs a card action: Home Assistant's `tap_action` shapes plus
  /// `ks://` links for navigate and url.
  Future<void> runAction(Map<String, Object?> action, {String? entity}) async {
    switch (action['action']) {
      case 'toggle':
        if (entity == null) return;
        final domain = entity.split('.').first;
        final (d, s) = switch (domain) {
          'script' => ('script', 'turn_on'),
          'scene' => ('scene', 'turn_on'),
          'button' || 'input_button' => (domain, 'press'),
          'lock' =>
            entities[entity]?.state == 'locked'
                ? ('lock', 'unlock')
                : ('lock', 'lock'),
          _ => ('homeassistant', 'toggle'),
        };
        await socket.callService(d, s, target: {'entity_id': entity});
      case 'perform-action' || 'call-service':
        final name = '${action['perform_action'] ?? action['service'] ?? ''}';
        final dot = name.indexOf('.');
        if (dot <= 0) return;
        final target = action['target'];
        await socket.callService(
          name.substring(0, dot),
          name.substring(dot + 1),
          data: action['data'] is Map
              ? (action['data'] as Map).cast<String, Object?>()
              : const {},
          target: target is Map && target.isNotEmpty
              ? target.cast<String, Object?>()
              : null,
        );
      case 'navigate':
        final path = '${action['navigation_path'] ?? ''}';
        final link = kioskLinkAction(path);
        if (link != null && link['type'] == 'native_dashboard') {
          open('${link['path']}', view: link['view'] as String?);
        } else if (link != null) {
          await runKioskAction?.call(link);
        } else if (current.value != null && path.isNotEmpty) {
          // A bare view path of this dashboard.
          viewPath.value = current.value!.view(path).path;
        }
      default:
        return;
    }
  }

  void _registerCommands() {
    commands
      ..register(
        Command(
          name: 'openNativeDashboard',
          description: 'Show a native dashboard over the kiosk.',
          params: const {
            'path': 'the dashboard path',
            'view': 'optional: the view path',
          },
          handler: (p) async {
            final ok = open('${p['path'] ?? ''}', view: p['view'] as String?);
            return ok
                ? const CommandResult.ok()
                : const CommandResult.fail('no such dashboard');
          },
        ),
      )
      ..register(
        Command(
          name: 'closeNativeDashboard',
          description: 'Close the native dashboard on screen.',
          handler: (_) async {
            close();
            return const CommandResult.ok();
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardList',
          description: 'The native dashboards on this kiosk.',
          handler: (_) async => CommandResult.ok([
            for (final d in dashboards.value.values)
              {
                'id': d.id,
                'path': d.path,
                'title': d.title,
                'theme': d.theme,
                'views': d.views.length,
              },
          ]),
        ),
      )
      ..register(
        Command(
          name: 'dashboardGet',
          description: 'One native dashboard, by id or path.',
          params: const {'id': 'the dashboard id', 'path': 'or its path'},
          handler: (p) async {
            final d = dashboards.value['${p['id']}'] ?? byPath('${p['path']}');
            return d == null
                ? const CommandResult.fail('no such dashboard')
                : CommandResult.ok(d.toJson());
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardPut',
          description:
              'Save a native dashboard, replacing the one with the same id.',
          params: const {'doc': 'the dashboard document'},
          handler: (p) async {
            final doc = p['doc'];
            if (doc is! Map) return const CommandResult.fail('doc required');
            try {
              final d = await put(doc.cast<String, Object?>());
              return CommandResult.ok({'id': d.id, 'path': d.path});
            } on FormatException catch (e) {
              return CommandResult.fail(e.message);
            }
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardDelete',
          description: 'Delete a native dashboard.',
          params: const {'id': 'the dashboard id'},
          handler: (p) async => await delete('${p['id']}')
              ? const CommandResult.ok()
              : const CommandResult.fail('no such dashboard'),
        ),
      );
  }

  @override
  Future<void> dispose() async {
    _cacheWrite?.cancel();
    socket.dispose();
    entities.dispose();
    dashboards.dispose();
    current.dispose();
    viewPath.dispose();
    words.dispose();
  }
}
