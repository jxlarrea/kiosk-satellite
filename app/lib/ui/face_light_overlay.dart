import 'package:flutter/material.dart';

import '../managers/ground_control/face_light.dart';

/// The face light's screen light: a warm white view over the screensaver
/// that fades in slowly, so a face in the dark gets enough light to be
/// recognized without a flash of white in a dark room. It answers no
/// touch: a tap reaches the screensaver under it.
class FaceLightOverlay extends StatefulWidget {
  const FaceLightOverlay({super.key, required this.light});

  final FaceLight light;

  /// Warm, like a lamp: easier on eyes used to the dark than a cold white.
  static const color = Color(0xFFFFF1DC);

  @override
  State<FaceLightOverlay> createState() => _FaceLightOverlayState();
}

class _FaceLightOverlayState extends State<FaceLightOverlay>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this);

  /// The opacity the fade ends at.
  double _opacity = 1;

  @override
  void initState() {
    super.initState();
    widget.light.screen.addListener(_changed);
    _changed();
  }

  @override
  void didUpdateWidget(FaceLightOverlay old) {
    super.didUpdateWidget(old);
    if (old.light == widget.light) return;
    old.light.screen.removeListener(_changed);
    widget.light.screen.addListener(_changed);
    _changed();
  }

  void _changed() {
    final screen = widget.light.screen.value;
    if (screen == null) {
      _controller.animateBack(0, duration: FaceLight.fadeOut);
      return;
    }
    setState(() => _opacity = screen.opacity);
    _controller.animateTo(1, duration: screen.fade);
  }

  @override
  void dispose() {
    widget.light.screen.removeListener(_changed);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = _controller.value;
          if (t == 0) return const SizedBox.shrink();
          return SizedBox.expand(
            child: ColoredBox(
              color: FaceLightOverlay.color.withValues(alpha: _opacity * t),
            ),
          );
        },
      ),
    );
  }
}
