import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Show TV and line-in was a switch on the Sonos page and one on the
/// Music Assistant page. It is one setting on the Media Player page now,
/// beside Show Bluetooth (issue #1807).
void main() {
  late SettingsManager settings;

  Future<void> build(Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    final log = Logger();
    settings = SettingsManager(EventBus(), CommandRegistry(log), log);
    await settings.init();
  }

  test('the switch of each page is gone and Bluetooth shows by default', () {
    final keys = defs.allSettings.map((def) => def.key);
    expect(keys, isNot(contains('sendspin.sonos_inputs')));
    expect(keys, isNot(contains('sendspin.ma_inputs')));
    expect(defs.sendspinShowInputs.defaultValue, isFalse);
    expect(defs.sendspinShowBluetooth.defaultValue, isTrue);
  });

  test('both sit on the main page and show for a speaker elsewhere', () {
    final media = [
      for (final def in defs.allSettings)
        if (def.category == 'Sendspin' && def.subpage == null && !def.hidden)
          def.key,
    ];
    final at = media.indexOf(defs.sendspinVolumeKeyStep.key);
    expect(media.sublist(at + 1, at + 3), [
      defs.sendspinShowInputs.key,
      defs.sendspinShowBluetooth.key,
    ]);
    for (final def in [defs.sendspinShowInputs, defs.sendspinShowBluetooth]) {
      expect(def.dependsOn, defs.sendspinPlayerSource.key);
      for (final source in ['ha', 'ma', 'sonos']) {
        expect(def.dependsSatisfiedBy(source), isTrue, reason: source);
      }
      expect(def.dependsSatisfiedBy(''), isFalse);
    }
  });

  test('a kiosk keeps what the switch of its source said', () async {
    for (final (source, sonos, ma, shown) in [
      ('sonos', true, false, true),
      ('sonos', false, true, false),
      ('ma', false, true, true),
      ('ma', true, false, false),
      // A source that had no switch: on when either was.
      ('ha', true, false, true),
      ('', false, true, true),
      ('ha', false, false, false),
    ]) {
      await build({
        'ks.sendspin.player_source': source,
        if (source.isNotEmpty) 'ks.sendspin.player': '$source:p1',
        'ks.sendspin.sonos_inputs': sonos,
        'ks.sendspin.ma_inputs': ma,
      });
      final reason = '$source sonos=$sonos ma=$ma';
      expect(settings.get(defs.sendspinShowInputs), shown, reason: reason);
      expect(settings.get(defs.sendspinShowBluetooth), isTrue, reason: reason);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.get('ks.sendspin.sonos_inputs'), isNull, reason: reason);
      expect(prefs.get('ks.sendspin.ma_inputs'), isNull, reason: reason);
    }
  });

  test('a setting already stored wins over the retired switches', () async {
    await build({
      'ks.sendspin.player_source': 'sonos',
      'ks.sendspin.player': 'sonos:p1',
      'ks.sendspin.sonos_inputs': true,
      'ks.sendspin.show_inputs': false,
    });
    expect(settings.get(defs.sendspinShowInputs), isFalse);
  });

  test('an older backup or leader sets it by the followed source', () async {
    for (final (source, batch, shown) in [
      (
        'ma',
        {'sendspin.sonos_inputs': true, 'sendspin.ma_inputs': false},
        false,
      ),
      (
        'ma',
        {'sendspin.ma_inputs': true, 'sendspin.sonos_inputs': false},
        true,
      ),
      (
        'sonos',
        {'sendspin.sonos_inputs': true, 'sendspin.ma_inputs': false},
        true,
      ),
      (
        'ha',
        {'sendspin.sonos_inputs': false, 'sendspin.ma_inputs': true},
        true,
      ),
    ]) {
      await build({
        'ks.sendspin.player_source': source,
        'ks.sendspin.player': '$source:p1',
      });
      for (final MapEntry(:key, :value) in batch.entries) {
        expect(
          await settings.setFromJson(key, value, batch: batch),
          isTrue,
          reason: key,
        );
      }
      expect(
        settings.get(defs.sendspinShowInputs),
        shown,
        reason: '$source $batch',
      );
    }
  });

  test('the other page turned off changes nothing', () async {
    await build({
      'ks.sendspin.player_source': 'ma',
      'ks.sendspin.player': 'ma:p1',
      'ks.sendspin.show_inputs': true,
    });
    expect(await settings.setFromJson('sendspin.sonos_inputs', false), isTrue);
    expect(settings.get(defs.sendspinShowInputs), isTrue);
    expect(await settings.setFromJson('sendspin.ma_inputs', false), isTrue);
    expect(settings.get(defs.sendspinShowInputs), isFalse);
  });
}
