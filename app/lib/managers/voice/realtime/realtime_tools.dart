import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'mcp_client.dart';
import 'realtime_image.dart';

/// A tool as the model sees it.
class RealtimeToolSpec {
  const RealtimeToolSpec({
    required this.name,
    required this.description,
    required this.parameters,
  });

  final String name;
  final String description;

  /// JSON Schema for the arguments.
  final Map<String, Object?> parameters;

  Map<String, Object?> toJson() => {
    'type': 'function',
    'name': name,
    'description': description,
    'parameters': parameters,
  };
}

/// What running a tool came back with.
class RealtimeToolOutput {
  const RealtimeToolOutput(
    this.text, {
    this.error = false,
    this.endConversation = false,
    this.images = const [],
  });

  /// Handed to the model as the call's output.
  final String text;
  final bool error;

  /// Inline images returned by the tool, kept out of text and logs.
  final List<McpImage> images;

  static const unsupportedImages = RealtimeToolOutput(
    '{"error": "This realtime provider or model does not support image tool '
    'results. No image was delivered. Do not describe an earlier image."}',
    error: true,
  );

  /// The model asked to end the conversation.
  final bool endConversation;
}

/// The tools a direct backend offers the model, and how they run.
abstract class RealtimeToolbox {
  /// The tools, fetched once per session. Throws when they cannot be read.
  Future<List<RealtimeToolSpec>> list();

  Future<RealtimeToolOutput> call(String name, Map<String, Object?> args);

  /// The original name of [name], for display.
  String originalName(String name);

  void close() {}
}

/// Tools that end the conversation, run in the app itself.
class LocalToolbox implements RealtimeToolbox {
  const LocalToolbox();

  static const endConversation = 'end_conversation';

  static const _end = RealtimeToolSpec(
    name: endConversation,
    description:
        'End the voice conversation. Call it when the user says goodbye, '
        'thanks you and is done, or asks you to stop listening. Say a short '
        'goodbye in the same response.',
    parameters: {'type': 'object', 'properties': <String, Object?>{}},
  );

  @override
  Future<List<RealtimeToolSpec>> list() async => const [_end];

  @override
  Future<RealtimeToolOutput> call(
    String name,
    Map<String, Object?> args,
  ) async {
    if (name == endConversation) {
      return const RealtimeToolOutput(
        '{"success": true}',
        endConversation: true,
      );
    }
    return RealtimeToolOutput('{"error": "unknown tool $name"}', error: true);
  }

  @override
  String originalName(String name) => name;

  @override
  void close() {}
}

/// One camera offered to a realtime model for on-demand stills.
class RealtimeCameraChoice {
  const RealtimeCameraChoice({
    required this.id,
    required this.name,
    this.entityId,
    this.kiosk = false,
  });

  final String id;
  final String name;
  final String? entityId;
  final bool kiosk;
}

/// Built-in on-demand camera snapshot tool: captures one still frame from
/// this kiosk's camera or a configured camera when the user asks the
/// assistant to look at something.
class CameraToolbox implements RealtimeToolbox {
  CameraToolbox({
    required this.cameras,
    required this.capture,
    ToolImageNormalizer? normalizeImage,
  }) : _normalizeImage = normalizeImage ?? normalizeToolImage;

  static const cameraSnapshot = 'camera_snapshot';
  static const kioskCameraId = 'kiosk';

  final FutureOr<List<RealtimeCameraChoice>> Function() cameras;
  final Future<({Uint8List bytes, String mimeType})> Function(
    RealtimeCameraChoice camera,
  ) capture;
  final ToolImageNormalizer _normalizeImage;

