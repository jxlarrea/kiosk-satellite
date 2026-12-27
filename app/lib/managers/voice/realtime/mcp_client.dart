import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// One tool an MCP server offers.
class McpTool {
  const McpTool({
    required this.name,
    required this.description,
    required this.inputSchema,
  });

  final String name;
  final String description;

  /// JSON Schema for the arguments.
  final Map<String, Object?> inputSchema;
}

/// A validated static inline image (JPEG, PNG or WebP) carried by a tool
/// result. Image payloads never go into diagnostic logs.
class McpImage {
  const McpImage({required this.mimeType, required this.data});

  final String mimeType;

  /// Clean single-line base64 without whitespace.
  final String data;

  /// Upper bound on a single raw tool image before on-device downscaling.
  static const maxInputBytes = 8 * 1024 * 1024;
  static const maxEncodedInputLength = ((maxInputBytes + 2) ~/ 3) * 4;
  static const maxCount = 4;

  static String? normalizeMime(String? raw) {
    final lower = (raw ?? '').split(';').first.trim().toLowerCase();
    return switch (lower) {
      'image/jpeg' || 'image/jpg' => 'image/jpeg',
      'image/png' => 'image/png',
      'image/webp' => 'image/webp',
      _ => null,
    };
  }

  /// Detects a static JPEG, PNG or non-animated WebP from magic bytes.
  static String? detectMime(Uint8List bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      if (_isAnimatedPng(bytes)) return null;
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      if (bytes.length >= 21 &&
          bytes[12] == 0x56 &&
          bytes[13] == 0x50 &&
          bytes[14] == 0x38 &&
          bytes[15] == 0x58 &&
          (bytes[20] & 0x02) != 0) {
        return null;
      }
      return 'image/webp';
    }
    return null;
  }

  static bool _isAnimatedPng(Uint8List bytes) {
    if (bytes.length < 33) return false;
    final view = ByteData.sublistView(bytes);
    var i = 8;
    while (i + 12 <= bytes.length) {
      final length = view.getInt32(i);
      if (length < 0 || i + 12 + length > bytes.length) return false;
      final type = view.getUint32(i + 4);
      // acTL chunk before IDAT marks an APNG with more than one frame.
      if (type == 0x6163544C) {
        return length >= 8 && view.getInt32(i + 8) > 1;
      }
      if (type == 0x49444154 || type == 0x49454E44) return false;
      i += 12 + length;
    }
    return false;
  }

  static McpImage? fromBytes(Uint8List bytes, {String? mimeType}) {
    if (bytes.isEmpty || bytes.length > maxInputBytes) return null;
    final detected = detectMime(bytes);
    if (detected == null) return null;
    if (mimeType != null && mimeType.trim().isNotEmpty) {
      final declared = normalizeMime(mimeType);
      if (declared != detected) return null;
    }
    return McpImage(mimeType: detected, data: base64Encode(bytes));
  }

  static McpImage? parseBlock(Map item) {
    final mime = item['mimeType'];
    final rawData = item['data'];
    if (mime is! String || rawData is! String) return null;
    final declared = normalizeMime(mime);
    if (declared == null) return null;
    final cleaned = rawData.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty || cleaned.length > maxEncodedInputLength) {
      return null;
    }
    try {
      final bytes = base64Decode(cleaned);
      return fromBytes(bytes, mimeType: declared);
    } on FormatException {
      return null;
    }
  }

  Uint8List decodeBytes() => base64Decode(data);
}

/// What a tool call came back with: its text, any inline images and
/// whether the server flagged it as an error.
class McpResult {
  const McpResult(this.text, {this.error = false, this.images = const []});
  final String text;
  final List<McpImage> images;
  final bool error;
}

class McpException implements Exception {
  McpException(this.message, {this.status});
  final String message;

  /// The HTTP status, when the server answered with one.
  final int? status;

  @override
  String toString() => message;
}

/// A minimal MCP client over Streamable HTTP: initialize, list tools, call
/// a tool. Enough for Home Assistant's MCP Server integration and any
/// server that speaks the same transport. A reply comes back either as
/// plain JSON or as a short server-sent event stream, and both are read.
class McpClient {
  McpClient({
    required this.url,
    this.token = '',
    this.tokenProvider,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
    this.clientVersion = '',
    this.deviceId,
    this.deviceName,
  }) : _client = client ?? http.Client();

  final Uri url;
  final String token;
  final String Function()? tokenProvider;
  final Duration timeout;
  final String clientVersion;
  final http.Client _client;

  /// The Home Assistant device the calls act for. Home Assistant offers
  /// the timer tools only to a device that can run timers, and starts the
  /// timers on it. Scripts get it as [scriptDeviceArgument]. Null for any
  /// other server.
  final Future<String?> Function()? deviceId;

  /// The kiosk's name, which scripts get as [scriptNameArgument]. Null or
  /// empty leaves it out.
  final String Function()? deviceName;

  static const protocolVersion = '2025-06-18';

