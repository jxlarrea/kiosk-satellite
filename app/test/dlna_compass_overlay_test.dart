import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/managers/camera/kiosk_cameras.dart';
import 'package:kiosk_satellite/managers/dlna/dlna_manager.dart';
import 'package:kiosk_satellite/managers/js_api/js_api_manager.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/ui/camera_player/native_camera_player.dart';
import 'package:kiosk_satellite/ui/dlna_media_overlay.dart';
import 'package:kiosk_satellite/ui/kiosk_screen.dart';
import 'package:kiosk_satellite/ui/native_dashboard/native_dashboard_overlay.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart' show VideoPlayer;
// The platform interface belongs to the video_player dependency.
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _FakeVideoPlatform extends VideoPlayerPlatform {
  int _nextId = 100;
  final Map<int, StreamController<VideoEvent>> _events = {};
  final Map<int, String> activeUris = {};

  @override
  Future<void> init() async {}

  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    final id = ++_nextId;
    activeUris[id] = options.dataSource.uri ?? '';
    late final StreamController<VideoEvent> controller;
    controller = StreamController<VideoEvent>.broadcast(
      onListen: () {
        scheduleMicrotask(() {
          if (!controller.isClosed) {
            controller.add(
              VideoEvent(
                eventType: VideoEventType.initialized,
                duration: const Duration(minutes: 90),
                size: const Size(1920, 1080),
              ),
            );
          }
        });
      },
    );
    _events[id] = controller;
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) =>
      _events[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async {
    activeUris.remove(playerId);
    await _events.remove(playerId)?.close();
  }

  @override
  Future<void> play(int playerId) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {}

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      Texture(textureId: options.playerId);
}

class _FakeWebRtcPlatform {
  int _nextTexture = 0;
  int _nextPc = 0;
  final Set<int> activeRenderers = {};
  final Set<String> activePeers = {};
  final List<MethodChannel> _eventChannels = [];
  final Set<String> _listening = {};

  static const _method = MethodChannel('FlutterWebRTC.Method');

  static const _parameters = {
    'transactionId': '',
    'encodings': <Object?>[],
    'headerExtensions': <Object?>[],
    'codecs': <Object?>[],
    'rtcp': {'cname': '', 'reducedSize': false},
  };

