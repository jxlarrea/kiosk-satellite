package me.jxl.kiosk_satellite.plugins

import java.io.File
import me.jxl.kiosk.plugins.VisualizerSpec

/** What a plugin asked openPlaybackAudio for, checked. */
internal data class PluginPlaybackAudioRequest(val bands: Int, val fps: Int, val waveform: Boolean, val fft: Boolean) {
    companion object {
        fun parse(options: Map<String, Any?>): PluginPlaybackAudioRequest {
            require(options.keys.all { it in setOf("bands", "fps", "waveform", "fft") }) { "Unknown playback audio option" }
            return PluginPlaybackAudioRequest(
                whole(options["bands"], 64, PluginVisualizers.BANDS, "Playback audio bands must be 16 to 256"),
                whole(options["fps"], 60, PluginVisualizers.RATES, "Playback audio fps must be 10 to 60"),
                flag(options["waveform"], "waveform"), flag(options["fft"], "fft"),
            )
        }

        private fun flag(value: Any?, name: String): Boolean {
            require(value == null || value is Boolean) { "Playback audio $name must be a boolean" }
            return value == true
        }

        private fun whole(value: Any?, default: Int, range: IntRange, message: String): Int {
            if (value == null) return default
            require(value is Number && value.toDouble() == Math.floor(value.toDouble()) && value.toInt() in range) { message }
            return value.toInt()
        }
    }
}

/** The music visualizers of one live session: Android views or pages under its assets. */
internal class PluginVisualizers<F : Any>(private val directory: File, private val clock: () -> Long = System::nanoTime) {
    private val items = linkedMapOf<String, Map<String, Any>>()
    private val views = hashMapOf<String, Pair<VisualizerSpec, F>>()
    private var closed = false
    private var generation = 0
    private var window = clock()
    private var changes = 0

    @Synchronized fun publishView(key: String, title: String, spec: VisualizerSpec, factory: F) {
        val item = describe(key, title, spec)
        budget()
        views[key] = spec to factory
        items[key] = item + mapOf("view" to true, "generation" to ++generation)
    }

    @Synchronized fun publishAsset(key: String, title: String, entry: String, spec: VisualizerSpec) {
        require(entry.endsWith(".html") || entry.endsWith(".htm")) { "Visualizer entry must be an HTML asset" }
        PluginPackage.assetFile(directory, entry)
        val item = describe(key, title, spec)
        budget()
        views.remove(key)
        items[key] = item + mapOf("entry" to entry, "generation" to ++generation)
    }

    private fun describe(key: String, title: String, spec: VisualizerSpec): Map<String, Any> {
        require(key.matches(Regex("[a-z][a-z0-9_]{0,39}"))) { "Invalid visualizer key" }
        require(title.isNotBlank() && title.length <= 80) { "Invalid visualizer title" }
        require(spec.bands() in BANDS) { "Visualizer bands must be 16 to 256" }
        require(spec.framesPerSecond() in RATES) { "Visualizer frames per second must be 10 to 60" }
        require(items.containsKey(key) || items.size < 8) { "At most eight visualizers are supported" }
        val picture = spec.thumbnail()
        if (picture != null) {
            require(listOf(".png", ".jpg", ".jpeg", ".webp").any { picture.lowercase().endsWith(it) }) { "Visualizer thumbnail must be a PNG, JPEG or WebP" }
            require(PluginPackage.assetFile(directory, picture).length() <= MAX_THUMBNAIL_BYTES) { "Visualizer thumbnail must be at most 256 KB" }
        }
        return mapOf(
            "key" to key, "title" to title, "drawsCover" to spec.drawsCover(), "bands" to spec.bands(),
            "fps" to spec.framesPerSecond(), "waveform" to spec.waveform(), "fft" to spec.fft(),
        ) + if (picture == null) emptyMap() else mapOf("thumbnail" to picture)
    }

    private fun budget() {
        check(!closed) { "Plugin session has ended" }
        val now = clock()
        if (now - window >= 1_000_000_000L) { window = now; changes = 0 }
        check(changes < 8) { "At most eight visualizer changes per second are supported" }
        changes++
    }

    /** The spec and factory of a native visualizer, only while it is still the generation Flutter asked for. */
    @Synchronized fun view(key: String, generation: Int): Pair<VisualizerSpec, F>? =
        views[key]?.takeIf { !closed && items[key]?.get("generation") == generation }

    @Synchronized fun remove(key: String) { budget(); items.remove(key); views.remove(key) }
    @Synchronized fun snapshot(): List<Map<String, Any>> = items.values.toList()
    @Synchronized fun close() { closed = true; items.clear(); views.clear() }

    companion object {
        val BANDS = 16..256
        val RATES = 10..60
        const val MAX_THUMBNAIL_BYTES = 256 * 1024
    }
}
