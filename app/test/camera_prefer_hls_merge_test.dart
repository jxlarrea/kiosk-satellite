import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Prefer MSE over WebRTC merged into Prefer HLS over WebRTC, which now puts
/// HLS first for Go2RTC cameras too.
void main() {
  late SettingsManager settings;

  Future<void> build(Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    final log = Logger();
    settings = SettingsManager(EventBus(), CommandRegistry(log), log);
    await settings.init();
  }

  test('the MSE setting is gone', () {
    expect(
      defs.allSettings.map((def) => def.key),
      isNot(contains('camera.prefer_mse')),
    );
  });

  test('a kiosk that preferred MSE prefers HLS', () async {
    await build({'ks.camera.prefer_mse': true});
    expect(settings.get(defs.cameraPreferHls), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.get('ks.camera.prefer_mse'), isNull);
  });

  test('MSE off leaves Prefer HLS as it was', () async {
    await build({'ks.camera.prefer_mse': false, 'ks.camera.prefer_hls': true});
    expect(settings.get(defs.cameraPreferHls), isTrue);
    await build({'ks.camera.prefer_mse': false});
    expect(settings.get(defs.cameraPreferHls), isFalse);
  });

  test(
    'an older backup that preferred MSE prefers HLS, in either order',
    () async {
      for (final batch in [
        {'camera.prefer_mse': true, 'camera.prefer_hls': false},
        {'camera.prefer_hls': false, 'camera.prefer_mse': true},
      ]) {
        await build({});
        await settings.import(batch);
        expect(settings.get(defs.cameraPreferHls), isTrue, reason: '$batch');
      }
    },
  );

  test('an older backup with MSE off changes nothing', () async {
    await build({'ks.camera.prefer_hls': true});
    expect(await settings.setFromJson('camera.prefer_mse', false), isTrue);
    expect(settings.get(defs.cameraPreferHls), isTrue);
  });
}
