import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:web_socket_channel/io.dart';

import 'mcp_client.dart';
import 'realtime_backend.dart';
import 'realtime_tools.dart';

/// The providers a direct backend talks to. OpenAI and xAI speak OpenAI's
/// realtime protocol and differ in where the session puts the voice and the
/// turn detection. Gemini speaks Google's Live API (gemini_live_backend).
/// Vercel AI Gateway serves other providers' models: its backend is theirs
/// (gateway_realtime).
enum RealtimeProvider {
  openai(
    id: 'openai',
    endpoint: 'wss://api.openai.com/v1/realtime',
    model: 'gpt-realtime',
    voice: 'marin',
  ),
  xai(
    id: 'xai',
    endpoint: 'wss://api.x.ai/v1/realtime',
    model: 'grok-voice-latest',
    voice: 'eve',
  ),
  gemini(
    id: 'gemini',
    endpoint:
        'wss://generativelanguage.googleapis.com/ws/google.ai.'
        'generativelanguage.v1beta.GenerativeService.BidiGenerateContent',
    model: 'gemini-3.8-live',
    voice: 'Puck',
  ),
  vercel(
    id: 'vercel',
    endpoint: 'wss://ai-gateway.vercel.sh/v4/ai/realtime-model',
    model: 'openai/gpt-realtime-2',
    voice: '',
  );

  const RealtimeProvider({
    required this.id,
    required this.endpoint,
    required this.model,
    required this.voice,
  });

  final String id;
  final String endpoint;
  final String model;
  final String voice;

  static RealtimeProvider byId(String id) =>
      values.firstWhere((p) => p.id == id, orElse: () => openai);
}

class RealtimeConfig {
  const RealtimeConfig({
    required this.provider,
    this.endpoint = '',
    this.apiKey = '',
    this.model = '',
    this.voice = '',
    this.instructions = '',
    this.speed = 1,
    this.reasoning = '',
    this.search = false,
    this.xSearch = false,
    this.proactive = false,
    this.semanticVad = false,
  });

  final RealtimeProvider provider;

  /// Empty for the provider's own address. A relay on the local network
  /// goes here, and then [apiKey] may stay empty.
  final String endpoint;
  final String apiKey;
  final String model;
  final String voice;
  final String instructions;

  /// How fast the answers play, 1 for the provider's normal pace. OpenAI's
  /// protocol takes it as `audio.output.speed`. Gemini has no such setting.
  final double speed;

  /// OpenAI's reasoning effort (minimal to xhigh) or Gemini's thinking
  /// level (minimal to high), empty for the model's own. xAI has none and
  /// refuses the field.
  final String reasoning;

  /// The provider's own web search: Google Search on Gemini, web_search
  /// on xAI. OpenAI has none.
  final bool search;

  /// xAI only: its X search tool.
  final bool xSearch;

  /// Gemini only: proactive audio, which only Google's v1alpha API has.
  final bool proactive;

  /// OpenAI only: `semantic_vad` instead of 500 ms `server_vad` when
  /// server turn detection is active.
  final bool semanticVad;

  String get effectiveModel =>
      model.trim().isEmpty ? provider.model : model.trim();
  String get effectiveVoice =>
      voice.trim().isEmpty ? provider.voice : voice.trim();

  /// The WebSocket address, with the model in the query unless the
  /// address already names one. Gemini names the model in its setup
  /// message instead, and proactive audio takes its v1alpha API. Vercel's
  /// gateway takes it as ai-model-id.
  Uri get url {
    var base = endpoint.trim().isEmpty ? provider.endpoint : endpoint.trim();
    if (provider == RealtimeProvider.gemini &&
        proactive &&
        endpoint.trim().isEmpty) {
      base = base.replaceFirst('.v1beta.', '.v1alpha.');
    }
    final uri = Uri.parse(
      base
          .replaceFirst(RegExp('^https://'), 'wss://')
          .replaceFirst(RegExp('^http://'), 'ws://'),
    );
    final param = provider == RealtimeProvider.vercel ? 'ai-model-id' : 'model';
    if (provider == RealtimeProvider.gemini ||
        uri.queryParameters.containsKey(param)) {
      return uri;
    }
    return uri.replace(
      queryParameters: {...uri.queryParameters, param: effectiveModel},
    );
  }
}

