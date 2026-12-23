import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/voice/assist_view.dart';
import 'package:kiosk_satellite/ui/assist/art_aurora.dart';
import 'package:kiosk_satellite/ui/assist/assist_art.dart';
import 'package:kiosk_satellite/ui/assist/assist_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Host extends StatefulWidget {
  const _Host({super.key, required this.builder});
  final Widget Function(ArtClock clock) builder;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> with SingleTickerProviderStateMixin {
  late final ArtClock clock = ArtClock(this);

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(clock);
}

void main() {
  const size = Size(400, 300);

  /// The glow over black after three seconds at [level], as pixels.
  Future<ByteData> draw(
    WidgetTester tester, {
    required double level,
    double? countdown,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      _Host(
        key: UniqueKey(),
        builder: (clock) => RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: const Color(0xFF000000),
            child: AuroraArt(
              dark: true,
              mode: ArtMode.listening,
              reactive: true,
              level: ValueNotifier(level),
              clock: clock,
              reach: 100,
              countdown: countdown == null ? null : ValueNotifier(countdown),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    late ByteData bytes;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      image.dispose();
    });
    await tester.pumpWidget(const SizedBox());
    return bytes;
  }

  int light(ByteData pixels, int x, int up) {
    final at = ((size.height.toInt() - 1 - up) * size.width.toInt() + x) * 4;
    return pixels.getUint8(at) +
        pixels.getUint8(at + 1) +
        pixels.getUint8(at + 2);
  }

  testWidgets('silence leaves a dim strip and a voice raises the arc', (
    tester,
  ) async {
    final quiet = await draw(tester, level: 0);
    final loud = await draw(tester, level: 0.8);
    // Along the edge there is color either way.
    expect(light(quiet, 200, 4), greaterThan(20));
    // Where the arc stands there is next to none until someone talks.
    expect(light(quiet, 200, 70), lessThan(20));
    expect(light(loud, 200, 66), greaterThan(250));
    // It is an arc: down at the sides where it is up in the middle.
    expect(light(loud, 200, 66), greaterThan(light(loud, 40, 66) * 2));
  });

  testWidgets('a docked conversation running out closes the glow in', (
    tester,
  ) async {
    final open = await draw(tester, level: 0.8, countdown: 1);
    final half = await draw(tester, level: 0.8, countdown: 0.5);
    final over = await draw(tester, level: 0.8, countdown: 0);
    expect(light(open, 20, 4), greaterThan(60));
    expect(light(half, 20, 4), 0);
    expect(light(half, 200, 30), greaterThan(150));
    expect(light(over, 200, 30), 0);
  });

  test('the glow keeps in proportion on a narrow screen', () {
    expect(auroraReach(const Size(1280, 800)), closeTo(192, 0.1));
    expect(auroraReach(const Size(390, 844)), lessThan(110));
    expect(auroraReach(const Size(3840, 2160)), 200);
  });

  testWidgets('draws full screen and docked, with no bar and no bullets', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final c = AppContainer();
    await c.settings.init();
    // A companion screen: this test starts no voice session.
    await c.settings.set(defs.voiceEnabled, true);
    await c.settings.set(defs.voiceCompanionMode, true);
    await c.settings.set(defs.voiceSkin, 'aurora');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AssistOverlay(container: c)),
      ),
    );
    for (final docked in [false, true]) {
      c.voice.view.value = AssistView(
        phase: AssistPhase.thinking,
        docked: docked,
        command: 'Turn on the lights',
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(AuroraArt), findsOneWidget);
      expect(find.byType(DockedBarLayer), findsNothing);
      expect(find.byType(ThinkingDots), findsNothing);
      // The words stand over the middle of the glow.
      final words = tester.getCenter(find.text('Turn on the lights')).dx;
      final glow = tester.getCenter(find.byType(AuroraArt)).dx;
      expect(words, closeTo(glow, 1));
    }
    c.voice.view.value = AssistView.hidden;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
    await c.settings.dispose();
  });
}
