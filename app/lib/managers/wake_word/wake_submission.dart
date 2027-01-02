import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../analytics/analytics_manager.dart';
import '../update/update_http_client.dart';
import 'wake_diagnostics.dart';

/// Why a recording did not go out. [code] is what the remote admin gets and
/// turns into words of its own.
enum WakeSubmitFailure {
  terms('terms_required'),
  gone('recording_gone'),
  notKsWake('not_ks_wake'),
  offline('unreachable'),
  busy('too_many'),
  refused('refused');

  const WakeSubmitFailure(this.code);
  final String code;
}

/// Sends one wake word diagnostics recording to the author of Kiosk
/// Satellite, when someone in the KS-Wake Improvement Program presses Submit
/// on it.
///
/// A submission is anonymous. [report] is everything that leaves the kiosk
/// and docs/microphone.md lists it: change one and change the other. No
/// name or address of the kiosk, its network or its owner goes in, and the
/// time is cut down to the day. The one id is random, made for submissions
/// alone, and tells which recordings came from the same kiosk.
class WakeSubmitter {
  WakeSubmitter({
    this.endpoint = defaultEndpoint,
    this.clientFactory = createStrictHttpClient,
    this.timeout = const Duration(seconds: 30),
  });

  static const defaultEndpoint =
      'https://submissions.kiosksatellite.com/v1/submissions';

  /// The version of the terms someone accepts to join the program. Raise it
  /// when they change in a way people have to accept again.
  static const termsVersion = 2;

  /// The internal setting with the version of the terms someone accepted on
  /// this kiosk. Empty after leaving the program.
  static const termsKey = 'wake_submission_terms';

  /// Whether [terms], the value of [termsKey], puts a kiosk in the program.
  static bool joined(String terms) =>
      (int.tryParse(terms) ?? 0) >= termsVersion;

  final String endpoint;
  final http.Client Function() clientFactory;
  final Duration timeout;

  /// Null once the recording arrived.
  Future<WakeSubmitFailure?> send(Map<String, Object?> report) async {
    final client = clientFactory();
    try {
      final response = await client
          .post(
            Uri.parse(endpoint),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(report),
          )
          .timeout(timeout);
      return switch (response.statusCode) {
        200 => null,
        429 || 503 => WakeSubmitFailure.busy,
        >= 500 => WakeSubmitFailure.offline,
        _ => WakeSubmitFailure.refused,
      };
    } on TimeoutException {
      return WakeSubmitFailure.offline;
    } on IOException {
      return WakeSubmitFailure.offline;
    } on http.ClientException {
      return WakeSubmitFailure.offline;
    } finally {
      client.close();
    }
  }

  static final _random = Random.secure();

  /// A new [kioskId] for [report].
  static String newKioskId() => [
    for (var i = 0; i < 8; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  /// [device] is what `getDeviceInfo` answers. Only the fields named here
  /// are read from it: it also holds the kiosk's name and addresses.
  static Map<String, Object?> report({
    required WakeActivation activation,
    required Uint8List wav,
    required Map<String, Object?> device,
    required String language,
    required String kioskId,
    @visibleForTesting String? locale,
  }) {
    final context = activation.context ?? const <String, Object?>{};
    Map<String, Object?> section(String name) => switch (context[name]) {
      final Map m => m.cast<String, Object?>(),
      _ => const {},
    };
    final systemLocale = locale ?? Platform.localeName;
    final at = activation.at;
    String two(int n) => '$n'.padLeft(2, '0');
    final rom = device['rom'];
    final abis = device['abis'];
    return {
      'schema': 1,
      'engine': 'ks_wake',
      'terms': termsVersion,
      'kiosk_id': kioskId,
      'kind': activation.nearMiss ? 'near_miss' : 'activation',
      'stop': activation.stop,
      'wake_word': activation.wakeWord,
      'recorded_on': '${at.year}-${two(at.month)}-${two(at.day)}',
      // English is what the app starts with, so it says little about who
      // is talking. The system's language does then.
      'language': language == 'en' ? systemLocale : language,
      'model': section('model'),
      'detection': {
        'score': activation.score,
        'threshold': activation.threshold,
        ...section('detection'),
      },
      'audio': section('audio'),
      'device': {
        'manufacturer': device['manufacturer'],
        'model': device['model'],
        'codename': device['device'],
        'android': device['osVersion'],
        'sdk': device['sdkInt'],
        'abi': abis is List && abis.isNotEmpty ? abis.first : null,
        'ram_gb': AnalyticsManager.nominalRamGb(device['ramTotal']),
        if (rom is Map) ...{
          'system_image': rom['id'] ?? rom['name'],
          'system_image_version': rom['version'],
        },
        'locale': systemLocale,
      },
      // The version that recorded it, which an update since may have
      // replaced.
      'app': section('app').isNotEmpty
          ? section('app')
          : {
              'version': device['appVersion'],
              'build': '${device['buildNumber'] ?? ''}',
              'at_submission': true,
            },
      'audio_wav': base64Encode(wav),
    };
  }
}