  void _mockSyncMethod(
    TestDefaultBinaryMessenger messenger,
    String channel,
    Object? Function(MethodCall call) handler,
  ) {
    const codec = StandardMethodCodec();
    messenger.setMockMessageHandler(channel, (data) {
      final call = codec.decodeMethodCall(data);
      return SynchronousFuture(codec.encodeSuccessEnvelope(handler(call)));
    });
  }

  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    _eventChannels.add(const MethodChannel('FlutterWebRTC.Event'));
    _mockSyncMethod(messenger, 'FlutterWebRTC.Event', (_) => null);
    _mockSyncMethod(messenger, _method.name, (call) {
      final args = call.arguments is Map ? call.arguments as Map : const {};
      switch (call.method) {
        case 'initialize':
          return null;
        case 'createVideoRenderer':
          final id = ++_nextTexture;
          activeRenderers.add(id);
          final texChannel = 'FlutterWebRTC/Texture$id';
          _eventChannels.add(MethodChannel(texChannel));
          _mockSyncMethod(messenger, texChannel, (c) {
            if (c.method == 'listen') _listening.add(texChannel);
            if (c.method == 'cancel') _listening.remove(texChannel);
            return null;
          });
          return {'textureId': id};
        case 'videoRendererDispose':
          activeRenderers.remove(args['textureId']);
          return null;
        case 'videoRendererSetSrcObject':
          return null;
        case 'createPeerConnection':
          final pcId = 'pc${++_nextPc}';
          activePeers.add(pcId);
          final pcChannel = 'FlutterWebRTC/peerConnectionEvent$pcId';
          _eventChannels.add(MethodChannel(pcChannel));
          _mockSyncMethod(messenger, pcChannel, (c) {
            if (c.method == 'listen') _listening.add(pcChannel);
            if (c.method == 'cancel') _listening.remove(pcChannel);
            return null;
          });
          return {'peerConnectionId': pcId};
        case 'peerConnectionClose':
          return null;
        case 'peerConnectionDispose':
          activePeers.remove('${args['peerConnectionId']}');
          return null;
        case 'addTransceiver':
          final kind = args['mediaType'] as String;
          return {
            'transceiverId': 'transceiver-$kind',
            'direction': 'recvonly',
            'mid': '0',
            'sender': {
              'senderId': 'sender-$kind',
              'track': <Object?, Object?>{},
              'rtpParameters': _parameters,
              'ownsTrack': false,
            },
            'receiver': {
              'receiverId': 'receiver-$kind',
              'track': {
                'id': kind,
                'label': kind,
                'kind': kind,
                'enabled': true,
              },
              'rtpParameters': _parameters,
            },
          };
        case 'createOffer' || 'getLocalDescription':
          return {'sdp': 'v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 96\r\n', 'type': 'offer'};
        case 'setLocalDescription':
          final pcId = '${args['peerConnectionId']}';
          final pcChannel = 'FlutterWebRTC/peerConnectionEvent$pcId';
          Timer(const Duration(milliseconds: 20), () {
            if (!_listening.contains(pcChannel)) return;
            for (final kind in const ['host', 'srflx']) {
              messenger.handlePlatformMessage(
                pcChannel,
                const StandardMethodCodec().encodeSuccessEnvelope({
                  'event': 'onCandidate',
                  'candidate': {
                    'candidate':
                        'candidate:1 1 udp 1 192.0.2.1 50000 typ $kind',
                    'sdpMid': '0',
                    'sdpMLineIndex': 0,
                  },
                }),
                (_) {},
              );
            }
          });
          return null;
        case 'setRemoteDescription':
          final pcId = '${args['peerConnectionId']}';
          final pcChannel = 'FlutterWebRTC/peerConnectionEvent$pcId';
          final texId = _nextTexture;
          final texChannel = 'FlutterWebRTC/Texture$texId';
          scheduleMicrotask(() {
            if (_listening.contains(pcChannel)) {
              messenger.handlePlatformMessage(
                pcChannel,
                const StandardMethodCodec().encodeSuccessEnvelope({
                  'event': 'onTrack',
                  'track': {
                    'id': 'video',
                    'label': 'video',
                    'kind': 'video',
                    'enabled': true,
                  },
                  'streams': [
                    {
                      'streamId': 'stream-1',
                      'ownerTag': pcId,
                      'audioTracks': <Object?>[],
                      'videoTracks': [
                        {
                          'id': 'video',
                          'label': 'video',
                          'kind': 'video',
                          'enabled': true,
                        },
                      ],
                    },
                  ],
                  'transceiver': {
                    'transceiverId': 'transceiver-video',
                    'direction': 'recvonly',
                    'mid': '0',
                  },
                  'receiver': {
                    'receiverId': 'receiver-video',
                    'track': {
                      'id': 'video',
                      'label': 'video',
                      'kind': 'video',
                      'enabled': true,
                    },
                    'rtpParameters': _parameters,
                  },
                }),
                (_) {},
              );
            }
            if (_listening.contains(texChannel)) {
              messenger.handlePlatformMessage(
                texChannel,
                const StandardMethodCodec().encodeSuccessEnvelope({
                  'event': 'didTextureChangeVideoSize',
                  'id': texId,
                  'width': 1280.0,
                  'height': 720.0,
                }),
                (_) {},
              );
              messenger.handlePlatformMessage(
                texChannel,
                const StandardMethodCodec().encodeSuccessEnvelope({
                  'event': 'didFirstFrameRendered',
                  'id': texId,
                }),
                (_) {},
              );
            }
          });
          return null;
        case 'getStats':
          return {'stats': <Object?>[]};
      }
      return null;
    });
  }

  void remove() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in _eventChannels) {
      messenger.setMockMessageHandler(channel.name, null);
    }
    _listening.clear();
    messenger.setMockMessageHandler(_method.name, null);
  }
}

class _FakeKioskCameras implements KioskCameras {
  @override
  List<({String id, String name})> get list => const [
    (id: 'cam1', name: 'Kitchen Cam'),
  ];

  @override
  String? sourceOf(String id) => 'ha:camera.kitchen';

  @override
  List<String> transports(String id) => const ['webrtc'];

  @override
  Future<Map<String, Object?>?> rtcConfig(String id) async => null;

  @override
  Future<({String answer, Future<void> Function() close})> offer(
    String id,
    String offer,
    void Function(Map<String, Object?> candidate) onCandidate, {
    bool fullscreen = false,
  }) async => (
    answer: 'v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 96\r\na=sendonly\r\n',
    close: () async {},
  );

