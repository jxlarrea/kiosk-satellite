package me.jxl.kiosk_satellite.visualizer

import me.jxl.kiosk.plugins.AudioFrame
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class VisualizerBridgeTest {
    private val frame = AudioFrame(AudioFrame.Values().apply {
        loudness = 0.5f; bass = 0.25f; onset = 1f; beat = true; bpm = 124.05f; gain = 1f
        spectrumLeft = floatArrayOf(0f, 0.125f, 1f)
        spectrumRight = floatArrayOf(0.001f, 0.01f, 0.1f)
        waveformLeft = floatArrayOf(-1f, -0.0305f, 0.5f)
        fftLeft = floatArrayOf(Float.NaN, 0.00004f)
    })

    @Test fun `a page reads every value`() {
        val json = JSONObject(VisualizerBridge.json(frame))
        assertEquals("playback", json.getString("source"))
        assertEquals(124.05, json.getDouble("bpm"), 0.001)
        assertTrue(json.getBoolean("beat"))
        fun list(name: String) = json.getJSONArray(name).let { a -> (0 until a.length()).map { a.getDouble(it) } }
        assertEquals(listOf(0.0, 0.125, 1.0), list("spectrumLeft"))
        assertEquals(listOf(0.001, 0.01, 0.1), list("spectrumRight"))
        assertEquals(listOf(-1.0, -0.0305, 0.5), list("waveformLeft"))
        assertEquals(listOf(0.0, 0.00004), list("fftLeft"))
        assertTrue(list("fftRight").isEmpty())
    }

    @Test fun `the built-in ones read the head and both channels`() {
        val packed = VisualizerBridge.packed(frame)
        assertEquals(VisualizerBridge.HEAD + 6, packed.size)
        assertEquals(0.5f, packed[0], 0f)
        assertEquals(1f, packed[5], 0f)
        assertEquals(1f, packed[VisualizerBridge.HEAD + 2], 0f)
        assertEquals(0.1f, packed[VisualizerBridge.HEAD + 5], 0f)
    }
}
