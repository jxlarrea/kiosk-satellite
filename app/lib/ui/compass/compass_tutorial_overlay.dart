import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../l10n/messages.dart';
import '../theme.dart';

/// Post-onboarding tutorial overlay shown once when the kiosk first opens its
/// dashboard. Demonstrates how dragging right pulls Quick Controls in from the
/// left of the center dashboard, adapts to short viewports such as Echo Show 5
/// (787x393) and dismisses on Got it, Open Quick Controls or a swipe right.
class CompassTutorialOverlay extends StatefulWidget {
  const CompassTutorialOverlay({
    super.key,
    required this.onDismiss,
    required this.onOpenQuickControls,
    this.animateInTests = false,
  });

  final VoidCallback onDismiss;
  final VoidCallback onOpenQuickControls;
  final bool animateInTests;

  @override
  State<CompassTutorialOverlay> createState() => _CompassTutorialOverlayState();
}

class _CompassTutorialOverlayState extends State<CompassTutorialOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop;
  Offset? _dragStart;
  bool _acted = false;

  bool get _shouldLoop =>
      widget.animateInTests || !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  void initState() {
    super.initState();
    _loop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4400),
      animationBehavior: AnimationBehavior.preserve,
    );
    if (_shouldLoop) {
      _loop.repeat();
    } else {
      // Settled mid-swipe under widget tests so pumpAndSettle completes while
      // keeping both panes and the touch indicator visible.
      _loop.value = 0.56;
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  void _dismiss() {
    if (_acted) return;
    _acted = true;
    widget.onDismiss();
  }

  void _openQuickControls() {
    if (_acted) return;
    _acted = true;
    widget.onOpenQuickControls();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final isShort = size.height <= 620 && size.width >= 600;
    final isNarrow = size.width < 500;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final strings = l10n(context);

    final cardColor = dark ? const Color(0xFF2A2B2F) : Colors.white;
    final borderColor = dark ? const Color(0xFF3C3E43) : const Color(0xFFDFDCD5);
    final eyebrowColor = dark ? const Color(0xFF67B3B6) : scheme.primary;

    Widget eyebrow() => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SvgPicture.asset(
          'assets/branding/mark.svg',
          width: isShort ? 22 : 24,
          height: isShort ? 22 : 24,
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            strings.kioskTutorialEyebrow.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: eyebrowColor,
            ),
          ),
        ),
      ],
    );

    Widget actions({required bool compact}) {
      final pad = compact
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 9)
          : const EdgeInsets.symmetric(horizontal: 22, vertical: 12);
      final gotItPad = compact
          ? const EdgeInsets.symmetric(horizontal: 20, vertical: 9)
          : const EdgeInsets.symmetric(horizontal: 26, vertical: 12);
      return Wrap(
        alignment: WrapAlignment.end,
        spacing: 10,
        runSpacing: 8,
        children: [
          FilledButton.tonal(
            onPressed: _openQuickControls,
            style: FilledButton.styleFrom(padding: pad),
            child: Text(
              strings.kioskTutorialOpenQuickControls,
              style: TextStyle(
                fontSize: compact ? 12.5 : 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          FilledButton(
            onPressed: _dismiss,
            style: FilledButton.styleFrom(padding: gotItPad),
            child: Text(
              strings.kioskTutorialGotIt,
              style: TextStyle(
                fontSize: compact ? 13 : 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      );
    }

    final Widget cardBody;
    if (isShort) {
      cardBody = ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              flex: 5,
              child: _AnimatedCompassStage(
                animation: _loop,
                compact: true,
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              flex: 7,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  eyebrow(),
                  const SizedBox(height: 8),
                  Text(
                    strings.kioskTutorialTitle,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: Ks.displayFont,
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    strings.kioskTutorialBody,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    strings.kioskTutorialSides,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.38,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: actions(compact: true),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    } else {
      cardBody = ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isNarrow ? 356 : 472),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            eyebrow(),
            const SizedBox(height: 14),
            _AnimatedCompassStage(
              animation: _loop,
              compact: false,
            ),
            const SizedBox(height: 16),
            Text(
              strings.kioskTutorialTitle,
              style: theme.textTheme.titleLarge?.copyWith(
                fontFamily: Ks.displayFont,
                fontWeight: FontWeight.w700,
                fontSize: isNarrow ? 19 : 21,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              strings.kioskTutorialBody,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.45,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              strings.kioskTutorialSides,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.42,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 18),
            Align(
              alignment: Alignment.centerRight,
              child: actions(compact: false),
            ),
          ],
        ),
      );
    }

    return Positioned.fill(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => _dragStart = e.position,
        onPointerMove: (e) {
          final start = _dragStart;
          if (start == null || _acted) return;
          final d = e.position - start;
          if (d.dx > 56 && d.dx.abs() > d.dy.abs() * 1.6) {
            _dragStart = null;
            _openQuickControls();
          }
        },
        onPointerUp: (_) => _dragStart = null,
        onPointerCancel: (_) => _dragStart = null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _dismiss,
          child: ColoredBox(
            color: Colors.black.withValues(alpha: 0.64),
            child: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: GestureDetector(
                    onTap: () {},
                    child: Material(
                      color: cardColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(isShort ? 24 : 28),
                        side: BorderSide(color: borderColor),
                      ),
                      elevation: 16,
                      shadowColor: Colors.black.withValues(alpha: 0.5),
                      child: SingleChildScrollView(
                        padding: EdgeInsets.all(isShort ? 16 : 24),
                        child: cardBody,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedCompassStage extends StatelessWidget {
  const _AnimatedCompassStage({
    required this.animation,
    required this.compact,
  });

  final Animation<double> animation;
  final bool compact;

  static double _segment(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final strings = l10n(context);

    final stageBg = dark ? const Color(0xFF1D1E22) : const Color(0xFFEFEDE9);
    final borderColor = dark ? const Color(0xFF3C3E43) : const Color(0xFFDFDCD5);
    final frameBg = dark ? const Color(0xFF202124) : const Color(0xFFF5F4F2);
    final qcBg = dark ? const Color(0xFF2A2B2F) : Colors.white;
    final tileBg = dark ? const Color(0xFF35373C) : const Color(0xFFE5E2DC);
    final dashBg = dark ? const Color(0xFF171A1F) : const Color(0xFFEAECEF);
    final dashCard = dark ? const Color(0xFF23272F) : Colors.white;
    final highlightColor = dark ? const Color(0xFF67B3B6) : scheme.primary;

    return Container(
      height: compact ? 172 : 188,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: stageBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '↑ ${strings.kioskTutorialTopViews}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.78),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 274, maxHeight: 116),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final w = box.maxWidth;
                    final h = box.maxHeight;
                    return AnimatedBuilder(
                      animation: animation,
                      builder: (context, _) {
                        final t = animation.value;

                        // Slide progress: 0 = Dashboard centered, 1 = Quick Controls revealed
                        final double slide;
                        if (t < 0.14) {
                          slide = 0.0;
                        } else if (t < 0.46) {
                          slide = Curves.easeOutCubic.transform(
                            _segment(t, 0.14, 0.46),
                          );
                        } else if (t < 0.76) {
                          slide = 1.0;
                        } else if (t < 0.92) {
                          slide =
                              1.0 -
                              Curves.easeInOutCubic.transform(
                                _segment(t, 0.76, 0.92),
                              );
                        } else {
                          slide = 0.0;
                        }

                        // Subtle Compass zoom-out while swiping
                        final double zoom;
                        if (t >= 0.12 && t < 0.26) {
                          zoom =
                              1.0 -
                              0.10 *
                                  Curves.easeOut.transform(
                                    _segment(t, 0.12, 0.26),
                                  );
                        } else if (t >= 0.26 && t < 0.40) {
                          zoom = 0.90;
                        } else if (t >= 0.40 && t < 0.50) {
                          zoom =
                              0.90 +
                              0.10 *
                                  Curves.easeOut.transform(
                                    _segment(t, 0.40, 0.50),
                                  );
                        } else if (t >= 0.76 && t < 0.84) {
                          zoom =
                              1.0 -
                              0.07 *
                                  Curves.easeOut.transform(
                                    _segment(t, 0.76, 0.84),
                                  );
                        } else if (t >= 0.84 && t < 0.92) {
                          zoom =
                              0.93 +
                              0.07 *
                                  Curves.easeOut.transform(
                                    _segment(t, 0.84, 0.92),
                                  );
                        } else {
                          zoom = 1.0;
                        }

                        // Touch disc opacity & x offset
                        final double fingerOpacity;
                        final double fingerProgress;
                        if (t < 0.12) {
                          fingerOpacity = Curves.easeOut.transform(
                            _segment(t, 0.02, 0.12),
                          );
                          fingerProgress = 0.0;
                        } else if (t < 0.46) {
                          fingerOpacity = 1.0;
                          fingerProgress = Curves.easeOutCubic.transform(
                            _segment(t, 0.12, 0.46),
                          );
                        } else if (t < 0.58) {
                          fingerOpacity =
                              1.0 -
                              Curves.easeIn.transform(_segment(t, 0.46, 0.58));
                          fingerProgress = 1.0;
                        } else {
                          fingerOpacity = 0.0;
                          fingerProgress = 0.0;
                        }

                        // Settings tile highlight while Quick Controls is resting on screen
                        final double settingsGlow;
                        if (t >= 0.46 && t < 0.55) {
                          settingsGlow = _segment(t, 0.46, 0.55);
                        } else if (t >= 0.55 && t < 0.74) {
                          settingsGlow = 1.0;
                        } else if (t >= 0.74 && t < 0.84) {
                          settingsGlow = 1.0 - _segment(t, 0.74, 0.84);
                        } else {
                          settingsGlow = 0.0;
                        }

                        final startX = w * 0.06;
                        final endX = w * 0.68;
                        final fingerX =
                            startX + (endX - startX) * fingerProgress;
                        final trailWidth = (fingerX - startX + 12).clamp(
                          12.0,
                          w,
                        );

                        return Transform.scale(
                          scale: zoom,
                          child: Container(
                            width: w,
                            height: h,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: frameBg,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: borderColor),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.24),
                                  blurRadius: 16,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Stack(
                              children: [
                                // Sliding 2-pane track: [Quick Controls | Dashboard]
                                Positioned(
                                  left: -w + (w * slide),
                                  top: 0,
                                  width: w * 2,
                                  height: h,
                                  child: Row(
                                    children: [
                                      // Left pane: Quick Controls
                                      SizedBox(
                                        width: w,
                                        height: h,
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: qcBg,
                                            border: Border(
                                              right: BorderSide(
                                                color: borderColor,
                                              ),
                                            ),
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.all(9),
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment
                                                      .spaceBetween,
                                              children: [
                                                Row(
                                                  children: [
                                                    SvgPicture.asset(
                                                      'assets/branding/mark.svg',
                                                      width: 14,
                                                      height: 14,
                                                    ),
                                                    const SizedBox(width: 5),
                                                    Expanded(
                                                      child: Text(
                                                        strings
                                                            .compassQuickControlsView,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                    ),
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 6,
                                                            vertical: 1.5,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: scheme
                                                            .secondaryContainer,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              99,
                                                            ),
                                                      ),
                                                      child: Text(
                                                        strings.compassSideLeft,
                                                        style: TextStyle(
                                                          fontSize: 9.5,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: scheme
                                                              .onSecondaryContainer,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                Column(
                                                  children: [
                                                    _MiniBar(
                                                      fill: 0.74,
                                                      trackColor: tileBg,
                                                      fillColor: scheme.primary,
                                                    ),
                                                    const SizedBox(height: 4),
                                                    _MiniBar(
                                                      fill: 0.50,
                                                      trackColor: tileBg,
                                                      fillColor: scheme.primary,
                                                    ),
                                                  ],
                                                ),
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 4,
                                                              vertical: 4,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: tileBg,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                7,
                                                              ),
                                                          border: Border.all(
                                                            color: Color.lerp(
                                                              borderColor,
                                                              highlightColor,
                                                              settingsGlow,
                                                            )!,
                                                            width:
                                                                1.0 +
                                                                0.8 *
                                                                    settingsGlow,
                                                          ),
                                                        ),
                                                        child: Row(
                                                          mainAxisAlignment:
                                                              MainAxisAlignment
                                                                  .center,
                                                          children: [
                                                            Icon(
                                                              Icons
                                                                  .settings_outlined,
                                                              size: 10.5,
                                                              color: highlightColor,
                                                            ),
                                                            const SizedBox(
                                                              width: 3,
                                                            ),
                                                            Flexible(
                                                              child: Text(
                                                                strings
                                                                    .commonSettings,
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style:
                                                                    const TextStyle(
                                                                      fontSize:
                                                                          9.5,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w600,
                                                                    ),
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 5),
                                                    Expanded(
                                                      child: _MiniStubTile(
                                                        bg: tileBg,
                                                        border: borderColor,
                                                        icon: Icons.refresh,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 5),
                                                    Expanded(
                                                      child: _MiniStubTile(
                                                        bg: tileBg,
                                                        border: borderColor,
                                                        icon: Icons
                                                            .bedtime_outlined,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      // Center pane: Dashboard
                                      SizedBox(
                                        width: w,
                                        height: h,
                                        child: ColoredBox(
                                          color: dashBg,
                                          child: Padding(
                                            padding: const EdgeInsets.all(9),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                Row(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment
                                                          .spaceBetween,
                                                  children: [
                                                    Flexible(
                                                      child: Text(
                                                        strings.setupDashboard,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                    ),
                                                    Text(
                                                      strings.compassCenter,
                                                      style: TextStyle(
                                                        fontSize: 9.5,
                                                        color: scheme
                                                            .onSurfaceVariant,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 7),
                                                Expanded(
                                                  child: Row(
                                                    children: [
                                                      Expanded(
                                                        child: _MiniDashCard(
                                                          bg: dashCard,
                                                          border: borderColor,
                                                          accent:
                                                              scheme.primary,
                                                          muted: scheme
                                                              .onSurfaceVariant,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Expanded(
                                                        child: _MiniDashCard(
                                                          bg: dashCard,
                                                          border: borderColor,
                                                          accent:
                                                              scheme.primary,
                                                          muted: scheme
                                                              .onSurfaceVariant,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                // Animated motion trail
                                if (fingerOpacity > 0.01)
                                  Positioned(
                                    left: startX - 6,
                                    top: (h - 11) / 2,
                                    width: trailWidth,
                                    height: 11,
                                    child: Opacity(
                                      opacity: (fingerOpacity * 0.85).clamp(
                                        0.0,
                                        1.0,
                                      ),
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            99,
                                          ),
                                          gradient: LinearGradient(
                                            colors: [
                                              highlightColor.withValues(
                                                alpha: 0.0,
                                              ),
                                              highlightColor.withValues(
                                                alpha: 0.55,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                // Animated touch disc
                                if (fingerOpacity > 0.01)
                                  Positioned(
                                    left: fingerX - 15,
                                    top: (h - 30) / 2,
                                    width: 30,
                                    height: 30,
                                    child: Opacity(
                                      opacity: fingerOpacity.clamp(0.0, 1.0),
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: highlightColor.withValues(
                                            alpha: 0.30,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFF7FD0D3),
                                            width: 2,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(
                                                alpha: 0.35,
                                              ),
                                              blurRadius: 10,
                                              offset: const Offset(0, 3),
                                            ),
                                          ],
                                        ),
                                        child: const Center(
                                          child: SizedBox(
                                            width: 10,
                                            height: 10,
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '← ${strings.compassQuickControlsView}   ·   ${strings.kioskTutorialRightBottomViews} →',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.3,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.78),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniBar extends StatelessWidget {
  const _MiniBar({
    required this.fill,
    required this.trackColor,
    required this.fillColor,
  });

  final double fill;
  final Color trackColor;
  final Color fillColor;

  @override
  Widget build(BuildContext context) => Container(
    height: 7,
    decoration: BoxDecoration(
      color: trackColor,
      borderRadius: BorderRadius.circular(99),
    ),
    alignment: Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: fill,
      child: Container(
        decoration: BoxDecoration(
          color: fillColor,
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    ),
  );
}

class _MiniStubTile extends StatelessWidget {
  const _MiniStubTile({
    required this.bg,
    required this.border,
    required this.icon,
  });

  final Color bg;
  final Color border;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(7),
      border: Border.all(color: border),
    ),
    child: Icon(
      icon,
      size: 11,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

class _MiniDashCard extends StatelessWidget {
  const _MiniDashCard({
    required this.bg,
    required this.border,
    required this.accent,
    required this.muted,
  });

  final Color bg;
  final Color border;
  final Color accent;
  final Color muted;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(7),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 28,
          height: 5,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(height: 5),
        Container(
          width: 42,
          height: 5,
          decoration: BoxDecoration(
            color: muted.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ],
    ),
  );
}
