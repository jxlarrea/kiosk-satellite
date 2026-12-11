import 'dart:convert';

class CameraServer {
  const CameraServer({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.username = '',
    this.password = '',
    this.allowInvalidCertificate = false,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String username;
  final String password;
  final bool allowInvalidCertificate;

  CameraServer copyWith({
    String? name,
    String? baseUrl,
    String? username,
    String? password,
    bool? allowInvalidCertificate,
  }) => CameraServer(
    id: id,
    name: name ?? this.name,
    baseUrl: baseUrl ?? this.baseUrl,
    username: username ?? this.username,
    password: password ?? this.password,
    allowInvalidCertificate:
        allowInvalidCertificate ?? this.allowInvalidCertificate,
  );

  Map<String, Object?> toJson({bool includePassword = true}) => {
    'id': id,
    'name': name,
    'baseUrl': baseUrl,
    if (username.isNotEmpty) 'username': username,
    if (includePassword && password.isNotEmpty) 'password': password,
    if (!includePassword) 'passwordSet': password.isNotEmpty,
    if (allowInvalidCertificate)
      'allowInvalidCertificate': allowInvalidCertificate,
  };

  static CameraServer fromJson(Map<Object?, Object?> json) => CameraServer(
    id: '${json['id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    baseUrl: '${json['baseUrl'] ?? ''}',
    username: '${json['username'] ?? ''}',
    password: '${json['password'] ?? ''}',
    allowInvalidCertificate: json['allowInvalidCertificate'] == true,
  );
}

class CameraSource {
  const CameraSource({
    required this.id,
    required this.name,
    required this.kind,
    this.serverId,
    this.streamName,
    this.whepUrl,
    this.entityId,
    this.streamTypes,
    this.preferredProtocol = 'auto',
    this.fullscreenStreamName,
    this.snapshotSource = 'auto',
    this.snapshotEntityId,
    this.snapshotUrl,
    this.imported = false,
    this.missing = false,
  });

  final String id;
  final String name;

  /// `go2rtc`, `whep`, or `ha` (a Home Assistant camera entity streamed
  /// over HA's own WebRTC signaling, issue #124).
  final String kind;
  final String? serverId;
  final String? streamName;
  final String? whepUrl;

  /// The `camera.*` entity id backing a `ha` camera.
  final String? entityId;

  /// The frontend stream types Home Assistant reported for a `ha` camera
  /// when it was imported (`web_rtc`, `hls`). Null means unknown (a camera
  /// added by hand or imported before HLS support existed).
  final List<String>? streamTypes;
  final String preferredProtocol;
  final String? fullscreenStreamName;

  /// Where the still picture shown while the live stream connects comes
  /// from (issue #1663): `auto` (a Home Assistant camera's own picture, a
  /// Go2RTC stream's `frame.jpeg`, nothing for WHEP), `entity` (the
  /// Home Assistant camera in [snapshotEntityId]), `url` (the picture at
  /// [snapshotUrl], issue #1697) or `off`.
  final String snapshotSource;
  final String? snapshotEntityId;

  /// An http(s) URL answering with a JPEG, PNG or WebP picture, such as
  /// Frigate's `latest.webp`. A login in the URL is sent as Basic auth.
  final String? snapshotUrl;
  final bool imported;
  final bool missing;

  static const snapshotSources = {'auto', 'entity', 'url', 'off'};

  /// The Home Assistant camera whose picture stands in while this camera
  /// connects, or null when the picture comes from Go2RTC or there is none.
  String? get snapshotEntity {
    final entity = switch (snapshotSource) {
      'entity' => snapshotEntityId,
      'auto' when kind == 'ha' => entityId,
      _ => null,
    };
    return entity != null && entity.startsWith('camera.') ? entity : null;
  }

  /// The picture URL for snapshotSource `url`, or null when there is none
  /// or it is not an http(s) URL.
  Uri? get snapshotUri {
    if (snapshotSource != 'url') return null;
    return validSnapshotUrl(snapshotUrl ?? '');
  }

  static Uri? validSnapshotUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return null;
    }
    return uri;
  }

  /// Whether this camera has a picture to show while it connects.
  bool get hasSnapshot =>
      snapshotEntity != null ||
      snapshotUri != null ||
      (snapshotSource == 'auto' && kind == 'go2rtc' && !missing);

