package me.jxl.kiosk_satellite.plugins

import android.app.Application
import android.graphics.SurfaceTexture
import android.os.Looper
import android.view.Surface
import io.flutter.view.TextureRegistry
import java.util.concurrent.CopyOnWriteArrayList
import me.jxl.kiosk.plugins.CardRenderer
import me.jxl.kiosk.plugins.CardSurface
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.LooperMode

@RunWith(RobolectricTestRunner::class)
@LooperMode(LooperMode.Mode.PAUSED)
@Config(application = Application::class)
class PluginCardTexturesTest {
    private var nextId = 1L

    private inner class Producer : TextureRegistry.SurfaceProducer {
        val id = nextId++
        var released = false
        var listener: TextureRegistry.SurfaceProducer.Callback? = null
        private var w = 0
        private var h = 0
        private val surface = Surface(SurfaceTexture(0))
        override fun id() = id
        override fun release() { released = true }
        override fun setSize(width: Int, height: Int) { w = width; h = height }
        override fun getWidth() = w
        override fun getHeight() = h
        override fun getSurface() = surface
        override fun getForcedNewSurface() = surface
        override fun setCallback(callback: TextureRegistry.SurfaceProducer.Callback?) { listener = callback }
        override fun scheduleFrame() {}
        override fun handlesCropAndRotation() = false
    }

    private val producers = mutableListOf<Producer>()
    private val registry = object : TextureRegistry {
        override fun createSurfaceProducer(lifecycle: TextureRegistry.SurfaceLifecycle) = Producer().also { producers += it }
        override fun createSurfaceTexture() = throw UnsupportedOperationException()
        override fun registerSurfaceTexture(texture: SurfaceTexture) = throw UnsupportedOperationException()
        override fun createImageTexture() = throw UnsupportedOperationException()
    }

    /** Runs the main looper until [done], while the render thread works on its own. */
    private fun until(done: () -> Boolean) {
        val end = System.currentTimeMillis() + 5_000
        while (!done()) {
            assertTrue("timed out", System.currentTimeMillis() < end)
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
    }

    private class Recorder(private val frames: Int, private val throwOnFrame: Boolean = false) : CardRenderer {
        val events = CopyOnWriteArrayList<String>()
        override fun onFrame(surface: CardSurface, frameTimeNanos: Long) {
            if (throwOnFrame) throw IllegalStateException("boom")
            events += "frame"
            if (events.count { it == "frame" } < frames) surface.requestFrame()
        }
        override fun onResize(surface: CardSurface, width: Int, height: Int) { events += "resize $width x $height" }
        override fun onArgs(surface: CardSurface, args: Map<String, Any>) { events += "args $args" }
        override fun onTouch(surface: CardSurface, action: Int, x: Float, y: Float) { events += "touch $action $x $y" }
        override fun onDestroy() { events += "destroy" }
    }

    @Test fun drawsOnRequestAndCleansUp() {
        val failures = mutableListOf<Throwable>()
        val textures = PluginCardTextures({ registry }, { _, _, e -> failures += e }, { false })
        rejects { textures.publish("t", "Bad Key", CardRenderer.Factory { _, _ -> Recorder(1) }) }
        repeat(PluginCardTextures.MAX_RENDERERS) { i -> textures.publish("t", "r$i", CardRenderer.Factory { _, _ -> Recorder(1) }) }
        rejects { textures.publish("t", "one-more", CardRenderer.Factory { _, _ -> Recorder(1) }) }
        // A renderer missing from a session cannot be shown.
        rejects { textures.create("p", "t", "gone", 100, 50, 2f, emptyMap()) }

        val recorder = Recorder(frames = 3)
        var created: Map<String, Any>? = null
        textures.publish("t", "r0", CardRenderer.Factory { surface, args ->
            assertEquals(100, surface.width()); assertEquals(50, surface.height()); assertEquals(2f, surface.density())
            created = args; recorder
        })
        val id = textures.create("p", "t", "r0", 100, 50, 2f, mapOf("level" to 0.5))
        // Three frames: the first and two it asked for, then quiet.
        until { recorder.events.count { it == "frame" } == 3 }
        assertEquals(mapOf("level" to 0.5), created)
        Thread.sleep(100)
        assertEquals(3, recorder.events.count { it == "frame" })

        textures.args(id, mapOf("level" to 1.0))
        textures.touch(id, CardSurface.TOUCH_DOWN, 10f, 20f)
        textures.resize(id, 200, 80)
        until { recorder.events.any { it.startsWith("resize 200") } }
        assertTrue(recorder.events.contains("args {level=1.0}"))
        assertTrue(recorder.events.contains("touch 0 10.0 20.0"))
        assertEquals(1, textures.stats().size)

        textures.dispose(id)
        until { producers.first().released }
        assertTrue(recorder.events.contains("destroy"))
        assertTrue(textures.stats().isEmpty())
        assertTrue(failures.isEmpty())
    }

    @Test fun aRendererThatThrowsFailsItsPluginAndTheSessionEndsItsCards() {
        val failures = mutableListOf<String>()
        val textures = PluginCardTextures({ registry }, { id, token, e -> failures += "$id $token ${e.message}" }, { true })
        textures.publish("t", "bad", CardRenderer.Factory { _, _ -> Recorder(1, throwOnFrame = true) })
        textures.create("p", "t", "bad", 10, 10, 1f, emptyMap())
        until { failures.isNotEmpty() }
        assertEquals("p t boom", failures.single())
        until { producers.last().released }

        val quiet = Recorder(frames = 1)
        textures.publish("u", "ok", CardRenderer.Factory { _, _ -> quiet })
        textures.create("q", "u", "ok", 10, 10, 1f, emptyMap())
        until { quiet.events.contains("frame") }
        textures.close("u")
        until { quiet.events.contains("destroy") && producers.last().released }
        assertTrue(textures.keys("u").isEmpty())
    }

    private fun rejects(action: () -> Unit) {
        try { action(); fail("Expected rejection") } catch (_: IllegalArgumentException) {} catch (_: IllegalStateException) {}
    }
}
