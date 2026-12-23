import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/key_nav.dart';

/// Issue #377: what the kiosk screen does with a dpad/arrow/select press,
/// state by state. The kiosk screen itself cannot be pumped (the dashboard
/// is a platform view), so the decision table is tested on its own.
void main() {
  KeyNavAction decide({
    bool lockdown = false,
    bool screensaverActive = false,
    bool overlayUp = false,
    bool routeCovered = false,
    bool menuOpen = false,
    bool menuFocused = false,
    bool nowPlayingControls = false,
  }) => decideNavKey(
    lockdown: lockdown,
    screensaverActive: screensaverActive,
    nowPlayingControls: nowPlayingControls,
    overlayUp: overlayUp,
    routeCovered: routeCovered,
    menuOpen: menuOpen,
    menuFocused: menuFocused,
  );

  group('decideNavKey', () {
    test('Now Playing with controls lets the arrows walk its buttons', () {
      expect(
        decide(screensaverActive: true, nowPlayingControls: true),
        KeyNavAction.pass,
      );
      // Without controls the view is a screensaver like any other.
      expect(decide(screensaverActive: true), KeyNavAction.swallow);
      // Lockdown still wins.
      expect(
        decide(
          lockdown: true,
          screensaverActive: true,
          nowPlayingControls: true,
        ),
        KeyNavAction.swallow,
      );
    });

    test('keys over the bare kiosk are swallowed, not left to a '
        'focus search across invisible widgets', () {
      // Native routing hands them all to the WebView, left included
      // (issue #745); one only lands here with no WebView to take it.
      expect(decide(), KeyNavAction.swallow);
    });

    test('lockdown swallows everything, screensaver dismissal included', () {
      expect(decide(lockdown: true), KeyNavAction.swallow);
      expect(
        decide(lockdown: true, screensaverActive: true),
        KeyNavAction.swallow,
      );
    });

    test('a showing screensaver takes the press as its dismissal only', () {
      expect(decide(screensaverActive: true), KeyNavAction.swallow);
    });

    test('Quick Controls without focus gets focused first', () {
      expect(decide(menuOpen: true), KeyNavAction.focusMenu);
    });

    test('focused Quick Controls leaves the arrows to focus traversal', () {
      expect(decide(menuOpen: true, menuFocused: true), KeyNavAction.pass);
    });

    test('a covering route - settings, a dialog - owns its keys', () {
      expect(decide(routeCovered: true), KeyNavAction.pass);
      expect(decide(routeCovered: true, menuOpen: true), KeyNavAction.pass);
    });

    test('launcher, camera view and rotation pages are left alone', () {
      expect(decide(overlayUp: true), KeyNavAction.pass);
      // Over Quick Controls too: its focus is not the one to move.
      expect(decide(overlayUp: true, menuOpen: true), KeyNavAction.pass);
    });

    test('screensaver outranks Quick Controls left behind it', () {
      expect(
        decide(screensaverActive: true, menuOpen: true, menuFocused: true),
        KeyNavAction.swallow,
      );
    });
  });
}
