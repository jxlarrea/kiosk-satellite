import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/assist/art_aurora.dart';
import 'package:kiosk_satellite/ui/assist/art_hal.dart';
import 'package:kiosk_satellite/ui/assist/art_jarvis.dart';
import 'package:kiosk_satellite/ui/assist/art_kitt.dart';
import 'package:kiosk_satellite/ui/assist/art_lens_flares.dart';
import 'package:kiosk_satellite/ui/assist/art_logo.dart';
import 'package:kiosk_satellite/ui/assist/art_waveform.dart';
import 'package:kiosk_satellite/ui/assist/assist_art.dart';
import 'package:kiosk_satellite/ui/assist/assist_skins.dart';

class _Host extends StatefulWidget {
  const _Host({required this.builder});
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

class _ClockHost extends StatefulWidget {
  const _ClockHost({required this.running});
  final bool running;

  @override
  State<_ClockHost> createState() => _ClockHostState();
}

class _ClockHostState extends State<_ClockHost>
    with SingleTickerProviderStateMixin {
  late final ArtClock clock;

  @override
  void initState() {
    super.initState();
    clock = ArtClock(this, running: widget.running);
  }

  @override
  void didUpdateWidget(_ClockHost old) {
    super.didUpdateWidget(old);
    clock.running = widget.running;
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  // A running clock asks for every frame, so the overlay's clock stops
  // while the overlay is hidden, or the kiosk would draw nonstop after the
  // first voice turn.
  testWidgets('a stopped clock asks for no frames', (tester) async {
    await tester.pumpWidget(const _ClockHost(running: true));
    expect(tester.binding.transientCallbackCount, 1);
    await tester.pumpWidget(const _ClockHost(running: false));
    expect(tester.binding.transientCallbackCount, 0);
  });

  // A video result pauses the clock: no frames while it plays, and the
  // animations carry on from the second they stopped at.
  testWidgets('a paused clock asks for no frames and holds its time', (
    tester,
  ) async {
    late ArtClock clock;
    await tester.pumpWidget(
      _Host(
        builder: (c) {
          clock = c;
          return const SizedBox();
        },
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(clock.seconds, closeTo(2, 0.001));

    var ticks = 0;
    clock.addListener(() => ticks++);
    clock.paused = true;
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(minutes: 5));
    expect(ticks, 0);
    expect(clock.seconds, closeTo(2, 0.001));

    clock.paused = false;
    expect(tester.binding.transientCallbackCount, 1);
    await tester.pump();
    expect(clock.seconds, closeTo(2, 0.001));
    await tester.pump(const Duration(seconds: 1));
    expect(clock.seconds, closeTo(3, 0.001));
  });

  test('a paused level glide moves without asking for a repaint', () {
    final source = ValueNotifier<double>(0);
    final glide = LevelGlide(source);
    var asked = 0;
    glide.addListener(() => asked++);
    source.value = 0.5;
    expect(asked, 1);

    glide.paused = true;
    source.value = 1;
    expect(asked, 1);
    glide.paused = false;
    expect(asked, 2);
    source.value = 0.2;
    expect(asked, 3);
    glide.dispose();
    source.dispose();
  });

  // Every skin's bar, backdrop and bullets, and the canvas art of the
  // three animated ones, in every mode, light and dark, at rest and loud:
  // a painter that throws leaves a skin blank on the kiosk.
  for (final skin in assistSkins) {
    testWidgets('${skin.name} paints', (tester) async {
      final level = ValueNotifier<double>(0);
      for (final dark in [false, true]) {
        for (final mode in ArtMode.values) {
          for (final value in [0.0, 0.8]) {
            level.value = value;
            final palette = skin.palette(dark);
            await tester.pumpWidget(
              MaterialApp(
                home: SizedBox(
                  width: 1280,
                  height: 800,
                  child: _Host(
                    builder: (clock) => Stack(
                      children: [
                        Positioned.fill(
                          child: SkinBackdrop(
                            skin: skin,
                            color: palette.backdrop,
                          ),
                        ),
                        if (skin.art == SkinArt.waveform)
                          Positioned.fill(
                            child: WaveformArt(
                              dark: dark,
                              mode: mode,
                              reactive: true,
                              level: level,
                            ),
                          ),
                        if (skin.art == SkinArt.lensFlares)
                          Positioned.fill(
                            child: LensFlaresArt(
                              mode: mode,
                              reactive: true,
                              level: level,
                            ),
                          ),
                        if (skin.art == SkinArt.jarvis)
                          for (final compact in [false, true])
                            Positioned.fill(
                              child: JarvisArt(
                                mode: mode,
                                reactive: true,
                                level: level,
                                clock: clock,
                                compact: compact,
                                countdown: compact ? level : null,
                              ),
                            ),
                        if (skin.art == SkinArt.kitt)
                          for (final (compact, reactive, box) in [
                            (false, true, null),
                            (
                              false,
                              false,
                              const Rect.fromLTWH(240, 24, 800, 600),
                            ),
                            (true, true, null),
                          ])
                            Positioned.fill(
                              child: KittArt(
                                mode: mode,
                                reactive: reactive,
                                level: level,
                                clock: clock,
                                compact: compact,
                                countdown: compact ? level : null,
                                box: box,
                              ),
                            ),
                        if (skin.art == SkinArt.hal)
                          for (final (compact, reactive, box) in [
                            (false, true, null),
                            (
                              false,
                              false,
                              const Rect.fromLTWH(240, 24, 800, 600),
                            ),
                            (true, true, null),
                          ])
                            Positioned.fill(
                              child: HalArt(
                                mode: mode,
                                reactive: reactive,
                                level: level,
                                clock: clock,
                                compact: compact,
                                countdown: compact ? level : null,
                                box: box,
                              ),
                            ),
                        if (skin.art == SkinArt.aurora)
                          for (final docked in [false, true])
                            for (final reactive in [false, true])
                              Positioned.fill(
                                child: AuroraArt(
                                  dark: dark,
                                  mode: mode,
                                  reactive: reactive,
                                  level: level,
                                  clock: clock,
                                  reach: docked ? 100 : null,
                                  countdown: docked ? level : null,
                                ),
                              ),
                        if (skin.voiceOnly)
                          for (final reactive in [false, true])
                            Positioned.fill(
                              child: LogoArt(
                                mode: mode,
                                reactive: reactive,
                                level: level,
                                clock: clock,
                                fade: level,
                              ),
                            ),
                        for (final reactive in [false, true])
                          Positioned.fill(
                            child: SkinBarLayer(
                              skin: skin,
                              mode: mode,
                              reactive: reactive,
                              level: level,
                              clock: clock,
                            ),
                          ),
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final idle in [false, true])
                                ThinkingDots(
                                  skin: skin,
                                  colors: palette.dots,
                                  scale: 1,
                                  clock: clock,
                                  idle: idle,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 120));
            expect(tester.takeException(), isNull);
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