  @override
  Future<String?> hlsUrl(String id) async => null;

  @override
  Future<String?> go2rtcHlsUrl(String id, {bool fullscreen = false}) async =>
      null;

  @override
  void releaseGo2rtcHls(String url) {}

  @override
  CameraMjpegTarget? mjpegTarget(String id, {bool fullscreen = false}) => null;

  @override
  Future<String?> snapshotUrl(String id, {bool fullscreen = false}) async =>
      null;

  @override
  bool get allowH265 => true;
}

NativeDashboard _dashboardWithWebRtcCard() => NativeDashboard.fromJson({
  'schema': 1,
  'id': 'kitchen',
  'path': 'kitchen',
  'title': 'Kitchen',
  'views': [
    {
      'path': 'main',
      'title': 'Main',
      'sections': [
        {
          'cards': [
            {
              'type': 'picture-entity',
              'camera': 'cam1',
              'camera_view': 'live',
              'name': 'Kitchen Cam',
            },
            {
              'type': 'popup',
              'hash': '#lights',
              'title': 'Kitchen Lights',
              'cards': [
                {'type': 'heading', 'heading': 'Popup Body'},
              ],
            },
          ],
        },
      ],
    },
  ],
});

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  late VideoPlayerPlatform originalVideo;
  late _FakeVideoPlatform video;
  late _FakeWebRtcPlatform webrtc;
  late Completer<bool> activityAttached;

  setUpAll(() async {
    final font = FontLoader('Rubik')
      ..addFont(rootBundle.load('assets/fonts/Rubik.ttf'));
    await font.load();
  });

  setUp(() {
    originalVideo = VideoPlayerPlatform.instance;
    video = _FakeVideoPlatform();
    VideoPlayerPlatform.instance = video;
    webrtc = _FakeWebRtcPlatform();
    activityAttached = Completer<bool>();
  });

  tearDown(() {
    VideoPlayerPlatform.instance = originalVideo;
    webrtc.remove();
    for (final channel in const [
      MethodChannel('kiosk_satellite/background'),
      MethodChannel('kiosk_satellite/lock'),
      MethodChannel('kiosk_satellite/device_details'),
    ]) {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    }
  });

  void installMocks() {
    webrtc.install();
    for (final channel in const [
      MethodChannel('kiosk_satellite/background'),
      MethodChannel('kiosk_satellite/lock'),
      MethodChannel('kiosk_satellite/device_details'),
    ]) {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'isActivityAttached') return activityAttached.future;
        if (call.method == 'platformVideoFirst') return false;
        return null;
      });
    }
  }

  Future<void> flushChannels(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    await tester.pump();
  }

  Future<void> shutDown(
    WidgetTester tester,
    AppContainer c, {
    bool browser = false,
    bool camera = false,
  }) async {
    await tester.pumpWidget(const SizedBox.shrink());
    if (!activityAttached.isCompleted) activityAttached.complete(true);
    await tester.pump(const Duration(seconds: 6));
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
      await c.nativeDashboards.dispose();
      if (camera) await c.camera.dispose();
      if (browser) await c.browser.dispose();
      await c.settings.dispose();
      await c.bus.dispose();
      await c.log.dispose();
    });
  }

  testWidgets(
    'DLNA video covers a Compass native dashboard, stops its WebRTC card and '
    'dismisses on tap or back (issue #1957)',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      installMocks();

      SharedPreferences.setMockInitialValues({
        'ks.nav.style': 'compass',
        'ks.nav.compass_layout': jsonEncode({
          'center': {'kind': 'native_dashboard', 'path': 'kitchen'},
        }),
      });
      final c = AppContainer();
      await c.settings.init();
      c.device.appVersion = 'test';
      c.jsApi = JsApiManager(c.bus, c.commands, c.log, c.device.appVersion);
      final dashboard = _dashboardWithWebRtcCard();
      c.nativeDashboards.dashboards.value = {'kitchen': dashboard};
      c.nativeDashboards.cameras = _FakeKioskCameras();

      var closed = false;
      addTearDown(() async {
        if (!closed) await shutDown(tester, c);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: appSupportedLocales,
          navigatorObservers: [kioskRouteObserver],
          home: KioskScreen(container: c),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));

      // Native dashboard and its live WebRTC camera card are showing onstage.
      expect(find.byType(NativeDashboardScreen), findsOneWidget);
      expect(webrtc.activeRenderers, hasLength(1));
      expect(webrtc.activePeers, hasLength(1));

      // Open a native dashboard popup too: DLNA must cover and preserve it.
      c.nativeDashboards.popup.value = dashboard.views.first.sections.first
          .cards[1];
      await tester.pump();
      expect(find.text('Popup Body'), findsOneWidget);

      // Push a DLNA movie, as Home Assistant's dlna_dmr does.
      c.dlna.media.value = const DlnaMedia(
        uri: 'http://jellyfin.local/movie.mkv',
        kind: 'video',
        metadata: '',
        title: 'Movie Night',
      );
      c.dlna.transportState.value = 'PLAYING';
      await flushChannels(tester);

      // Dashboard and popup are hidden offstage and the WebRTC card released
      // its renderer so it cannot fight the DLNA video surface.
      expect(find.byType(NativeDashboardScreen), findsNothing);
      expect(find.text('Popup Body'), findsNothing);
      expect(webrtc.activeRenderers, isEmpty);
      expect(webrtc.activePeers, isEmpty);
      expect(
        find.descendant(
          of: find.byType(DlnaMediaOverlay),
          matching: find.byType(VideoPlayer),
        ),
        findsOneWidget,
      );
      expect(video.activeUris.values, ['http://jellyfin.local/movie.mkv']);

      // Back stops DLNA without closing the hidden popup behind it.
      c.bus.publish(const KioskBackPressed());
      await flushChannels(tester);

      expect(c.dlna.media.value, isNull);
      expect(c.dlna.transportState.value, 'STOPPED');
      expect(video.activeUris, isEmpty);
      expect(find.byType(NativeDashboardScreen), findsOneWidget);
      expect(find.text('Popup Body'), findsOneWidget);
      expect(webrtc.activeRenderers, hasLength(1));

      // Close the popup, push DLNA video again and tap the screen to stop it.
      c.nativeDashboards.closePopup();
      c.dlna.media.value = const DlnaMedia(
        uri: 'http://jellyfin.local/movie2.mkv',
        kind: 'video',
        metadata: '',
      );
      c.dlna.transportState.value = 'PLAYING';
      await flushChannels(tester);

      expect(find.byType(NativeDashboardScreen), findsNothing);
      expect(webrtc.activeRenderers, isEmpty);

      await tester.tapAt(const Offset(640, 400));
      await flushChannels(tester);

      expect(c.dlna.media.value, isNull);
      expect(c.dlna.transportState.value, 'STOPPED');
      expect(find.byType(NativeDashboardScreen), findsOneWidget);
      expect(webrtc.activeRenderers, hasLength(1));

      closed = true;
      await shutDown(tester, c);
    },
  );

  testWidgets(
    'DLNA video hides a Classic native start dashboard and stops its WebRTC card',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      installMocks();

      SharedPreferences.setMockInitialValues({
        'ks.nav.style': 'classic',
        'ks.browser.start_url': 'ks://dashboard/kitchen',
      });
      final c = AppContainer();
      await c.settings.init();
      await c.browser.init();
      c.device.appVersion = 'test';
      c.jsApi = JsApiManager(c.bus, c.commands, c.log, c.device.appVersion);
      final dashboard = _dashboardWithWebRtcCard();
      c.nativeDashboards.dashboards.value = {'kitchen': dashboard};
      c.nativeDashboards.home.value = dashboard;
      c.nativeDashboards.cameras = _FakeKioskCameras();
      c.browser.pageNeeded.value = false;

      var closed = false;
      addTearDown(() async {
        if (!closed) await shutDown(tester, c, browser: true);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: appSupportedLocales,
          navigatorObservers: [kioskRouteObserver],
          home: KioskScreen(container: c),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(NativeDashboardScreen), findsOneWidget);
      expect(webrtc.activeRenderers, hasLength(1));

      c.dlna.media.value = const DlnaMedia(
        uri: 'http://jellyfin.local/movie.mkv',
        kind: 'video',
        metadata: '',
      );
      c.dlna.transportState.value = 'PLAYING';
      await flushChannels(tester);

      expect(find.byType(NativeDashboardScreen), findsNothing);
      expect(webrtc.activeRenderers, isEmpty);
      expect(video.activeUris.values, ['http://jellyfin.local/movie.mkv']);

      await tester.tapAt(const Offset(640, 400));
      await flushChannels(tester);

      expect(c.dlna.media.value, isNull);
      expect(find.byType(NativeDashboardScreen), findsOneWidget);
      expect(webrtc.activeRenderers, hasLength(1));

      closed = true;
      await shutDown(tester, c, browser: true);
    },
  );

  testWidgets(
    'DLNA video covers a Compass camera view while an opened doorbell camera '
    'view stays on top',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      installMocks();

      SharedPreferences.setMockInitialValues({
        'ks.nav.style': 'compass',
        'ks.camera.auto_dismiss_seconds': 0,
        'ks.camera.config': jsonEncode({
          'version': 1,
          'servers': [],
          'cameras': [
            {
              'id': 'cam_patio',
              'name': 'Patio',
              'kind': 'ha',
              'entityId': 'camera.patio',
            },
            {
              'id': 'cam_door',
              'name': 'Front Door',
              'kind': 'ha',
              'entityId': 'camera.front_door',
            },
          ],
          'views': [
            {
              'id': 'patio',
              'name': 'Patio View',
              'cameraIds': ['cam_patio'],
            },
            {
              'id': 'doorbell',
              'name': 'Doorbell View',
              'cameraIds': ['cam_door'],
            },
          ],
        }),
        'ks.nav.compass_layout': jsonEncode({
          'center': {'kind': 'camera', 'id': 'patio'},
        }),
      });
      final c = AppContainer();
      await c.settings.init();
      await c.camera.init();
      c.camera.behindAnotherApp = () async => false;
      c.device.appVersion = 'test';
      c.jsApi = JsApiManager(c.bus, c.commands, c.log, c.device.appVersion);

      var closed = false;
      addTearDown(() async {
        if (!closed) await shutDown(tester, c, camera: true);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: appSupportedLocales,
          navigatorObservers: [kioskRouteObserver],
          home: KioskScreen(container: c),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      expect(c.camera.activeViewId.value, 'patio');
      expect(c.camera.showingCompassView, isTrue);
      expect(find.byType(NativeCameraPlayer), findsOneWidget);

      // DLNA video covers the Compass camera view and puts it offstage.
      c.dlna.media.value = const DlnaMedia(
        uri: 'http://jellyfin.local/movie.mkv',
        kind: 'video',
        metadata: '',
      );
      c.dlna.transportState.value = 'PLAYING';
      await flushChannels(tester);

      expect(find.byType(NativeCameraPlayer), findsNothing);
      expect(
        find.descendant(
          of: find.byType(DlnaMediaOverlay),
          matching: find.byType(VideoPlayer),
        ),
        findsOneWidget,
      );

      // Opening a non-Compass camera view (such as a doorbell) stays on top of
      // DLNA and hides DlnaMediaOverlay offstage while keeping its player warm.
      await c.camera.showView('doorbell');
      await tester.pump(const Duration(milliseconds: 400));

      expect(c.camera.activeViewId.value, 'doorbell');
      expect(c.camera.showingCompassView, isFalse);
      expect(c.camera.viewCovers.value, isTrue);
      expect(find.byType(NativeCameraPlayer), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(DlnaMediaOverlay),
          matching: find.byType(VideoPlayer),
        ),
        findsNothing,
      );
      expect(video.activeUris.values, ['http://jellyfin.local/movie.mkv']);

      // Back closes the doorbell camera view first, uncovering DLNA video.
      c.bus.publish(const KioskBackPressed());
      await tester.pump(const Duration(milliseconds: 400));

      expect(c.camera.showingCompassView, isTrue);
      expect(c.dlna.media.value, isNotNull);
      expect(
        find.descendant(
          of: find.byType(DlnaMediaOverlay),
          matching: find.byType(VideoPlayer),
        ),
        findsOneWidget,
      );

      // A second Back (past KioskScreen's 200 ms echo guard) stops DLNA and
      // uncovers the Compass camera view.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 220)),
      );
      c.bus.publish(const KioskBackPressed());
      await flushChannels(tester);

      expect(c.dlna.media.value, isNull);
      expect(find.byType(NativeCameraPlayer), findsOneWidget);

      closed = true;
      await shutDown(tester, c, camera: true);
    },
  );
}
