import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiosk_satellite/managers/voice/realtime/gateway_realtime.dart';
import 'package:kiosk_satellite/managers/voice/realtime/gemini_live_backend.dart';
import 'package:kiosk_satellite/managers/voice/realtime/mcp_client.dart';
import 'package:kiosk_satellite/managers/voice/realtime/openai_realtime_backend.dart';
import 'package:kiosk_satellite/managers/voice/realtime/realtime_backend.dart';
import 'package:kiosk_satellite/managers/voice/realtime/realtime_tools.dart';

Future<void> _pump() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

final _jpegA = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x01, 0xFF, 0xD9]);
// Hardware camera JPEG with trailing zero padding past FF D9.
final _jpegPadded = Uint8List.fromList([
  0xFF,
  0xD8,
  0xFF,
  0xE0,
  0x02,
  0xFF,
  0xD9,
  0x00,
  0x00,
]);
final _pngBytes = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x00,
]);
final _webpStatic = Uint8List.fromList([
  0x52, 0x49, 0x46, 0x46, // RIFF
  0x10, 0x00, 0x00, 0x00,
  0x57, 0x45, 0x42, 0x50, // WEBP
  0x56, 0x50, 0x38, 0x20, // VP8
]);
final _webpAnimated = Uint8List.fromList([
  0x52, 0x49, 0x46, 0x46, // RIFF
  0x16, 0x00, 0x00, 0x00,
  0x57, 0x45, 0x42, 0x50, // WEBP
  0x56, 0x50, 0x38, 0x58, // VP8X
  0x0A, 0x00, 0x00, 0x00,
  0x02, 0x00, 0x00, 0x00, // animation flag
]);

class _Socket implements RealtimeSocket {
  final incoming = StreamController<Object?>();
  final sent = <Map<String, Object?>>[];

  @override
  Stream<Object?> get messages => incoming.stream;

  @override
  String? get closeReason => null;

  @override
  void send(String message) =>
      sent.add((jsonDecode(message) as Map).cast<String, Object?>());

  void server(Map<String, Object?> event) => incoming.add(jsonEncode(event));

  @override
  Future<void> close() => incoming.close();
}

