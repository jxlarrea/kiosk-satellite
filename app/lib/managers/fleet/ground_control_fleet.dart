import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Authenticated HTTP client for Ground Control's `/api/fleet/kiosk/*`
/// endpoints. Light notifications ride the existing `/api/kiosk` control
/// WebSocket while snapshots, Native Dashboards and binary blobs travel over
/// HTTP so payloads are never bounded by WebSocket frame limits.
class GroundControlFleetClient {
  GroundControlFleetClient({
    required this.clientFactory,
    this.requestTimeout = const Duration(seconds: 15),
    this.blobTimeout = const Duration(minutes: 10),
  });

  final http.Client Function() clientFactory;
  final Duration requestTimeout;
  final Duration blobTimeout;

  String? baseUrl;
  String? ticket;
  String? deviceId;
  String Function() haToken = () => '';

  bool get ready =>
      baseUrl != null &&
      baseUrl!.isNotEmpty &&
      ticket != null &&
      ticket!.isNotEmpty &&
      deviceId != null &&
      deviceId!.isNotEmpty;

  Map<String, String> _headers({String? contentType}) => {
    'Content-Type': ?contentType,
    if (haToken().isNotEmpty) 'Authorization': 'Bearer ${haToken()}',
    'X-Kiosk-Device': ?deviceId,
    'X-Kiosk-Ticket': ?ticket,
  };

  Future<(int, Map<String, Object?>?)> getJson(String path) async {
    if (!ready) return (0, null);
    final client = clientFactory();
    try {
      final res = await client
          .get(Uri.parse('$baseUrl$path'), headers: _headers())
          .timeout(requestTimeout);
      return (res.statusCode, _decode(res.body));
    } catch (_) {
      return (0, null);
    } finally {
      client.close();
    }
  }

  Future<(int, Map<String, Object?>?)> postJson(
    String path,
    Map<String, Object?> body,
  ) async {
    if (!ready) return (0, null);
    final client = clientFactory();
    try {
      final res = await client
          .post(
            Uri.parse('$baseUrl$path'),
            headers: _headers(contentType: 'application/json'),
            body: jsonEncode(body),
          )
          .timeout(requestTimeout);
      return (res.statusCode, _decode(res.body));
    } catch (_) {
      return (0, null);
    } finally {
      client.close();
    }
  }

  Future<bool> putBlob(String sha256Hex, List<int> bytes) async {
    if (!ready) return false;
    final client = clientFactory();
    try {
      final res = await client
          .put(
            Uri.parse('$baseUrl/api/fleet/kiosk/blobs/$sha256Hex'),
            headers: _headers(contentType: 'application/octet-stream'),
            body: bytes,
          )
          .timeout(blobTimeout);
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }

  Future<Uint8List?> getBlob(String sha256Hex) async {
    if (!ready) return null;
    final client = clientFactory();
    try {
      final res = await client
          .get(
            Uri.parse('$baseUrl/api/fleet/kiosk/blobs/$sha256Hex'),
            headers: _headers(),
          )
          .timeout(blobTimeout);
      return res.statusCode == 200 ? res.bodyBytes : null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static Map<String, Object?>? _decode(String raw) {
    if (raw.isEmpty) return null;
    try {
      final v = jsonDecode(raw);
      return v is Map ? v.cast<String, Object?>() : null;
    } catch (_) {
      return null;
    }
  }
}
