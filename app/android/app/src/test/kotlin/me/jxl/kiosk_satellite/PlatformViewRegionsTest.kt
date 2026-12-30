package me.jxl.kiosk_satellite

import android.app.Activity
import android.app.Application
import android.content.Context
import android.graphics.Color
import android.graphics.Region
import android.os.Looper
import android.view.SurfaceView
import android.view.View
import android.widget.FrameLayout
import io.flutter.embedding.android.FlutterSurfaceView
import io.flutter.embedding.engine.mutatorsstack.FlutterMutatorView
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(manifest = Config.NONE, application = Application::class, sdk = [30])
class PlatformViewRegionsTest {
    /**
     * Robolectric does not allocate a WindowManager SurfaceControl for a plain
     * SurfaceView, so its stock gatherTransparentRegion skips the punch-out.
     * This mirrors Android's real SurfaceView contract once a surface exists.
     */
    private class PunchSurfaceView(context: Context) : SurfaceView(context) {
        private val loc = IntArray(2)

        override fun onAttachedToWindow() {
            super.onAttachedToWindow()
            parent?.requestTransparentRegion(this)
        }

        override fun gatherTransparentRegion(region: Region?): Boolean {
            if (visibility != VISIBLE) return true
            if (region != null && width > 0 && height > 0) {
                getLocationInWindow(loc)
                region.op(
                    loc[0],
                    loc[1],
                    loc[0] + width,
                    loc[1] + height,
                    Region.Op.UNION,
                )
            }
            return false
        }
    }

    private fun attach(build: (Activity) -> PlatformViewRegions): PlatformViewRegions {
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val root = build(activity)
        activity.setContentView(root)
        shadowOf(Looper.getMainLooper()).idle()
        return root
    }

    @Test fun clampsOversizedVideoSurfaceToMutatorAndFlutterBounds() {
        lateinit var flutter: FrameLayout
        lateinit var baseSurface: PunchSurfaceView
        lateinit var baseImage: View
        lateinit var mutator: FlutterMutatorView
        lateinit var videoSurface: PunchSurfaceView
        val root = attach { activity ->
            flutter = FrameLayout(activity)
            baseSurface = PunchSurfaceView(activity)
            baseImage = View(activity).apply { setBackgroundColor(Color.BLACK) }
            mutator = FlutterMutatorView(activity)
            videoSurface = PunchSurfaceView(activity)
            mutator.addView(videoSurface)
            flutter.addView(baseSurface)
            flutter.addView(baseImage)
            flutter.addView(mutator)
            PlatformViewRegions(activity, flutter)
        }
        root.layout(0, 0, 960, 480)
        flutter.layout(0, 0, 960, 480)
        baseSurface.layout(0, 0, 960, 480)
        baseImage.layout(0, 0, 960, 480)
        // Reproduces the Echo Show 5 layout from issue #2248: a card extending
        // past the 480px bottom edge with a 960x720 video SurfaceView inside.
        mutator.layout(0, 99, 555, 515)
        videoSurface.layout(0, 0, 1170, 877)

        val winAt = IntArray(2)
        flutter.getLocationInWindow(winAt)
        val wx = winAt[0]
        val wy = winAt[1]

        assertFalse(root.gatherTransparentRegion(null))

        val region = Region(wx, wy, wx + 960, wy + 480)
        assertFalse(root.gatherTransparentRegion(region))
        assertEquals(Region(wx, wy + 99, wx + 555, wy + 480), region)
        assertFalse(region.contains(wx + 556, wy + 200))
        assertFalse(region.contains(wx + 700, wy + 450))
        assertTrue(region.contains(wx + 200, wy + 200))
    }

    @Test fun preservesOpaqueFlutterOverlayAboveClampedMutator() {
        lateinit var flutter: FrameLayout
        lateinit var baseImage: View
        lateinit var mutator: FlutterMutatorView
        lateinit var videoSurface: PunchSurfaceView
        lateinit var overlay: View
        val root = attach { activity ->
            flutter = FrameLayout(activity)
            baseImage = View(activity).apply { setBackgroundColor(Color.BLACK) }
            mutator = FlutterMutatorView(activity)
            videoSurface = PunchSurfaceView(activity)
            overlay = View(activity).apply { setBackgroundColor(Color.BLACK) }
            mutator.addView(videoSurface)
            flutter.addView(baseImage)
            flutter.addView(mutator)
            flutter.addView(overlay)
            PlatformViewRegions(activity, flutter)
        }
        root.layout(0, 0, 960, 480)
        flutter.layout(0, 0, 960, 480)
        baseImage.layout(0, 0, 960, 480)
        mutator.layout(0, 99, 555, 515)
        videoSurface.layout(0, 0, 2340, 1316)
        overlay.layout(0, 411, 555, 464)

        val winAt = IntArray(2)
        flutter.getLocationInWindow(winAt)
        val wx = winAt[0]
        val wy = winAt[1]

        val region = Region(wx, wy, wx + 960, wy + 480)
        root.gatherTransparentRegion(region)

        val expected = Region(wx, wy + 99, wx + 555, wy + 480).apply {
            op(wx, wy + 411, wx + 555, wy + 464, Region.Op.DIFFERENCE)
        }
        assertEquals(expected, region)
        assertFalse(region.contains(wx + 100, wy + 430))
        assertFalse(region.contains(wx + 600, wy + 430))
    }

    @Test fun offscreenMutatorContributesNoTransparentPixels() {
        lateinit var flutter: FrameLayout
        lateinit var baseImage: View
        lateinit var mutator: FlutterMutatorView
        lateinit var videoSurface: PunchSurfaceView
        val root = attach { activity ->
            flutter = FrameLayout(activity)
            baseImage = View(activity).apply { setBackgroundColor(Color.BLACK) }
            mutator = FlutterMutatorView(activity)
            videoSurface = PunchSurfaceView(activity)
            mutator.addView(videoSurface)
            flutter.addView(baseImage)
            flutter.addView(mutator)
            PlatformViewRegions(activity, flutter)
        }
        root.layout(0, 0, 960, 480)
        flutter.layout(0, 0, 960, 480)
        baseImage.layout(0, 0, 960, 480)
        mutator.layout(0, 520, 555, 840)
        videoSurface.layout(0, 0, 1920, 1080)

        val winAt = IntArray(2)
        flutter.getLocationInWindow(winAt)
        val wx = winAt[0]
        val wy = winAt[1]

        val region = Region(wx, wy, wx + 960, wy + 480)
        root.gatherTransparentRegion(region)
        assertTrue(region.isEmpty)
        shadowOf(Looper.getMainLooper()).idle()
    }

    @Test fun realFlutterSurfaceViewDoesNotReceiveNullRegionWhenAllOpaque() {
        lateinit var flutter: FrameLayout
        lateinit var flutterSurface: FlutterSurfaceView
        val root = attach { activity ->
            flutter = FrameLayout(activity)
            flutterSurface = FlutterSurfaceView(activity)
            flutter.addView(flutterSurface)
            PlatformViewRegions(activity, flutter)
        }
        root.layout(0, 0, 960, 480)
        flutter.layout(0, 0, 960, 480)
        flutterSurface.layout(0, 0, 960, 480)

        val winAt = IntArray(2)
        flutter.getLocationInWindow(winAt)
        val wx = winAt[0]
        val wy = winAt[1]

        val region = Region(wx, wy, wx + 960, wy + 480)
        assertTrue(root.gatherTransparentRegion(region))
        assertTrue(region.isEmpty)
    }
}