  @override
  Future<List<RealtimeToolSpec>> list() async {
    final available = await cameras();
    final hasKiosk = available.any((c) => c.kiosk);
    final listed = [
      for (final c in available)
        c.kiosk
            ? '${c.id} (this kiosk\'s own camera, facing the person and room)'
            : '${c.id} (${c.name})',
    ];
    final cameraDesc = available.isEmpty
        ? 'Which camera to capture.'
        : 'Which camera to capture. Available: ${listed.join(', ')}.'
              '${hasKiosk ? ' Omit or pass "$kioskCameraId" for this kiosk\'s camera.' : ''}';
    return [
      RealtimeToolSpec(
        name: cameraSnapshot,
        description:
            'Capture a single fresh camera snapshot on demand to see what is '
            'in front of this kiosk or inspect a configured camera. Call it '
            'when the user asks what you see, what they are holding or asks '
            'to visually check a camera.',
        parameters: {
          'type': 'object',
          'properties': <String, Object?>{
            'camera': <String, Object?>{
              'type': 'string',
              'description': cameraDesc,
              if (available.isNotEmpty)
                'enum': [for (final c in available) c.id],
            },
          },
        },
      ),
    ];
  }

  @override
  Future<RealtimeToolOutput> call(
    String name,
    Map<String, Object?> args,
  ) async {
    if (name != cameraSnapshot) {
      return RealtimeToolOutput(
        jsonEncode({'error': 'unknown tool $name'}),
        error: true,
      );
    }
    final available = await cameras();
    if (available.isEmpty) {
      return RealtimeToolOutput(
        jsonEncode({
          'error':
              'No camera is available on this kiosk. Turn on the device '
              'camera under Settings > Camera or add a camera with snapshots '
              'under Settings > Camera Streams.',
        }),
        error: true,
      );
    }
    final requested = '${args['camera'] ?? ''}'.trim();
    final picked = _resolve(available, requested);
    if (picked == null) {
      final options = [
        for (final c in available) '${c.id} (${c.name})',
      ].join(', ');
      return RealtimeToolOutput(
        jsonEncode({
          'error': requested.isEmpty
              ? 'Specify which camera to capture. Available: $options'
              : 'Unknown camera "$requested". Available: $options',
        }),
        error: true,
      );
    }
    try {
      final raw = await capture(picked);
      final scaled = await _normalizeImage(raw.bytes, mimeType: raw.mimeType);
      if (scaled == null) {
        return RealtimeToolOutput(
          jsonEncode({
            'error': 'Camera "${picked.name}" returned an unreadable image.',
          }),
          error: true,
        );
      }
      return RealtimeToolOutput(
        jsonEncode({'camera': picked.id, 'name': picked.name}),
        images: [scaled],
      );
    } catch (e) {
      return RealtimeToolOutput(
        jsonEncode({'error': 'Could not capture "${picked.name}": $e'}),
        error: true,
      );
    }
  }

  static RealtimeCameraChoice? _resolve(
    List<RealtimeCameraChoice> available,
    String requested,
  ) {
    if (requested.isEmpty) {
      return available.where((c) => c.kiosk).firstOrNull ??
          (available.length == 1 ? available.single : null);
    }
    final lower = requested.toLowerCase();
    for (final c in available) {
      if (c.id == requested) return c;
    }
    for (final c in available) {
      if (c.id.toLowerCase() == lower ||
          c.name.toLowerCase() == lower ||
          (c.entityId != null && c.entityId!.toLowerCase() == lower)) {
        return c;
      }
    }
    if (const {'kiosk', 'this', 'self', 'device', 'front', 'local'}
        .contains(lower)) {
      final kiosk = available.where((c) => c.kiosk).firstOrNull;
      if (kiosk != null) return kiosk;
    }
    final partial = [
      for (final c in available)
        if (c.name.toLowerCase().contains(lower)) c,
    ];
    return partial.length == 1 ? partial.single : null;
  }

  @override
  String originalName(String name) => name;

  @override
  void close() {}
}

/// Tools from an MCP server: Home Assistant's own MCP Server integration,
/// or another one the user points at.
class McpToolbox implements RealtimeToolbox {
  McpToolbox(
    this._client, {
    this.notFound,
    DateTime Function()? now,
    ToolImageNormalizer? normalizeImage,
  }) : _now = now ?? DateTime.now,
       _normalizeImage = normalizeImage ?? normalizeToolImage;

  final McpClient _client;

  /// What to say when the server is not there at all (HTTP 404): for Home
  /// Assistant, that its MCP Server integration is not set up.
  final String? notFound;

  final DateTime Function() _now;
  final ToolImageNormalizer _normalizeImage;

  /// Model-safe name to the server's name.
  final _names = <String, String>{};

  /// How long a timer start blocks the same start again (issue #1475).
  /// Models repeat a start within a second of its answer. A user asking
  /// again waits for the answer to play first, so takes longer than this.
  static const repeatTimerStart = Duration(seconds: 5);

  /// The timer starts in this conversation, by their arguments, and when
  /// the model last asked for each.
  final _timerStarts = <String, DateTime>{};

