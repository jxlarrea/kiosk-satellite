import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/voice/assist_view.dart';
import 'package:kiosk_satellite/ui/assist/assist_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The lightbox's WebView as an empty box: no platform view in a test.
class _NoWebViews extends InAppWebViewPlatform {
  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) => _NoWebView(params);
}

class _NoWebView extends PlatformInAppWebViewWidget {
  _NoWebView(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      throw UnimplementedError();

  @override
  void dispose() {}
}

void main() {
  late AppContainer c;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    c = AppContainer();
    await c.settings.init();
    // A companion screen: opening a result reaches no voice session, which
    // this test does not start.
    await c.settings.set(defs.voiceEnabled, true);
    await c.settings.set(defs.voiceCompanionMode, true);
    InAppWebViewPlatform.instance = _NoWebViews();
  });

  tearDown(() async {
    await c.settings.dispose();
  });

  const lingering = AssistView(
    phase: AssistPhase.speaking,
    lingering: true,
    command: 'Find a video about cats',
    answer: 'Here is one.',
    results: [
      AssistResult('videos', {
        'items': [
          {'video_id': 'abc', 'title': 'Cats', 'channel': 'Cat TV'},
        ],
      }),
    ],
  );

  // The skin's art under a playing video costs the video its frames on some
  // tablets, so nothing of the skin asks for a frame until the video closes.
  for (final skin in [
    'waveform',
    'jarvis',
    'hal-9000',
    'kitt',
    'lens-flares',
    'aurora',
  ]) {
    testWidgets('$skin stops drawing while a video result plays', (
      tester,
    ) async {
      await c.settings.set(defs.voiceSkin, skin);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AssistOverlay(container: c)),
        ),
      );
      c.voice.view.value = lingering;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.binding.transientCallbackCount, greaterThan(0));

      await tester.tap(find.text('Cats'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.binding.transientCallbackCount, 0);

      // A tap outside the video closes it, and the skin moves again.
      await tester.tapAt(const Offset(4, 4));
      // The tap waits out the overlay's double tap.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));

      c.voice.view.value = AssistView.hidden;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
