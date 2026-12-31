package me.jxl.kiosk_satellite.plugins

import android.view.Gravity
import android.view.WindowManager.LayoutParams.MATCH_PARENT
import android.view.WindowManager.LayoutParams.WRAP_CONTENT
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PluginSystemOverlayWindowsTest {
    private val wrap = PluginOverlays.WRAP
    private val fill = PluginOverlays.FILL

    private fun box(spec: PluginOverlays.Placement) = systemOverlayBox(spec, 1000, 600, 2f)

    @Test fun showsOnlyOverOtherAppsOnAnUnlockedKiosk() {
        assertNull(systemOverlayBlock(headless = false, granted = true, locked = false, inFront = false))
        assertEquals("foreground", systemOverlayBlock(headless = false, granted = true, locked = false, inFront = true))
        assertEquals("lockdown", systemOverlayBlock(headless = false, granted = true, locked = true, inFront = false))
        assertEquals("permission", systemOverlayBlock(headless = false, granted = false, locked = false, inFront = false))
        assertEquals("no_screen", systemOverlayBlock(headless = true, granted = true, locked = false, inFront = false))
    }

    @Test fun measuresFromTheAnchoredEdges() {
        val clock = box(PluginOverlays.Placement("top-right", wrap, wrap, listOf(1, 2, 3, 4), offsetX = -5, offsetY = 6))
        assertEquals(Gravity.TOP or Gravity.RIGHT, clock.gravity)
        // A right anchor counts inward, so moving left adds to the distance.
        assertEquals(6 + 10, clock.x)
        assertEquals(4 + 12, clock.y)
        assertEquals(WRAP_CONTENT, clock.width)
        assertEquals(1000 - 2 - 6, clock.maxWidth)
        assertEquals(600 - 4 - 8, clock.maxHeight)

        val bar = box(PluginOverlays.Placement("bottom", 100, 20, listOf(0, 0, 0, 10), offsetY = -5))
        assertEquals(Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL, bar.gravity)
        assertEquals(0, bar.x)
        assertEquals(20 + 10, bar.y)
        assertEquals(200, bar.width)
        assertEquals(40, bar.height)
    }

    @Test fun centersInsideUnevenInsets() {
        val card = box(PluginOverlays.Placement("center", wrap, wrap, listOf(20, 0, 0, 10)))
        assertEquals(Gravity.CENTER_HORIZONTAL or Gravity.CENTER_VERTICAL, card.gravity)
        assertEquals(20, card.x)
        assertEquals(-10, card.y)
        assertEquals(Gravity.LEFT or Gravity.CENTER_VERTICAL, box(PluginOverlays.Placement("left", wrap, wrap)).gravity)
    }

    @Test fun fillsTheAreaLessTheInsets() {
        val full = box(PluginOverlays.Placement("center", fill, fill))
        assertEquals(MATCH_PARENT, full.width)
        assertEquals(MATCH_PARENT, full.height)
        val inset = box(PluginOverlays.Placement("center", fill, fill, listOf(10, 0, 10, 0)))
        assertEquals(960, inset.width)
        assertEquals(MATCH_PARENT, inset.height)
        // A fixed side never runs past the area.
        assertEquals(1000, box(PluginOverlays.Placement("center", 4096, wrap)).width)
    }

    @Test fun keepsFocusOutOfWhatDartHears() {
        val overlays = PluginOverlays<String>()
        val entry = overlays.show("picker", PluginOverlays.Placement("center", fill, fill, focusable = true), "f")
        assertEquals(true, entry.spec.focusable)
        assertEquals(false, overlays.snapshot().single().containsKey("focusable"))
        assertEquals(listOf(entry), overlays.live())
        overlays.close()
        assertEquals(emptyList<Any>(), overlays.live())
    }
}
