import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// An opened camera view hides everything under it, and every frame of
/// its cameras is a frame Flutter draws: whatever stays in the tree under
/// it is drawn again each time (Impeller keeps no raster cache), and a
/// dashboard page left in the frame keeps Flutter on the slower surface a
/// platform view needs. The kiosk screen takes those layers out of the
/// frame while `CameraManager.viewCovers` holds. The overlay and the
/// kiosk screen need a whole app to mount, so what a Dart test holds onto
/// is the wiring.
void main() {
  final screen = File('lib/ui/kiosk_screen.dart').readAsStringSync();
  final overlay = File('lib/ui/camera_view_overlay.dart').readAsStringSync();

  String body(String source, RegExp start, String end) {
    final from = start.firstMatch(source);
    expect(from, isNotNull, reason: start.pattern);
    final to = source.indexOf(end, from!.end);
    expect(to, greaterThan(0), reason: start.pattern);
    return source.substring(from.start, to);
  }

  test('the dashboard plane leaves the frame under a camera view', () {
    final hidden = body(screen, RegExp(r'bool get _planeHidden \{'), '\n  }');
    expect(hidden, contains('c.camera.viewCovers.value'));
    final listens = body(
      screen,
      RegExp(r'late final Listenable _planeCover = Listenable\.merge\(\['),
      ']);',
    );
    expect(listens, contains('c.camera.viewCovers'));
  });

  test('so do a native start dashboard and the pages over it', () {
    final home = body(
      screen,
      RegExp(r'if \(!c\.browser\.pageNeeded\.value\)\s+Positioned\.fill\('),
      'TickerMode(enabled: !off, child: home!)',
    );
    expect(home, contains('c.camera.viewCovers,'));
    expect(home, contains('c.camera.viewCovers.value'));
    final pages = body(screen, RegExp(r'bool _pagesHidden\(\) =>'), ';');
    expect(pages, contains('c.camera.viewCovers.value'));
    final under = body(screen, RegExp(r'bool _underCover\(\) =>'), ';');
    expect(under, contains('c.camera.viewCovers.value'));
    for (final listenable in ['_pagesCover', '_coverAbove']) {
      final listens = body(
        screen,
        RegExp('late final Listenable $listenable = Listenable\\.merge\\(\\['),
        ']);',
      );
      expect(listens, contains('c.camera.viewCovers'), reason: listenable);
    }
  });

  test('the view covers only while it is all the way in and staying', () {
    final covers = body(overlay, RegExp(r'bool get _covers =>'), ';');
    // Only the opened view: the screensaver's grid is the same widget and
    // the screensaver hides the dashboard on its own terms.
    expect(covers, contains('widget.interactive'));
    // Not while it slides in or out, when the dashboard shows beside it,
    // and not once it was asked to leave.
    expect(covers, contains('_slide.status == AnimationStatus.completed'));
    expect(covers, contains('widget.view != null'));
    expect(covers, contains('!_closing'));
  });
}
