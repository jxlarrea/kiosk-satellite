import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/browser/browser_manager.dart';
import 'package:kiosk_satellite/managers/device/screen_capture.dart';
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Android 7 has no window copy, so a screen that Flutter draws is
/// captured from Flutter (issue #2120).
void main() {
  const image = MethodChannel('kiosk_satellite/image');
  late EventBus bus;
  late CommandRegistry commands;
  late BrowserManager browser;
  Map<Object?, Object?>? encoded;

  tearDown(() => ScreenCapture.sdkInt = null);

  Future<void> build(WidgetTester tester, {required int sdk}) async {
    ScreenCapture.sdkInt = sdk;
    encoded = null;
    SharedPreferences.setMockInitialValues({});
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(image, (
      call,
    ) async {
      encoded = call.arguments as Map<Object?, Object?>;
      return Uint8List.fromList([1, 2, 3]);
    });
    await tester.pumpWidget(
      RepaintBoundary(
        key: ScreenCapture.flutterKey,
        child: const ColoredBox(color: Color(0xFF204060)),
      ),
    );
    await tester.runAsync(() async {
      bus = EventBus();
      final log = Logger();
      commands = CommandRegistry(log);
      final settings = SettingsManager(bus, commands, log);
      await settings.init();
      commands.register(
        Command(
          name: 'isScreenOn',
          description: 'stub',
          handler: (_) async => const CommandResult.ok(true),
        ),
      );
      browser = BrowserManager(bus, commands, log, settings);
      await browser.init();
    });
  }

  Future<CommandResult> shoot(WidgetTester tester, {int width = 400}) async {
    final result = await tester.runAsync(
      () => commands.execute('screenshot', {'width': width}),
    );
    return result!;
  }

  Future<void> done(WidgetTester tester) async {
    await tester.runAsync(() async => browser.dispose());
  }

  testWidgets('Android 7 with no page takes what Flutter draws', (
    tester,
  ) async {
    await build(tester, sdk: 25);
    final result = await shoot(tester);
    expect(result.ok, isTrue);
    expect(base64Decode(result.data as String), [1, 2, 3]);
    expect(encoded!['width'], 400);
    expect(encoded!['height'], 300);
    expect((encoded!['rgba'] as Uint8List).take(4), [0x20, 0x40, 0x60, 0xFF]);
    await done(tester);
  });

  testWidgets('the picture is never larger than the panel', (tester) async {
    await build(tester, sdk: 25);
    await shoot(tester, width: 9999);
    expect(encoded!['width'], 2400);
    await done(tester);
  });

  testWidgets('Android 8 and later keep to the window copy', (tester) async {
    await build(tester, sdk: 26);
    final result = await shoot(tester);
    expect(result.ok, isFalse);
    expect(encoded, isNull);
    await done(tester);
  });

  testWidgets('a page on top is not left blank in a Flutter picture', (
    tester,
  ) async {
    await build(tester, sdk: 25);
    browser.overlayUrl.value = 'https://example.com/';
    expect((await shoot(tester)).ok, isFalse);
    expect(encoded, isNull);
    // Settings open over that page: Flutter draws the screen again.
    browser.setCovered('settings', covered: true);
    expect((await shoot(tester)).ok, isTrue);
    browser.setCovered('settings', covered: false);
    browser.overlayUrl.value = null;

    bus.publish(const ScreensaverViewChanged(view: 'website'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect((await shoot(tester)).ok, isFalse);
    bus.publish(const ScreensaverViewChanged(view: 'clock'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    expect((await shoot(tester)).ok, isTrue);
    await done(tester);
  });
}
