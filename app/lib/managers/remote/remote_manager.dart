import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate' show Isolate;
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show md5;
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/services.dart'
    show AssetBundle, AssetManifest, rootBundle;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/headless.dart';
import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../../l10n/generated/ui_strings.dart';
import '../intercom/intercom_routes.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import 'auth.dart';
import 'observations.dart';

/// Embedded remote-management server (docs/remote-api.md).
///
/// REST + WebSocket, both thin adapters over the [CommandRegistry] and
/// [SettingsManager] — nothing here implements a feature. Serves the
/// remote-ui SPA at `/` (placeholder until remote-ui is built).
class RemoteManager extends Manager {
  RemoteManager(
    super.bus,
    super.commands,
    super.log,
    this._settings, {
    AssetBundle? assetBundle,
  }) : _assetBundle = assetBundle ?? rootBundle;

  final AssetBundle _assetBundle;

  final SettingsManager _settings;
  late final AuthStore _auth;

  @override
  String get name => 'remote';

  @override
  String get commandSource => 'remote admin';

  /// The full screen views up right now, from [FullscreenViewChanged].
  final _fullscreenViews = <String>{};

  late final _intercomRoutes = IntercomRoutes(
    commands,
    requiresTls: () => _settings.get(defs.intercomTls),
  );

  HttpServer? _server;
  bool _runningTls = false;
  bool _renewed = false;
  Timer? _tlsRestart;
  Timer? _certificateCheck;
  Future<void>? _syncQueue;
  int _activeMutations = 0;

  void _scheduleTlsRestart() {
    _tlsRestart?.cancel();
    _tlsRestart = Timer(const Duration(milliseconds: 750), () {
      if (_activeMutations > 0) {
        _scheduleTlsRestart();
      } else {
        unawaited(_sync());
      }
    });
  }

  Future<void> _checkCertificate() async {
    if (!_settings.get(defs.remoteTls) &&
        !_settings.get(defs.cameraRtspTls) &&
        !_settings.get(defs.intercomTls)) {
      return;
    }
    try {
      final material = await _settings.tls.load();
      if (!material.imported &&
          material.expires.difference(DateTime.now()).inDays < 30) {
        await _settings.tls.change('renew');
      } else if (!material.expires.isAfter(DateTime.now())) {
        bus.publish(const TlsIdentityChanged());
      }
    } catch (e) {
      log.warn(name, 'TLS certificate check failed: $e');
    }
  }

  /// Why the server is not listening, or null when it is (or when it is off
  /// on purpose). "Remote management" being on is not the same as the server
  /// running — it also needs an admin password and a free port — and the
  /// difference used to be invisible: the switch read on, nothing served,
  /// and on a restart not even a log line said so.
  final ValueNotifier<String?> stoppedReason = ValueNotifier(null);

  /// The last bind failure, kept so [stoppedReason] can name it.
  String? _startError;

  String _currentUrl = '';
  final _wsClients = <WebSocketChannel>{};
  final _wsTopics = <WebSocketChannel, Set<String>>{};
  final _subscribedClients = <WebSocketChannel>{};
  final _pendingSettings = <String>{};
  final _pendingTopics = <String>{};
  final _pendingTopicResults = <String, Map<String, Object?>>{};
  Timer? _updatesTimer;
  bool _statsReading = false;
  Set<String> _observedTopics = {};
  late final _observations = RemoteObservations(commands, (topic, results) {
    _broadcast({
      'type': 'update',
      'topic': topic,
      'results': results,
    }, topic: topic);
  });
  final _subscriptions = <StreamSubscription<Object?>>[];
  String? _indexHtml;
  Uint8List? _indexGzip;
  Future<void>? _adminBundle;
  Timer? _bundleIdleTimer;

  static const _bundleIdleDuration = Duration(minutes: 5);

  /// The SPA's stylesheet and ES modules, keyed by file name under
  /// `assets/remote-ui/static/`, discovered from the asset manifest so a
  /// new module only needs to exist to be served.
  final _staticFiles = <String, Uint8List>{};

  /// Gzip of each static file that shrinks by it, made once with the
  /// bundle. The panel compresses a megabyte of source one time per app
  /// life instead of on every cold load, and a client that sends
  /// `Accept-Encoding: gzip` gets about a third of the bytes.
  final _staticGzip = <String, Uint8List>{};

  /// The newest device-camera frame, for the admin's snapshot preview.
  /// Mirrored off the bus rather than fetched on request: serving a cached
  /// frame is free, and the admin page refreshing must not drive captures.
  Uint8List? _lastSnapshot;
  DateTime? _lastSnapshotAt;

