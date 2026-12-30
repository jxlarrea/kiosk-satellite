package me.jxl.kiosk_satellite

import android.content.Context
import android.graphics.Rect
import android.graphics.Region
import android.view.ViewGroup
import android.widget.FrameLayout
import io.flutter.embedding.engine.mutatorsstack.FlutterMutatorView

/**
 * Keeps every Flutter platform view's transparent region inside its own slot
 * (issue #2248).
 *
 * Flutter wraps each Android platform view in a [FlutterMutatorView] sized to
 * its on-screen slot and applies any scale or clip in `draw` and
 * `dispatchDraw`. `FlutterMutatorView` does not override
 * [gatherTransparentRegion] and Android's [ViewGroup.gatherTransparentRegion]
 * neither scales nor clips a child [android.view.SurfaceView] to its parent's
 * bounds. When a video `SurfaceView` is larger than its card (from a
 * `FittedBox`, a `BoxFit.cover` crop, pinch zoom or UI scaling), its
 * transparent region spills across neighboring cards and below the card. Once
 * `FlutterSurfaceView`'s idle buffer is gone, SurfaceFlinger stops drawing the
 * rest of the window across that spilled region and leaves the screen black.
 *
 * Walking the `FlutterView`'s children in order and clamping each
 * `FlutterMutatorView`'s changes to its own window bounds preserves the hole
 * inside the card, leaves outside cards opaque and still lets Flutter overlay
 * surfaces above the platform view punch opaque controls back out.
 */
class PlatformViewRegions(
    context: Context,
    private val flutter: ViewGroup,
) : FrameLayout(context) {
    private val flutterAt = IntArray(2)
    private val childAt = IntArray(2)
    private val slot = Rect()
    private val outside = Region()

    init {
        addView(
            flutter,
            LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT),
        )
    }

    override fun gatherTransparentRegion(region: Region?): Boolean {
        if (region == null) return super.gatherTransparentRegion(null)
        if (flutter.visibility == GONE && flutter.animation == null) {
            return super.gatherTransparentRegion(region)
        }
        flutter.getLocationInWindow(flutterAt)
        val flutterLeft = flutterAt[0]
        val flutterTop = flutterAt[1]
        val flutterRight = flutterLeft + flutter.width
        val flutterBottom = flutterTop + flutter.height
        var noneTransparent = true
        for (i in 0 until flutter.childCount) {
            val child = flutter.getChildAt(i)
            if (child.visibility == GONE && child.animation == null) continue
            if (child is FlutterMutatorView) {
                child.getLocationInWindow(childAt)
                slot.set(
                    maxOf(flutterLeft, childAt[0]),
                    maxOf(flutterTop, childAt[1]),
                    minOf(flutterRight, childAt[0] + child.width),
                    minOf(flutterBottom, childAt[1] + child.height),
                )
                outside.set(region)
                if (!slot.isEmpty) {
                    outside.op(slot, Region.Op.DIFFERENCE)
                }
                if (!child.gatherTransparentRegion(region)) {
                    noneTransparent = false
                }
                if (slot.isEmpty) {
                    region.set(outside)
                } else {
                    region.op(slot, Region.Op.INTERSECT)
                    region.op(outside, Region.Op.UNION)
                }
            } else if (!child.gatherTransparentRegion(region)) {
                noneTransparent = false
            }
        }
        return noneTransparent
    }
}