void main() {
  group('McpImage and McpClient', () {
    test('accepts padded JPEGs, line-wrapped base64, PNG and static WebP', () {
      final wrapped =
          '${base64Encode(_jpegPadded).substring(0, 6)}\r\n'
          '${base64Encode(_jpegPadded).substring(6)}';
      final jpeg = McpImage.parseBlock({
        'type': 'image',
        'mimeType': 'image/jpg',
        'data': wrapped,
      });
      expect(jpeg, isNotNull);
      expect(jpeg!.mimeType, 'image/jpeg');
      expect(jpeg.decodeBytes(), _jpegPadded);

      final png = McpImage.parseBlock({
        'type': 'image',
        'mimeType': 'image/png',
        'data': base64Encode(_pngBytes),
      });
      expect(png?.mimeType, 'image/png');

      final webp = McpImage.parseBlock({
        'type': 'image',
        'mimeType': 'image/webp',
        'data': base64Encode(_webpStatic),
      });
      expect(webp?.mimeType, 'image/webp');
    });

    test('rejects animated WebP, SVG, mismatched MIME and oversized data', () {
      expect(
        McpImage.parseBlock({
          'type': 'image',
          'mimeType': 'image/webp',
          'data': base64Encode(_webpAnimated),
        }),
        isNull,
      );
      expect(
        McpImage.parseBlock({
          'type': 'image',
          'mimeType': 'image/svg+xml',
          'data': base64Encode(utf8.encode('<svg></svg>')),
        }),
        isNull,
      );
      expect(
        McpImage.parseBlock({
          'type': 'image',
          'mimeType': 'image/png',
          'data': base64Encode(_jpegA),
        }),
        isNull,
      );
      expect(
        McpImage.parseBlock({
          'type': 'image',
          'mimeType': 'image/jpeg',
          'data': 'A' * (McpImage.maxEncodedInputLength + 4),
        }),
        isNull,
      );
    });

    test('McpToolbox forwards normalized images and fails on bad blocks', () async {
      var mode = 'ok';
      final client = McpClient(
        url: Uri.parse('http://127.0.0.1:8123/api/mcp'),
        client: MockClient((req) async {
          final body = jsonDecode(req.body) as Map;
          final method = body['method'];
          if (method == 'notifications/initialized') {
            return http.Response('', 202);
          }
          final result = switch (method) {
            'tools/list' => {
              'tools': [
                {
                  'name': 'snap',
                  'description': 'Take snapshot',
                  'inputSchema': {'type': 'object', 'properties': {}},
                },
              ],
            },
            'tools/call' => switch (mode) {
              'ok' => {
                'content': [
                  {
                    'type': 'image',
                    'mimeType': 'image/jpeg',
                    'data': base64Encode(_jpegA),
                  },
                ],
              },
              'isError' => {
                'isError': true,
                'content': [
                  {'type': 'text', 'text': 'camera offline'},
                  {
                    'type': 'image',
                    'mimeType': 'image/jpeg',
                    'data': base64Encode(_jpegA),
                  },
                ],
              },
              'tooMany' => {
                'content': [
                  for (var i = 0; i < 5; i++)
                    {
                      'type': 'image',
                      'mimeType': 'image/jpeg',
                      'data': base64Encode(_jpegA),
                    },
                ],
              },
              _ => {
                'content': [
                  {
                    'type': 'image',
                    'mimeType': 'image/jpeg',
                    'data': 'not-base64!',
                  },
                ],
              },
            },
            _ => <String, Object?>{},
          };
          return http.Response(
            jsonEncode({'jsonrpc': '2.0', 'id': body['id'], 'result': result}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final box = McpToolbox(
        client,
        normalizeImage: (bytes, {mimeType}) async =>
            McpImage.fromBytes(_jpegPadded, mimeType: 'image/jpeg'),
      );
      await box.list();

      var out = await box.call('snap', const {});
      expect(out.error, isFalse);
      expect(out.images.single.decodeBytes(), _jpegPadded);

      mode = 'isError';
      out = await box.call('snap', const {});
      expect(out.error, isTrue);
      expect(out.images, isEmpty);

      mode = 'tooMany';
      out = await box.call('snap', const {});
      expect(out.error, isTrue);
      expect(out.images, isEmpty);

      mode = 'bad';
      out = await box.call('snap', const {});
      expect(out.error, isTrue);
      expect(out.images, isEmpty);
      box.close();
    });
  });

  group('CameraToolbox', () {
    test('resolves kiosk default, configured camera names and errors', () async {
      var available = <RealtimeCameraChoice>[
        const RealtimeCameraChoice(
          id: 'kiosk',
          name: 'This kiosk',
          kiosk: true,
        ),
        const RealtimeCameraChoice(
          id: 'cam_3d',
          name: '3D Printer',
          entityId: 'camera.prusa_cam',
        ),
      ];
      final captured = <String>[];
      final box = CameraToolbox(
        cameras: () => available,
        capture: (choice) async {
          captured.add(choice.id);
          return (
            bytes: choice.kiosk ? _jpegA : _pngBytes,
            mimeType: choice.kiosk ? 'image/jpeg' : 'image/png',
          );
        },
      );

      final specs = await box.list();
      expect(specs.single.name, CameraToolbox.cameraSnapshot);
      final cameraProp =
          (specs.single.parameters['properties'] as Map)['camera'] as Map;
      expect(cameraProp['enum'], ['kiosk', 'cam_3d']);

      // Default omitted camera selects the kiosk's own camera.
      var out = await box.call('camera_snapshot', const {});
      expect(out.error, isFalse);
      expect(captured.last, 'kiosk');
      expect(out.images.single.mimeType, 'image/jpeg');

      // Resolves configured camera by human name or entity ID.
      out = await box.call('camera_snapshot', const {'camera': '3d printer'});
      expect(out.error, isFalse);
      expect(captured.last, 'cam_3d');
      expect(out.images.single.mimeType, 'image/png');

      out = await box.call(
        'camera_snapshot',
        const {'camera': 'camera.prusa_cam'},
      );
      expect(out.error, isFalse);
      expect(captured.last, 'cam_3d');

      // Unknown camera lists valid choices.
      out = await box.call('camera_snapshot', const {'camera': 'garage'});
      expect(out.error, isTrue);
      expect(out.text, contains('3D Printer'));

      // Empty camera list explains how to turn one on.
      available = const [];
      out = await box.call('camera_snapshot', const {});
      expect(out.error, isTrue);
      expect(out.text, contains('Settings > Camera'));
    });
  });

  group('GeminiLiveBackend image tool results', () {
    CameraToolbox cameraBox() => CameraToolbox(
      cameras: () => const [
        RealtimeCameraChoice(id: 'kiosk', name: 'This kiosk', kiosk: true),
      ],
      capture: (_) async => (bytes: _jpegA, mimeType: 'image/jpeg'),
    );

    test('attaches FunctionResponse parts on models/gemini-3.8-live', () async {
      final socket = _Socket();
      final backend = GeminiLiveBackend(
        config: const RealtimeConfig(
          provider: RealtimeProvider.gemini,
          model: 'models/gemini-3.8-live',
        ),
        toolbox: cameraBox(),
        connector: (_, _) async => socket,
      );
      final sub = backend.events.listen((_) {});
      await backend.start(const RealtimeStart());
      socket.server({'setupComplete': <String, Object?>{}});
      socket.server({
        'toolCall': {
          'functionCalls': [
            {
              'id': 'c1',
              'name': 'camera_snapshot',
              'args': <String, Object?>{},
            },
          ],
        },
      });
      await _pump();

      final toolMsg = socket.sent.singleWhere(
        (m) => m.containsKey('toolResponse'),
      );
      final fn =
          ((toolMsg['toolResponse'] as Map)['functionResponses'] as List).single
              as Map;
      expect(fn['id'], 'c1');
      final part = ((fn['parts'] as List).single as Map)['inlineData'] as Map;
      expect(part['mimeType'], 'image/jpeg');
      expect(part['data'], base64Encode(_jpegA));
      expect((fn['response'] as Map)['images'], [
        {r'$ref': part['displayName']},
      ]);
      await backend.close();
      await sub.cancel();
    });

    test('refuses images on pre-Gemini-3 models and gateway', () async {
      for (final gateway in [false, true]) {
        final socket = _Socket();
        final wired = gateway
            ? gatewayBackend(
                const RealtimeConfig(
                  provider: RealtimeProvider.vercel,
                  model: 'google/gemini-3.8-live',
                ),
                cameraBox(),
                connector: (_, _) async => socket,
              )
            : GeminiLiveBackend(
                config: const RealtimeConfig(
                  provider: RealtimeProvider.gemini,
                  model: 'gemini-2.5-flash-live',
                ),
                toolbox: cameraBox(),
                connector: (_, _) async => socket,
              );
        final sub = wired.events.listen((_) {});
        await wired.start(const RealtimeStart());
        if (!gateway) {
          socket.server({'setupComplete': <String, Object?>{}});
          socket.server({
            'toolCall': {
              'functionCalls': [
                {
                  'id': 'c1',
                  'name': 'camera_snapshot',
                  'args': <String, Object?>{},
                },
              ],
            },
          });
        } else {
          socket.server({
            'raw': {'setupComplete': <String, Object?>{}},
          });
          socket.server({
            'raw': {
              'toolCall': {
                'functionCalls': [
                  {
                    'id': 'c1',
                    'name': 'camera_snapshot',
                    'args': <String, Object?>{},
                  },
                ],
              },
            },
          });
        }
        await _pump();
        final serialized = jsonEncode(socket.sent);
        expect(serialized, isNot(contains(base64Encode(_jpegA))));
        expect(serialized, contains('No image was delivered'));
        await wired.close();
        await sub.cancel();
      }
    });
  });

  group('OpenAiRealtimeBackend image tool results', () {
    CameraToolbox cameraBox() => CameraToolbox(
      cameras: () => const [
        RealtimeCameraChoice(id: 'kiosk', name: 'This kiosk', kiosk: true),
      ],
      capture: (_) async => (bytes: _jpegA, mimeType: 'image/jpeg'),
    );

    test('delivers input_image on custom Azure deployment name before output', () async {
      final socket = _Socket();
      final backend = OpenAiRealtimeBackend(
        config: const RealtimeConfig(
          provider: RealtimeProvider.openai,
          endpoint: 'wss://my-resource.openai.azure.com/openai/realtime',
          model: 'my-voice-deployment',
        ),
        toolbox: cameraBox(),
        connector: (_, _) async => socket,
      );
      final sub = backend.events.listen((_) {});
      await backend.start(const RealtimeStart());
      socket.server({'type': 'session.updated'});
      await _pump();

      socket.server({
        'type': 'response.created',
        'response': {'id': 'r1'},
      });
      socket.server({
        'type': 'response.function_call_arguments.done',
        'call_id': 'call_1',
        'name': 'camera_snapshot',
        'arguments': '{}',
      });
      socket.server({
        'type': 'response.done',
        'response': {'status': 'completed'},
      });
      await _pump();

      final imgCreate = socket.sent.singleWhere(
        (m) =>
            m['type'] == 'conversation.item.create' &&
            (m['item'] as Map)['type'] == 'message',
      );
      final item = imgCreate['item'] as Map;
      final content = item['content'] as List;
      expect((content[0] as Map)['text'], contains('call_1'));
      expect(
        (content[1] as Map)['image_url'],
        'data:image/jpeg;base64,${base64Encode(_jpegA)}',
      );
      // Output and response.create wait for server confirmation.
      expect(
        socket.sent.where(
          (m) =>
              m['type'] == 'conversation.item.create' &&
              (m['item'] as Map)['type'] == 'function_call_output',
        ),
        isEmpty,
      );

      socket.server({
        'type': 'conversation.item.created',
        'item': {'id': item['id']},
      });
      await _pump();

      final outCreate = socket.sent.singleWhere(
        (m) =>
            m['type'] == 'conversation.item.create' &&
            (m['item'] as Map)['type'] == 'function_call_output',
      );
      expect((outCreate['item'] as Map)['call_id'], 'call_1');
      expect(socket.sent.last['type'], 'response.create');

      await backend.close();
      await sub.cancel();
    });

    test('deletes accepted image item if user barges in mid-delivery', () async {
      final socket = _Socket();
      final backend = OpenAiRealtimeBackend(
        config: const RealtimeConfig(provider: RealtimeProvider.openai),
        toolbox: cameraBox(),
        connector: (_, _) async => socket,
      );
      final sub = backend.events.listen((_) {});
      await backend.start(const RealtimeStart());
      socket.server({'type': 'session.updated'});
      await _pump();

      socket.server({
        'type': 'response.created',
        'response': {'id': 'r1'},
      });
      socket.server({
        'type': 'response.function_call_arguments.done',
        'call_id': 'call_barge',
        'name': 'camera_snapshot',
        'arguments': '{}',
      });
      socket.server({
        'type': 'response.done',
        'response': {'status': 'completed'},
      });
      await _pump();

      final imgCreate = socket.sent.singleWhere(
        (m) =>
            m['type'] == 'conversation.item.create' &&
            (m['item'] as Map)['type'] == 'message',
      );
      final itemId = (imgCreate['item'] as Map)['id'];

      // User starts speaking before the ack lands.
      socket.server({'type': 'input_audio_buffer.speech_started'});
      socket.server({
        'type': 'conversation.item.added',
        'item': {'id': itemId},
      });
      await _pump();

      expect(
        socket.sent.any(
          (m) =>
              m['type'] == 'conversation.item.delete' && m['item_id'] == itemId,
        ),
        isTrue,
      );
      final outCreate = socket.sent.singleWhere(
        (m) =>
            m['type'] == 'conversation.item.create' &&
            (m['item'] as Map)['type'] == 'function_call_output',
      );
      expect(
        (outCreate['item'] as Map)['output'],
        contains('could not be delivered'),
      );

      await backend.close();
      await sub.cancel();
    });

    test('redacts error logs on OpenAI rejection and skips images on xAI', () async {
      final logs = <String>[];
      for (final provider in [RealtimeProvider.openai, RealtimeProvider.xai]) {
        final socket = _Socket();
        final backend = OpenAiRealtimeBackend(
          config: RealtimeConfig(provider: provider),
          toolbox: cameraBox(),
          connector: (_, _) async => socket,
          log: logs.add,
        );
        final sub = backend.events.listen((_) {});
        await backend.start(const RealtimeStart());
        socket.server({'type': 'session.updated'});
        await _pump();

        socket.server({
          'type': 'response.created',
          'response': {'id': 'r1'},
        });
        socket.server({
          'type': 'response.function_call_arguments.done',
          'call_id': 'call_err',
          'name': 'camera_snapshot',
          'arguments': '{}',
        });
        socket.server({
          'type': 'response.done',
          'response': {'status': 'completed'},
        });
        await _pump();

        if (provider == RealtimeProvider.openai) {
          final imgCreate = socket.sent.singleWhere(
            (m) =>
                m['type'] == 'conversation.item.create' &&
                (m['item'] as Map)['type'] == 'message',
          );
          socket.server({
            'type': 'error',
            'error': {
              'event_id': imgCreate['event_id'],
              'code': 'invalid_value',
              'message':
                  'Rejected data:image/jpeg;base64,${base64Encode(_jpegA)}',
            },
          });
          await _pump();
        } else {
          expect(
            socket.sent.any((m) => jsonEncode(m).contains('input_image')),
            isFalse,
          );
        }

        final outCreate = socket.sent.singleWhere(
          (m) =>
              m['type'] == 'conversation.item.create' &&
              (m['item'] as Map)['type'] == 'function_call_output',
        );
        expect(
          (outCreate['item'] as Map)['output'],
          contains(
            provider == RealtimeProvider.openai
                ? 'could not be delivered'
                : 'No image was delivered',
          ),
        );
        await backend.close();
        await sub.cancel();
      }
      expect(logs.join('\n'), isNot(contains(base64Encode(_jpegA))));
    });
  });
}
