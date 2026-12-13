/// The kiosk's own cameras, as Settings > Cameras lists them, as the native
/// players reach them: the camera view, the camera screensaver and a native
/// dashboard's Camera card, through [CameraStream]. The app implements it on
/// top of the camera manager.
abstract interface class KioskCameras {
  /// Every camera, by id and name, in the order Settings lists them.
  List<({String id, String name})> get list;

  /// What [id] plays, the same on every kiosk that has the camera (see
  /// CameraConfiguration.sourceKey), or null.
  String? sourceOf(String id);

  /// The ways [id] plays, best first, as Settings > Cameras orders them:
  /// `webrtc`, `go2rtc-hls` (Go2RTC's own HLS stream), `hls` (Home
  /// Assistant's) and `mjpeg` (Home Assistant's or Go2RTC's). Empty for a
  /// camera that is not set up anymore.
  List<String> transports(String id);

  /// The peer connection's configuration (ICE servers), or null for the
  /// defaults a camera on the local network needs. `dataChannel` in it
  /// names the data channel the camera's offer has to carry (see
  /// [cameraDataChannel] in camera_peer.dart).
  Future<Map<String, Object?>?> rtcConfig(String id);

  /// Sends the WebRTC [offer] for [id] and answers with the camera's SDP
  /// answer. Candidates that come after it go to [onCandidate] until
  /// `close` runs. [fullscreen] asks for the camera's full screen stream,
  /// where it has one.
  Future<({String answer, Future<void> Function() close})> offer(
    String id,
    String offer,
    void Function(Map<String, Object?> candidate) onCandidate, {
    bool fullscreen = false,
  });

  /// Home Assistant's HLS playlist for [id], or null.
  Future<String?> hlsUrl(String id);

  /// Go2RTC's HLS playlist for [id] through the app's relay, or null.
  /// [releaseGo2rtcHls] ends it.
  Future<String?> go2rtcHlsUrl(String id, {bool fullscreen = false});

  /// Ends a stream [go2rtcHlsUrl] handed out.
  void releaseGo2rtcHls(String url);

  /// The MJPEG stream of [id], Home Assistant's or Go2RTC's, or null for a
  /// camera that has none. [fullscreen] asks for a Go2RTC camera's full
  /// screen stream, where it has one.
  CameraMjpegTarget? mjpegTarget(String id, {bool fullscreen = false});

  /// A link to a fresh still picture of [id], good for one fetch, or null
  /// when the camera has none.
  Future<String?> snapshotUrl(String id, {bool fullscreen = false});

  /// Whether H.265 may be offered, as Settings > Cameras allows.
  bool get allowH265;
}

/// Where a camera's MJPEG stream is and how to ask for it: the
/// Authorization header that opens it, or null for none, and whether the
/// server's certificate may be one the device does not trust, as a Go2RTC
/// server's settings allow.
typedef CameraMjpegTarget = ({
  Uri uri,
  String? authorization,
  bool allowInvalidCertificate,
});

/// The camera of this kiosk that a native dashboard Camera card picked:
/// [id] when this kiosk has it, or else the camera that plays the same
/// [source]. Ids are made on each kiosk, so a card shared in a fleet finds
/// its camera on the other kiosks by what it plays. Null when this kiosk
/// has neither.
String? pickedCamera(KioskCameras? cameras, Object? id, Object? source) {
  if (cameras == null) return null;
  final list = cameras.list;
  if (id is String && id.isNotEmpty && list.any((c) => c.id == id)) return id;
  if (source is! String || source.isEmpty) return null;
  return list.where((c) => cameras.sourceOf(c.id) == source).firstOrNull?.id;
}