/// A text socket, so tests can stand in for the network.
abstract class RealtimeSocket {
  Stream<Object?> get messages;
  void send(String message);
  Future<void> close();

  /// The close code and reason the peer gave, once closed.
  String? get closeReason;
}

typedef RealtimeConnector =
    Future<RealtimeSocket> Function(Uri url, Map<String, String> headers);

class _ChannelSocket implements RealtimeSocket {
  _ChannelSocket(this._channel);
  final IOWebSocketChannel _channel;

  @override
  Stream<Object?> get messages => _channel.stream;

  @override
  void send(String message) => _channel.sink.add(message);

  @override
  Future<void> close() => _channel.sink.close();

  @override
  String? get closeReason {
    final code = _channel.closeCode;
    final reason = _channel.closeReason;
    if (code == null) return null;
    return reason == null || reason.isEmpty ? '$code' : '$code $reason';
  }
}

Future<RealtimeSocket> connectRealtimeSocket(
  Uri url,
  Map<String, String> headers,
) async {
  final channel = IOWebSocketChannel.connect(
    url,
    headers: headers,
    pingInterval: const Duration(seconds: 20),
    connectTimeout: const Duration(seconds: 10),
    customClient: HttpClient(),
  );
  await channel.ready;
  return _ChannelSocket(channel);
}

/// A direct backend over OpenAI's realtime protocol. Runs the tools itself:
/// Home Assistant's through its MCP server, and the app's own.
class OpenAiRealtimeBackend implements RealtimeBackend {
  OpenAiRealtimeBackend({
    required this.config,
    required this.toolbox,
    RealtimeConnector? connector,
    this.log,
    this.readyTimeout = const Duration(seconds: 10),
    this.allowToolImages = true,
  }) : _connector = connector ?? connectRealtimeSocket;

  final RealtimeConfig config;
  final RealtimeToolbox toolbox;

  /// Direct OpenAI Realtime sessions accept `input_image` user items. xAI
  /// and the Vercel AI Gateway protocol do not.
  final bool allowToolImages;
  bool get _supportsToolImages =>
      allowToolImages && config.provider == RealtimeProvider.openai;

  int _imageSeq = 0;
  int _turnEpoch = 0;
  final _imageAcksByItem = <String, Completer<bool>>{};
  final _imageAcksByEvent = <String, Completer<bool>>{};

  final RealtimeConnector _connector;
  final void Function(String line)? log;
  final Duration readyTimeout;

  static const rate = 24000;

  /// What OpenAI transcribes the user with, for the overlay. On Azure it
  /// is a deployment of its own in the same resource, and without one
  /// every transcription fails with DeploymentNotFound.
  static const transcribeModel = 'gpt-4o-mini-transcribe';

  static const defaultInstructions =
      'You are a voice assistant in the user\'s home. Keep '
      'answers short and conversational, since they are spoken aloud. Use '
      'the tools to check and control the home. Answer in the language the '
      'user speaks to you. When the user is done, call end_conversation.';

  final _events = StreamController<RealtimeEvent>();
  RealtimeSocket? _socket;
  StreamSubscription<Object?>? _sub;
  bool _closing = false;
  bool _ready = false;
  Timer? _readyTimer;

  /// An answer is being generated.
  bool _responding = false;

  /// The server heard the user start talking over the answer: with server
  /// VAD it cancels the answer itself, so the kiosk does not.
  bool _serverInterrupted = false;

  /// The kiosk cancelled the open answer.
  bool _cancelled = false;

  /// The user's turn came while an answer was still open, and its reply
  /// waits for that answer to be done. OpenAI refuses a new answer until
  /// then, cancelled or not, and a refused turn stays in the conversation
  /// unanswered: the next answer replies to it instead of to what the user
  /// said after it.
  bool _turnWaiting = false;

  /// The event id of the last reply asked for a user's turn, which an error
  /// about it carries.
  String _turnEvent = '';
  int _turnCount = 0;

  /// The names of the tools the session was given. Any other call is one
  /// the provider ran itself.
  final _toolNames = <String>{};

  /// Tool calls of the current answer still running, and whether the
  /// answer ended with outputs the model has not answered yet.
  int _calls = 0;
  bool _outputsPending = false;
  bool _responseDone = true;

  final _userText = <String, String>{};

  /// The last events each way, but for audio and deltas, for the log when
  /// an answer repeats itself.
  final _recent = <String>[];