  @override
  Future<void> init() async {
    _settings.tls.registerCommands();
    _subscriptions.add(
      bus.on<TlsIdentityChanged>().listen((_) {
        _renewed = true;
        _scheduleTlsRestart();
      }),
    );
    _certificateCheck = Timer.periodic(
      const Duration(hours: 6),
      (_) => unawaited(_checkCertificate()),
    );
    await _checkCertificate();
    // Persistent signing secret → tokens survive app restarts.
    final secret = await _settings.secret('remote_auth', () {
      final random = Random.secure();
      return base64Url.encode(
        List<int>.generate(32, (_) => random.nextInt(256)),
      );
    });
    _auth = AuthStore(secret);
    // Minted for a fleet leader when this kiosk accepts its invitation:
    // the same signed token as a login, carrying the leader's id, which
    // the gate below reads to keep it off everything but the fleet
    // endpoints and only while that leader is this kiosk's. Ten years,
    // like an automation token; leaving the fleet is what revokes it.
    commands.register(
      Command(
        name: 'issueFleetToken',
        description:
            'A bearer token good only for the fleet endpoints, naming the '
            'leader it was minted for (the fleet sync manager asks on '
            'accept).',
        params: const {'leader': "The leader's kiosk id"},
        handler: (p) async {
          final leader = '${p['leader'] ?? ''}';
          if (leader.isEmpty) {
            return const CommandResult.fail('leader required');
          }
          return CommandResult.ok(
            _auth.issueToken(ttl: AuthStore.maxTtl, claims: {'fleet': leader}),
          );
        },
      ),
    );

    // Minted by a leader for each follower its fleet shares native
    // dashboards with: it opens only the leader's dashboard endpoints, for
    // that follower's changes, and only while the follower is in the fleet
    // with a profile that shares them (the fleet sync manager checks).
    commands.register(
      Command(
        name: 'issueFleetMemberToken',
        description:
            "A bearer token good only for this leader's native dashboard "
            'endpoints, naming the follower it was minted for (the fleet '
            'sync manager sends it with each push that carries dashboards).',
        params: const {'member': "The follower's kiosk id"},
        handler: (p) async {
          final member = '${p['member'] ?? ''}';
          if (member.isEmpty) {
            return const CommandResult.fail('member required');
          }
          return CommandResult.ok(
            _auth.issueToken(ttl: AuthStore.maxTtl, claims: {'member': member}),
          );
        },
      ),
    );

    _subscriptions.add(
      bus.on<PageChanged>().listen((e) => _currentUrl = e.url),
    );
    _subscriptions.add(bus.on<UrlChanged>().listen((e) => _currentUrl = e.url));
    _subscriptions.add(
      bus.on<CameraSnapshotTaken>().listen((e) {
        _lastSnapshot = e.jpeg;
        _lastSnapshotAt = DateTime.now();
      }),
    );

    // Live event feed for connected WS clients. sound-level is excluded:
    // it fires at up to 20 Hz for the page's reactive bar and the admin
    // UI has no use for it.
    _subscriptions.add(
      bus.stream.listen((event) {
        _queueTopics(event);
        final wireName = event.wireName;
        if (wireName == null ||
            wireName == 'sound-level' ||
            _wsClients.isEmpty) {
          return;
        }
        _broadcast({
          'type': 'event',
          'event': wireName,
          'data': event.toJson(),
        });
      }),
    );
    _subscriptions.add(
      log.stream.listen((entry) {
        if (_wsClients.isEmpty) return;
        _broadcast({'type': 'log', 'entry': entry.toJson()});
      }),
    );

    // Relay the page's JS console to admin clients (ConsoleMessage has no
    // wireName, so it is not covered by the generic event feed above).
    _subscriptions.add(
      bus.on<ConsoleLine>().listen((event) {
        if (_wsClients.isEmpty) return;
        _broadcast({'type': 'console', ...event.toJson()});
      }),
    );

    // Match getBrightness: the slider controls Maximum brightness in adaptive
    // mode, so ambient dimming must not replace it with the panel's level.
    _subscriptions.add(
      bus.on<BrightnessChanged>().listen((e) {
        if (_wsClients.isEmpty) return;
        _broadcast({'type': 'brightness', 'level': e.level});
      }),
    );

    // The ambient light reading, for the live row on the Adaptive
    // brightness page: the curve's ends are typed against it. No wireName
    // (the page has no use for it), and damped at the sensor to a few a
    // minute at most.
    _subscriptions.add(
      bus.on<LightLevelChanged>().listen((e) {
        if (_wsClients.isEmpty) return;
        _broadcast({'type': 'lightlevel', 'lux': e.lux});
      }),
    );

    // The light level adaptive brightness follows, the sensor's or a Home
    // Assistant entity's (issue #911), for the curve's marker and the
    // Light sensor entity row.
    _subscriptions.add(
      bus.on<AdaptiveLightChanged>().listen((e) {
        if (_wsClients.isEmpty) return;
        _broadcast({
          'type': 'adaptivelight',
          'source': e.source,
          'lux': e.lux,
          'live': e.live,
        });
      }),
    );

    // The room's noise level as adaptive volume follows it and each
    // volume's share of its slider (issue #1450), for the Room noise row
    // and the curve's marker.
    _subscriptions.add(
      bus.on<AdaptiveVolumeChanged>().listen((e) {
        if (_wsClients.isEmpty) return;
        _broadcast({
          'type': 'adaptivevolume',
          'noise': e.noise,
          'assistant': e.assistant,
          'media': e.media,
          'intercom': e.intercom,
        });
      }),
    );

    // What the Home Assistant motion entity reads (issue #973), for its
    // row on the Motion Sensor page.
    _subscriptions.add(
      bus.on<ExternalMotionChanged>().listen((e) {
        if (_wsClients.isEmpty) return;
        _broadcast({'type': 'externalmotion', 'detected': e.detected});
      }),
    );

    // Mic level samples for the admin settings meter. No wireName (the page
    // computes its own levels), and they only flow while a client holds a
    // mic-level watch, so this is not a standing 10 Hz feed.
    _subscriptions.add(
      bus.on<MicLevelSample>().listen((e) {
        if (_wsClients.isEmpty) return;
        _broadcast({'type': 'micLevel', 'rms': e.rms});
      }),
    );

    // Now Playing and the intercom screens, likewise internal: the
    // Overview labels its screenshot by them and takes a fresh one.
    _subscriptions.add(
      bus.on<FullscreenViewChanged>().listen((e) {
        if (e.shown) {
          _fullscreenViews.add(e.view);
        } else {
          _fullscreenViews.remove(e.view);
        }
        if (_wsClients.isEmpty) return;
        // With the screen events: the same clients redraw from both.
        _broadcast({
          'type': 'fullscreen-view',
          'view': e.view,
          'shown': e.shown,
        }, topic: 'events');
      }),
    );

    // Wake-word state, likewise: no wireName, so the generic feed skips it.
    //
    // The admin shows the same wake-word panel as the device's own settings
    // screen, and that one updates live off this event. Without relaying it,
    // the remote copy silently went stale — toggle the master switch and the
    // status, engine and wake words all kept describing the state before the
    // toggle until someone reloaded the page. Two views of one device that
    // disagree are worse than one view.
    _subscriptions.add(
      bus.on<WakeWordStateChanged>().listen((_) {
        if (_wsClients.isEmpty) return;
        _broadcast({'type': 'wakeword-state'});
      }),
    );

    _subscriptions.add(
      bus.on<SettingChanged>().listen((e) {
        if (e.key == defs.remoteTls.key) {
          _scheduleTlsRestart();
          return;
        }
        // Losing remote access is the one settings change nobody can diagnose
        // afterwards from here, because the log this writes to is served by
        // the very server it just switched off. At warn so it also reaches
        // the platform log, where `adb logcat` can still find it.
        if (e.key == defs.remoteEnabled.key &&
            !_settings.get(defs.remoteEnabled)) {
          log.warn(name, 'remote management switched off');
        }
        if (e.key == defs.remoteEnabled.key ||
            e.key == defs.remotePort.key ||
            e.key == defs.remotePassword.key ||
            // Setup completing (start URL set) may mean the server should
            // stop — the wizard ran on the setup-mode allowance alone.
            e.key == defs.startUrl.key) {
          _sync();
        }
      }),
    );

    // Live header stats. Battery, CPU load and temperature change on their own,
    // so push them on a cadence rather than only at connect. Cheap while nobody
    // is watching — it does nothing with no clients — and deliberately its own
    // lean message, not a full state re-push, so it never disturbs the
    // brightness slider or url the admin might be interacting with.
    _statsTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      if (!_hasTopic('stats') || _statsReading) return;
      _statsReading = true;
      try {
        // getStats, not getDeviceInfo: the full read walks every network
        // interface to answer questions this tick never asks.
        final info = await commands.execute('getStats', const {});
        final data = info.data;
        if (data is! Map) return;
        _broadcast({
          'type': 'stats',
          'battery': data['battery'],
          'charging': data['charging'],
          'cpu': data['cpu'],
          'temp': data['temp'],
          'memFree': data['memFree'],
          'memTotal': data['memTotal'],
        });
      } finally {
        _statsReading = false;
      }
    });

    await _sync();
  }

  Timer? _statsTimer;

  /// Unconfigured device: the remote onboarding wizard must be reachable,
  /// password or not — its own first step is to set one.
  bool get _setupMode => _settings.get(defs.startUrl).isEmpty;

  Future<void> _sync() {
    final next = (_syncQueue ?? Future<void>.value()).then((_) => _syncNow());
    _syncQueue = next.catchError((Object e) {
      log.error(name, 'Server configuration failed: $e');
    });
    return next;
  }

  Future<void> _syncNow() async {
    final enabled = _settings.get(defs.remoteEnabled);
    final hasPassword = _settings.get(defs.remotePassword).isNotEmpty;
    final port = _settings.get(defs.remotePort).toInt();
    final wantRunning = _setupMode || (enabled && hasPassword);
    if (wantRunning && _server == null) {
      await _start();
    } else if (!wantRunning && _server != null) {
      await _stop();
    } else if (wantRunning &&
        _server != null &&
        (_server!.port != port ||
            _runningTls != _settings.get(defs.remoteTls) ||
            (_runningTls && _renewed))) {
      // Only endpoint or certificate changes restart the listener. Password
      // changes must finish without interrupting the onboarding response.
      await _stop();
      await _start();
    }
    // Said every time, not only on the transition that switched it off: the
    // silent case was the one that mattered — enabled, no password, nothing
    // running, and a restart that logged nothing at all.
    stoppedReason.value = _server != null || !enabled
        ? null
        : !hasPassword
        ? 'Set an admin password below to start the server.'
        : _startError ?? 'The server is not running.';
    final reason = stoppedReason.value;
    if (reason != null) log.warn(name, 'not serving: $reason');
  }

  Future<void> _start() async {
    final port = _settings.get(defs.remotePort).toInt();
    try {
      final tls = _settings.get(defs.remoteTls);
      final context = tls
          ? (await _settings.tls.load()).securityContext()
          : null;
      _server = context == null
          ? await HttpServer.bind(InternetAddress.anyIPv4, port)
          : await HttpServer.bindSecure(InternetAddress.anyIPv4, port, context);
      _server!.listen(
        _handleHttpRequest,
        onError: (Object error) {
          log.debug(name, 'Connection refused: $error');
        },
      );
      _runningTls = tls;
      _renewed = false;
      _startError = null;
      log.info(name, 'listening on :$port');
    } catch (e) {
      _startError = 'Could not listen on port $port: $e';
      log.error(name, 'failed to start on :$port: $e');
    }
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    final authorization = request.headers.value(
      HttpHeaders.authorizationHeader,
    );
    final token = authorization?.startsWith('Bearer ') == true
        ? authorization!.substring(7)
        : null;
    // Unauthenticated slow uploads must not delay a listener change.
    final mutating =
        (request.method == 'POST' || request.method == 'PATCH') &&
        (_setupMode || _auth.validate(token));
    if (mutating) _activeMutations++;
    try {
      await shelf_io.handleRequest(
        request,
        const Pipeline().addHandler(_route),
      );
    } catch (e) {
      log.debug(name, 'Connection ended: $e');
    } finally {
      if (mutating) _activeMutations--;
    }
  }

  Future<void> _stop() async {
    for (final client in _wsClients.toList()) {
      // Not awaited: a dead peer's close never completes and would stall
      // the settings-driven restart behind it.
      unawaited(client.sink.close());
    }
    _wsClients.clear();
    _wsTopics.clear();
    _subscribedClients.clear();
    _syncObservers();
    _updatesTimer?.cancel();
    _updatesTimer = null;
    _bundleIdleTimer?.cancel();
    _bundleIdleTimer = null;
    _evictAdminBundle();
    _pendingSettings.clear();
    _pendingTopics.clear();
    // Released before the close, and forced: turning remote management off
    // from the remote admin closes the very connection serving that request,
    // and a graceful close waits for it forever. That left _server non-null,
    // so every later sync took the "restart" branch, awaited the same stuck
    // close, and never started anything again — the switch read on and
    // nothing served until the app was restarted.
    final server = _server;
    _server = null;
    await server?.close(force: true);
    log.info(name, 'stopped');
  }

  // ── Routing ──────────────────────────────────────────────────────────

  Future<Response> _route(Request request) async {
    final path = request.url.path;

    if (path.isEmpty || path == 'index.html') {
      await _ensureAdminBundle();
      return _index(request);
    }
    if (path.startsWith('static/')) {
      await _ensureAdminBundle();
      return _staticFile(request, path.substring('static/'.length));
    }
    if (path.startsWith('voice_skins/')) {
      return _voiceSkin(request, path.substring('voice_skins/'.length));
    }
    if (path == 'api/login') return _login(request);
    if (path == 'api/ws') return _ws(request);

    // First-run onboarding. Status is public (the UI decides whether to
    // show the wizard); the password endpoint works exactly once — only
    // while no password exists on an unconfigured device — and answers
    // with a session token so the wizard continues authenticated.
    if (path == 'api/setup/status') {
      // The name the device goes by right now: what was set, or the model.
      // The wizard's first page seeds its Device name field with it, so
      // the remote and device wizards start from the same value.
      final info = await commands.execute('getDeviceInfo', const {});
      final data = info.ok ? info.data as Map? : null;
      final deviceName = data?['name'];
      return _json(200, {
        'setupNeeded': _setupMode,
        // The wizard skips the dashboard on a device without a screen.
        'headless': Headless.active,
        'passwordNeeded': _settings.get(defs.remotePassword).isEmpty,
        'deviceName': deviceName is String ? deviceName : '',
        'language': _settings.get(defs.uiLanguage),
        'languages': [
          for (final language in defs.uiLanguage.options!)
            {
              'value': language,
              'label': defs.uiLanguage.optionLabels?[language] ?? language,
            },
        ],
        // An import applied its settings but the OS permission prompts are
        // still being answered on the device; the start URL (what ends
        // setup) lands after them. The UI shows "finish on the device"
        // instead of an empty wizard.
        'importPending': _settings.importFinishing,
      });
    }
    // The wizard's first page shows the service's grants before any
    // password exists, so it cannot carry a token yet. These two answer
    // only in that window (unconfigured device, no password), the same
    // window in which anyone may set the password anyway; the moment one
    // exists the page logs in and uses the gated commands like the rest.
    final passwordless =
        _setupMode && _settings.get(defs.remotePassword).isEmpty;
    // Before the first password, setup may change only the bundled UI language.
    // Once a password exists, the same choice requires its authenticated session.
    if (path == 'api/setup/language' && request.method == 'POST') {
      if (!_setupMode ||
          (!passwordless && !_auth.validate(_bearerToken(request)))) {
        return _json(403, {'error': 'setup language change not allowed'});
      }
      final body = await _body(request);
      final language = body?['language'];
      if (language is! String || !defs.uiLanguage.options!.contains(language)) {
        return _json(400, {'error': 'unsupported language'});
      }
      await _settings.set(defs.uiLanguage, language);
      return _json(200, {'language': _settings.get(defs.uiLanguage)});
    }
    if (path == 'api/setup/grants' && request.method == 'GET') {
      if (!passwordless) return _json(403, {'error': 'setup already done'});
      final perms = await commands.execute('getSystemPermissions', const {});
      final service = await commands.execute('getServiceStatus', const {});
      return _json(200, {
        'permissions': perms.ok ? perms.data : null,
        'grants': service.ok ? (service.data as Map)['grants'] : null,
      });
    }
    if (path == 'api/setup/grant' && request.method == 'POST') {
      if (!passwordless) return _json(403, {'error': 'setup already done'});
      final body = await _body(request);
      final which = body?['which'];
      if (which is! List) return _json(400, {'error': 'which required'});
      final out = await commands.execute('requestOsPermissions', {
        'which': which,
      });
      return _json(out.ok ? 200 : 400, out.toJson());
    }
    if (path == 'api/setup/password' && request.method == 'POST') {
      if (!_setupMode) return _json(403, {'error': 'setup already done'});
      // Setting one is public (there is nothing to authenticate with yet);
      // changing one, from the wizard's Welcome step after a Back, needs
      // the session that password minted, or anyone on the network could
      // take an unconfigured tablet's admin over.
      if (_settings.get(defs.remotePassword).isNotEmpty &&
          !_auth.validate(_bearerToken(request))) {
        return _json(403, {'error': 'setup already done'});
      }
      final body = await _body(request);
      final password = body?['password'];
      if (password is! String || password.length < 4) {
        return _json(400, {'error': 'password must be at least 4 characters'});
      }
      // The first page's other field. It rides the same request because
      // before a password exists there is no session to PATCH settings
      // with; the wizard sends it whenever it sends a password.
      final deviceName = body?['deviceName'];
      if (deviceName is String) {
        await _settings.set(defs.deviceName, deviceName.trim());
      }
      await _settings.set(defs.remotePassword, password);
      await _settings.set(defs.remoteEnabled, true);
      log.info(name, 'remote password set by onboarding');
      return _json(200, {'token': _auth.issueToken()});
    }

    // Deliberately public (issue #75): the point of a health check is a
    // monitor polling it every minute, and a monitor cannot do a login
    // dance around a 7-day token. Read-only hardware facts; no settings,
    // no secrets, no page content. Any origin may read it (issue #1128),
    // so a static page can list kiosks by name and version. A plain GET
    // needs no preflight.
    if (path == 'api/health' && request.method == 'GET') return _health();

    // Fleet Management's public face, for a kiosk that has no token here
    // yet: who this kiosk is, an invitation to follow (which waits on the
    // screen and decides nothing by itself) and what became of one. The
    // nonce in the invitation is the only secret in the exchange.
    if (path == 'api/fleet/identity' && request.method == 'GET') {
      final r = await commands.execute('fleetIdentity', const {});
      return r.ok
          ? _json(200, (r.data as Map).cast<String, Object?>())
          : _json(503, {'error': r.error});
    }
    if (path == 'api/fleet/invite' && request.method == 'POST') {
      final ip = _clientIp(request);
      final last = _inviteAt[ip];
      final now = DateTime.now();
      if (last != null && now.difference(last) < const Duration(seconds: 3)) {
        return _json(429, {'error': 'too many invitations'});
      }
      _inviteAt[ip] = now;
      final body = await _body(request);
      if (body == null) return _json(400, {'error': 'invalid JSON'});
      final r = await commands.execute('fleetInviteReceived', {
        ...body,
        // Where it really came from, whatever the body says.
        'address': ip,
      });
      return _json(r.ok ? 200 : 400, r.toJson());
    }
    if (path.startsWith('api/fleet/invite/') && request.method == 'GET') {
      final r = await commands.execute('fleetInvitePoll', {
        'invite': path.substring('api/fleet/invite/'.length),
      });
      return _json(200, (r.data as Map?)?.cast<String, Object?>() ?? {});
    }

    if (path.startsWith('api/intercom/')) return _intercomRoutes(request);

    if (path.startsWith('api/companion/')) return _companionRoute(request);

    // Shared timers between kiosks, before the password like the intercom's
    // knock: a kiosk has no session on the kiosks it shares with. The
    // receiving kiosk's Show shared timers switch is the gate.
    if ((path == 'api/timers/shared' || path == 'api/timers/shared/action') &&
        request.method == 'POST') {
      final received = DateTime.now().millisecondsSinceEpoch;
      final body = await _body(request);
      if (body == null) return _json(400, {'error': 'invalid JSON'});
      final r = await commands.execute(
        path.endsWith('/action') ? 'sharedTimersAction' : 'sharedTimersReceive',
        {...body, 'address': _clientIp(request), 'received': received},
      );
      if (!r.ok) return _json(400, {'error': r.error});
      final data = (r.data as Map?)?.cast<String, Object?>() ?? const {};
      final code = data['code'];
      return _json(code is int ? code : 200, {
        for (final e in data.entries)
          if (e.key != 'code') e.key: e.value,
      });
    }

    if (!path.startsWith('api/')) return Response.notFound('not found');

    // Everything else under /api/ requires a bearer token.
    final token = _bearerToken(request);
    if (!_auth.validate(token)) {
      return _json(401, {'error': 'unauthorized'});
    }
    // A fleet token is a leader's, not an admin's: it opens the fleet
    // endpoints and the update commands, nothing else and only while the
    // leader it names is the one this kiosk follows. Leaving the fleet
    // revokes every token that leader holds without a revocation list.
    final fleetClaim = _auth.claimsOf(token)?['fleet'];
    if (fleetClaim != null) {
      if (fleetClaim != _followedLeaderId) {
        return _json(403, {'error': "not this kiosk's leader"});
      }
      if (!_fleetScoped.contains(path)) {
        return _json(403, {'error': 'fleet token'});
      }
    }
    // A member token is a follower's, for this leader's native dashboard
    // endpoints alone.
    final member = _auth.claimsOf(token)?['member'];
    if (member != null && !path.startsWith('api/fleet/dashboards')) {
      return _json(403, {'error': 'fleet member token'});
    }
    if (path.startsWith('api/fleet/dashboards')) {
      if (member is! String || member.isEmpty) {
        return _json(403, {'error': 'a fleet member token only'});
      }
      return _memberDashboards(request, member);
    }

    switch ((request.method, path)) {
      case ('GET', 'api/info'):
        return _info();
      case ('GET', 'api/settings'):
        return _json(200, _settingsPayload());
      case ('PATCH', 'api/settings'):
        return _patchSettings(request);
      case ('GET', 'api/settings/export'):
        return _json(200, _settings.export());
      case ('POST', 'api/settings/import'):
        return _import(request);
      // The full backup: settings with secrets plus the page's
      // localStorage — strictly bearer-gated like everything else here.
      case ('GET', 'api/config/export'):
        // The fleet export asks for its followers without their native
        // dashboards (dashboards=0).
        final exported = await commands.execute('exportConfig', {
          'dashboards': request.url.queryParameters['dashboards'] != '0',
        });
        return exported.ok
            ? _json(200, (exported.data as Map).cast<String, Object?>())
            : _json(500, {'error': exported.error});
      // The same backup for this kiosk and every follower it leads, in one
      // file. An admin token only: a fleet token is not scoped to it.
      case ('GET', 'api/fleet/export'):
        final exported = await commands.execute('fleetExport', const {});
        return exported.ok
            ? _json(200, (exported.data as Map).cast<String, Object?>())
            : _json(500, {'error': exported.error});
      case ('POST', 'api/config/import'):
        final body = await _body(request);
        if (body == null) return _json(400, {'error': 'invalid JSON'});
        // The body is the config file itself, so the import options ride
        // as query parameters ("0"/"false" = off, anything else = on).
        bool flag(String name) {
          final v = request.url.queryParameters[name];
          return v != '0' && v != 'false';
        }
        final imported = await commands.execute('importConfig', {
          'config': body,
          'adoptIdentity': flag('adoptIdentity'),
          'importLocalStorage': flag('importLocalStorage'),
          // Off unless asked for: on a fleet member it reaches the leader.
          'importDashboards':
              request.url.queryParameters['importDashboards'] == '1',
        });
        return _json(imported.ok ? 200 : 400, imported.toJson());
      case ('GET', 'api/commands'):
        return _json(200, {
          'commands': [
            for (final c in commands.all)
              {
                'name': c.name,
                'description': c.description,
                'params': c.params,
              },
          ],
        });
      case ('GET', 'api/logs'):
        return _json(200, (await _read('logs'))!);
      case ('GET', 'api/console'):
        return _json(200, (await _read('console'))!);
      case ('GET', 'api/screenshot'):
        return _screenshot();
      case ('GET', 'api/media/artwork'):
        return _artwork();
      case ('GET', 'api/camera/snapshot'):
        final snapshot = _lastSnapshot;
        if (snapshot == null) {
          return _json(404, {'error': 'no snapshot has been taken yet'});
        }
        return Response.ok(
          snapshot,
          headers: {
            'Content-Type': 'image/jpeg',
            'Cache-Control': 'no-store',
            'X-Snapshot-At': _lastSnapshotAt!.toUtc().toIso8601String(),
          },
        );
      case ('GET', 'api/fleet/status'):
        final r = await commands.execute('fleetFollowerStatus', const {});
        return _json(200, (r.data as Map?)?.cast<String, Object?>() ?? {});
      case ('POST', 'api/fleet/apply'):
        final body = await _body(request);
        if (body == null) return _json(400, {'error': 'invalid JSON'});
        final r = await commands.execute('fleetApply', body);
        return _json(r.ok ? 200 : 400, r.toJson());
      case ('POST', 'api/fleet/leave'):
        final r = await commands.execute('fleetLeaderLeft', const {});
        return _json(200, r.toJson());
      case ('POST', 'api/fleet/roster'):
        final body = await _body(request);
        if (body == null) return _json(400, {'error': 'invalid JSON'});
        final r = await commands.execute('fleetRosterReceived', {
          ...body,
          'senderAddress': _clientIp(request),
        });
        return _json(r.ok ? 200 : 400, r.toJson());
      case ('GET', 'api/files/download'):
        return _fileDownload(request);
      case ('POST', 'api/files/upload'):
        return _fileUpload(request);
      // The APK is the raw body, streamed to the update manager, which
      // keeps it only when it is a newer Kiosk Satellite build (#566).
      // The install is a second call, installUploadedApk, so what was
      // uploaded can be checked before anything happens on the device.
      case ('POST', 'api/update/upload'):
        final r = await commands.execute('receiveUploadedUpdate', {
          'stream': request.read(),
          'length': request.contentLength,
        });
        return _json(r.ok ? 200 : 400, r.toJson());
      // An image for the native dashboards' background, the raw body.
      case ('POST', 'api/dashboards/background'):
        final r = await commands.execute('dashboardBackgroundUpload', {
          'name': request.url.queryParameters['name'] ?? '',
          'stream': request.read(),
          'length': request.contentLength,
        });
        return _json(r.ok ? 200 : 400, r.toJson());
      // A custom wake word file, the raw body, into the staging folder.
      // commitCustomWakeModels then checks the upload's files together.
      case ('POST', 'api/voice/wake-models/upload'):
        final r = await commands.execute('stageCustomWakeModel', {
          'name': request.url.queryParameters['name'] ?? '',
          'stream': request.read(),
          'length': request.contentLength,
        });
        return _json(r.ok ? 200 : 400, r.toJson());
      // The fleet leader's side of the custom wake word models: what this
      // kiosk has, a file to keep and a file to drop.
      case ('GET', 'api/fleet/wake-models'):
        final r = await commands.execute('customWakeModelsManifest', const {});
        return _json(r.ok ? 200 : 400, r.toJson());
      case ('PUT', 'api/fleet/wake-models'):
        final r = await commands.execute('receiveCustomWakeModelFile', {
          'path': request.url.queryParameters['path'] ?? '',
          'stream': request.read(),
          'length': request.contentLength,
        });
        return _json(r.ok ? 200 : 400, r.toJson());
      // A plugin package from the leader, the raw body, held until the
      // push that installs it.
      case ('PUT', 'api/fleet/plugins'):
        final r = await commands.execute('fleetStagePlugin', {
          'sha256': request.url.queryParameters['sha256'] ?? '',
          'stream': request.read(),
          'length': request.contentLength,
        });
        return _json(r.ok ? 200 : 400, r.toJson());
      case ('DELETE', 'api/fleet/wake-models'):
        final r = await commands.execute('removeCustomWakeModelFile', {
          'path': request.url.queryParameters['path'] ?? '',
        });
        return _json(r.ok ? 200 : 400, r.toJson());
    }

    // POST /api/commands/<name>
    if (request.method == 'POST' && path.startsWith('api/commands/')) {
      return _command(request, path.substring('api/commands/'.length));
    }

    return Response.notFound('not found');
  }

  // ── Handlers ─────────────────────────────────────────────────────────

  Future<Response> _login(Request request) async {
    if (request.method != 'POST') return Response.notFound('not found');
    final ip =
        (request.context['shelf.io.connection_info'] as HttpConnectionInfo?)
            ?.remoteAddress
            .address ??
        'unknown';
    if (_auth.isThrottled(ip)) {
      return _json(429, {'error': 'too many attempts'});
    }
    final body = await _body(request);
    final password = body?['password'];
    if (password is String &&
        password.isNotEmpty &&
        password == _settings.get(defs.remotePassword)) {
      _auth.clearFailures(ip);
      // ttl_days (issue #84): a Home Assistant rest_command cannot redo the
      // login dance every week, so an automation logs in once with a long
      // expiry and pastes the token into its config for good.
      final days = (body?['ttl_days'] as num?)?.toInt();
      return _json(200, {
        'token': _auth.issueToken(
          ttl: days == null ? null : Duration(days: days),
        ),
      });
    }
    _auth.recordFailure(ip);
    log.warn(name, 'failed login from $ip');
    return _json(401, {'error': 'invalid password'});
  }

  Future<Response> _info() async {
    return _json(200, await _deviceState());
  }

  /// The Device Info tab's Hardware section as one JSON read (issue #75):
  /// identity, addresses, battery, screen, memory, storage, CPU load and
  /// temperature, and the app and network uptimes. One stable shape for
  /// external monitoring to poll, instead of the three command calls the
  /// admin UI assembles the same rows from.
  Future<Response> _health() async {
    final device = await commands.execute('getDeviceInfo', const {});
    final details = await commands.execute('getDeviceDetails', const {});
    final screenOn = await commands.execute('isScreenOn', const {});
    final brightness = await commands.execute('getBrightness', const {});
    final link = await commands.execute('getNetworkLink', const {});
    final fleet = await commands.execute('fleetIdentity', const {});
    final info = (device.data as Map?)?.cast<String, Object?>() ?? const {};
    final det = (details.data as Map?)?.cast<String, Object?>() ?? const {};
    final identity = (fleet.data as Map?)?.cast<String, Object?>() ?? const {};
    final body = {
      'name': info['name'],
      'model': info['model'],
      'brand': det['brand'],
      'androidVersion': info['osVersion'],
      'sdkInt': info['sdkInt'],
      'androidBuild': det['androidBuild'],
      if (det['rom'] != null || info['rom'] != null)
        'rom': det['rom'] ?? info['rom'],
      'appVersion': info['appVersion'],
      'ip': info['ip'],
      'ipv6': info['ipv6'],
      'battery': info['battery'],
      'charging': info['charging'],
      'screenOn': screenOn.ok ? screenOn.data : null,
      'brightness': (brightness.data as num?)?.toDouble(),
      'screen': det['screen'],
      'ram': det['ram'],
      'storage': det['storage'],
      'cpu': {
        'usage': info['cpu'],
        'clock': info['cpuClock'],
        'temp': info['temp'],
      },
      // The system WebView updates itself out from under the app, so it is
      // the first suspect when one panel renders unlike its neighbors.
      'webview': det['webview'],
      // Null while offline. Wi-Fi adds signal, link speed and frequency.
      'link': link.ok ? link.data : null,
      // Seconds. `network` is null while offline; its clock starts at app
      // start at the earliest (see DeviceDetails.uptime).
      'uptime': info['uptime'],
      // Fleet Management: whether this kiosk leads a fleet and the name of
      // the leader it follows, null when it follows none (issue #1128).
      'leader': identity['leader'],
      'follows': identity['follows'],
    };
    return Response(
      200,
      body: jsonEncode(body),
      headers: {
        'content-type': 'application/json',
        'access-control-allow-origin': '*',
      },
    );
  }

  /// What the device is doing, as the admin's dashboard draws it.
  ///
  /// Brightness comes from the screen manager rather than getDeviceInfo, which
  /// is about identity and battery. It belongs here because the admin shows a
  /// brightness control: a slider with nothing behind it is not a control, it
  /// is a decoration that happens to send.
  ///
  /// The screen, screensaver and camera view states are here for the same
  /// reason: the dashboard's quick controls are one tile each that reads
  /// "Screen off" or "Screen on" by what the panel is doing, and a tile
  /// born saying one of them before anyone asked would be guessing. Live
  /// changes reach the client through the event feed (screenon/screenoff,
  /// screensaverstart/screensaverstop, cameraview, and fullscreen-view
  /// messages for Now Playing and the intercom screens); this is the
  /// snapshot they diff against.
  Future<Map<String, Object?>> _deviceState() async {
    final device = await commands.execute('getDeviceInfo', const {});
    final brightness = await commands.execute('getBrightness', const {});
    final screenOn = await commands.execute('isScreenOn', const {});
    final screensaver = await commands.execute('isScreensaverActive', const {});
    final cameraView = await commands.execute('getCameraViewState', const {});
    return {
      ...?(device.data as Map<String, Object?>?),
      'brightness': (brightness.data as num?)?.toDouble(),
      'screenOn': screenOn.ok ? screenOn.data as bool? : null,
      'screensaverActive': screensaver.ok ? screensaver.data as bool? : null,
      'cameraView': cameraView.ok ? cameraView.data : null,
      'nowPlayingShown': _fullscreenViews.contains('nowPlaying'),
      'intercomShown': _fullscreenViews.contains('intercom'),
      'currentUrl': _currentUrl,
    };
  }

  Map<String, Object?> _settingsPayload() => {
    'settings': _settings.describe(),
    // Named second-level pages, so the remote can label an entry
    // row for a page that has no settings of its own.
    'subpageHints': subpageHints,
  };

  /// The reads the admin page makes at boot, one shape whether they come
  /// over HTTP or as a `get` request on the socket, so a connected page
  /// never has to fall back to polling HTTP for them.
  Future<Map<String, Object?>?> _read(String name) async {
    switch (name) {
      case 'info':
        return _deviceState();
      case 'settings':
        return _settingsPayload();
      case 'logs':
        return {
          'logs': [for (final e in log.recent) e.toJson()],
        };
      case 'console':
        final console = await commands.execute('getConsole', const {});
        return {'console': console.data};
    }
    return null;
  }

  Future<Response> _patchSettings(Request request) async {
    final body = await _body(request);
    if (body == null) return _json(400, {'error': 'invalid JSON'});
    return _json(200, await _applySettings(body));
  }

  Future<Map<String, Object?>> _applySettings(Map<String, dynamic> body) async {
    final rejected = <String>[];
    // The validator's own words per rejected key, where a definition has
    // one, so the page can say what was wrong with the value instead of
    // silently keeping the old one.
    final errors = <String, String>{};
    for (final entry in body.entries) {
      if (!await _settings.setFromJson(
        entry.key,
        entry.value,
        source: 'remote admin',
        batch: body,
      )) {
        rejected.add(entry.key);
        final def = _settings.defByKey(entry.key);
        final message = def == null
            ? null
            : _settings.validate(def, entry.value, batch: body);
        if (message != null) errors[entry.key] = message;
      }
    }
    return {'ok': rejected.isEmpty, 'rejected': rejected, 'errors': errors};
  }

  Future<Response> _import(Request request) async {
    final body = await _body(request);
    if (body == null) return _json(400, {'error': 'invalid JSON'});
    // Provisioning a second device from another's dump must not carry the
    // source's identity along, exactly like /api/config/import (issue
    // #221): adoptIdentity=0 keeps this device's own name, ESPHome node
    // name and Sendspin player id. Default on, matching importConfig, so a
    // same-device restore keeps its discovered HA device.
    final adopt = request.url.queryParameters['adoptIdentity'];
    if (adopt == '0' || adopt == 'false') {
      await _settings.shedImportedIdentity(body);
    }
    final applied = await _settings.import(body);
    return _json(200, {'applied': applied});
  }

  Future<Response> _command(Request request, String commandName) async {
    if (commandName == 'importTlsCertificate' && !_runningTls) {
      return _json(400, {
        'ok': false,
        'error': 'Enable HTTPS before importing a private key remotely.',
      });
    }
    if (_deviceOnly.contains(commandName)) {
      return _json(403, {'error': 'answered on the kiosk itself'});
    }
    final params = await _body(request) ?? const <String, Object?>{};
    final result = await commands.execute(commandName, params);
    return _json(result.ok ? 200 : 400, result.toJson());
  }

  /// Commands that only the kiosk's own screen may run: answering an
  /// intercom call is a confirmation the remote admin must not give, and
  /// the remote admin never turns the camera on in a call.
  static const _deviceOnly = {
    'intercomAnswer',
    'intercomDecline',
    'intercomVideoCall',
    'intercomCamera',
    'intercomSwitchCamera',
  };

  /// What a fleet token opens: the follower's side of the fleet wire and
  /// the update commands the leader drives.
  static const _fleetScoped = {
    'api/fleet/status',
    'api/fleet/apply',
    'api/fleet/leave',
    'api/fleet/roster',
    'api/fleet/wake-models',
    'api/fleet/plugins',
    // The leader's fleet backup reads each follower's full configuration.
    'api/config/export',
    'api/commands/getUpdateStatus',
    'api/commands/checkUpdateNow',
    'api/commands/installUpdate',
    'api/update/upload',
    'api/commands/installUploadedApk',
  };

  /// A fleet member's native dashboard calls: a look to see that this
  /// leader answers (GET), a change (POST) and a delete (POST .../delete).
  Future<Response> _memberDashboards(Request request, String member) async {
    final path = request.url.path;
    final CommandResult r;
    switch ((request.method, path)) {
      case ('GET', 'api/fleet/dashboards'):
        r = await commands.execute('fleetDashboardPing', {'member': member});
      case ('POST', 'api/fleet/dashboards'):
        final body = await _body(request);
        if (body == null) return _json(400, {'error': 'invalid JSON'});
        r = await commands.execute('fleetDashboardSave', {
          ...body,
          'member': member,
        });
      case ('POST', 'api/fleet/dashboards/delete'):
        final body = await _body(request);
        if (body == null) return _json(400, {'error': 'invalid JSON'});
        r = await commands.execute('fleetDashboardDelete', {
          ...body,
          'member': member,
        });
      default:
        return Response.notFound('not found');
    }
    return _json(r.ok ? 200 : 409, r.toJson());
  }

  /// One invitation per client every few seconds: the endpoint is public.
  final _inviteAt = <String, DateTime>{};

  /// The id of the leader this kiosk follows or null.
  String? get _followedLeaderId {
    final raw = _settings.get(defs.fleetLeaderInfo);
    if (raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      final id = map is Map ? map['id'] : null;
      return id is String && id.isNotEmpty ? id : null;
    } catch (_) {
      return null;
    }
  }

  /// Companion screens, before the password like Fleet's invitation: the
  /// kiosks have no session on each other. An invitation waits on the
  /// screen and decides nothing by itself, and the stream opens only for
  /// the nonce of an invitation this kiosk sent.
  Future<Response> _companionRoute(Request request) async {
    final path = request.url.path;
    final ip = _clientIp(request);
    if (path == 'api/companion/identity' && request.method == 'GET') {
      final r = await commands.execute('companionIdentity', const {});
      return r.ok
          ? _json(200, (r.data as Map).cast<String, Object?>())
          : _json(503, {'error': r.error});
    }
    if (path == 'api/companion/invite' && request.method == 'POST') {
      final last = _inviteAt[ip];
      final now = DateTime.now();
      if (last != null && now.difference(last) < const Duration(seconds: 3)) {
        return _json(429, {'error': 'too many invitations'});
      }
      _inviteAt[ip] = now;
      final body = await _body(request);
      if (body == null) return _json(400, {'error': 'invalid JSON'});
      final r = await commands.execute('companionInviteReceived', {
        ...body,
        // Where it really came from, whatever the body says.
        'address': ip,
      });
      return _json(r.ok ? 200 : 400, r.toJson());
    }
    if (path.startsWith('api/companion/invite/') && request.method == 'GET') {
      final r = await commands.execute('companionInvitePoll', {
        'nonce': path.substring('api/companion/invite/'.length),
      });
      return _json(200, (r.data as Map?)?.cast<String, Object?>() ?? {});
    }
    if ((path == 'api/companion/leave' || path == 'api/companion/left') &&
        request.method == 'POST') {
      final body = await _body(request);
      if (body == null) return _json(400, {'error': 'invalid JSON'});
      final r = await commands.execute(
        path.endsWith('left') ? 'companionLeft' : 'companionLeave',
        body,
      );
      return _json(r.ok ? 200 : 404, r.toJson());
    }
    if (path == 'api/companion/stream') {
      final id = request.url.queryParameters['id'] ?? '';
      final verified = await commands.execute('companionStreamVerify', {
        'id': id,
        'nonce': request.url.queryParameters['nonce'] ?? '',
        'address': ip,
      });
      if (!verified.ok) return _json(403, {'error': 'refused'});
      return webSocketHandler(pingInterval: const Duration(seconds: 15), (
        WebSocketChannel channel,
        String? protocol,
      ) {
        // In-process: the channel rides the command's parameters.
        commands.execute('companionAttach', {'id': id, 'channel': channel});
      })(request);
    }
    return Response.notFound('not found');
  }

  static String _clientIp(Request request) =>
      (request.context['shelf.io.connection_info'] as HttpConnectionInfo?)
          ?.remoteAddress
          .address ??
      'unknown';

  /// Path safety for both file endpoints lives in the files manager
  /// (fileResolve refuses anything escaping its root); these only stream.
  Future<String?> _resolveFilePath(Request request) async {
    final resolved = await commands.execute('fileResolve', {
      'root': request.url.queryParameters['root'],
      'path': request.url.queryParameters['path'],
    });
    final data = resolved.data;
    return resolved.ok && data is Map ? data['path'] as String? : null;
  }

  Future<Response> _fileDownload(Request request) async {
    final path = await _resolveFilePath(request);
    if (path == null) return _json(400, {'error': 'invalid path'});
    final file = File(path);
    if (!await file.exists()) return _json(404, {'error': 'no such file'});
    final name = Uri.encodeComponent(file.uri.pathSegments.last);
    return Response.ok(
      file.openRead(),
      headers: {
        'content-type': 'application/octet-stream',
        'content-length': '${await file.length()}',
        'content-disposition': 'attachment; filename="$name"',
      },
    );
  }

  Future<Response> _fileUpload(Request request) async {
    final path = await _resolveFilePath(request);
    if (path == null) return _json(400, {'error': 'invalid path'});
    final file = File(path);
    try {
      await file.parent.create(recursive: true);
      final sink = file.openWrite();
      try {
        await sink.addStream(request.read());
      } finally {
        await sink.close();
      }
    } on FileSystemException catch (e) {
      return _json(500, {
        'error': 'write failed: ${e.osError?.message ?? e.message}',
      });
    }
    log.info(name, 'uploaded ${file.path} (${await file.length()} bytes)');
    return _json(200, {'ok': true, 'size': await file.length()});
  }

  Future<Response> _screenshot() async {
    final result = await commands.execute('screenshot', const {});
    if (!result.ok || result.data is! String) {
      return _json(500, {'error': result.error ?? 'screenshot failed'});
    }
    final bytes = base64Decode(result.data as String);
    // Captures are JPEG; the screen-off placeholder is PNG. Label by the
    // magic bytes rather than promising one of them.
    final png = bytes.length > 1 && bytes[0] == 0x89 && bytes[1] == 0x50;
    // A person asked to see the screen: the Home Assistant twins get the
    // same frame and Last screenshot moves with it.
    bus.publish(ScreenshotTaken(jpeg: bytes));
    return Response.ok(
      bytes,
      headers: {'content-type': png ? 'image/png' : 'image/jpeg'},
    );
  }

  /// The shown track's cover, fetched by the device: a browser cannot
  /// load it from a Music Assistant image proxy on a self-signed address.
  Future<Response> _artwork() async {
    final result = await commands.execute('sendspinArtwork', const {});
    if (!result.ok || result.data is! Map) {
      return _json(404, {'error': result.error ?? 'no artwork'});
    }
    final data = result.data as Map;
    final bytes = base64Decode('${data['data']}');
    // Label by the magic bytes rather than trusting the URL's extension.
    final type = bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50
        ? 'image/png'
        : bytes.length > 3 && bytes[0] == 0x47 && bytes[1] == 0x49
        ? 'image/gif'
        : bytes.length > 11 && bytes[8] == 0x57 && bytes[9] == 0x45
        ? 'image/webp'
        : 'image/jpeg';
    return Response.ok(
      bytes,
      headers: {
        'Content-Type': type,
        'Cache-Control': 'no-store',
        'X-Artwork-Url': '${data['url']}',
      },
    );
  }

  FutureOr<Response> _ws(Request request) {
    final token = request.url.queryParameters['token'];
    final claims = _auth.claimsOf(token);
    if (claims == null || claims.containsKey('fleet')) {
      return _json(401, {'error': 'unauthorized'});
    }
    return webSocketHandler(pingInterval: const Duration(seconds: 30), (
      WebSocketChannel channel,
      String? protocol,
    ) {
      _wsClients.add(channel);
      // Preserve the original feed for API clients until they subscribe.
      _wsTopics[channel] = {
        'state',
        'events',
        'stats',
        'console',
        'logs',
        'brightness',
        'lightlevel',
        'micLevel',
        'wakeword-state',
      };
      _sendState(channel);
      void remove() {
        _wsClients.remove(channel);
        _wsTopics.remove(channel);
        _subscribedClients.remove(channel);
        _syncObservers();
        if (_wsClients.isEmpty && _adminBundle != null) _armBundleIdleTimer();
      }

      channel.stream.listen(
        (raw) async {
          Object? id;
          var mutating = false;
          try {
            if (!_auth.validate(token)) {
              await channel.sink.close(1008, 'Session expired');
              return;
            }
            final msg = jsonDecode(raw as String) as Map<String, dynamic>;
            id = msg['id'];
            mutating = msg['type'] == 'command' || msg['type'] == 'settings';
            if (mutating) _activeMutations++;
            if (msg['type'] == 'ping') {
              _send(channel, {'type': 'pong'});
              return;
            }
            if (msg['type'] == 'subscribe') {
              final topics = (msg['topics'] as List).cast<String>().toSet();
              final previous = _wsTopics[channel] ?? const <String>{};
              _wsTopics[channel] = topics;
              _subscribedClients.add(channel);
              _syncObservers();
              if (topics.contains('settings') &&
                  !previous.contains('settings')) {
                _send(channel, {
                  'type': 'settings',
                  'snapshot': true,
                  ..._settingsPayload(),
                });
              }
              _send(channel, {'type': 'result', 'id': id, 'ok': true});
              return;
            }
            if (msg['type'] == 'settings') {
              final result = await _applySettings(
                (msg['values'] as Map).cast<String, dynamic>(),
              );
              _send(channel, {'type': 'result', 'id': id, ...result});
              return;
            }
            if (msg['type'] == 'get') {
              final data = await _read('${msg['name']}');
              _send(channel, {
                'type': 'result',
                'id': id,
                'ok': data != null,
                'data': ?data,
                if (data == null) 'error': 'Unsupported request',
              });
              return;
            }
            if (msg['type'] != 'command' ||
                msg['name'] is! String ||
                _deviceOnly.contains(msg['name']) ||
                (msg['name'] == 'importTlsCertificate' && !_runningTls)) {
              _send(channel, {
                'type': 'result',
                'id': id,
                'ok': false,
                'error': 'Unsupported request',
              });
              return;
            }
            final result = await commands.execute(
              msg['name'] as String,
              (msg['params'] as Map?)?.cast<String, Object?>() ?? const {},
            );
            _send(channel, {
              'type': 'result',
              'id': id,
              'name': msg['name'],
              ...result.toJson(),
            });
          } catch (e) {
            _send(channel, {
              'type': 'result',
              'id': id,
              'ok': false,
              'error': 'Invalid request',
            });
            log.debug(name, 'bad ws message: $e');
          } finally {
            if (mutating) _activeMutations--;
          }
        },
        onDone: remove,
        onError: (_) => remove(),
      );
    })(request);
  }

  Future<void> _sendState(WebSocketChannel channel) async {
    final state = await _deviceState();
    _send(channel, {
      'type': 'state',
      'device': state,
      'currentUrl': state['currentUrl'],
    });
  }

  void _send(WebSocketChannel channel, Map<String, Object?> message) {
    if (_wsClients.contains(channel)) channel.sink.add(jsonEncode(message));
  }

  bool _hasTopic(String topic) =>
      _wsTopics.values.any((topics) => topics.contains(topic));

  void _broadcast(Map<String, Object?> message, {String? topic}) {
    topic ??= switch (message['type']) {
      'event' => 'events',
      'log' => 'logs',
      _ => message['type'] as String,
    };
    String? encoded;
    for (final client in _wsClients.toList()) {
      if (_wsTopics[client]?.contains(topic) != true) continue;
      // A peer that closed underneath us is removed when its stream ends;
      // until then its sink refuses writes, which must not cut the other
      // clients out of this message.
      try {
        client.sink.add(encoded ??= jsonEncode(message));
      } catch (_) {}
    }
  }

  void _syncObservers() {
    final topics = _subscribedClients
        .expand((client) => _wsTopics[client] ?? const <String>{})
        .toSet();
    if (topics.length == _observedTopics.length &&
        topics.containsAll(_observedTopics)) {
      return;
    }
    _observedTopics = topics;
    _observations.observe(topics);
    bus.publish(RemoteObserversChanged(Set.unmodifiable(topics)));
  }

  // Collapse event bursts once for all viewers. Binary audio and camera
  // frames never enter this feed, and unused topics do no serialization.
  void _queueTopics(AppEvent event) {
    if (_wsClients.isEmpty) return;
    // A settings change is not a status change. The Overview's tiles read
    // status commands whose answers a manager owns, and each manager says
    // so itself (RemoteStatusChanged) when its status moves: the service
    // when its reasons change, Home Assistant when the connection does,
    // the player when it starts or stops. The few settings a status
    // command reads straight from the store are named here.
    final topics = switch (event) {
      SettingOptionsChanged() => {'settings'},
      SettingChanged(:final key) => {
        'settings',
        // The Voice Satellite cards re-read the controlled entities on
        // this, a full snapshot on the device, so only the settings that
        // feed that snapshot (the HA link, the wake word, the microphone)
        // ask for it, not a screensaver color.
        if (key.startsWith('ha.') ||
            key.startsWith('wake_word.') ||
            key.startsWith('audio.') ||
            key.startsWith('web.'))
          'voice',
        // haStatus reports whether a URL and token are configured.
        if (key == 'ha.url' || key == 'ha.token') 'ha',
        // sendspinStatus reports the enabled switch and the followed
        // player's name.
        if (key.startsWith('sendspin.')) 'media',
        if (key == 'camera.config') 'cameras',
        if (key == 'gestures.mappings') 'gestures',
        if (key == 'sendspin.sonos_hosts') 'sonos',
        if (key == 'sendspin.sonos_hosts' ||
            key == 'sendspin.player_source' ||
            key == 'sendspin.ma_url' ||
            key == 'sendspin.ma_token' ||
            key == 'ha.url' ||
            key == 'ha.token')
          'media-players',
        if (key == 'audio.mic_device' ||
            key == 'audio.speaker_device' ||
            key == 'audio.mic_channel')
          'audio',
      },
      TlsIdentityChanged() => const <String>{},
      HaClientIdentityChanged() => {'ha', 'settings'},
      UserAuthoritiesChanged() => {'ha', 'settings'},
      RemoteStatusChanged(:final topic) => {topic},
      ShizukuStateChanged() => {'shizuku', 'service', 'plugins'},
      LocationChanged() => {'location'},
      VolumeChanged() => {'volume'},
      CameraSnapshotTaken() => {'camera-snapshot'},
      PersonSensorChanged() => {'person'},
      SendspinNowPlayingChanged() => {'media'},
      PluginEntityStateChanged() || PluginEntityCatalogChanged() => {'plugins'},
      PluginHaStateChanged() => {'plugins'},
      WakeWordStateChanged() => const <String>{},
      FleetChanged() => {'fleet'},
      FleetSyncChanged() => {'fleetsync'},
      IntercomStateChanged() => {'intercom'},
      UpdateStateChanged() || SystemUpdateStateChanged() => {'update'},
      BluetoothLinksChanged() => {'bluetooth'},
      AudioDevicesChanged() => {'audio'},
      ActivityAttached() || AmbientDisplayChanged() => {'service'},
      PageChanged() || UrlChanged() => {'filter'},
      _ => const <String>{},
    };
    _pendingTopics.addAll(topics.where(_hasTopic));
    if (event is RemoteStatusChanged &&
        event.results != null &&
        _hasTopic(event.topic)) {
      _pendingTopicResults[event.topic] = event.results!;
    }
    if (event is SettingChanged && _hasTopic('settings')) {
      _pendingSettings.add(event.key);
    }
    if (event is SettingOptionsChanged && _hasTopic('settings')) {
      _pendingSettings.add(event.key);
    }
    if (_pendingTopics.isEmpty || _updatesTimer != null) return;
    _updatesTimer = Timer(const Duration(milliseconds: 100), () {
      _updatesTimer = null;
      if (_pendingSettings.isNotEmpty) {
        _broadcast({
          'type': 'settings',
          'settings': _settings.describe(keys: _pendingSettings),
        });
        _pendingSettings.clear();
      }
      for (final topic in _pendingTopics) {
        if (topic == 'settings') continue;
        // A sampled diagnostic answers with its results, and only when
        // they moved: viewers paint from the push instead of re-reading.
        if (RemoteObservations.covers(topic)) {
          _observations.poke(topic);
        } else {
          final results = _pendingTopicResults.remove(topic);
          _broadcast({
            'type': 'update',
            'topic': topic,
            'results': ?results,
          }, topic: topic);
        }
      }
      _pendingTopics.clear();
    });
  }

  // ── Helpers ──────────────────────────────────────────────────────────

  /// API traffic never loads the admin assets. Overlapping page and static
  /// requests share one load, including the existing missing-asset fallback.
  Future<void> _ensureAdminBundle() {
    _armBundleIdleTimer();
    return _adminBundle ??= _loadAdminBundle();
  }

  void _armBundleIdleTimer() {
    _bundleIdleTimer?.cancel();
    _bundleIdleTimer = Timer(_bundleIdleDuration, () {
      _bundleIdleTimer = null;
      if (_wsClients.isEmpty) _evictAdminBundle();
    });
  }

  void _evictAdminBundle() {
    _adminBundle = null;
    _indexHtml = null;
    _indexGzip = null;
    _staticFiles.clear();
    _staticGzip.clear();
  }

  Future<void> _loadAdminBundle() async {
    // The admin SPA: index.html plus the ES modules and stylesheet under
    // static/. Load it on first use and replace the page's __KSV__ token
    // with a content hash. Static files can be cached forever while the
    // page itself never is.
    final watch = Stopwatch()..start();
    try {
      final files = <String, Uint8List>{};
      final index = await _assetBundle.loadString(
        'assets/remote-ui/index.html',
      );
      final manifest = await AssetManifest.loadFromAssetBundle(_assetBundle);
      const prefix = 'assets/remote-ui/static/';
      final names =
          manifest.listAssets().where((k) => k.startsWith(prefix)).toList()
            ..sort();
      final hashed = BytesBuilder(copy: false)..add(utf8.encode(index));
      for (final key in names) {
        final bytes = (await _assetBundle.load(key)).buffer.asUint8List();
        files[key.substring(prefix.length)] = bytes;
        hashed.add(bytes);
      }
      final compressedCatalogs = await UiStrings.loadCompressedCatalogs(
        _assetBundle,
      );
      for (final entry in compressedCatalogs.entries) {
        hashed.add(utf8.encode(entry.key));
        hashed.add(entry.value);
      }
      final version = md5
          .convert(hashed.takeBytes())
          .toString()
          .substring(0, 12);
      // The page pins main.js by hash, but the imports inside the modules
      // would fetch bare './x.js' URLs that the immutable cache header
      // then keeps forever. Stamp the hash into every import specifier so
      // one changed file re-fetches the whole graph. Include side-effect
      // imports, which minification can leave after removing unused names,
      // and literal dynamic imports.
      final import$ = RegExp(
        r"""((?:from\s*|import\s*(?:\(\s*)?)['"]\./[A-Za-z0-9._-]+\.js)(['"])""",
      );
      for (final entry in files.entries.toList()) {
        if (!entry.key.endsWith('.js')) continue;
        files[entry.key] = utf8.encode(
          utf8
              .decode(entry.value)
              .replaceAllMapped(import$, (m) => "${m[1]}?v=$version${m[2]}"),
        );
      }
      final page = index.replaceAll('__KSV__', version);
      // Off the UI isolate, inflate the catalogs and deflate the static bundle
      // so the kiosk keeps drawing without dropping frames on low-end panels.
      final (catalogsJs, gzipped) = await Isolate.run(() {
        final js = UiStrings.encodeCatalogsJsFromCompressed(compressedCatalogs);
        final all = {...files, 'catalogs.js': js, _indexKey: utf8.encode(page)};
        return (js, _gzipAll(all));
      });
      files['catalogs.js'] = catalogsJs;
      // Publish only the complete bundle so a failed load exposes no partial files.
      _staticFiles.addAll(files);
      _indexHtml = page;
      _indexGzip = gzipped.remove(_indexKey);
      _staticGzip.addAll(gzipped);
      log.debug(
        name,
        'remote-ui bundle loaded (${files.length} files, '
        '${gzipped.length} gzipped, ${watch.elapsedMilliseconds}ms)',
      );
    } catch (e) {
      log.warn(name, 'remote-ui asset missing: $e');
    }
  }

  /// Key the page travels under through the one-shot gzip pass. A slash
  /// keeps it clear of any static file name.
  static const _indexKey = '/index.html';

  /// Gzips every file, keeping only the results that pay for the header:
  /// fonts and images are already compressed and would only grow.
  static Map<String, Uint8List> _gzipAll(Map<String, Uint8List> files) {
    final codec = GZipCodec(level: 9);
    final out = <String, Uint8List>{};
    for (final entry in files.entries) {
      final packed = codec.encode(entry.value);
      if (packed.length * 10 < entry.value.length * 9) {
        out[entry.key] = Uint8List.fromList(packed);
      }
    }
    return out;
  }

  /// Whether the client lists gzip in Accept-Encoding with a nonzero
  /// weight. Every browser does; the check exists for curl -H '' and
  /// clients that name only br or zstd.
  static bool _acceptsGzip(Request request) {
    final header = request.headers['accept-encoding'];
    if (header == null) return false;
    for (final part in header.split(',')) {
      final params = part.split(';').map((s) => s.trim().toLowerCase());
      final coding = params.first;
      if (coding != 'gzip' && coding != '*') continue;
      final q = params
          .skip(1)
          .firstWhere((p) => p.startsWith('q='), orElse: () => 'q=1');
      if ((double.tryParse(q.substring(2)) ?? 0) > 0) return true;
    }
    return false;
  }

  /// One response body for [request]: the gzip when it exists and the
  /// client takes it, the raw bytes otherwise. Both carry `Vary` so a
  /// shared cache keeps the two apart.
  static Response _encoded(
    Request request,
    Object identity,
    Uint8List? gzipped,
    Map<String, String> headers,
  ) {
    final packed = gzipped != null && _acceptsGzip(request);
    return Response.ok(
      packed ? gzipped : identity,
      headers: {
        ...headers,
        'vary': 'accept-encoding',
        if (packed) 'content-encoding': 'gzip',
      },
    );
  }

  Response _index(Request request) =>
      _encoded(request, _indexHtml ?? _placeholderHtml, _indexGzip, const {
        'content-type': 'text/html; charset=utf-8',
        // The page pins its static files by content hash (?v=), so it must
        // never be cached itself: a stale page would pin stale modules.
        'cache-control': 'no-store',
      });

  /// Static files are public like the page itself (the login gate lives in
  /// the page, not around it) and content-addressed via the ?v= hash, so
  /// far-future caching is safe: any change serves under a new URL.
  Response _staticFile(Request request, String name) {
    final bytes = _staticFiles[name];
    if (bytes == null) return Response.notFound('not found');
    const types = {
      'js': 'text/javascript; charset=utf-8',
      'css': 'text/css; charset=utf-8',
      'svg': 'image/svg+xml',
      'png': 'image/png',
      'woff2': 'font/woff2',
    };
    final ext = name.split('.').last;
    return _encoded(request, bytes, _staticGzip[name], {
      'content-type': types[ext] ?? 'application/octet-stream',
      'cache-control': 'public, max-age=31536000, immutable',
    });
  }

  /// The Voice Satellite skin screenshots the device's picker shows, for
  /// the admin's picker. Public like the static files: they are the app's
  /// own pictures. Their URLs carry no content hash, so the browser checks
  /// back each time by ETag: an update that changes a picture shows it
  /// right away instead of a day later.
  Future<Response> _voiceSkin(Request request, String file) async {
    if (!RegExp(r'^[a-z0-9-]+\.webp$').hasMatch(file)) {
      return Response.notFound('not found');
    }
    try {
      final data = await _assetBundle.load('assets/voice_skins/$file');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      final etag = '"${md5.convert(bytes)}"';
      const cache = 'public, no-cache';
      if (request.headers['if-none-match'] == etag) {
        return Response.notModified(
          headers: {'etag': etag, 'cache-control': cache},
        );
      }
      return Response.ok(
        bytes,
        headers: {
          'content-type': 'image/webp',
          'cache-control': cache,
          'etag': etag,
        },
      );
    } catch (_) {
      return Response.notFound('not found');
    }
  }

  static String? _bearerToken(Request request) {
    final header = request.headers['authorization'];
    if (header == null || !header.startsWith('Bearer ')) return null;
    return header.substring(7);
  }

  static Future<Map<String, Object?>?> _body(Request request) async {
    try {
      final text = await request.readAsString();
      final decoded = jsonDecode(text);
      return decoded is Map ? decoded.cast<String, Object?>() : null;
    } catch (_) {
      return null;
    }
  }

  static Response _json(int status, Map<String, Object?> body) => Response(
    status,
    body: jsonEncode(body),
    headers: {'content-type': 'application/json'},
  );

  @override
  Future<void> dispose() async {
    _tlsRestart?.cancel();
    _certificateCheck?.cancel();
    _bundleIdleTimer?.cancel();
    await _syncQueue;
    _statsTimer?.cancel();
    _observations.dispose();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    return _stop();
  }
}

/// Served at `/` until the remote-ui SPA is built and bundled.
const _placeholderHtml = '''
<!doctype html>
<html>
<head><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Kiosk Satellite</title>
<style>
  body { font-family: system-ui, sans-serif; display: grid; place-items: center;
         min-height: 100vh; margin: 0; background: #0f1117; color: #e6e8ee; }
  main { text-align: center; }
  h1 { font-weight: 600; }
  code { background: #1c2030; padding: 2px 6px; border-radius: 4px; }
</style></head>
<body><main>
  <h1>&#128752; Kiosk Satellite</h1>
  <p>The remote admin UI is not built yet.</p>
  <p>The REST API is live &mdash; start with <code>POST /api/login</code>.</p>
</main></body>
</html>
''';
