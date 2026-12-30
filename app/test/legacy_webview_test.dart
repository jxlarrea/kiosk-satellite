import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;

/// Issues #302 and #2212: old GPUs that cannot hand Flutter's overlay frames
/// back or lock them for CPU read abort the process the moment a hybrid
/// composition WebView appears, so every InAppWebView has to be drawn through
/// a texture there instead. The switch is written natively before Dart runs,
/// which makes the key a contract between the two.
void main() {
  test('the legacy WebView renderer is a Device setting, off by default', () {
    expect(defs.allSettings, contains(defs.legacyWebView));
    expect(defs.legacyWebView.key, 'render.legacy_webview');
    expect(defs.legacyWebView.defaultValue, isFalse);
    expect(defs.legacyWebView.category, 'Device');
  });

  test('the native probe writes the key this setting reads', () {
    final guard = File(
      'android/app/src/main/kotlin/me/jxl/kiosk_satellite/'
      'WebViewCompositingGuard.kt',
    ).readAsStringSync();
    // shared_preferences prefixes its own keys with "flutter.", the
    // settings store prefixes its own with "ks.".
    expect(guard, contains('"flutter.ks.${defs.legacyWebView.key}"'));
    // Probe v1 only checked acquireLatestImage() and missed drivers that
    // fail locking planes for CPU access in getPlanes() (issue #2212).
    expect(guard, contains('PROBE_VERSION = 2L'));
    expect(guard, contains('image.planes'));
    // The stamp is committed before the probe runs so a driver that dies
    // inside EGL takes the app down once rather than at every launch.
    final stamp = guard.indexOf('putLong(PROBED');
    final probe = guard.indexOf('producerFormatMismatches()');
    expect(stamp, greaterThan(0));
    expect(stamp, lessThan(probe));
  });

  test('every InAppWebView follows the setting', () {
    final pattern = RegExp(r'(?<![A-Za-z0-9_])InAppWebView\(');
    final flag = RegExp(
      r'useHybridComposition:\s*![^,]*\.settings\.get\(\s*defs\.legacyWebView\s*,?\s*\)',
    );
    var total = 0;
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      final views = pattern.allMatches(source).length;
      if (views == 0) continue;
      total += views;
      expect(
        source.contains('useHybridComposition: true'),
        isFalse,
        reason: '${entity.path} hard-codes useHybridComposition: true',
      );
      expect(
        flag.allMatches(source).length,
        views,
        reason:
            '${entity.path} has $views InAppWebView(s) without '
            'useHybridComposition wired to defs.legacyWebView',
      );
    }
    expect(total, 6);
  });
}
