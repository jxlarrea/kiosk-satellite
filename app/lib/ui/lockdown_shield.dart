import '../l10n/messages.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'glance_row.dart' show GlanceTapTarget;
import 'theme.dart';

/// Lockdown Mode's in-app touch shield (discussion #143).
///
/// A transparent, opaque-to-hit-testing layer mounted topmost on the kiosk
/// stack: the dashboard stays fully glanceable underneath, it just stops
/// answering. A tap is acknowledged with a transient "Screen is locked"
/// pill, so a locked tablet reads as locked instead of broken.
///
/// This is the fallback layer: the primary shield is the screen-level
/// draw-over-apps window (LockShieldOverlay.kt), which covers the whole
/// display and normally consumes every touch before it reaches Flutter.
/// This widget matters when the overlay grant is missing, and during the
/// exit gesture's PIN prompt, when the overlay lets touches through.
///
/// The shield deliberately swallows pointers at the Flutter layer only.
/// The lockdown exit gesture is counted natively at the Activity
/// (KioskLock.kt sees every pointer before Flutter does), so the taps
/// that end the mode land regardless of what is mounted here.
///
/// With [blackout] the same shield paints solid black instead: nothing to
/// see and nothing to touch. The kiosk screen reports the covered surface
/// to the browser so the dashboard stops compositing underneath.
///
/// With [glanceThrough] (Allow At a Glance tap actions, while the
/// screensaver shows) a touch on an At a Glance entity that has a tap
/// action falls through the shield to it. Every other touch stays here.
class LockdownShield extends StatefulWidget {
  const LockdownShield({
    super.key,
    this.blackout = false,
    this.glanceThrough = false,
  });

  final bool blackout;
  final bool glanceThrough;

  @override
  State<LockdownShield> createState() => _LockdownShieldState();
}

class _LockdownShieldState extends State<LockdownShield> {
  bool _pillVisible = false;
  Timer? _hide;

  void _onPointerDown(PointerDownEvent _) {
    _hide?.cancel();
    if (!_pillVisible) setState(() => _pillVisible = true);
    _hide = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _pillVisible = false);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: _GlanceHole(open: widget.glanceThrough, child: _shield()),
    );
  }

  Widget _shield() {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onPointerDown,
      child: ColoredBox(
        color: widget.blackout ? Colors.black : Colors.transparent,
        child: Align(
          // Low on the screen, clear of dashboard headers and the
          // screensaver clock positions alike.
          alignment: const Alignment(0, 0.82),
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _pillVisible ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(Ks.radiusCard),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.lock_outline,
                      size: 18,
                      color: Colors.white70,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      l10n(context).lockdownScreenLocked,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lets a touch through the shield where an At a Glance entity with a tap
/// action is, while [open]. The Stack then tests the layers under the
/// shield, and the entity takes the touch.
class _GlanceHole extends SingleChildRenderObjectWidget {
  const _GlanceHole({required this.open, super.child});

  final bool open;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlanceHole(open);

  @override
  void updateRenderObject(BuildContext context, _RenderGlanceHole render) {
    render.open = open;
  }
}

class _RenderGlanceHole extends RenderProxyBox {
  _RenderGlanceHole(this.open);

  bool open;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (open && GlanceTapTarget.hits(localToGlobal(position))) return false;
    return super.hitTest(result, position: position);
  }
}