  void _remember(String line) {
    _recent.add(line);
    if (_recent.length > 40) _recent.removeAt(0);
  }

  static final _segmentTag = RegExp(r'</?response_segment_\d+_already_spoken>');
  static final _segment = RegExp(
    r'<response_segment_(\d+)_already_spoken>[\s\S]*?'
    r'(</response_segment_\1_already_spoken>|$)',
  );

  /// [text] without what xAI marks as already spoken. Grok once answered
  /// with its answer again inside `response_segment_0_already_spoken` tags
  /// after the user talked over the answer before (2026-11-25), and said
  /// it twice. Left in, the bubble shows the tags and the next
  /// conversation's instructions carry them in the earlier exchanges.
  static String spokenText(String text) =>
      text.replaceAll(_segment, '').replaceAll(_segmentTag, '');
  final _answer = StringBuffer();

  @override
  RealtimeCapabilities get capabilities => RealtimeCapabilities(
    inputRate: rate,
    outputRate: rate,
    clientTurns: _clientTurns,
  );

  /// OpenAI lets the client take the turns over. xAI accepts the same
  /// switches and ignores them, so its server keeps the turns and the
  /// session holds the microphone back while an answer plays instead.
  bool get _clientTurns => config.provider == RealtimeProvider.openai;

  /// The user item the last speech went into, and those dropped as not the
  /// user, whose transcripts are not shown.
  String _lastSpeechItem = '';
  final _dropped = <String>{};

  /// A failed transcription was reported this conversation: it fails the
  /// same way for every utterance.
  bool _transcriptionWarned = false;

  /// Problems already logged this conversation, for those that would
  /// repeat with every message.
  final _noted = <String>{};

  void _note(String kind, String line) {
    if (_noted.add(kind)) log?.call(line);
  }

  @override
  Stream<RealtimeEvent> get events => _events.stream;

