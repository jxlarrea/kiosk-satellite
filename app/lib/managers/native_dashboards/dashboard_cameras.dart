/// The kiosk's own cameras, as Settings > Cameras lists them, for a native
/// dashboard's camera card. The card plays them natively, with no WebView:
/// over WebRTC, or over Home Assistant's HLS for a Home Assistant camera
/// whose stream has no WebRTC. Set on the native dashboards manager by the
/// app.
abstract interface class DashboardCameras {
  /// Every camera, by id and name, in the order Settings lists them.
  List<({String id, String name})> get list;

  /// The ways [id] can play, best first: `webrtc` and `hls`. Empty for a
  /// camera that is not set up anymore.
  List<String> transports(String id);

  /// The peer connection's configuration (ICE servers), or null for the
  /// defaults a camera on the local network needs.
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

  /// An HLS playlist for [id], or null.
  Future<String?> hlsUrl(String id);

  /// A link to a fresh still picture of [id], good for one fetch, or null
  /// when the camera has none.
  Future<String?> snapshotUrl(String id);

  /// Whether H.265 may be offered, as Settings > Cameras allows.
  bool get allowH265;
}
