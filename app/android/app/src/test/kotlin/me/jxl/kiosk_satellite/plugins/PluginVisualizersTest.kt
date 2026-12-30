package me.jxl.kiosk_satellite.plugins

import java.io.File
import java.nio.file.Files
import me.jxl.kiosk.plugins.VisualizerSpec
import org.junit.After
import org.junit.Assert.*
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30], application = android.app.Application::class)
class PluginVisualizersTest {
    private lateinit var root: File

    @Before fun setUp() {
        root = Files.createTempDirectory("visualizers").toFile()
        File(root, "assets").mkdirs()
        File(root, "assets/index.html").writeText("<html></html>")
        File(root, "assets/meter.webp").writeBytes(ByteArray(100))
        File(root, "assets/big.png").writeBytes(ByteArray(300 * 1024))
    }

    @After fun tearDown() { root.deleteRecursively() }

    private fun refused(block: () -> Unit) {
        try { block(); fail("accepted") } catch (_: IllegalArgumentException) {}
    }

    @Test fun `a view keeps its spec and only its last generation is built`() {
        val all = PluginVisualizers<String>(root) { 1L }
        all.publishView("meter", "Stereo Meter", VisualizerSpec().drawsCover(true).bands(32).thumbnail("meter.webp"), "first")
        val first = all.snapshot().single()
        assertEquals("Stereo Meter", first["title"])
        assertEquals(true, first["drawsCover"])
        assertEquals(32, first["bands"])
        assertEquals("meter.webp", first["thumbnail"])
        assertEquals("first", all.view("meter", first["generation"] as Int)?.second)
        all.publishView("meter", "Stereo Meter", VisualizerSpec(), "second")
        assertNull(all.view("meter", first["generation"] as Int))
        assertEquals("second", all.view("meter", all.snapshot().single()["generation"] as Int)?.second)
        all.close()
        assertTrue(all.snapshot().isEmpty())
        try { all.publishView("meter", "Stereo Meter", VisualizerSpec(), "third"); fail("accepted") } catch (_: IllegalStateException) {}
    }

    @Test fun `a page replaces a view under the same key`() {
        val all = PluginVisualizers<String>(root) { 1L }
        all.publishView("plasma", "Plasma", VisualizerSpec(), "view")
        all.publishAsset("plasma", "Plasma", "index.html", VisualizerSpec().waveform(true))
        val item = all.snapshot().single()
        assertEquals("index.html", item["entry"])
        assertNull(item["view"])
        assertEquals(true, item["waveform"])
        assertNull(all.view("plasma", item["generation"] as Int))
    }

    @Test fun `what does not fit is refused`() {
        val all = PluginVisualizers<String>(root) { 1L }
        refused { all.publishView("Meter", "Meter", VisualizerSpec(), "") }
        refused { all.publishView("meter", " ", VisualizerSpec(), "") }
        refused { all.publishView("meter", "Meter", VisualizerSpec().bands(8), "") }
        refused { all.publishView("meter", "Meter", VisualizerSpec().framesPerSecond(120), "") }
        refused { all.publishView("meter", "Meter", VisualizerSpec().thumbnail("big.png"), "") }
        refused { all.publishView("meter", "Meter", VisualizerSpec().thumbnail("index.html"), "") }
        refused { all.publishAsset("meter", "Meter", "../index.html", VisualizerSpec()) }
        refused { all.publishAsset("meter", "Meter", "meter.webp", VisualizerSpec()) }
        assertTrue(all.snapshot().isEmpty())
        repeat(8) { all.publishView("v$it", "V", VisualizerSpec(), "") }
        refused { all.publishView("v8", "V", VisualizerSpec(), "") }
        // Eight changes in one second is the most.
        try { all.remove("v0"); fail("accepted") } catch (_: IllegalStateException) {}
    }

    @Test fun `playback audio options are checked`() {
        assertEquals(PluginPlaybackAudioRequest(64, 60, false, false), PluginPlaybackAudioRequest.parse(emptyMap()))
        assertEquals(PluginPlaybackAudioRequest(16, 20, true, true),
            PluginPlaybackAudioRequest.parse(mapOf("bands" to 16, "fps" to 20.0, "waveform" to true, "fft" to true)))
        refused { PluginPlaybackAudioRequest.parse(mapOf("bands" to 300)) }
        refused { PluginPlaybackAudioRequest.parse(mapOf("fps" to 5)) }
        refused { PluginPlaybackAudioRequest.parse(mapOf("waveform" to 1)) }
        refused { PluginPlaybackAudioRequest.parse(mapOf("rate" to 60)) }
    }

    @Test fun `the stage arrives in the pixels of the view`() {
        val stage = PluginVisualizerViews.stage(mapOf(
            "width" to 600.0, "focus" to listOf(0.0, 50.0, 600.0, 400.0), "cover" to listOf(200.0, 100.0, 400.0, 300.0),
            "layout" to "horizontal", "panel" to "lyrics", "colors" to listOf(0xFFFF0000L, 1, 2, 3), "intensity" to 1.5,
        ), 1200, 2000)
        assertEquals(100f, stage.focus().top, 0f)
        assertEquals(800f, stage.cover()!!.right, 0f)
        assertEquals(2000f, stage.bounds().bottom, 0f)
        assertEquals(0xFFFF0000.toInt(), stage.colors()[0])
        assertEquals("lyrics", stage.panel())
        assertEquals(1.5f, stage.intensity(), 0f)
        val bare = PluginVisualizerViews.stage(emptyMap<String, Any>(), 100, 50)
        assertNull(bare.cover())
        assertEquals(bare.bounds(), bare.focus())
    }
}