  void _emit(RealtimeEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  @override
  Future<void> start(RealtimeStart start) async {
    _manual = start.manualTurns;
    final url = config.url;
    log?.call('connecting to ${url.replace(query: '')}');
    List<RealtimeToolSpec> tools;
    try {
      tools = await toolbox.list();
    } catch (e) {
      tools = const [];
      _emit(RealtimeWarning('tools: $e'));
    }
    _toolNames.addAll(tools.map((t) => t.name));
    if (toolbox case final CombinedToolbox box when box.problems.isNotEmpty) {
      for (final problem in box.problems) {
        _emit(RealtimeWarning(problem));
      }
    }
    if (_closing) return;
    try {
      _socket = await _connector(url, _authHeaders(url, config.apiKey.trim()));
    } catch (e) {
      _finish(error: realtimeConnectError(e));
      return;
    }
    if (_closing) {
      await _socket?.close();
      return;
    }
    _sub = _socket!.messages.listen(
      _onMessage,
      onError: (Object e) => _finish(error: describeRealtimeError(e)),
      onDone: () {
        final reason = _socket?.closeReason;
        _finish(
          error: _closing
              ? null
              : 'connection closed${reason == null ? '' : ' ($reason)'}',
        );
      },
    );
    _send(_sessionUpdate(start, tools));
    if (_replaysHistory && start.history.isNotEmpty) {
      for (final turn in start.history) {
        _send(_historyItem(turn));
      }
      log?.call('replayed ${start.history.length} earlier lines');
    }
    _readyTimer = Timer(readyTimeout, () {
      if (!_ready) _finish(error: 'no answer from the provider');
    });
  }

  /// OpenAI takes the earlier exchanges as the conversation's own items,
  /// which the model follows far better than the same lines in its
  /// instructions: from there "turn it off" missed the AC it had just
  /// turned on. xAI gets them in the instructions.
  bool get _replaysHistory => config.provider == RealtimeProvider.openai;

  static Map<String, Object?> _historyItem(RealtimeTurn turn) => {
    'type': 'conversation.item.create',
    'item': {
      'type': 'message',
      'role': turn.user ? 'user' : 'assistant',
      'content': [
        {'type': turn.user ? 'input_text' : 'output_text', 'text': turn.text},
      ],
    },
  };

  Map<String, Object?> _sessionUpdate(
    RealtimeStart start,
    List<RealtimeToolSpec> tools,
  ) {
    final added = realtimeContextText(
      context: start.context,
      history: _replaysHistory ? const [] : start.history,
    );
    final instructions = [
      config.instructions.trim().isEmpty
          ? defaultInstructions
          : config.instructions.trim(),
      if (added.isNotEmpty) added,
    ].join('\n\n');
    const format = {'type': 'audio/pcm', 'rate': rate};
    final language = start.language.split(RegExp('[-_]')).first.toLowerCase();
    final toolList = [for (final tool in tools) tool.toJson()];
    final xaiTools = [
      ...toolList,
      if (config.search) {'type': 'web_search'},
      if (config.xSearch) {'type': 'x_search'},
    ];
    final turnDetection = _manual ? null : _serverVad;
    final session = switch (config.provider) {
      RealtimeProvider.openai => {
        'type': 'realtime',
        'model': config.effectiveModel,
        'instructions': instructions,
        'output_modalities': ['audio'],
        'audio': {
          'input': {
            'format': format,
            'transcription': {
              'model': transcribeModel,
              if (language.length == 2) 'language': language,
            },
            'turn_detection': turnDetection == null
                ? null
                : _openAiTurnDetection,
          },
          'output': {
            'format': format,
            'voice': config.effectiveVoice,
            if (config.speed != 1) 'speed': config.speed,
          },
        },
        if (config.reasoning.isNotEmpty)
          'reasoning': {'effort': config.reasoning},
        if (toolList.isNotEmpty) 'tools': toolList,
        if (toolList.isNotEmpty) 'tool_choice': 'auto',
      },
      RealtimeProvider.xai => {
        'voice': config.effectiveVoice,
        'instructions': instructions,
        'turn_detection': turnDetection,
        'audio': {
          'input': {
            'format': format,
            if (language.length == 2)
              'transcription': {'language_hint': language},
          },
          'output': {
            'format': format,
            if (config.speed != 1) 'speed': config.speed,
          },
        },
        if (xaiTools.isNotEmpty) 'tools': xaiTools,
      },
      RealtimeProvider.gemini => throw UnsupportedError(
        'Gemini speaks the Live API (GeminiLiveBackend)',
      ),
      RealtimeProvider.vercel => throw UnsupportedError(
        'The gateway runs the backend of its model\'s provider '
        '(gatewayBackend)',
      ),
    };
    return {'type': 'session.update', 'session': session};
  }

  void _send(Map<String, Object?> message) {
    final socket = _socket;
    if (socket == null || _closing) return;
    final type = '${message['type'] ?? ''}';
    if (type != 'input_audio_buffer.append') _remember('> $type');
    try {
      socket.send(jsonEncode(message));
    } catch (e) {
      _note('send', 'send failed: $e');
    }
  }

  @override
  void sendAudio(Uint8List pcm) {
    if (!_ready || pcm.isEmpty) return;
    _send({'type': 'input_audio_buffer.append', 'audio': base64Encode(pcm)});
  }

  /// The server's speech detection, unless the session takes the turns
  /// (manual, while Ground Control follows the user).
  static const _serverVad = {
    'type': 'server_vad',
    'silence_duration_ms': 500,
    'prefix_padding_ms': 300,
  };

  /// OpenAI's: the session decides whether speech is the user (userTurn).
  static const _openAiTurns = {
    ..._serverVad,
    'create_response': false,
    'interrupt_response': false,
  };

  static const _openAiSemanticTurns = {
    'type': 'semantic_vad',
    'create_response': false,
    'interrupt_response': false,
  };

  Map<String, Object?> get _openAiTurnDetection =>
      config.semanticVad ? _openAiSemanticTurns : _openAiTurns;

  bool _manual = false;

  @override
  void endTurn() {
    if (!_manual) return;
    // An empty buffer is refused with an error, which is harmless here.
    _send({'type': 'input_audio_buffer.commit'});
    if (config.provider == RealtimeProvider.xai) {
      // With turn_detection off xAI runs "client_controlled" and answers
      // the commit itself. A reply asked for as well was taken as a second
      // turn whenever xAI had started its own answer by the time it came:
      // the same answer twice, the second one after a note that the reply
      // was already spoken.
      if (_responding && !_cancelled) {
        _send({'type': 'response.cancel'});
        _cancelled = true;
      }
      return;
    }
    if (_responding) {
      // The user's turn wins over an answer still open on the server.
      if (!_cancelled) _send({'type': 'response.cancel'});
      _cancelled = true;
      _turnWaiting = true;
    } else {
      _replyToTurn();
    }
  }

  @override
  void autoTurns() {
    if (!_manual) return;
    _manual = false;
    log?.call('speech detection back to the server');
    _send({
      'type': 'session.update',
      'session': switch (config.provider) {
        RealtimeProvider.openai => {
          'type': 'realtime',
          'audio': {
            'input': {'turn_detection': _openAiTurnDetection},
          },
        },
        _ => {'turn_detection': _serverVad},
      },
    });
  }

  String _toldSpeaker = '';

  /// A system item: the model reads it with the conversation, and it says
  /// nothing back for it.
  @override
  void speaker(String name) {
    if (!_ready || name == _toldSpeaker) return;
    _toldSpeaker = name;
    _send({
      'type': 'conversation.item.create',
      'item': {
        'type': 'message',
        'role': 'system',
        'content': [
          {'type': 'input_text', 'text': realtimeSpeakerText(name)},
        ],
      },
    });
  }

  @override
  void userTurn({required bool keep}) {
    if (!_clientTurns) return;
    if (keep) {
      // The user's turn wins over an answer still open on the server: one
      // the kiosk stopped whose cancel has not landed, or one that started
      // as the user spoke.
      if (_responding) {
        if (!_cancelled) _send({'type': 'response.cancel'});
        _cancelled = true;
        _turnWaiting = true;
      } else {
        _replyToTurn();
      }
      return;
    }
    final item = _lastSpeechItem;
    if (item.isEmpty) return;
    _dropped.add(item);
    _send({'type': 'conversation.item.delete', 'item_id': item});
  }

  void _replyToTurn() {
    _turnEvent = 'turn_${++_turnCount}';
    _send({'type': 'response.create', 'event_id': _turnEvent});
  }

  /// Instructions on the response replace the session's for that answer
  /// only. A system item with the same words was ignored by xAI.
  @override
  void speak(String line) => _send({
    'type': 'response.create',
    'response': {'instructions': realtimeSpeakPrompt(line)},
  });

  @override
  void interrupted(String itemId, int playedMs) {
    _turnEpoch++;
    if (_responding && !_serverInterrupted && !_cancelled) {
      _send({'type': 'response.cancel'});
      _cancelled = true;
    }
    if (itemId.isEmpty) return;
    _send({
      'type': 'conversation.item.truncate',
      'item_id': itemId,
      'content_index': 0,
      'audio_end_ms': playedMs < 0 ? 0 : playedMs,
    });
  }

  void _onMessage(Object? raw) {
    final Map<String, Object?> msg;
    try {
      msg =
          (jsonDecode(raw is String ? raw : utf8.decode(raw as List<int>))
                  as Map)
              .cast<String, Object?>();
    } catch (e) {
      _note('message', 'unreadable message: ${realtimeLogText('$e')}');
      return;
    }
    final type = '${msg['type'] ?? ''}';
    if (!type.endsWith('.delta')) {
      final id = msg['item_id'] ?? msg['response_id'] ?? '';
      _remember('< $type${'$id'.isEmpty ? '' : ' ${'$id'.split('-').first}'}');
    }
    switch (type) {
      case 'session.updated':
        _markReady();
      case 'session.created':
        // Some servers only confirm the update through a later event: the
        // session is usable once it exists, if nothing else comes.
        Timer(const Duration(seconds: 2), _markReady);
      case 'error':
        _onError(msg['error']);
      case 'conversation.item.added' || 'conversation.item.created':
        if (msg['item'] case final Map item) {
          final ack = _imageAcksByItem['${item['id'] ?? ''}'];
          if (ack != null && !ack.isCompleted) ack.complete(true);
        }
      case 'input_audio_buffer.speech_started':
        _turnEpoch++;
        _serverInterrupted = _responding && !_clientTurns;
        _emit(RealtimeSpeechStarted(audioMs: _audioMs(msg['audio_start_ms'])));
      case 'input_audio_buffer.speech_stopped':
        _lastSpeechItem = '${msg['item_id'] ?? ''}';
        _emit(RealtimeSpeechStopped(audioMs: _audioMs(msg['audio_end_ms'])));
      case 'conversation.item.input_audio_transcription.delta'
          when !_dropped.contains('${msg['item_id'] ?? ''}'):
        final id = '${msg['item_id'] ?? ''}';
        final text = '${_userText[id] ?? ''}${msg['delta'] ?? ''}';
        _userText[id] = text;
        _emit(RealtimeUserText(text, complete: false));
      case 'conversation.item.input_audio_transcription.updated':
        final text = '${msg['transcript'] ?? msg['text'] ?? ''}';
        if (text.isNotEmpty) _emit(RealtimeUserText(text, complete: false));
      case 'conversation.item.input_audio_transcription.completed'
          when !_dropped.contains('${msg['item_id'] ?? ''}'):
        final id = '${msg['item_id'] ?? ''}';
        _userText.remove(id);
        final text = '${msg['transcript'] ?? ''}'.trim();
        if (text.isNotEmpty) {
          _emit(RealtimeUserText(text));
        } else {
          // The model still heard the audio and may answer it.
          log?.call('heard no words in that speech');
        }
      case 'conversation.item.input_audio_transcription.failed':
        // The model still heard the user. Only the overlay goes without
        // their words.
        final error = msg['error'] is Map ? msg['error'] as Map : const {};
        final reason = '${error['code'] ?? error['message'] ?? 'unknown'}';
        log?.call('transcription failed: $reason');
        if (!_transcriptionWarned) {
          _transcriptionWarned = true;
          _emit(
            RealtimeWarning(
              'transcription with $transcribeModel failed: $reason',
            ),
          );
        }
      case 'response.created':
        _responding = true;
        _serverInterrupted = false;
        _cancelled = false;
        _responseDone = false;
        _answer.clear();
        _emit(const RealtimeResponseStarted());
      case 'response.output_audio.delta' || 'response.audio.delta':
        final delta = msg['delta'];
        if (delta is String && delta.isNotEmpty) {
          try {
            _emit(
              RealtimeAudio('${msg['item_id'] ?? ''}', base64Decode(delta)),
            );
          } catch (e) {
            _note('audio', 'unreadable audio: $e');
          }
        }
      case 'response.output_audio_transcript.delta' ||
          'response.audio_transcript.delta' ||
          'response.output_text.delta' ||
          'response.text.delta':
        final delta = '${msg['delta'] ?? ''}';
        if (delta.isNotEmpty) {
          _answer.write(delta);
          _emit(RealtimeAnswerText(spokenText('$_answer')));
        }
      case 'response.output_audio_transcript.done' ||
          'response.audio_transcript.done':
        final text = '${msg['transcript'] ?? ''}';
        if (text.isNotEmpty) {
          _answer
            ..clear()
            ..write(text);
        }
        final said = '$_answer';
        if (said.contains(_segmentTag)) {
          log?.call(
            'answer repeated what it already said, events before it: '
            '${_recent.join(', ')}',
          );
        }
        _emit(RealtimeAnswerText(spokenText(said).trim(), complete: true));
      case 'response.function_call_arguments.done':
        unawaited(
          _runTool(
            '${msg['call_id'] ?? ''}',
            '${msg['name'] ?? ''}',
            '${msg['arguments'] ?? ''}',
          ),
        );
      case 'response.done':
        _responding = false;
        _responseDone = true;
        final response = msg['response'];
        if (response is Map && response['status'] == 'incomplete') {
          // Cut short by the provider: its output limit or a content
          // filter. What was said of it still plays.
          final details = response['status_details'];
          log?.call(
            'answer incomplete: '
            '${details is Map ? details['reason'] ?? details : 'no reason given'}',
          );
        }
        if (response is Map && response['status'] == 'failed') {
          final details = response['status_details'];
          final error = details is Map ? details['error'] : null;
          _emit(
            RealtimeWarning(
              error is Map
                  ? '${error['message'] ?? 'the answer failed'}'
                  : 'the answer failed',
            ),
          );
        }
        _emit(const RealtimeResponseDone());
        if (_turnWaiting) {
          _turnWaiting = false;
          // The reply answers any tool outputs already in the conversation
          // too.
          if (_calls == 0) _outputsPending = false;
          _replyToTurn();
        }
        _answerTools();
      case _ when _failure(type):
        // A failure the kiosk has no handling for, named by the provider.
        log?.call('$type: ${realtimeLogText(msg['error'] ?? msg)}');
    }
  }

  static int? _audioMs(Object? value) => value is num ? value.round() : null;

  static bool _failure(String type) =>
      type.contains('fail') ||
      type.contains('error') ||
      type.contains('incomplete');

  void _markReady() {
    if (_ready || _closing) return;
    _ready = true;
    _readyTimer?.cancel();
    log?.call('session ready');
    _emit(const RealtimeReady());
  }

  /// Errors the protocol produces in normal use: a cancel with nothing to
  /// cancel, a truncate past what was sent.
  static bool _benign(String code, String message) =>
      code == 'response_cancel_not_active' ||
      message.contains('no active response') ||
      message.toLowerCase().contains('truncat');

  void _onError(Object? error) {
    final map = error is Map ? error : const {};
    final code = '${map['code'] ?? ''}';
    final imageAck = _imageAcksByEvent['${map['event_id'] ?? ''}'];
    if (imageAck != null) {
      log?.call('image item refused (${code.isEmpty ? 'error' : code})');
      if (!imageAck.isCompleted) imageAck.complete(false);
      return;
    }
    final message = '${map['message'] ?? 'error'}';
    log?.call('error $code: $message');
    if (_ready && _benign(code, message)) return;
    if (_ready &&
        code == 'conversation_already_has_active_response' &&
        _turnEvent.isNotEmpty &&
        map['event_id'] == _turnEvent) {
      // An answer the kiosk had not heard of yet was open, such as one
      // asked for tool outputs a moment before. The turn's reply goes once
      // that answer is done.
      _turnWaiting = true;
      return;
    }
    if (!_ready) {
      _finish(error: message);
      return;
    }
    _emit(RealtimeWarning(message));
  }

  /// xAI runs its web and X searches itself and still reports each one
  /// as a function call, after the answer that used it: web_search,
  /// x_keyword_search and the like. They need no output.
  bool _providerTool(String name) =>
      config.provider == RealtimeProvider.xai &&
      (config.search || config.xSearch) &&
      !_toolNames.contains(name);

  Future<void> _runTool(String callId, String name, String arguments) async {
    if (callId.isEmpty || name.isEmpty) return;
    if (_providerTool(name)) {
      log?.call('provider ran $name');
      return;
    }
    _calls++;
    final epoch = _turnEpoch;
    final display = toolbox.originalName(name);
    _emit(RealtimeToolActivity(display));
    Map<String, Object?> args;
    try {
      final decoded = arguments.isEmpty ? const {} : jsonDecode(arguments);
      args = decoded is Map ? decoded.cast<String, Object?>() : const {};
    } catch (e) {
      log?.call('tool $display: unreadable arguments ($e)');
      args = const {};
    }
    RealtimeToolOutput output;
    try {
      output = await toolbox.call(name, args);
    } catch (e) {
      output = RealtimeToolOutput(jsonEncode({'error': '$e'}), error: true);
    }
    if (!output.error && output.images.isNotEmpty) {
      if (!_supportsToolImages) {
        output = RealtimeToolOutput.unsupportedImages;
      } else {
        final delivered = await _deliverToolImages(
          callId: callId,
          toolName: display,
          images: output.images,
          epoch: epoch,
        );
        if (!delivered) {
          output = RealtimeToolOutput(
            jsonEncode({
              'error':
                  'The image could not be delivered to this turn. '
                  'Do not describe an earlier image as current.',
            }),
            error: true,
          );
        } else {
          final base = output.text.trim();
          output = RealtimeToolOutput(
            base.isEmpty
                ? jsonEncode({
                    'ok': true,
                    'note': 'Fresh image attached in conversation.',
                  })
                : '$base\n(Fresh image attached in conversation.)',
            endConversation: output.endConversation,
          );
        }
      }
    }
    _calls--;
    if (output.error) {
      log?.call('tool $display failed: ${realtimeLogText(output.text)}');
    }
    if (_closing) return;
    _emit(RealtimeToolActivity(display, done: true, error: output.error));
    _send({
      'type': 'conversation.item.create',
      'item': {
        'type': 'function_call_output',
        'call_id': callId,
        'output': output.text,
      },
    });
    if (output.endConversation) {
      _emit(const RealtimeEndRequested());
      return;
    }
    _outputsPending = true;
    _answerTools();
  }

  /// OpenAI's `function_call_output` takes a string only. Inject the tool's
  /// images as a user message item first and wait for the server to confirm
  /// it before returning the tool output, keeping [_calls] nonzero so
  /// `response.create` cannot race ahead of the image.
  Future<bool> _deliverToolImages({
    required String callId,
    required String toolName,
    required List<McpImage> images,
    required int epoch,
  }) async {
    if (_closing || !_ready || epoch != _turnEpoch) return false;
    final seq = ++_imageSeq;
    final itemId = 'ks_img_$seq';
    final eventId = 'ks_img_ev_$seq';
    final ack = Completer<bool>();
    _imageAcksByItem[itemId] = ack;
    _imageAcksByEvent[eventId] = ack;
    try {
      _send({
        'type': 'conversation.item.create',
        'event_id': eventId,
        'item': {
          'id': itemId,
          'type': 'message',
          'role': 'user',
          'content': [
            {
              'type': 'input_text',
              'text': 'Image output from tool $toolName (call $callId).',
            },
            for (final img in images)
              {
                'type': 'input_image',
                'image_url': 'data:${img.mimeType};base64,${img.data}',
              },
          ],
        },
      });
      final accepted = await ack.future.timeout(
        const Duration(seconds: 8),
        onTimeout: () => false,
      );
      if (!accepted || _closing) return false;
      if (epoch != _turnEpoch) {
        _send({'type': 'conversation.item.delete', 'item_id': itemId});
        return false;
      }
      return true;
    } finally {
      _imageAcksByItem.remove(itemId);
      _imageAcksByEvent.remove(eventId);
    }
  }

  void _cancelImageAcks() {
    for (final ack in _imageAcksByItem.values) {
      if (!ack.isCompleted) ack.complete(false);
    }
    _imageAcksByItem.clear();
    _imageAcksByEvent.clear();
  }

  /// Once an answer's tool calls are all back and the answer itself is
  /// done, ask the model to answer the outputs.
  void _answerTools() {
    if (!_outputsPending || _calls > 0 || !_responseDone) return;
    _outputsPending = false;
    _send({'type': 'response.create'});
  }

  void _finish({String? error}) {
    _readyTimer?.cancel();
    _cancelImageAcks();
    if (_events.isClosed) return;
    if (error != null) log?.call('closed: $error');
    _emit(RealtimeClosed(error: error));
    unawaited(_events.close());
  }

  /// Azure OpenAI answers a Bearer key with a redirect to the same address
  /// with the key in the query, and dart:io cannot follow a redirect to
  /// wss. Its own api-key header connects without one.
  static Map<String, String> _authHeaders(Uri url, String key) {
    if (key.isEmpty) return const {};
    final host = url.host.toLowerCase();
    if (host.endsWith('.azure.com') || host.endsWith('.azure.us')) {
      return {'api-key': key};
    }
    return {'Authorization': 'Bearer $key'};
  }

  @override
  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    _cancelImageAcks();
    _readyTimer?.cancel();
    await _sub?.cancel();
    await _socket?.close();
    toolbox.close();
    if (!_events.isClosed) await _events.close();
  }
}

/// Why a connection was not made, for the provider's row. The provider
/// turning it down answers the upgrade with an HTTP status: say what that
/// usually means.
String realtimeConnectError(Object e) {
  final status = RegExp(r'status code: (\d+)').firstMatch('$e')?.group(1);
  return switch (status) {
    '400' || '401' || '403' =>
      'The provider refused the connection (HTTP $status). Check the '
          'API key.',
    '404' => 'The endpoint has no realtime service (HTTP 404).',
    '429' =>
      'The provider is limiting requests (HTTP 429). Check the '
          'account\'s quota.',
    _ => describeRealtimeError(e),
  };
}

String describeRealtimeError(Object e) {
  // The socket's wrapper adds nothing a person needs to read. A failed
  // redirect quotes the address it went to, which can carry a key.
  final text = '$e'
      .replaceFirst('WebSocketChannelException: ', '')
      .replaceAllMapped(
        RegExp(
          r'([?&](?:api[-_]?key|key|token|access_token)=)[^&\s]+',
          caseSensitive: false,
        ),
        (m) => '${m[1]}***',
      );
  return text.length > 200 ? '${text.substring(0, 200)}...' : text;
}
