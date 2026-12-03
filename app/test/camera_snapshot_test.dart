import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/camera/camera_manager.dart';
import 'package:kiosk_satellite/managers/camera/models.dart';
import 'package:kiosk_satellite/managers/home_assistant/home_assistant_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A snapshot while the live stream connects (issue #1663): each camera's
/// snapshot source, the relay that fetches the picture with the
/// credentials the page cannot send, and the page wiring that shows it
/// until the first frame.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('snapshot source', () {
    test('auto follows the camera type', () {
      const ha = CameraSource(
        id: 'a',
        name: 'Door',
        kind: 'ha',
        entityId: 'camera.door',
      );
      expect(ha.snapshotEntity, 'camera.door');
      expect(ha.hasSnapshot, isTrue);

      const go2rtc = CameraSource(
        id: 'b',
        name: 'Yard',
        kind: 'go2rtc',
        serverId: 's',
        streamName: 'yard',
      );
      expect(go2rtc.snapshotEntity, isNull);
      expect(go2rtc.hasSnapshot, isTrue);
      expect(go2rtc.copyWith(missing: true).hasSnapshot, isFalse);

      const whep = CameraSource(
        id: 'c',
        name: 'Street',
        kind: 'whep',
        whepUrl: 'https://example.net/whep',
      );
      expect(whep.hasSnapshot, isFalse);
    });

    test('entity and off override the type', () {
      const go2rtc = CameraSource(
        id: 'b',
        name: 'Doorbell',
        kind: 'go2rtc',
        serverId: 's',
        streamName: 'doorbell',
        snapshotSource: 'entity',
        snapshotEntityId: 'camera.doorbell',
      );
      expect(go2rtc.snapshotEntity, 'camera.doorbell');
      expect(go2rtc.hasSnapshot, isTrue);

      const whep = CameraSource(
        id: 'c',
        name: 'Street',
        kind: 'whep',
        whepUrl: 'https://example.net/whep',
        snapshotSource: 'entity',
        snapshotEntityId: 'camera.street',
      );
      expect(whep.hasSnapshot, isTrue);

      const off = CameraSource(
        id: 'a',
        name: 'Door',
        kind: 'ha',
        entityId: 'camera.door',
        snapshotSource: 'off',
      );
      expect(off.hasSnapshot, isFalse);
    });

    test('round trips and leaves the default out of the config', () {
      const plain = CameraSource(
        id: 'a',
        name: 'Door',
        kind: 'ha',
        entityId: 'camera.door',
      );
      expect(plain.toJson().containsKey('snapshotSource'), isFalse);
      expect(plain.toJson().containsKey('snapshotEntityId'), isFalse);

      const picked = CameraSource(
        id: 'b',
        name: 'Doorbell',
        kind: 'go2rtc',
        serverId: 's',
        streamName: 'doorbell',
        snapshotSource: 'entity',
        snapshotEntityId: 'camera.doorbell',
      );
      final decoded = CameraSource.fromJson(
        jsonDecode(jsonEncode(picked.toJson())) as Map,
      );
      expect(decoded.snapshotSource, 'entity');
      expect(decoded.snapshotEntityId, 'camera.doorbell');

      // An unknown value from a hand-edited config falls back to auto.
      final odd = CameraSource.fromJson({
        'id': 'x',
        'name': 'X',
        'kind': 'ha',
        'entityId': 'camera.x',
        'snapshotSource': 'sometimes',
      });
      expect(odd.snapshotSource, 'auto');
    });

    test('url takes an http(s) picture on any camera type (#1697)', () {
      const whep = CameraSource(
        id: 'c',
        name: 'Street',
        kind: 'whep',
        whepUrl: 'https://example.net/whep',
        snapshotSource: 'url',
        snapshotUrl: 'http://frigate:5000/api/street/latest.webp?height=480',
      );
      expect(whep.hasSnapshot, isTrue);
      expect(whep.snapshotEntity, isNull);
      expect(whep.snapshotUri?.path, '/api/street/latest.webp');

      final decoded = CameraSource.fromJson(
        jsonDecode(jsonEncode(whep.toJson())) as Map,
      );
      expect(decoded.snapshotSource, 'url');
      expect(decoded.snapshotUrl, whep.snapshotUrl);

      // A URL left behind by another source is neither used nor saved.
      final entity = whep.copyWith(
        snapshotSource: 'entity',
        snapshotEntityId: 'camera.street',
      );
      expect(entity.snapshotUri, isNull);
      expect(entity.toJson().containsKey('snapshotUrl'), isFalse);

      for (final bad in ['', 'frigate/latest.webp', 'ftp://frigate/a.jpg']) {
        expect(
          whep.copyWith(snapshotUrl: bad).hasSnapshot,
          isFalse,
          reason: bad,
        );
      }
    });
  });

  test('cameraPutSource validates and keeps the snapshot source', () async {
    const config = CameraConfiguration(
      servers: [
        CameraServer(id: 'server', name: 'Local', baseUrl: 'http://go2rtc'),
      ],
    );
    SharedPreferences.setMockInitialValues({
      'ks.camera.config': config.encode(),
    });
    final bus = EventBus();
    final logger = Logger();
    final commands = CommandRegistry(logger);
    final settings = SettingsManager(bus, commands, logger);
    await settings.init();
    final cameras = CameraManager(
      bus,
      commands,
      logger,
      settings,
      HomeAssistantManager(bus, commands, logger, settings),
    );
    await cameras.init();
    addTearDown(cameras.dispose);

    final base = {
      'name': 'Doorbell',
      'kind': 'go2rtc',
      'serverId': 'server',
      'streamName': 'doorbell',
    };
    final unknown = await commands.execute('cameraPutSource', {
      ...base,
      'snapshotSource': 'sometimes',
    });
    expect(unknown.ok, isFalse);
    final noEntity = await commands.execute('cameraPutSource', {
      ...base,
      'snapshotSource': 'entity',
      'snapshotEntityId': 'light.porch',
    });
    expect(noEntity.ok, isFalse);

    final put = await commands.execute('cameraPutSource', {
      ...base,
      'snapshotSource': 'entity',
      'snapshotEntityId': 'camera.doorbell',
    });
    expect(put.ok, isTrue, reason: put.error);
    final id = '${(put.data as Map)['id']}';
    expect(cameras.config.cameras.single.snapshotEntity, 'camera.doorbell');

    // An edit that does not mention the snapshot keeps it.
    final rename = await commands.execute('cameraPutSource', {
      'id': id,
      'name': 'Front door',
    });
    expect(rename.ok, isTrue, reason: rename.error);
    expect(cameras.config.cameras.single.snapshotSource, 'entity');
    expect(cameras.config.cameras.single.snapshotEntityId, 'camera.doorbell');

    // Leaving entity drops the picked camera.
    final off = await commands.execute('cameraPutSource', {
      'id': id,
      'name': 'Front door',
      'snapshotSource': 'off',
    });
    expect(off.ok, isTrue, reason: off.error);
    expect(cameras.config.cameras.single.snapshotEntityId, isNull);
    expect(cameras.config.cameras.single.hasSnapshot, isFalse);

    // A URL source needs an http(s) URL.
    for (final bad in ['', 'frigate/latest.webp', 'ftp://frigate/a.jpg']) {
      final result = await commands.execute('cameraPutSource', {
        'id': id,
        'name': 'Front door',
        'snapshotSource': 'url',
        'snapshotUrl': bad,
      });
      expect(result.ok, isFalse, reason: bad);
      expect(result.error, 'valid snapshot URL required');
    }
    final url = await commands.execute('cameraPutSource', {
      'id': id,
      'name': 'Front door',
      'snapshotSource': 'url',
      'snapshotUrl': ' http://frigate:5000/api/door/latest.webp ',
    });
    expect(url.ok, isTrue, reason: url.error);
    expect(
      cameras.config.cameras.single.snapshotUrl,
      'http://frigate:5000/api/door/latest.webp',
    );
    expect(cameras.config.cameras.single.hasSnapshot, isTrue);

    // Leaving url drops the URL.
    final auto = await commands.execute('cameraPutSource', {
      'id': id,
      'name': 'Front door',
      'snapshotSource': 'auto',
    });
    expect(auto.ok, isTrue, reason: auto.error);
    expect(cameras.config.cameras.single.snapshotUrl, isNull);

    // The URL can carry a login, so the command log leaves it out.
    final command = commands.all.singleWhere(
      (c) => c.name == 'cameraPutSource',
    );
    expect(command.secretParams, contains('snapshotUrl'));
  });

  test('the relay fetches each source with its credentials, once', () async {
    HttpOverrides.global = _RealHttpOverrides();
    addTearDown(() => HttpOverrides.global = null);
    // One fake upstream for both: Go2RTC's frame.jpeg and Home Assistant's
    // camera proxy. Records what each request carried.
    final seen = <String, String?>{};
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    upstream.listen((request) async {
      final response = request.response;
      var key = request.uri.path == '/api/frame.jpeg'
          ? 'go2rtc:${request.uri.queryParameters['src']}'
          : request.uri.path;
      seen[key] = request.headers.value(HttpHeaders.authorizationHeader);
      if (request.uri.path == '/api/frame.jpeg' ||
          request.uri.path == '/api/camera_proxy/camera.doorbell') {
        response.headers.contentType = ContentType('image', 'jpeg');
        response.add(const [0xff, 0xd8, 1, 2, 3, 0xff, 0xd9]);
      } else if (request.uri.path == '/api/street/latest.webp') {
        key = 'url:${request.uri.query}';
        seen[key] = request.headers.value(HttpHeaders.authorizationHeader);
        response.headers.contentType = ContentType('image', 'webp');
        response.add(const [0x52, 0x49, 0x46, 0x46]);
      } else if (request.uri.path == '/api/camera_proxy/camera.broken') {
        // A camera that answers with an error page, not a picture.
        response.headers.contentType = ContentType.html;
        response.write('<html>500</html>');
      } else {
        response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    });
    final base = 'http://127.0.0.1:${upstream.port}';

    final config = CameraConfiguration(
      servers: [
        CameraServer(
          id: 'server',
          name: 'Local',
          baseUrl: base,
          username: 'user',
          password: 'secret',
        ),
      ],
      cameras: [
        const CameraSource(
          id: 'yard',
          name: 'Yard',
          kind: 'go2rtc',
          serverId: 'server',
          streamName: 'yard_sub',
          fullscreenStreamName: 'yard_main',
        ),
        const CameraSource(
          id: 'doorbell',
          name: 'Doorbell',
          kind: 'go2rtc',
          serverId: 'server',
          streamName: 'doorbell',
          snapshotSource: 'entity',
          snapshotEntityId: 'camera.doorbell',
        ),
        const CameraSource(
          id: 'broken',
          name: 'Broken',
          kind: 'ha',
          entityId: 'camera.broken',
        ),
        const CameraSource(
          id: 'street',
          name: 'Street',
          kind: 'whep',
          whepUrl: 'https://example.net/whep',
        ),
        // A custom picture URL (#1697), one with a login in it.
        CameraSource(
          id: 'street-url',
          name: 'Street',
          kind: 'whep',
          whepUrl: 'https://example.net/whep',
          snapshotSource: 'url',
          snapshotUrl: '$base/api/street/latest.webp?height=480',
        ),
        CameraSource(
          id: 'street-login',
          name: 'Street',
          kind: 'whep',
          whepUrl: 'https://example.net/whep',
          snapshotSource: 'url',
          snapshotUrl:
              'http://viewer:p%40ss@127.0.0.1:${upstream.port}'
              '/api/street/latest.webp?login=1',
        ),
      ],
    );
    SharedPreferences.setMockInitialValues({
      'ks.camera.config': config.encode(),
    });
    final bus = EventBus();
    final logger = Logger();
    final commands = CommandRegistry(logger);
    final settings = SettingsManager(bus, commands, logger);
    await settings.init();
    final ha = _FakeHaManager(bus, commands, logger, settings, base);
    final cameras = CameraManager(bus, commands, logger, settings, ha);
    await cameras.init();
    addTearDown(cameras.dispose);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    Future<({int status, List<int> bytes, String? type})> fetch(
      Map<String, Object?> endpoint,
    ) async {
      expect(endpoint['ok'], isTrue, reason: '${endpoint['error']}');
      final response = await (await client.getUrl(
        Uri.parse('${endpoint['url']}'),
      )).close();
      final bytes = await response.fold<List<int>>(
        [],
        (all, chunk) => all..addAll(chunk),
      );
      return (
        status: response.statusCode,
        bytes: bytes,
        type: response.headers.contentType?.mimeType,
      );
    }

    // Go2RTC: frame.jpeg of the camera's stream, with the server login.
    final yard = await cameras.snapshotEndpoint(cameraId: 'yard');
    final yardPicture = await fetch(yard);
    expect(yardPicture.status, HttpStatus.ok);
    expect(yardPicture.type, 'image/jpeg');
    expect(yardPicture.bytes, const [0xff, 0xd8, 1, 2, 3, 0xff, 0xd9]);
    expect(
      seen['go2rtc:yard_sub'],
      'Basic ${base64Encode(utf8.encode('user:secret'))}',
    );

    // A token is single use.
    final replay = await (await client.getUrl(
      Uri.parse('${yard['url']}'),
    )).close();
    expect(replay.statusCode, HttpStatus.notFound);
    await replay.drain<void>();

    // Focused, the picture comes from the fullscreen stream.
    await fetch(
      await cameras.snapshotEndpoint(cameraId: 'yard', fullscreen: true),
    );
    expect(seen.containsKey('go2rtc:yard_main'), isTrue);

    // A Go2RTC camera with a Home Assistant camera picked: the camera
    // proxy, with the Home Assistant token.
    final doorbell = await fetch(
      await cameras.snapshotEndpoint(cameraId: 'doorbell'),
    );
    expect(doorbell.status, HttpStatus.ok);
    expect(seen['/api/camera_proxy/camera.doorbell'], 'Bearer ha-token');
    expect(seen.containsKey('go2rtc:doorbell'), isFalse);

    // Anything but a picture is not passed on to the tile.
    final broken = await fetch(
      await cameras.snapshotEndpoint(cameraId: 'broken'),
    );
    expect(broken.status, HttpStatus.badGateway);

    // WHEP has no picture of its own.
    final street = await cameras.snapshotEndpoint(cameraId: 'street');
    expect(street['ok'], isFalse);

    // A snapshot URL is fetched as given and a WebP passes through.
    final custom = await fetch(
      await cameras.snapshotEndpoint(cameraId: 'street-url'),
    );
    expect(custom.status, HttpStatus.ok);
    expect(custom.type, 'image/webp');
    expect(seen.containsKey('url:height=480'), isTrue);
    expect(seen['url:height=480'], isNull);

    // A login in the URL goes as Basic auth.
    await fetch(await cameras.snapshotEndpoint(cameraId: 'street-login'));
    expect(
      seen['url:login=1'],
      'Basic ${base64Encode(utf8.encode('viewer:p@ss'))}',
    );
  });

  group('wiring', () {
    final page = File('assets/camera-view/camera-view.js').readAsStringSync();

    test('the setting is registered and on by default', () {
      expect(defs.cameraSnapshotWhileConnecting.defaultValue, isTrue);
      expect(defs.cameraSnapshotWhileConnecting.category, 'Cameras');
      expect(defs.allSettings, contains(defs.cameraSnapshotWhileConnecting));
    });

    test('the overlay tells the page which cameras have a snapshot', () {
      final overlay = File(
        'lib/ui/camera_view_overlay.dart',
      ).readAsStringSync();
      expect(overlay, contains('defs.cameraSnapshotWhileConnecting'));
      expect(overlay, contains("'snapshot': snapshots && camera.hasSnapshot"));
      expect(overlay, contains("handlerName: 'cameraSnapshot'"));
      expect(page, contains("camera.snapshot !== true"));
    });

    test('the page shows it at start and on reconnect, and drops it at the '
        'first frame of every transport', () {
      String body(String pattern) =>
          RegExp(pattern, dotAll: true).firstMatch(page)?.group(1) ?? '';
      expect(
        body(r'async function start\(.*?\) \{(.*?)const markLive'),
        contains('showSnapshot(cameraId, session);'),
      );
      expect(
        body(r'const retry = \(message, switchMode\) => \{(.*?)\n  \};'),
        contains('showSnapshot(cameraId, session);'),
      );
      expect(
        body(r'function stop\(cameraId\) \{(.*?)\n\}'),
        contains('hideSnapshot(session);'),
      );
      // WebRTC, MSE and HLS through the video element and their own ready
      // points, MJPEG through its first decoded frame.
      expect(
        body(r'const videoReady = \(startup\) => \{(.*?)\n  \};'),
        contains('markLive();'),
      );
      expect(page, contains("video.addEventListener('playing', shown);"));
      expect(
        body(r'if \(img\.naturalWidth > 0\) \{(.*?)\n      \}'),
        contains('markLive();'),
      );
      expect(body(r'if \(decoding\) \{(.*?)return;'), contains('markLive();'));
    });

    test('a snapshot never comes back over a live stream', () {
      final show = RegExp(
        r'function showSnapshot\(cameraId, session\) \{(.*?)\n\}',
        dotAll: true,
      ).firstMatch(page)?.group(1);
      expect(show, isNotNull);
      expect(show, contains('session.live) return;'));
      expect(
        show,
        contains('!session.live && session.snapshotFetch === fetchId'),
      );
    });

    test('both editors offer the snapshot source', () {
      final device = File('lib/ui/camera_settings.dart').readAsStringSync();
      expect(device, contains("'snapshotSource': shownSnapshot()"));
      expect(device, contains('defs.cameraSnapshotWhileConnecting'));
      final remote = File('remote-ui/static/cameras.js').readAsStringSync();
      expect(remote, contains('snapshotSource: shownSnapshot()'));
      // From a URL with its Snapshot URL field (#1697).
      expect(device, contains("value: 'url'"));
      expect(device, contains("'snapshotUrl': snapshotUrl.text"));
      expect(
        remote,
        contains("{ value: 'url', label: cameraStreamsText('From a URL') }"),
      );
      expect(remote, contains('snapshotUrl: snapshotUrl.input.value'));
      final keys = RegExp(
        r'const playbackKeys = \[(.*?)\];',
        dotAll: true,
      ).firstMatch(remote)?.group(1);
      expect(keys, contains("'camera.snapshot_while_connecting'"));
      // In the same place as on the device: after Prefer HLS.
      expect(
        keys!.indexOf("'camera.snapshot_while_connecting'"),
        greaterThan(keys.indexOf("'camera.prefer_hls'")),
      );
      expect(
        keys.indexOf("'camera.snapshot_while_connecting'"),
        lessThan(keys.indexOf("'camera.single_audio'")),
      );
    });
  });
}

class _RealHttpOverrides extends HttpOverrides {}

class _FakeHaManager extends HomeAssistantManager {
  _FakeHaManager(
    super.bus,
    super.commands,
    super.log,
    super.settings,
    this.base,
  );

  final String base;

  @override
  ({Uri uri, String token})? cameraSnapshotTarget(String entityId) =>
      (uri: Uri.parse('$base/api/camera_proxy/$entityId'), token: 'ha-token');
}
