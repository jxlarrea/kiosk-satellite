import 'package:flutter/widgets.dart';

/// Draws a WebView at a share of its slot's resolution (the Render scale
/// setting, issue #1846): the child is laid out at [scale] times the slot
/// and painted back up to fill it. The page is rendered into the smaller
/// view, so a canvas, a 3D scene or a large repaint costs the GPU that many
/// fewer pixels, and Android scales the result up.
///
/// At 1.0 the child is returned as it is, so a kiosk that never set the
/// option has the tree it always had. The WebView under it is rebuilt when
/// the setting changes (its scripts carry the factor), which is why the
/// change of shape between 1.0 and anything lower is no concern here.
///
/// The child covers its share of the slot and one physical pixel more. The
/// engine floors the child's size to physical pixels on its way to the
/// platform view, so a child of exactly the slot's share can end a pixel
/// short, and painted up that is a hairline of whatever lies behind at the
/// right and bottom edges (the reason for the margin on the kiosk plane and
/// in ScreensaverWebView). The extra pixel guarantees the floor lands past
/// the slot's edge. The overhang, one pixel of the view painted up, is off
/// the slot. Nothing here clips it: the engine floors a clip to whole
/// logical pixels when it applies it to a platform view, which shaves the
/// last physical pixel off the edges on a screen with a fractional ratio.
/// A slot that fills the screen loses the overhang to the window, and the
/// page plane's only other neighbor, a Now Playing panel, is drawn over it.
/// No rounding up to a whole logical pixel as ScreensaverWebView does for
/// its page's whole CSS pixels: here the viewport scale carries the factor,
/// so a CSS pixel is not a logical one, and the layout width is written
/// into the viewport meta as a whole number (viewport_zoom_script.dart).
///
/// FittedBox, not Transform + OverflowBox: see UiScaler for what a
/// transform between two boxes of different sizes does to touches near the
/// edges. The FittedBox is given the child's extents over [scale], so it
/// paints with exactly the inverse factor on both axes.
class RenderScaleBox extends StatelessWidget {
  const RenderScaleBox({super.key, required this.scale, required this.child});

  /// 1.0 is the slot's own resolution; 0.5 draws a quarter of its pixels.
  final double scale;

  final Widget child;

  /// The child's extent for a slot of [slot] logical pixels.
  static double childExtent(double slot, double scale, double pixelRatio) =>
      slot * scale + 1 / pixelRatio;

  @override
  Widget build(BuildContext context) {
    if (scale >= 1) return child;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Every slot a WebView has is a bounded plane; without bounds there
        // is no size to take a share of, so the child is left alone.
        if (!constraints.hasBoundedWidth || !constraints.hasBoundedHeight) {
          return child;
        }
        // The real pixel ratio, not MediaQuery's, which carries the Scale
        // UI factor while the slot here is in true logical pixels.
        final ratio = View.of(context).devicePixelRatio;
        final width = childExtent(constraints.maxWidth, scale, ratio);
        final height = childExtent(constraints.maxHeight, scale, ratio);
        return OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: width / scale,
          maxWidth: width / scale,
          minHeight: height / scale,
          maxHeight: height / scale,
          child: FittedBox(
            fit: BoxFit.fill,
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, height: height, child: child),
          ),
        );
      },
    );
  }
}