  /// The request metadata key Home Assistant reads the device from.
  static const deviceMetaKey = 'io.home-assistant/device_id';

  String? _session;
  String? _lastAuthToken;
  bool _initialized = false;
  int _nextId = 1;

  String get _effectiveToken {
    final override = tokenProvider?.call().trim() ?? '';
    return override.isNotEmpty ? override : token.trim();
  }

  Map<String, String> get _headers {
    final auth = _effectiveToken;
    return {
      'Content-Type': 'application/json',
      'Accept': 'application/json, text/event-stream',
      if (auth.isNotEmpty) 'Authorization': 'Bearer $auth',
      'MCP-Protocol-Version': protocolVersion,
      'Mcp-Session-Id': ?_session,
    };
  }

  Future<void> _initialize() async {
    final auth = _effectiveToken;
    if (_lastAuthToken != null && _lastAuthToken != auth) {
      _session = null;
      _initialized = false;
    }
    if (_initialized) return;
    _lastAuthToken = auth;
    await _request('initialize', {
      'protocolVersion': protocolVersion,
      'capabilities': const <String, Object?>{},
      // Servers built on the MCP SDKs refuse a client without a version.
      'clientInfo': {
        'name': 'Kiosk Satellite',
        'version': clientVersion.isEmpty ? '1.0' : clientVersion,
      },
    });
    _initialized = true;
    await _notify('notifications/initialized');
  }

  /// The script variable that carries [deviceId] into every Home Assistant
  /// script the model runs, so a script knows which kiosk asked. Home
  /// Assistant passes a script call's arguments on as its variables,
  /// declared as fields or not.
  static const scriptDeviceArgument = 'ks_device_id';

  /// The script variable that carries [deviceName] the same way.
  static const scriptNameArgument = 'ks_device_name';

  /// Home Assistant's MCP Server names the tool of each exposed script
  /// this way. With more than one LLM API ticked on the server, every tool
  /// name starts with its API's id, and scripts come from Assist's.
  static bool isScriptTool(String name) =>
      name.startsWith('script__') || name.startsWith('assist__script__');

  Future<String?> _device() async {
    try {
      final device = await deviceId?.call();
      return device == null || device.isEmpty ? null : device;
    } catch (_) {
      // Without a device the tools still work, only the timers and the
      // scripts' device are left out.
      return null;
    }
  }

  /// What every script gets about the kiosk, each argument left out while
  /// unknown.
  Map<String, String> _scriptArguments(String? device) {
    var name = '';
    try {
      name = deviceName?.call().trim() ?? '';
    } catch (_) {}
    return {
      scriptDeviceArgument: ?device,
      if (name.isNotEmpty) scriptNameArgument: name,
    };
  }

  static Map<String, Object?>? _metaFor(String? device) =>
      device == null ? null : {deviceMetaKey: device};

  /// [schema] without the [fields] a script declares: the kiosk fills
  /// them in, so the model must not.
  static Map<String, Object?> _withoutFields(
    Map<String, Object?> schema,
    Iterable<String> fields,
  ) {
    final properties = schema['properties'];
    if (properties is! Map || !fields.any(properties.containsKey)) {
      return schema;
    }
    final required = schema['required'];
    return {
      ...schema,
      'properties': {...properties}..removeWhere((k, _) => fields.contains(k)),
      if (required is List)
        'required': [
          for (final field in required)
            if (!fields.contains(field)) field,
        ],
    };
  }

  /// Every tool the server offers, following its pages.
  Future<List<McpTool>> listTools() async {
    await _initialize();
    final device = await _device();
    final meta = _metaFor(device);
    final filled = _scriptArguments(device).keys;
    final tools = <McpTool>[];
    String? cursor;
    for (var page = 0; page < 20; page++) {
      final result = await _request('tools/list', {
        'cursor': ?cursor,
        '_meta': ?meta,
      });
      final list = result['tools'];
      if (list is List) {
        for (final raw in list) {
          if (raw is! Map) continue;
          final name = '${raw['name'] ?? ''}';
          if (name.isEmpty) continue;
          final declared = raw['inputSchema'];
          final schema = declared is Map
              ? declared.cast<String, Object?>()
              : const <String, Object?>{'type': 'object', 'properties': {}};
          tools.add(
            McpTool(
              name: name,
              description: '${raw['description'] ?? ''}',
              inputSchema: isScriptTool(name)
                  ? _withoutFields(schema, filled)
                  : schema,
            ),
          );
        }
      }
      final next = result['nextCursor'];
      if (next is! String || next.isEmpty) break;
      cursor = next;
    }
    return tools;
  }

