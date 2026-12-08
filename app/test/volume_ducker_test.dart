import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/sendspin/volume_ducker.dart';

void main() {
  test(
    'factor changes keep the original volume and restoration resets capture',
    () async {
      var current = 60;
      final writes = <int>[];
      final ducker = VolumeDucker(
        capture: () async => [
          DuckingVolume(current, (level) async {
            writes.add(level);
            current = level;
            return true;
          }),
        ],
        onError: (error) => fail('$error'),
      );
      await ducker.update(active: true, factor: .1);
      await ducker.update(active: true, factor: .1);
      await ducker.update(active: true, factor: .25);
      expect(ducker.volume, 60);
      await ducker.update(active: false, factor: .25);
      expect(writes, [6, 15, 60]);
      current = 80;
      await ducker.update(active: true, factor: .1);
      await ducker.close();
      expect(writes, [6, 15, 60, 8, 80]);
    },
  );

  test('ending a turn during a slow duck restores after the write', () async {
    final gate = Completer<bool>();
    final writes = <int>[];
    final ducker = VolumeDucker(
      capture: () async => [
        DuckingVolume(70, (level) {
          writes.add(level);
          return writes.length == 1 ? gate.future : Future.value(true);
        }),
      ],
      onError: (error) => fail('$error'),
    );
    final start = ducker.update(active: true, factor: .1);
    await pumpEventQueue();
    final end = ducker.update(active: false, factor: .1);
    expect(writes, [7]);
    gate.complete(true);
    await Future.wait([start, end]);
    expect(writes, [7, 70]);
    expect(ducker.volume, isNull);
  });

  test('ending while volume is being read makes no temporary write', () async {
    final gate = Completer<List<DuckingVolume>?>();
    final writes = <int>[];
    final ducker = VolumeDucker(
      capture: () => gate.future,
      onError: (error) => fail('$error'),
    );
    final start = ducker.update(active: true, factor: .1);
    await pumpEventQueue();
    final end = ducker.close();
    gate.complete([
      DuckingVolume(70, (level) async {
        writes.add(level);
        return true;
      }),
    ]);
    await Future.wait([start, end]);
    expect(writes, isEmpty);
  });

  test('close restores an in-flight write and rejects later updates', () async {
    final gate = Completer<bool>();
    final writes = <int>[];
    final ducker = VolumeDucker(
      capture: () async => [
        DuckingVolume(70, (level) {
          writes.add(level);
          return writes.length == 1 ? gate.future : Future.value(true);
        }),
      ],
      onError: (error) => fail('$error'),
    );
    final start = ducker.update(active: true, factor: .1);
    await pumpEventQueue();
    final close = ducker.close();
    gate.complete(true);
    await Future.wait([start, close]);
    await ducker.update(active: true, factor: .1);
    expect(writes, [7, 70]);
  });

  test('group ducking to zero restores exact room levels', () async {
    final levels = [7, 43];
    final ducker = VolumeDucker(
      capture: () async => [
        for (var i = 0; i < levels.length; i++)
          DuckingVolume(levels[i], (value) async {
            levels[i] = value;
            return true;
          }),
      ],
      onError: (error) => fail('$error'),
    );
    await ducker.update(active: true, factor: 0);
    expect(levels, [0, 0]);
    await ducker.close();
    expect(levels, [7, 43]);
  });

  test(
    'manual volume changes stay ducked and become the restored volume',
    () async {
      final writes = <int>[];
      Future<bool> write(int level) async {
        writes.add(level);
        return true;
      }

      final ducker = VolumeDucker(
        capture: () async => [DuckingVolume(60, write)],
        onError: (error) => fail('$error'),
      );
      await ducker.update(active: true, factor: .1);
      expect(await ducker.setVolume(80, write), isTrue);
      expect(writes, [6, 8]);
      expect(ducker.volume, 80);
      await ducker.close();
      expect(writes, [6, 8, 80]);
    },
  );

  test(
    'failed and partial writes retain the original levels for restoration',
    () async {
      final levels = [20, 70];
      var failSecond = true;
      final errors = <Object>[];
      final ducker = VolumeDucker(
        capture: () async => [
          for (var i = 0; i < levels.length; i++)
            DuckingVolume(levels[i], (value) async {
              if (i == 1 && failSecond) throw StateError('offline');
              levels[i] = value;
              return true;
            }),
        ],
        onError: errors.add,
      );
      await ducker.update(active: true, factor: .1);
      expect(levels, [2, 70]);
      expect(errors, hasLength(1));
      failSecond = false;
      await ducker.close();
      expect(levels, [20, 70]);
    },
  );

  group('a level someone else sets during the turn (issue #1768)', () {
    late List<int> writes;
    Future<bool> write(int level) async {
      writes.add(level);
      return true;
    }

    VolumeDucker ducker({Duration announcement = const Duration(hours: 1)}) =>
        VolumeDucker(
          capture: () async => [DuckingVolume(40, write)],
          onError: (error) => fail('$error'),
          announcement: announcement,
        );

    setUp(() => writes = []);

    test('stays at the end of the turn', () async {
      final d = ducker();
      await d.update(active: true, factor: .1);
      d.report(4);
      expect(d.volume, 40);
      d.report(20);
      expect(d.volume, 20);
      await d.update(active: true, factor: .1);
      await d.update(active: false, factor: .1);
      expect(writes, [4]);
      expect(d.volume, isNull);
      // The next turn starts from what the player is on then.
      await d.update(active: true, factor: .1);
      await d.close();
      expect(writes, [4, 4, 40]);
    });

    test('the echo may come before the write is answered', () async {
      final gate = Completer<bool>();
      final d = VolumeDucker(
        capture: () async => [
          DuckingVolume(40, (level) {
            writes.add(level);
            return writes.length == 1 ? gate.future : Future.value(true);
          }),
        ],
        onError: (error) => fail('$error'),
      );
      final duck = d.update(active: true, factor: .1);
      await pumpEventQueue();
      d.report(40);
      d.report(4);
      gate.complete(true);
      await duck;
      d.report(20);
      await d.update(active: false, factor: .1);
      expect(writes, [4]);
    });

    test('a report from before the duck is not one', () async {
      final d = ducker();
      await d.update(active: true, factor: .1);
      d.report(40);
      d.report(35);
      await d.update(active: false, factor: .1);
      expect(writes, [4, 40]);
    });

    test('an announcement that puts the level back is not one', () async {
      final d = ducker();
      await d.update(active: true, factor: .1);
      d.report(4);
      d.report(75);
      d.report(4);
      expect(d.volume, 40);
      await d.update(active: false, factor: .1);
      expect(writes, [4, 40]);
    });

    test('an announcement over after the turn is restored then', () async {
      final d = ducker();
      await d.update(active: true, factor: .1);
      d.report(4);
      d.report(75);
      await d.update(active: false, factor: .1);
      expect(writes, [4]);
      d.report(75);
      d.report(4);
      await d.update(active: false, factor: .1);
      expect(writes, [4, 40]);
      // Only once.
      d.report(4);
      await d.update(active: false, factor: .1);
      expect(writes, [4, 40]);
    });

    test('the temporary level long after the turn is left alone', () async {
      final d = ducker(announcement: const Duration(milliseconds: 10));
      await d.update(active: true, factor: .1);
      d.report(4);
      d.report(20);
      await d.update(active: false, factor: .1);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      d.report(4);
      await d.update(active: false, factor: .1);
      expect(writes, [4]);
    });

    test(
      'the slider after it ducks again and sets the restored level',
      () async {
        final d = ducker();
        await d.update(active: true, factor: .1);
        d.report(4);
        d.report(20);
        expect(await d.setVolume(50, write), isTrue);
        expect(d.volume, 50);
        // The echo of the level it was on is not someone else's.
        d.report(20);
        d.report(5);
        await d.update(active: false, factor: .1);
        expect(writes, [4, 5, 50]);
      },
    );

    test('a failed duck still restores', () async {
      var refuse = true;
      final errors = <Object>[];
      final d = VolumeDucker(
        capture: () async => [
          DuckingVolume(40, (level) async {
            writes.add(level);
            return !refuse;
          }),
        ],
        onError: errors.add,
      );
      await d.update(active: true, factor: .1);
      d.report(4);
      d.report(20);
      refuse = false;
      await d.update(active: false, factor: .1);
      expect(writes, [4, 40]);
      expect(errors, hasLength(1));
    });

    test('rooms asked at the end keep the ones set meanwhile', () async {
      final levels = [40, 60, 30];
      final d = VolumeDucker(
        capture: () async => [
          for (var i = 0; i < levels.length; i++)
            DuckingVolume(
              levels[i],
              (value) async {
                levels[i] = value;
                return true;
              },
              read: () async =>
                  i == 2 ? throw StateError('offline') : levels[i],
            ),
        ],
        onError: (error) => fail('$error'),
      );
      await d.update(active: true, factor: .1);
      expect(levels, [4, 6, 3]);
      levels[0] = 20;
      await d.update(active: false, factor: .1);
      expect(levels, [20, 60, 30]);
      expect(d.volume, isNull);
    });

    test('a room set meanwhile is all there was to restore', () async {
      var level = 40;
      final d = VolumeDucker(
        capture: () async => [
          DuckingVolume(level, (value) async {
            writes.add(value);
            level = value;
            return true;
          }, read: () async => level),
        ],
        onError: (error) => fail('$error'),
      );
      await d.update(active: true, factor: .1);
      level = 20;
      // Its reports are not followed: the room is asked.
      d.report(4);
      d.report(75);
      await d.update(active: false, factor: .1);
      expect(writes, [4]);
      expect(level, 20);
      await d.update(active: true, factor: .1);
      await d.close();
      expect(writes, [4, 2, 20]);
    });
  });
}