  static const preferredProtocols = {
    'auto': 'Auto',
    'webrtc': 'WebRTC',
    'hls': 'HLS',
    'mjpeg': 'MJPEG',
  };

  /// Available playback protocols in preference order. Auto follows the
  /// global preference. An explicit choice leads only when supported.
  /// [preferHls] puts HLS first for Go2RTC cameras as well, where it is
  /// Go2RTC's own HLS stream (`go2rtc-hls`). Their MJPEG is Go2RTC's
  /// `stream.mjpeg`, the one way a stream whose video is JPEG plays
  /// (issue #1864), and it comes last.
  List<String> playbackTransports({bool preferHls = false}) {
    if (kind == 'go2rtc') {
      if (missing) return const ['webrtc'];
      return preferHls
          ? const ['go2rtc-hls', 'webrtc', 'mjpeg']
          : const ['webrtc', 'go2rtc-hls', 'mjpeg'];
    }
    if (kind != 'ha') return const ['webrtc'];
    final types = streamTypes;
    final transports = [
      if (types == null || types.contains('web_rtc')) 'webrtc',
      if (types == null || types.contains('hls')) 'hls',
      'mjpeg',
    ];
    if (preferHls && transports.remove('hls')) {
      transports.insert(0, 'hls');
    }
    if (transports.remove(preferredProtocol)) {
      transports.insert(0, preferredProtocol);
    }
    return transports;
  }

  CameraSource copyWith({
    String? name,
    String? serverId,
    String? streamName,
    String? whepUrl,
    String? entityId,
    List<String>? streamTypes,
    String? preferredProtocol,
    String? fullscreenStreamName,
    String? snapshotSource,
    String? snapshotEntityId,
    String? snapshotUrl,
    bool? imported,
    bool? missing,
  }) => CameraSource(
    id: id,
    name: name ?? this.name,
    kind: kind,
    serverId: serverId ?? this.serverId,
    streamName: streamName ?? this.streamName,
    whepUrl: whepUrl ?? this.whepUrl,
    entityId: entityId ?? this.entityId,
    streamTypes: streamTypes ?? this.streamTypes,
    preferredProtocol: preferredProtocol ?? this.preferredProtocol,
    fullscreenStreamName: fullscreenStreamName ?? this.fullscreenStreamName,
    snapshotSource: snapshotSource ?? this.snapshotSource,
    snapshotEntityId: snapshotEntityId ?? this.snapshotEntityId,
    snapshotUrl: snapshotUrl ?? this.snapshotUrl,
    imported: imported ?? this.imported,
    missing: missing ?? this.missing,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'kind': kind,
    if (serverId != null) 'serverId': serverId,
    if (streamName != null) 'streamName': streamName,
    if (whepUrl != null) 'whepUrl': whepUrl,
    if (entityId != null) 'entityId': entityId,
    if (streamTypes != null) 'streamTypes': streamTypes,
    if (kind == 'ha') 'preferredProtocol': preferredProtocol,
    if (fullscreenStreamName != null && fullscreenStreamName!.isNotEmpty)
      'fullscreenStreamName': fullscreenStreamName,
    if (snapshotSource != 'auto') 'snapshotSource': snapshotSource,
    if (snapshotSource == 'entity' && snapshotEntityId != null)
      'snapshotEntityId': snapshotEntityId,
    if (snapshotSource == 'url' && snapshotUrl != null)
      'snapshotUrl': snapshotUrl,
    if (imported) 'imported': imported,
    if (missing) 'missing': missing,
  };

  static CameraSource fromJson(Map<Object?, Object?> json) => CameraSource(
    id: '${json['id'] ?? ''}',
    name: '${json['name'] ?? ''}',
    kind: '${json['kind'] ?? 'go2rtc'}',
    serverId: json['serverId'] as String?,
    streamName: json['streamName'] as String?,
    whepUrl: json['whepUrl'] as String?,
    entityId: json['entityId'] as String?,
    preferredProtocol:
        json['kind'] == 'ha' &&
            preferredProtocols.containsKey(json['preferredProtocol'])
        ? json['preferredProtocol'] as String
        : 'auto',
    streamTypes: json['streamTypes'] is List
        ? [
            for (final type in json['streamTypes'] as List)
              if (type is String) type,
          ]
        : null,
    fullscreenStreamName: json['fullscreenStreamName'] as String?,
    snapshotSource: snapshotSources.contains(json['snapshotSource'])
        ? json['snapshotSource'] as String
        : 'auto',
    snapshotEntityId: json['snapshotEntityId'] as String?,
    snapshotUrl: json['snapshotUrl'] as String?,
    imported: json['imported'] == true,
    missing: json['missing'] == true,
  );
}

