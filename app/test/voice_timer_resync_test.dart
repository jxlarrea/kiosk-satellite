import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/voice/voice_manager.dart';

/// The timer resync when Home Assistant takes the satellite again: the
/// kiosk's timers against what HassTimerStatus lists for its device. Home
/// Assistant sends no timer events while the kiosk is not connected.
void main() {
  const device = 'dev1';

  Map<String, Object?> listed(
    String id, {
    String name = '',
    int left = 300,
    bool active = true,
    String deviceId = device,
    int startMinutes = 10,
  }) => {
    'id': id,
    'name': name,
    'device_id': deviceId,
    'start_hours': 0,
    'start_minutes': startMinutes,
    'start_seconds': 0,
    'is_active': active,
    'total_seconds_left': left,
  };

  ({String id, String name, int totalSeconds, int secondsLeft, bool active})
  known(
    String id, {
    String name = '',
    int total = 600,
    int left = 300,
    bool active = true,
  }) => (
    id: id,
    name: name,
    totalSeconds: total,
    secondsLeft: left,
    active: active,
  );

  List<Map<String, Object?>> resync(
    List<Object?> ha,
    List<
      ({String id, String name, int totalSeconds, int secondsLeft, bool active})
    >
    kiosk, {
    Set<String> ringing = const {},
  }) => VoiceManager.timerResync(
    device: device,
    listed: ha,
    known: kiosk,
    ringing: ringing,
  );

  test('timers that agree change nothing', () {
    expect(resync([listed('t1')], [known('t1')]), isEmpty);
  });

  test('a second or two apart is the time the answer took', () {
    expect(resync([listed('t1', left: 298)], [known('t1')]), isEmpty);
    expect(resync([listed('t1', left: 302)], [known('t1')]), isEmpty);
  });

  test('a pause missed while away comes as updated', () {
    expect(
      resync([listed('t1', name: 'pasta', active: false)], [known('t1')]),
      [
        {
          'type': 1,
          'id': 't1',
          'name': 'pasta',
          'totalSeconds': 600,
          'secondsLeft': 300,
          'isActive': false,
        },
      ],
    );
  });

  test('time added while away comes as updated', () {
    final changes = resync([listed('t1', left: 420)], [known('t1')]);
    expect(changes.single['type'], 1);
    expect(changes.single['secondsLeft'], 420);
    expect(changes.single['isActive'], true);
  });

  test('a timer the kiosk lacks comes as updated with its start', () {
    // Started from Home Assistant while away, or held over an app restart.
    expect(
      resync([listed('t9', name: 'tea', left: 125, startMinutes: 3)], const []),
      [
        {
          'type': 1,
          'id': 't9',
          'name': 'tea',
          'totalSeconds': 180,
          'secondsLeft': 125,
          'isActive': true,
        },
      ],
    );
  });

  test('timers of other devices are left out', () {
    expect(resync([listed('t2', deviceId: 'other')], const []), isEmpty);
    // Absent for this device, so a kiosk timer with that id is gone here.
    expect(
      resync([listed('t1', deviceId: 'other')], [known('t1')]).single['type'],
      2,
    );
  });

  test('a timer whose countdown ran out comes as finished', () {
    expect(resync(const [], [known('t1', name: 'pasta', left: -40)]), [
      {
        'type': 3,
        'id': 't1',
        'name': 'pasta',
        'totalSeconds': 600,
        'secondsLeft': 0,
        'isActive': false,
      },
    ]);
    expect(resync(const [], [known('t1', left: 2)]).single['type'], 3);
  });

  test('a timer that ran out over 15 minutes ago comes as cancelled', () {
    expect(resync(const [], [known('t1', left: -900)]).single['type'], 3);
    expect(resync(const [], [known('t1', left: -901)]).single['type'], 2);
    expect(resync(const [], [known('t1', left: -8 * 3600)]).single['type'], 2);
  });

  test('a timer gone with time left comes as cancelled', () {
    expect(resync(const [], [known('t1', left: 200)]).single['type'], 2);
  });

  test('a paused timer gone comes as cancelled', () {
    expect(
      resync(const [], [known('t1', left: 0, active: false)]).single['type'],
      2,
    );
  });

  test('a ringing timer is left to its alert', () {
    expect(resync([listed('t1')], const [], ringing: {'t1'}), isEmpty);
  });

  test('entries that are not timers are skipped', () {
    expect(resync(['x', null, listed('')], const []), isEmpty);
  });

  test('without the device only the kiosk\'s own timers are compared', () {
    // The device lookup failed. A timer the kiosk holds is found by its
    // id, and one it lacks may be another device's, so it is left out.
    final changes = VoiceManager.timerResync(
      device: null,
      listed: [listed('t1', left: 120), listed('t9')],
      known: [known('t1'), known('t2')],
      ringing: const {},
    );
    expect(
      [for (final c in changes) (c['id'], c['type'])],
      [('t1', 1), ('t2', 2)],
    );
  });
}