  /// What the model gets when Home Assistant answers `HassStartTimer` with
  /// empty lists or when the model repeats the same start. Home Assistant
  /// answers timer actions with empty `speech` and `success: []`, which
  /// makes OpenAI Realtime report that the timer failed and makes Gemini
  /// Live call `HassStartTimer` again. It reads as a plain success because
  /// models repeat it to the user: "already running" made Gemini Live
  /// answer "Timer is already running" to a start it had just made twice
  /// in one turn (issue #1630).
  static final repeatedTimerStart = jsonEncode({
    'success': true,
    'result':
        'Timer started. Tell the user the timer is set. '
        'Do not call HassStartTimer again for it.',
  });

  static final _timerCancelled = jsonEncode({
    'success': true,
    'result': 'Timer cancelled.',
  });

  static final _timerPaused = jsonEncode({
    'success': true,
    'result': 'Timer paused.',
  });

  static final _timerResumed = jsonEncode({
    'success': true,
    'result': 'Timer resumed.',
  });

  static final _timerUpdated = jsonEncode({
    'success': true,
    'result': 'Timer updated.',
  });

  static String _intentBaseName(String name) {
    final i = name.lastIndexOf('__');
    return i < 0 ? name : name.substring(i + 2);
  }

  static bool _isTimerStart(String name) =>
      _intentBaseName(name) == 'HassStartTimer';

  static String? _timerActionResult(String name) =>
      switch (_intentBaseName(name)) {
        'HassStartTimer' => repeatedTimerStart,
        'HassCancelTimer' => _timerCancelled,
        'HassPauseTimer' => _timerPaused,
        'HassUnpauseTimer' => _timerResumed,
        'HassIncreaseTimer' || 'HassDecreaseTimer' => _timerUpdated,
        _ => null,
      };

  /// Home Assistant timer action intents return `response_type: action_done`
  /// with empty `speech`, `success: []` and `failed: []` because timers are
  /// not entities. Replace bare `action_done` payloads with an explicit
  /// success result while keeping any reply that already carries speech,
  /// speech slots or targets.
  static String _normalizeTimerOutput(String name, String text) {
    final replacement = _timerActionResult(name);
    if (replacement == null || !_isBareActionDone(text)) return text;
    return replacement;
  }