class CameraViewConfig {
  const CameraViewConfig({
    required this.id,
    required this.name,
    required this.cameraIds,
    this.showCameraNames = true,
    this.grid,
  });

  /// The view every install has. It is created on first load, survives
  /// deletion, and is allowed to stand empty — it is what the drawer, the
  /// screensaver and an automation reach for when nothing else is set up.
  static const defaultId = 'default';
  static const defaultName = 'Default';

  final String id;
  final String name;
  final List<String> cameraIds;
  final bool showCameraNames;

  /// The grid the view lays out on, 1 to 12 slots. Slots past the camera
  /// count render empty. Null falls back to the camera count, which is what
  /// every view saved before grids existed means.
  final int? grid;

  bool get isDefault => id == defaultId;

  /// The slot count the view actually renders with.
  int get effectiveGrid {
    final slots = grid ?? cameraIds.length;
    return slots < cameraIds.length ? cameraIds.length : slots;
  }

  CameraViewConfig copyWith({
    String? name,
    List<String>? cameraIds,
    bool? showCameraNames,
    int? grid,
  }) => CameraViewConfig(
    id: id,
    name: name ?? this.name,
    cameraIds: cameraIds ?? this.cameraIds,
    showCameraNames: showCameraNames ?? this.showCameraNames,
    grid: grid ?? this.grid,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'cameraIds': cameraIds,
    'showCameraNames': showCameraNames,
    if (grid != null) 'grid': grid,
    if (isDefault) 'isDefault': true,
  };

  static CameraViewConfig fromJson(Map<Object?, Object?> json) =>
      CameraViewConfig(
        id: '${json['id'] ?? ''}',
        name: '${json['name'] ?? ''}',
        cameraIds: [
          for (final id in json['cameraIds'] as List? ?? const [])
            if (id is String) id,
        ],
        showCameraNames: json['showCameraNames'] != false,
        grid: json['grid'] is num ? (json['grid'] as num).toInt() : null,
      );
}

class CameraConfiguration {
  const CameraConfiguration({
    this.version = 1,
    this.servers = const [],
    this.cameras = const [],
    this.views = const [],
  });

  final int version;
  final List<CameraServer> servers;
  final List<CameraSource> cameras;
  final List<CameraViewConfig> views;

  CameraViewConfig? get defaultView {
    for (final view in views) {
      if (view.isDefault) return view;
    }
    return null;
  }

  /// What [cameraId] plays, the same on every kiosk that has the camera,
  /// whatever its id there: `ha:` and the Home Assistant entity, `go2rtc:`
  /// and the server's address with the stream name, or `whep:` and the
  /// WHEP URL. A native dashboard Camera card shared in a fleet finds its
  /// camera on each kiosk by it. Null for a camera this kiosk lacks.
  String? sourceKey(String cameraId) {
    final camera = cameras.where((c) => c.id == cameraId).firstOrNull;
    if (camera == null) return null;
    String plain(String url) =>
        url.trim().toLowerCase().replaceFirst(RegExp(r'/+$'), '');
    switch (camera.kind) {
      case 'ha':
        final entity = camera.entityId ?? '';
        return entity.isEmpty ? null : 'ha:$entity';
      case 'whep':
        final url = camera.whepUrl ?? '';
        return url.isEmpty ? null : 'whep:${plain(url)}';
      case 'go2rtc':
        final server = servers
            .where((s) => s.id == camera.serverId)
            .firstOrNull;
        final stream = camera.streamName ?? '';
        if (server == null || stream.isEmpty) return null;
        return 'go2rtc:${plain(server.baseUrl)}/$stream';
    }
    return null;
  }

  /// The cameras no view holds (issue #1467). A camera only reaches the
  /// screen through a view, so these are the ones an import left behind.
  List<CameraSource> get unusedCameras {
    final used = {for (final view in views) ...view.cameraIds};
    return [
      for (final camera in cameras)
        if (!used.contains(camera.id)) camera,
    ];
  }

