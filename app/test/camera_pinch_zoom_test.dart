import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;

/// Pinch to zoom a single camera (issue #286). The gesture lives in the
/// native camera view, so what a Dart test holds onto is the wiring: the
/// setting and the one gate the view applies it under.
void main() {
  test('the setting is registered and on by default', () {
    expect(defs.cameraPinchZoom.defaultValue, isTrue);
    expect(defs.cameraPinchZoom.category, 'Cameras');
    expect(defs.allSettings, contains(defs.cameraPinchZoom));
  });

  test('the native camera view zooms one camera, never the screensaver', () {
    // _zoomId is the single gate: the setting, an interactive view (never
    // the screensaver, whose touches wake the kiosk), and the expanded or
    // only camera.
    final player = File(
      'lib/ui/camera_player/native_camera_player.dart',
    ).readAsStringSync();
    final gate = RegExp(
      r'String\? get _zoomId \{(.*?)\n  \}',
      dotAll: true,
    ).firstMatch(player)?.group(1);
    expect(gate, isNotNull);
    expect(gate, contains('!widget.interactive'));
    expect(gate, contains('defs.cameraPinchZoom'));
    expect(gate, contains('cameras.length == 1'));
    expect(gate, contains('_focus'));
  });

  test('the remote admin shows the row with the other playback settings', () {
    final remote = File('remote-ui/static/cameras.js').readAsStringSync();
    final keys = RegExp(
      r'const playbackKeys = \[(.*?)\];',
      dotAll: true,
    ).firstMatch(remote)?.group(1);
    expect(keys, isNotNull);
    expect(keys, contains("'camera.pinch_zoom'"));
    // Right after the sound toggle, as on the device.
    expect(
      keys!.indexOf("'camera.pinch_zoom'"),
      greaterThan(keys.indexOf("'camera.single_audio'")),
    );
    expect(
      keys.indexOf("'camera.pinch_zoom'"),
      lessThan(keys.indexOf("'camera.auto_dismiss_seconds'")),
    );
  });
}
