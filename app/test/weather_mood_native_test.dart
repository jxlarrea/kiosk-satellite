import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/weather_mood_particles.dart';
import 'package:kiosk_satellite/ui/weather_mood_renderer.dart';
import 'package:kiosk_satellite/ui/weather_mood_scene.dart';
import 'package:kiosk_satellite/ui/weather_mood_screensaver.dart';

void main() {
  test('cloud noise wraps across the texture edges and depth slices', () {
    final pixels = weatherMoodNoisePixels();
    int red(int x, int y) => pixels[(y * 256 + x) * 4];
    int green(int x, int y) => pixels[(y * 256 + x) * 4 + 1];

    for (var i = 0; i < 256; i++) {
      expect(red(i, 255), red(i, 0));
      expect(red(255, i), red(0, i));
      expect(green(i, 255), green(i, 0));
      expect(green(255, i), green(0, i));
    }
    // At the next depth the shader advances 37 columns and 17 rows.
    for (final x in [0, 117, 217, 218, 254, 255]) {
      for (final y in [0, 99, 237, 238, 254, 255]) {
        expect(green(x, y), red((x + 37) % 255, (y + 17) % 255));
      }
    }
  });

  test('native presets cover every Home Assistant condition', () {
    expect(weatherMoodPresets.keys.toSet(), weatherMoodConditions);
    final scene = WeatherMoodScene();
    for (final condition in weatherMoodConditions) {
      for (final night in [false, true]) {
        scene.update(
          condition: condition,
          night: night,
          lightning: true,
          immediate: true,
        );
        expect(scene.values.length, 10);
        expect(scene.values[1], night ? 1 : 0);
        expect(scene.thinClouds, condition == 'cloudy' ? 1 : 0);
        expect(
          scene.values.every((v) => v.isFinite && v >= 0 && v <= 1),
          isTrue,
        );
      }
    }
    scene.update(
      condition: 'snowy',
      night: false,
      lightning: true,
      immediate: true,
    );
    scene.update(
      condition: 'unavailable',
      night: true,
      lightning: true,
      immediate: true,
    );
    expect(scene.condition, 'snowy');
    expect(scene.values[4], 1);
    expect(scene.values[1], 1);
  });

  test('the thinner cloud layer follows the forecast across day and night', () {
    final scene = WeatherMoodScene();
    void show(
      String condition, {
      double twilight = 0,
      bool night = false,
      bool snap = false,
    }) => scene.update(
      condition: condition,
      night: night,
      twilight: twilight,
      lightning: false,
      immediate: snap,
    );

    show('cloudy', twilight: 1, snap: true);
    expect(scene.thinClouds, 1);
    show('cloudy', night: true);
    scene.advance(.1);
    expect(scene.twilight, inExclusiveRange(0, 1));
    expect(scene.thinClouds, 1);
    show('cloudy', twilight: .25, snap: true);
    expect(scene.thinClouds, 1);
    show('partlycloudy');
    scene.advance(.1);
    expect(scene.thinClouds, inExclusiveRange(0, 1));
    show('partlycloudy', snap: true);
    show('rainy');
    for (var i = 0; i < 25; i++) {
      scene.advance(.1);
      expect(scene.thinClouds, 0);
    }
  });

  test('weather transitions gradually and lightning stops immediately', () {
    final scene = WeatherMoodScene();
    scene.update(
      condition: 'sunny',
      night: false,
      lightning: true,
      immediate: true,
    );
    scene.update(
      condition: 'lightning-rainy',
      night: true,
      twilight: 1,
      lightning: true,
    );
    scene.advance(.1);
    expect(scene.values[0], inExclusiveRange(0, 1));
    expect(scene.twilight, inExclusiveRange(0, 1));
    scene.update(
      condition: 'lightning-rainy',
      night: true,
      lightning: true,
      immediate: true,
    );
    var flashes = 0;
    for (var i = 0; i < 500; i++) {
      scene.advance(.1);
      if (scene.lightning.strength > .05) flashes++;
    }
    expect(flashes, greaterThan(5));
    scene.update(condition: 'lightning-rainy', night: true, lightning: false);
    expect(scene.values[7], 0);
    expect(scene.lightning.strength, 0);
    expect(scene.values[2], 1);
  });

  test('cumulus the wind carried off glide back once it drops', () {
    final scene = WeatherMoodScene()..aspect = 1.6;
    scene.update(
      condition: 'windy',
      night: false,
      lightning: false,
      immediate: true,
    );
    final start = scene.cumulus;
    for (var i = 0; i < 100; i++) {
      scene.advance(.1);
    }
    // Ten seconds of full wind carry every cloud left.
    for (var i = 0; i < 3; i++) {
      expect(scene.cumulus[i], lessThan(start[i] - .5));
    }
    scene.update(condition: 'partlycloudy', night: false, lightning: false);
    for (var i = 0; i < 3000; i++) {
      scene.advance(.1);
    }
    // In calm air they end up where a fresh calm scene has them.
    final rest = .65 * math.sin((scene.time - 18) * .016);
    for (final offset in scene.cumulus) {
      expect(offset, closeTo(rest, 1e-6));
    }
    scene.update(condition: 'windy', night: false, lightning: false);
    for (var i = 0; i < 300; i++) {
      scene.advance(.1);
    }
    // A scene that starts over starts them at rest too.
    scene.update(
      condition: 'partlycloudy',
      night: false,
      lightning: false,
      immediate: true,
    );
    final settled = .65 * math.sin((scene.time - 18) * .016);
    for (final offset in scene.cumulus) {
      expect(offset, closeTo(settled, 1e-6));
    }
  });

  test('cloud keyframes slide with the wind', () {
    ({double x, double y, double z}) shift(double clouds, double wind) =>
        weatherMoodCloudShift(
          fromTime: 100,
          fromWind: 50,
          toTime: 100,
          toWind: 50 + wind,
          clouds: clouds,
        );
    // No time and no wind, no movement: the view samples itself.
    final still = weatherMoodCloudSource(.3, .7, shift(.5, 0), 1.6);
    expect(still.x, closeTo(.3, 1e-9));
    expect(still.y, closeTo(.7, 1e-9));
    // Wind carries scattered cumulus to the left, so the screen shows what
    // the keyframe had further right, and more so near the top, where the
    // cloud layer is closer.
    final sparse = shift(.065, 1);
    expect(sparse.x, closeTo(-.085, 1e-9));
    expect(sparse.y, 0);
    final low = weatherMoodCloudSource(.5, .1, sparse, 1.6),
        high = weatherMoodCloudSource(.5, .9, sparse, 1.6);
    expect(low.x, greaterThan(.5));
    expect(high.x - .5, greaterThan(2 * (low.x - .5)));
    expect(high.y, closeTo(.9, 1e-9));
    // Low clouds cross the screen faster than high ones.
    final near = weatherMoodCloudSource(.5, .5, sparse, 1.6, height: 1.2),
        far = weatherMoodCloudSource(.5, .5, sparse, 1.6, height: 2.4);
    expect(near.x - .5, closeTo(2 * (far.x - .5), 1e-9));
    // Overcast noise also sinks, so its keyframes need room above.
    final overcast = shift(.65, 1);
    expect(overcast.x, lessThan(0));
    expect(overcast.y, lessThan(0));
    expect(weatherMoodCloudSource(.5, .9, overcast, 1.6).y, greaterThan(.9));
  });

  test(
    'wind streaks keep their coverage at different display densities',
    () async {
      final particles = WeatherMoodParticles();
      addTearDown(particles.dispose);
      await particles.load();
      // Compare the same 2:1 field on a small display and a dense tablet.
      for (final ratio in [1.0, 3.0]) {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder)..scale(ratio);
        particles.paint(
          canvas,
          const Size(960, 480),
          weatherMoodPresets['windy']!,
          0,
          0,
          WeatherMoodLightning.none,
          pixelRatio: ratio,
        );
        final picture = recorder.endRecording();
        addTearDown(picture.dispose);
        final image = await picture.toImage(
          (960 * ratio).round(),
          (480 * ratio).round(),
        );
        addTearDown(image.dispose);
        final pixels = (await image.toByteData())!;
        var alpha = 0;
        for (var i = 3; i < pixels.lengthInBytes; i += 4) {
          alpha += pixels.getUint8(i);
        }
        // The individual strokes covered about 26 opaque logical pixels.
        expect(alpha / (255 * ratio * ratio), closeTo(26, 3));
      }
    },
  );

  test('high refresh displays get more time to prepare the same frame', () {
    final quality = WeatherMoodQuality(lowPower: false);
    expect(quality.renderDelay, quality.interval - quality.period ~/ 2);
    quality.period = const Duration(microseconds: 8333);
    expect(quality.vsyncs, 4);
    expect(quality.renderDelay.inMilliseconds, 26);
    expect(quality.renderDelay, greaterThan(quality.period * 3));
    expect(quality.interval, quality.period * 4);
    final echo = WeatherMoodQuality(lowPower: true)
      ..period = const Duration(microseconds: 16062);
    expect(echo.renderDelay, echo.interval - echo.period ~/ 2);
  });

  test('fast displays spread out cloud updates after the first image', () {
    WeatherMoodQuality.resetLearned();
    addTearDown(WeatherMoodQuality.resetLearned);
    final quality = WeatherMoodQuality(lowPower: false)
      ..period = const Duration(microseconds: 8333);
    int bands({bool first = false}) =>
        quality.cloudBands(1100, 688, first: first);
    expect(bands(first: true), 13);
    expect(bands(), 36);
    quality.wind = 1;
    expect(bands(), 18);
    expect(bands(first: true), 13);
    quality.period = const Duration(microseconds: 16667);
    expect(bands(), 13);
  });

  test(
    'a busy low-power renderer gets another band after a missed refresh',
    () {
      WeatherMoodQuality.resetLearned();
      addTearDown(WeatherMoodQuality.resetLearned);
      final quality = WeatherMoodQuality(lowPower: true)
        ..period = const Duration(microseconds: 16062)
        ..wind = 1
        ..tiles = 9;
      void window(int rasterMs, {bool miss = true}) {
        for (var i = 0; i < 10; i++) {
          quality.recordFrame(Duration(milliseconds: rasterMs));
          quality.recordTick(
            miss && i == 0
                ? quality.interval + quality.period
                : quality.interval,
          );
        }
      }

      window(43, miss: false);
      window(10);
      expect(quality.tiles, 9);
      window(43);
      expect(quality.tiles, 10);
      for (var i = 0; i < 8; i++) {
        window(43);
      }
      expect(quality.tiles, quality.maxTiles);
      expect(quality.scale, .64);
    },
  );

  test('quality spreads clouds over frames before shrinking them', () {
    WeatherMoodQuality.resetLearned();
    addTearDown(WeatherMoodQuality.resetLearned);
    final quality = WeatherMoodQuality(lowPower: true);
    expect(quality.steps, 40);
    expect(quality.fps, 20);
    expect(quality.tiles, 6);
    // Up to 1.2 seconds per keyframe, half that in full wind.
    expect(quality.maxTiles, 24);
    quality.wind = 1;
    expect(quality.maxTiles, 12);
    quality.wind = 0;
    expect(quality.width, lessThanOrEqualTo(360));
    const slow = Duration(milliseconds: 180), fast = Duration(milliseconds: 50);
    for (var i = 0; i < 10; i++) {
      quality.recordTick(slow);
    }
    // One window at a third of the target rate spreads clouds much further.
    expect(quality.tiles, 22);
    expect(quality.scale, .64);
    for (var i = 0; i < 100; i++) {
      quality.recordTick(slow);
    }
    expect(quality.tiles, quality.maxTiles);
    expect(quality.scale, .5);
    expect(quality.width, 280);
    expect(quality.height, 175);
    // A band count that proved too slow is never used again.
    for (var i = 0; i < 400; i++) {
      quality.recordFrame(const Duration(milliseconds: 5));
      quality.recordTick(fast);
    }
    expect(quality.tiles, quality.maxTiles);
    // Later sessions start from what this device sustained.
    final next = WeatherMoodQuality(lowPower: true);
    expect(next.tiles, quality.maxTiles);
    expect(next.scale, .5);
    final high = WeatherMoodQuality(lowPower: false);
    expect(high.tiles, 1);
    // No band may be large enough to trip a GPU hang reset: a full-size
    // Portal Go keyframe splits into 13 bands, an Echo Show one needs none.
    expect(high.minimumTiles(1100, 688), 13);
    expect(quality.minimumTiles(358, 224), 1);
    expect(high.fps, 30);
    // Deliberate one-off work, such as a full image after a settings
    // change, does not count against the device.
    high.skipTick();
    for (var i = 0; i < 3; i++) {
      high.recordTick(const Duration(milliseconds: 200));
    }
    expect(high.tiles, 1);
    // A 60 Hz display shows a 30 fps scene on every second refresh.
    expect(high.vsyncs, 2);
    high.period = const Duration(microseconds: 8333);
    expect(high.vsyncs, 4);
    high.period = const Duration(microseconds: 16667);
    for (var i = 0; i < 10; i++) {
      high.recordTick(const Duration(milliseconds: 50));
    }
    expect(high.tiles, 2);
    for (var i = 0; i < 400; i++) {
      high.recordFrame(const Duration(milliseconds: 3));
      high.recordTick(const Duration(milliseconds: 33));
    }
    expect(high.tiles, 2);
  });

  testWidgets('a hidden scene reports ready for the change it reflects', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(96, 54);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Test frames all read as slow, and what the renderer learns from them
    // would carry into later tests.
    addTearDown(WeatherMoodQuality.resetLearned);
    addTearDown(resetWeatherMoodPrograms);
    final ready = <int>[];
    Future<void> show(String condition, int token) async {
      await tester.pumpWidget(
        MaterialApp(
          home: WeatherMoodRenderer(
            condition: condition,
            night: false,
            lightning: false,
            active: true,
            lowPower: true,
            revealed: false,
            revealToken: token,
            onReady: ready.add,
          ),
        ),
      );
      // The scene renders for real, and some frames more show that it
      // reports once.
      for (var i = 0, more = 10; i < 400 && more > 0; i++) {
        if (ready.contains(token)) more--;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 60));
      }
    }

    await show('exceptional', 0);
    expect(ready, [0]);
    // The first real weather arrives with a new token and snaps the scene.
    await show('cloudy', 1);
    expect(ready, [0, 1]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
  });

  testWidgets('native shaders preserve skies and moon occlusion', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(WeatherMoodQuality.resetLearned);
    addTearDown(resetWeatherMoodPrograms);
    final key = GlobalKey();
    final failures = <Object>[];
    Future<List<int>> render(
      String condition,
      bool night, {
      double twilight = 0,
      bool lowPower = true,
      bool active = false,
      bool reduced = false,
      bool follow = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: key,
            child: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: WeatherMoodRenderer(
                key: ValueKey(lowPower),
                condition: condition,
                night: night,
                twilight: twilight,
                lightning: false,
                active: active,
                lowPower: lowPower,
                immediate: true,
                followAnimationScale: follow,
                onError: failures.add,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 40));
      // GPU pictures complete outside the widget test's fake clock.
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(failures, isEmpty);
      final pixels = await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: tester.view.devicePixelRatio);
        try {
          return (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!.buffer.asUint8List().toList();
        } finally {
          image.dispose();
        }
      });
      return pixels!;
    }

    int luminance(List<int> pixels, int x, int y) {
      final i = (y * 640 + x) * 4;
      return pixels[i] + pixels[i + 1] + pixels[i + 2];
    }

    final clear = await render('sunny', false);
    expect(luminance(clear, 320, 180), greaterThan(100));
    expect(luminance(clear, 538, 86), greaterThan(luminance(clear, 429, 86)));
    final night = await render('sunny', true);
    expect(luminance(night, 538, 86), greaterThan(500));
    expect(luminance(night, 320, 180), lessThan(luminance(clear, 320, 180)));
    expect(
      luminance(night, 516, 86),
      greaterThan(luminance(night, 429, 86) + 80),
    );
    // Changing display density must rebuild the cached sky at physical
    // resolution and keep the moon in the same place on the panel.
    tester.view.devicePixelRatio = 2;
    final denseNight = await render('sunny', true);
    expect(denseNight.length, night.length);
    expect(luminance(denseNight, 538, 86), greaterThan(500));
    tester.view.devicePixelRatio = 1;
    final fog = await render('fog', true);
    expect(luminance(fog, 538, 86), lessThan(luminance(night, 538, 86) * .6));
    final clouds = await render('cloudy', false, lowPower: false);
    expect(clouds, isNot(equals(clear)));
    expect(luminance(clouds, 320, 180), greaterThan(20));
    // At the start of the animation, the upper sky gets brighter toward
    // the sun on the right. A vignette would darken the middle instead.
    for (final sky in [clouds, await render('cloudy', false)]) {
      var totalLight = 0.0;
      var samples = 0;
      final upperSky = [0.0, 0.0, 0.0];
      for (var y = 0; y < 360; y += 8) {
        for (var x = 0; x < 640; x += 8) {
          final i = (y * 640 + x) * 4;
          final background = Color.fromARGB(
            255,
            sky[i],
            sky[i + 1],
            sky[i + 2],
          );
          final light = background.computeLuminance();
          totalLight += light;
          samples++;
          if (y < 160 && x >= 8 && x < 632) {
            upperSky[(x - 8) ~/ 208] += light;
          }
        }
      }
      expect(totalLight / samples, greaterThan(.34));
      expect(upperSky[1], greaterThan(upperSky[0]));
      expect(upperSky[2], greaterThan(upperSky[1]));
    }
    for (final condition in weatherMoodConditions) {
      for (final isNight in [false, true]) {
        final pixels = await render(condition, isNight);
        if (condition == 'cloudy' && isNight) {
          // The moon shows through the thin layer but stays muted.
          expect(luminance(pixels, 538, 86), inExclusiveRange(110, 280));
        }
        expect(
          luminance(pixels, 320, 180),
          greaterThan(0),
          reason: '$condition, night=$isNight',
        );
      }
    }
    // Check both shader variants and cached-sky invalidation on a period change.
    for (final lowPower in [false, true]) {
      final dawn = await render(
        'sunny',
        false,
        twilight: 1,
        lowPower: lowPower,
      );
      final i = (345 * 640 + 320) * 4;
      final upper = (60 * 640 + 320) * 4;
      expect(dawn[i], greaterThan(dawn[i + 2] * 1.1));
      expect(dawn[upper + 2], greaterThan(dawn[upper] * 1.5));
      expect(dawn, isNot(equals(clear)));
      final day = await render('sunny', false, lowPower: lowPower);
      expect(day[i + 2], greaterThan(day[i]));
      for (final condition in weatherMoodConditions) {
        final pixels = await render(
          condition,
          false,
          twilight: 1,
          lowPower: lowPower,
        );
        expect(
          luminance(pixels, 320, 180),
          greaterThan(0),
          reason: '$condition at dawn/dusk, lowPower=$lowPower',
        );
      }
    }
    final pausedRain = await render('rainy', true);
    expect(await render('rainy', true), equals(pausedRain));
    expect(
      await render('rainy', true, active: true),
      isNot(equals(pausedRain)),
    );
    // Android's reduced-animation preference does not freeze an animated
    // screensaver by default.
    final reducedRain = await render(
      'rainy',
      true,
      active: true,
      reduced: true,
    );
    expect(
      await render('rainy', true, active: true, reduced: true),
      isNot(equals(reducedRain)),
    );
    // Unless the screensaver is set to follow it (#870).
    final followedRain = await render(
      'rainy',
      true,
      active: true,
      reduced: true,
      follow: true,
    );
    expect(
      await render('rainy', true, active: true, reduced: true, follow: true),
      equals(followedRain),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    expect(tester.takeException(), isNull);
  });
}