  static bool _isBareActionDone(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      return false;
    }
    if (decoded is! Map || decoded['response_type'] != 'action_done') {
      return false;
    }
    final slots = decoded['speech_slots'];
    if (slots is Map && slots.isNotEmpty) return false;
    final speech = decoded['speech'];
    if (speech is Map && speech.isNotEmpty) {
      final hasWords = speech.values.any(
        (v) => v is! Map || '${v['speech'] ?? ''}'.trim().isNotEmpty,
      );
      if (hasWords) return false;
    }
    final data = decoded['data'];
    if (data is! Map || data.containsKey('code')) return false;
    final success = data['success'];
    final failed = data['failed'];
    if (success is List && success.isNotEmpty) return false;
    if (failed is List && failed.isNotEmpty) return false;
    return true;
  }

  /// The arguments of a start, without the blank ones Home Assistant
  /// ignores, in a fixed order.
  static String _startKey(Map<String, Object?> args) {
    final keys = args.keys.where((k) {
      final v = args[k];
      return v != null && (v is! String || v.trim().isNotEmpty);
    }).toList()..sort();
    return jsonEncode({for (final k in keys) k: args[k]});
  }

  /// A function name the model accepts: letters, digits, underscore and
  /// dash, 64 at most.
  static String safeName(String name) {
    var safe = name.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    if (safe.length > 64) safe = safe.substring(0, 64);
    return safe.isEmpty ? 'tool' : safe;
  }

  @override
  Future<List<RealtimeToolSpec>> list() async {
    final List<McpTool> tools;
    try {
      tools = await _client.listTools();
    } on McpException catch (e) {
      final hint = notFound;
      if (e.status == 404 && hint != null) {
        throw McpException(hint, status: 404);
      }
      rethrow;
    }
    _names.clear();
    final specs = <RealtimeToolSpec>[];
    for (final tool in tools) {
      final base = safeName(tool.name);
      var name = base;
      // Two names that collapse to one keep apart by a number.
      for (var n = 2; _names.containsKey(name); n++) {
        final suffix = '_$n';
        final keep = math.min(base.length, 64 - suffix.length);
        name = '${base.substring(0, keep)}$suffix';
      }
      _names[name] = tool.name;
      specs.add(
        RealtimeToolSpec(
          name: name,
          description: tool.description,
          parameters: _objectSchema(tool.inputSchema),
        ),
      );
    }
    return specs;
  }

  /// The model takes an object schema at the top.
  static Map<String, Object?> _objectSchema(Map<String, Object?> schema) {
    if (schema['type'] == 'object') {
      return {
        ...schema,
        if (schema['properties'] == null) 'properties': <String, Object?>{},
      };
    }
    return const {'type': 'object', 'properties': <String, Object?>{}};
  }

  @override
  Future<RealtimeToolOutput> call(
    String name,
    Map<String, Object?> args,
  ) async {
    final original = _names[name];
    if (original == null) {
      return RealtimeToolOutput(
        jsonEncode({'error': 'unknown tool $name'}),
        error: true,
      );
    }
    // Models such as Gemini Live sometimes call HassStartTimer again right
    // after it answered, and every call is one more timer. Home Assistant
    // timers have no id to tell them apart, so the copies cannot be
    // cancelled either. The same start again within a short while is
    // answered here and never reaches the server.
    String? start;
    if (_isTimerStart(original)) {
      start = _startKey(args);
      final now = _now();
      final last = _timerStarts[start];
      _timerStarts[start] = now;
      if (last != null && now.difference(last) < repeatTimerStart) {
        return RealtimeToolOutput(repeatedTimerStart);
      }
    }
    final output = await _call(original, args);
    // A start that failed can be tried again.
    if (start != null && output.error) _timerStarts.remove(start);
    return output;
  }

  Future<RealtimeToolOutput> _call(
    String original,
    Map<String, Object?> args,
  ) async {
    try {
      final result = await _client.callTool(original, args);
      final text = result.error
          ? result.text
          : _normalizeTimerOutput(original, result.text);
      if (result.error || result.images.isEmpty) {
        return RealtimeToolOutput(text, error: result.error);
      }
      final images = <McpImage>[];
      for (final raw in result.images) {
        final scaled = await _normalizeImage(
          raw.decodeBytes(),
          mimeType: raw.mimeType,
        );
        if (scaled == null) {
          return RealtimeToolOutput(
            jsonEncode({'error': 'The tool returned an unreadable image.'}),
            error: true,
          );
        }
        images.add(scaled);
      }
      return RealtimeToolOutput(
        text,
        images: List.unmodifiable(images),
      );
    } on TimeoutException {
      return RealtimeToolOutput(
        jsonEncode({'error': 'Home Assistant did not answer in time'}),
        error: true,
      );
    } catch (e) {
      return RealtimeToolOutput(jsonEncode({'error': '$e'}), error: true);
    }
  }

  @override
  String originalName(String name) => _names[name] ?? name;

  @override
  void close() => _client.close();
}

/// Several toolboxes as one: the first that knows a name runs it.
class CombinedToolbox implements RealtimeToolbox {
  CombinedToolbox(this._boxes);

  final List<RealtimeToolbox> _boxes;
  final _owner = <String, RealtimeToolbox>{};

  /// Why a toolbox offered nothing on the last [list]. The others still
  /// count: the conversation goes on without the tools that failed.
  final problems = <String>[];

  @override
  Future<List<RealtimeToolSpec>> list() async {
    _owner.clear();
    problems.clear();
    final all = <RealtimeToolSpec>[];
    for (final box in _boxes) {
      final List<RealtimeToolSpec> specs;
      try {
        specs = await box.list();
      } catch (e) {
        problems.add('$e');
        continue;
      }
      for (final spec in specs) {
        if (_owner.containsKey(spec.name)) continue;
        _owner[spec.name] = box;
        all.add(spec);
      }
    }
    return all;
  }

  @override
  Future<RealtimeToolOutput> call(String name, Map<String, Object?> args) {
    final box = _owner[name];
    if (box == null) {
      return Future.value(
        RealtimeToolOutput(
          jsonEncode({'error': 'unknown tool $name'}),
          error: true,
        ),
      );
    }
    return box.call(name, args);
  }

  @override
  String originalName(String name) => _owner[name]?.originalName(name) ?? name;

  @override
  void close() {
    for (final box in _boxes) {
      box.close();
    }
  }
}
