import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/events.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/glance/glance_manager.dart';
import 'package:kiosk_satellite/managers/home_assistant/home_assistant_manager.dart';
import 'package:kiosk_satellite/managers/kiosk/kiosk_manager.dart';
import 'package:kiosk_satellite/managers/screensaver/screensaver_manager.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/ui/glance_row.dart';
import 'package:kiosk_satellite/ui/lockdown_shield.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// At a Glance tap actions under Lockdown Mode (Allow At a Glance tap
/// actions) and kiosk mode (Disable At a Glance tap actions).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const action = {'type': 'timers'};
  const entity = GlanceEntity(
    entityId: 'light.porch',
    name: 'Porch',
    action: action,
  );

  test('the settings register where they belong', () {
    expect(defs.allSettings, contains(defs.lockdownAllowGlance));
    expect(defs.lockdownAllowGlance.defaultValue, isFalse);
    expect(defs.lockdownAllowGlance.category, 'Lockdown');
    expect(
      defs.lockdownAllowGlance.dependsOn,
      defs.lockdownAllowScreensaver.key,
    );
    expect(defs.allSettings, contains(defs.kioskDisableGlanceActions));
    expect(defs.kioskDisableGlanceActions.defaultValue, isFalse);
    expect(defs.kioskDisableGlanceActions.category, 'Kiosk');
    // The general group, next to Disable Gestures, not Allowed Actions.
    expect(defs.kioskDisableGlanceActions.section, isNull);
    expect(defs.kioskDisableGlanceActions.dependsOn, defs.kioskEnabled.key);
  });

  group('running a tap', () {
    late EventBus bus;
    late SettingsManager settings;
    late GlanceManager glance;
    late List<Map<String, Object?>> ran;

    Future<void> build(Map<String, Object> initial) async {
      SharedPreferences.setMockInitialValues(initial);
      bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      settings = SettingsManager(bus, commands, log);
      await settings.init();
      ran = [];
      glance =
          GlanceManager(
              bus,
              commands,
              log,
              settings,
              HomeAssistantManager(bus, commands, log, settings),
            )
            ..runAction = (a) async {
              ran.add(a);
              return const CommandResult.ok();
            };
      await glance.init();
    }

    tearDown(() async {
      await glance.dispose();
      await bus.dispose();
    });

    test('Lockdown Mode refuses unless Allow At a Glance tap actions is on '
        'with the screensaver allowed', () async {
      await build({'ks.lockdown.enabled': true});
      expect(await glance.tap(entity), GlanceTapOutcome.refused);
      // Allowed but hidden: the screensaver does not run while locked.
      await settings.set(defs.lockdownAllowGlance, true);
      expect(await glance.tap(entity), GlanceTapOutcome.refused);
      await settings.set(defs.lockdownAllowScreensaver, true);
      expect(await glance.tap(entity), GlanceTapOutcome.ran);
      expect(ran, hasLength(1));
    });

    test(
      'Disable At a Glance tap actions refuses in kiosk mode only',
      () async {
        await build({'ks.kiosk.disable_glance_actions': true});
        expect(await glance.tap(entity), GlanceTapOutcome.ran);
        await settings.set(defs.kioskEnabled, true);
        expect(await glance.tap(entity), GlanceTapOutcome.refused);
        await settings.set(defs.kioskDisableGlanceActions, false);
        expect(await glance.tap(entity), GlanceTapOutcome.ran);
      },
    );
  });

  test('the shield lets touches through only while the screensaver shows '
      'with Allow At a Glance tap actions', () {
    fakeAsync((async) {
      SharedPreferences.setMockInitialValues({
        'ks.lockdown.enabled': true,
        'ks.lockdown.allow_screensaver': true,
      });
      final bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      final settings = SettingsManager(bus, commands, log);
      settings.init();
      async.flushMicrotasks();
      final kiosk = KioskManager(bus, commands, log, settings);
      kiosk.init();
      async.flushMicrotasks();

      void screensaver(bool active) {
        bus.publish(ScreensaverStateChanged(active: active));
        async.flushMicrotasks();
      }

      screensaver(true);
      expect(
        kiosk.glanceThroughShield.value,
        isFalse,
        reason: 'off by default',
      );
      settings.set(defs.lockdownAllowGlance, true);
      async.flushMicrotasks();
      expect(kiosk.glanceThroughShield.value, isTrue);
      screensaver(false);
      expect(kiosk.glanceThroughShield.value, isFalse);
      screensaver(true);
      expect(kiosk.glanceThroughShield.value, isTrue);
      // Blackout shows nothing to tap.
      settings.set(defs.lockdownBlackout, true);
      async.flushMicrotasks();
      expect(kiosk.glanceThroughShield.value, isFalse);
      settings.set(defs.lockdownBlackout, false);
      async.flushMicrotasks();
      expect(kiosk.glanceThroughShield.value, isTrue);
      // The lock lifting closes it.
      settings.set(defs.lockdownEnabled, false);
      async.flushMicrotasks();
      expect(kiosk.glanceThroughShield.value, isFalse);
    });
  });

  test('a touch under Lockdown Mode never dismisses the screensaver', () {
    fakeAsync((async) {
      SharedPreferences.setMockInitialValues({
        'ks.screensaver.enabled': true,
        'ks.screensaver.mode': 'clock',
        'ks.lockdown.enabled': true,
        'ks.lockdown.allow_screensaver': true,
      });
      final bus = EventBus();
      final log = Logger();
      final commands = CommandRegistry(log);
      final settings = SettingsManager(bus, commands, log);
      settings.init();
      async.flushMicrotasks();
      final saver = ScreensaverManager(bus, commands, log, settings);
      saver.init();
      async.flushMicrotasks();
      saver.start();
      async.flushMicrotasks();
      expect(saver.isActive, isTrue);
      for (final source in ['touch', 'tap', 'pane_touch', 'touch_page']) {
        saver.notifyActivity(source);
        async.flushMicrotasks();
      }
      expect(saver.isActive, isTrue);
      saver.dispose();
    });
  });

  group('the in-app shield', () {
    Future<(int, int)> pump(WidgetTester tester, {required bool open}) async {
      var chip = 0;
      var under = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => under++,
                ),
              ),
              Center(
                child: GlanceTapTarget(
                  child: GestureDetector(
                    onTap: () => chip++,
                    child: const SizedBox(
                      width: 120,
                      height: 60,
                      child: Text('Porch'),
                    ),
                  ),
                ),
              ),
              LockdownShield(glanceThrough: open),
            ],
          ),
        ),
      );
      await tester.tap(find.text('Porch'));
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle(const Duration(seconds: 2));
      return (chip, under);
    }

    testWidgets('takes every touch while closed', (tester) async {
      expect(await pump(tester, open: false), (0, 0));
    });

    testWidgets('lets a touch through to an entity with a tap action and '
        'nowhere else', (tester) async {
      expect(await pump(tester, open: true), (1, 0));
    });
  });
}