  /// The view [key] names: its id, or its name for a hand-written
  /// `ks://camera/<name>` link (issue #1058). An empty key is the default
  /// view. Names are unique ignoring case. Failing an exact name, spaces,
  /// dashes and underscores count as the same separator, so "front-door"
  /// reaches "Front Door". An id wins over a name that happens to match it.
  CameraViewConfig? findView(String key) {
    if (key.isEmpty) return defaultView;
    final byId = views.where((view) => view.id == key).firstOrNull;
    if (byId != null) return byId;
    final name = key.trim().toLowerCase();
    final byName = views
        .where((view) => view.name.trim().toLowerCase() == name)
        .firstOrNull;
    if (byName != null) return byName;
    String slug(String value) =>
        value.trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '-');
    final wanted = slug(key);
    return views.where((view) => slug(view.name) == wanted).firstOrNull;
  }

  /// This configuration with the default view guaranteed present, first in
  /// the list. Every load goes through here, so nothing downstream has to
  /// wonder whether it exists.
  CameraConfiguration withDefaultView() {
    final existing = defaultView;
    return CameraConfiguration(
      version: version,
      servers: servers,
      cameras: cameras,
      views: [
        existing ??
            CameraViewConfig(
              id: CameraViewConfig.defaultId,
              // View names are unique, and someone may already have made
              // their own "Default" by hand. Step aside rather than create
              // a pair that neither can be renamed out of.
              name: _freeName(CameraViewConfig.defaultName),
              cameraIds: const [],
            ),
        for (final view in views)
          if (!view.isDefault) view,
      ],
    );
  }

  String _freeName(String preferred) {
    final taken = {for (final view in views) view.name.toLowerCase()};
    if (!taken.contains(preferred.toLowerCase())) return preferred;
    for (var suffix = 2; suffix < 100; suffix++) {
      final candidate = '$preferred $suffix';
      if (!taken.contains(candidate.toLowerCase())) return candidate;
    }
    return preferred;
  }

  CameraConfiguration copyWith({
    List<CameraServer>? servers,
    List<CameraSource>? cameras,
    List<CameraViewConfig>? views,
  }) => CameraConfiguration(
    version: version,
    servers: servers ?? this.servers,
    cameras: cameras ?? this.cameras,
    views: views ?? this.views,
  );

  Map<String, Object?> toJson({bool includePasswords = true}) => {
    'version': version,
    'servers': [
      for (final server in servers)
        server.toJson(includePassword: includePasswords),
    ],
    'cameras': [for (final camera in cameras) camera.toJson()],
    'views': [for (final view in views) view.toJson()],
  };

  String encode() => jsonEncode(toJson());

  static CameraConfiguration decode(String raw) {
    if (raw.trim().isEmpty) return const CameraConfiguration();
    final json = jsonDecode(raw);
    if (json is! Map) {
      throw const FormatException('camera config is not an object');
    }
    final version = json['version'];
    if (version != 1) {
      throw FormatException('unsupported camera config version: $version');
    }
    return CameraConfiguration(
      version: 1,
      servers: [
        for (final item in json['servers'] as List? ?? const [])
          if (item is Map) CameraServer.fromJson(item),
      ],
      cameras: [
        for (final item in json['cameras'] as List? ?? const [])
          if (item is Map) CameraSource.fromJson(item),
      ],
      views: [
        for (final item in json['views'] as List? ?? const [])
          if (item is Map) CameraViewConfig.fromJson(item),
      ],
    );
  }
}

/// The view ids the Camera Streams screensaver cycles through, from the
/// JSON array stored in `screensaver.camera_views`: strings only, in order,
/// each once. Anything unreadable is an empty rotation rather than a crash
/// in the screensaver.
List<String> decodeCameraViewIds(String json) {
  try {
    final decoded = jsonDecode(json);
    if (decoded is! List) return [];
    final ids = <String>[];
    for (final item in decoded) {
      if (item is String && item.isNotEmpty && !ids.contains(item)) {
        ids.add(item);
      }
    }
    return ids;
  } catch (_) {
    return [];
  }
}

String encodeCameraViewIds(List<String> ids) => jsonEncode(ids);
