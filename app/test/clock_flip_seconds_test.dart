import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/ui/clock_faces.dart';
import 'package:kiosk_satellite/ui/screensaver_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Show seconds on the Flip Clock (issue #1866): a third card after the
/// minutes, with a switch of its own that is off by default. The three
/// cards are the size that fits them in the room two cards take.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<AppContainer> container(Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://ha.local:8123',
      'ks.ha.token': 'token',
      'ks.screensaver.mode': 'clock',
      'ks.screensaver.clock_style': 'flip',
      ...prefs,
    });
    final c = AppContainer();
    await c.settings.init();
    return c;
  }

  // The change event reaches the face through the bus, a hop after the
  // write returns, so the frame that shows it is the second one.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
  }

  void screen(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  FlipClockFace face(WidgetTester tester) =>
      tester.widget<FlipClockFace>(find.byType(FlipClockFace));

  const screens = [
    Size(960, 480),
    Size(1920, 1080),
    Size(1280, 800),
    Size(1024, 768),
    Size(480, 480),
    Size(800, 1280),
  ];

  test('the switch is off, and shows with the Flip Clock only', () async {
    final c = await container({});
    expect(c.settings.get(defs.screensaverFlipSeconds), false);
    expect(c.settings.visible(defs.screensaverFlipSeconds), true);
    // The digital face's seconds are another switch.
    expect(c.settings.visible(defs.screensaverClockSeconds), false);
    for (final style in ['digital', 'roller', 'hand']) {
      await c.settings.set(defs.screensaverClockStyle, style);
      expect(
        c.settings.visible(defs.screensaverFlipSeconds),
        false,
        reason: style,
      );
    }
  });

  test('two cards keep the size they had', () {
    double h(Size size, {bool vertical = false, double room = 1}) =>
        FlipClockFace.cardHeight(
          size,
          scale: 1,
          vertical: vertical,
          room: room,
        );
    expect(h(const Size(1280, 800)), 800 * 0.72);
    expect(h(const Size(1024, 768)), 1024 * 0.46);
    expect(h(const Size(800, 1280), vertical: true), 1280 * 0.43);
    // The row under the face takes its share of the whole size.
    expect(h(const Size(1024, 768), room: 0.72), 1024 * 0.46 * (1 * 0.72));
  });

  test('three cards fit in the room two take', () {
    for (final size in screens) {
      for (final vertical in [false, true]) {
        final two = FlipClockFace.cardHeight(
          size,
          scale: 1,
          vertical: vertical,
        );
        final three = FlipClockFace.cardHeight(
          size,
          scale: 1,
          vertical: vertical,
          seconds: true,
        );
        final reason = '$size vertical $vertical';
        expect(three, lessThanOrEqualTo(two), reason: reason);
        // Along the cards, their widths or heights and the two gaps: no
        // more than two cards take on the screen that holds them tightest.
        final along = vertical ? three * 3.16 : three * 2.68;
        final most = vertical
            ? size.height * 0.43 * 2.08
            : size.width * 0.46 * 1.76;
        expect(along, lessThanOrEqualTo(most + 1e-6), reason: reason);
        final across = vertical ? three * 0.84 : three;
        expect(
          across,
          lessThanOrEqualTo(vertical ? size.width : size.height),
          reason: reason,
        );
      }
    }
    // The sizes of the issue's answer, on a tablet and an Echo Show 5.
    expect(
      FlipClockFace.cardHeight(const Size(1280, 800), scale: 1, seconds: true),
      closeTo(386.7, 0.1),
    );
    expect(
      FlipClockFace.cardHeight(const Size(960, 480), scale: 1, seconds: true),
      closeTo(290, 0.1),
    );
  });

  test('the row under the face takes height only from three cards', () {
    double h(Size size, {bool vertical = false, required double room}) =>
        FlipClockFace.cardHeight(
          size,
          scale: 1,
          vertical: vertical,
          seconds: true,
          room: room,
        );
    // A tablet's cards are held by the width, well under the height the
    // row leaves, so they keep their size.
    expect(
      h(const Size(1280, 800), room: 0.72),
      h(const Size(1280, 800), room: 1),
    );
    // An Echo Show 5 is wide enough for taller cards than the row leaves
    // room for: they come down to the height two cards have beside it.
    expect(
      h(const Size(960, 480), room: 0.72),
      closeTo(
        FlipClockFace.cardHeight(const Size(960, 480), scale: 1, room: 0.72),
        1e-6,
      ),
    );
    // Stacked, the height holds the cards, so the row takes its share.
    expect(
      h(const Size(800, 1280), vertical: true, room: 0.72),
      closeTo(h(const Size(800, 1280), vertical: true, room: 1) * 0.72, 1e-6),
    );
    // Never taller than the two cards the row already had room under.
    for (final size in screens) {
      for (final vertical in [false, true]) {
        final two = FlipClockFace.cardHeight(
          size,
          scale: 1,
          vertical: vertical,
          room: 0.72,
        );
        final three = h(size, vertical: vertical, room: 0.72);
        expect(
          vertical ? three * 3.16 : three,
          lessThanOrEqualTo((vertical ? two * 2.08 : two) + 1e-6),
          reason: '$size vertical $vertical',
        );
      }
    }
  });

  testWidgets('the third card comes and goes live on a write', (tester) async {
    final c = await container({});
    await tester.pumpWidget(MaterialApp(home: ClockScreensaver(container: c)));
    expect(face(tester).seconds, false);
    expect(find.byType(FlipCard), findsNWidgets(2));
    final two = tester.getSize(find.byType(FlipCard).first);

    await c.settings.set(defs.screensaverFlipSeconds, true);
    await settle(tester);
    expect(face(tester).seconds, true);
    expect(find.byType(FlipCard), findsNWidgets(3));
    final cards = tester.widgetList<FlipCard>(find.byType(FlipCard)).toList();
    expect(cards[2].value, face(tester).now.second.toString().padLeft(2, '0'));
    // One size for the three, smaller than the two had.
    expect(cards.map((c) => c.height).toSet(), hasLength(1));
    expect(cards.first.height, lessThan(two.height));

    await c.settings.set(defs.screensaverFlipSeconds, false);
    await settle(tester);
    expect(find.byType(FlipCard), findsNWidgets(2));
    expect(tester.getSize(find.byType(FlipCard).first), two);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the digital face\'s seconds add no card', (tester) async {
    final c = await container({'ks.screensaver.clock_seconds': true});
    await tester.pumpWidget(MaterialApp(home: ClockScreensaver(container: c)));
    expect(find.byType(FlipCard), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the seconds card flips every second', (tester) async {
    final c = await container({'ks.screensaver.flip_seconds': true});
    await tester.pumpWidget(MaterialApp(home: ClockScreensaver(container: c)));
    final before = face(tester).now;
    await tester.pump(const Duration(milliseconds: 1001));
    final after = face(tester).now;
    expect(after.isAfter(before), true);
    expect(
      tester.widgetList<FlipCard>(find.byType(FlipCard)).last.value,
      after.second.toString().padLeft(2, '0'),
    );
    // A flip takes 700 ms and leaves the card at rest before the next. The
    // clock's real milliseconds decide when that one starts.
    for (var i = 0; i < 30 && tester.hasRunningAnimations; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.hasRunningAnimations, false);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('without the card the face waits for the minute', (tester) async {
    final c = await container({});
    await tester.pumpWidget(MaterialApp(home: ClockScreensaver(container: c)));
    final before = face(tester).now;
    // Short of a minute whenever the test starts, unless it starts in the
    // last two seconds of one.
    if (before.second < 58) {
      await tester.pump(const Duration(milliseconds: 1001));
      expect(face(tester).now, before);
    }
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in screens) {
    for (final vertical in [false, true]) {
      testWidgets(
        'three cards stay on a ${size.width.round()}x${size.height.round()} '
        'screen${vertical ? ', stacked' : ''}',
        (tester) async {
          screen(tester, size);
          final c = await container({
            'ks.screensaver.flip_seconds': true,
            'ks.screensaver.clock_vertical': vertical,
            'ks.screensaver.clock_24h': true,
          });
          await tester.pumpWidget(
            MaterialApp(home: ClockScreensaver(container: c)),
          );
          final cards = find.byType(FlipCard);
          expect(cards, findsNWidgets(3));
          final all = Offset.zero & size;
          for (var i = 0; i < 3; i++) {
            // The card's own face: stacked, the widget around it is as
            // wide as the screen.
            final card = tester.widget<FlipCard>(cards.at(i));
            final rect = Rect.fromCenter(
              center: tester.getCenter(cards.at(i)),
              width: card.width,
              height: card.height,
            );
            expect(
              all.contains(rect.topLeft) && all.contains(rect.bottomRight),
              true,
              reason: 'card $i at $rect',
            );
            // Two digits on one line in every card.
            expect(card.value, hasLength(2));
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }
}