  Future<McpResult> callTool(
    String name,
    Map<String, Object?> arguments,
  ) async {
    await _initialize();
    final device = await _device();
    final meta = _metaFor(device);
    Future<Map<String, Object?>> call(Map<String, Object?> args) => _request(
      'tools/call',
      {'name': name, 'arguments': args, '_meta': ?meta},
    );
    Map<String, Object?> result;
    if (isScriptTool(name)) {
      final added = _scriptArguments(device);
      result = await call({...arguments, ...added});
      // A Home Assistant that checks script arguments against the fields
      // refuses an undeclared one: run the script without it, keeping the
      // ones it declares.
      for (
        var refused = _refusedKey(result, added.keys);
        refused != null;
        refused = _refusedKey(result, added.keys)
      ) {
        added.remove(refused);
        result = await call({...arguments, ...added});
      }
    } else {
      result = await call(arguments);
    }
    final parts = <String>[];
    final images = <McpImage>[];
    final isError = result['isError'] == true;
    final content = result['content'];
    if (content is List) {
      for (final item in content) {
        if (item is! Map) continue;
        final type = item['type'];
        if (type == 'text') {
          parts.add('${item['text']}');
        } else if (type == 'image' && !isError) {
          if (images.length >= McpImage.maxCount) {
            return const McpResult(
              'The tool returned too many images (at most 4 are supported).',
              error: true,
            );
          }
          final parsed = McpImage.parseBlock(item);
          if (parsed == null) {
            return const McpResult(
              'The tool returned an invalid, unsupported or oversized image.',
              error: true,
            );
          }
          images.add(parsed);
        }
      }
    }
    final structured = result['structuredContent'];
    if (parts.isEmpty && structured != null) parts.add(jsonEncode(structured));
    return McpResult(
      parts.join('\n'),
      error: isError,
      images: images.isEmpty ? const [] : List.unmodifiable(images),
    );
  }

  /// Which of the kiosk's [added] arguments the call was refused for
  /// before the script ran, or null. Any other error stands, so a script
  /// never runs twice.
  static String? _refusedKey(
    Map<String, Object?> result,
    Iterable<String> added,
  ) {
    if (result['isError'] != true) return null;
    final text = jsonEncode(result['content']);
    if (!text.contains('extra keys not allowed')) return null;
    // Home Assistant names the key as data['key'], ahead of any copy of
    // the arguments it quotes.
    for (final key in added) {
      if (text.contains("['$key']")) return key;
    }
    for (final key in added) {
      if (text.contains(key)) return key;
    }
    return null;
  }

  Future<void> _notify(String method) async {
    final response = await _client
        .post(
          url,
          headers: _headers,
          body: jsonEncode({'jsonrpc': '2.0', 'method': method}),
        )
        .timeout(timeout);
    if (response.statusCode >= 400) {
      throw McpException(
        '$method refused (HTTP ${response.statusCode})',
        status: response.statusCode,
      );
    }
  }

  Future<Map<String, Object?>> _request(
    String method,
    Map<String, Object?> params,
  ) async {
    final id = _nextId++;
    final request = http.Request('POST', url)
      ..headers.addAll(_headers)
      ..body = jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': params,
      });
    final streamed = await _client.send(request).timeout(timeout);
    final session = streamed.headers['mcp-session-id'];
    if (session != null && session.isNotEmpty) _session = session;
    if (streamed.statusCode == 404 &&
        _session != null &&
        method != 'initialize') {
      // The server forgot the session: start a new one once.
      _session = null;
      _initialized = false;
      await streamed.stream.drain<void>();
      await _initialize();
      return _request(method, params);
    }
    if (streamed.statusCode >= 400) {
      final body = await streamed.stream.bytesToString().timeout(timeout);
      throw McpException(
        'HTTP ${streamed.statusCode}${body.isEmpty ? '' : ': ${_short(body)}'}',
        status: streamed.statusCode,
      );
    }
    final type = streamed.headers['content-type'] ?? '';
    final Map<String, Object?> message;
    if (type.contains('text/event-stream')) {
      message = await _fromEvents(streamed.stream, id);
    } else {
      final body = await streamed.stream.bytesToString().timeout(timeout);
      message = _decode(body);
    }
    final error = message['error'];
    if (error is Map) {
      throw McpException('${error['message'] ?? 'error'}');
    }
    final result = message['result'];
    return result is Map ? result.cast<String, Object?>() : const {};
  }

  /// The response to [id] from a server-sent event stream.
  Future<Map<String, Object?>> _fromEvents(
    Stream<List<int>> stream,
    int id,
  ) async {
    final data = StringBuffer();
    await for (final line
        in stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .timeout(timeout)) {
      if (line.startsWith('data:')) {
        data.write(line.substring(5).trimLeft());
        continue;
      }
      if (line.isNotEmpty || data.isEmpty) continue;
      // A blank line ends an event.
      final message = _decode(data.toString());
      data.clear();
      if (message['id'] == id) return message;
    }
    if (data.isNotEmpty) {
      final message = _decode(data.toString());
      if (message['id'] == id) return message;
    }
    throw McpException('no response');
  }

  Map<String, Object?> _decode(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) return decoded.cast<String, Object?>();
    } catch (_) {}
    throw McpException('unreadable response: ${_short(body)}');
  }

  static String _short(String text) =>
      text.length > 160 ? '${text.substring(0, 160)}...' : text;

  void close() => _client.close();
}
