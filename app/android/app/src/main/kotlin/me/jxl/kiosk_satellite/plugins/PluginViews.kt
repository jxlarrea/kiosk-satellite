package me.jxl.kiosk_satellite.plugins

import me.jxl.kiosk.plugins.KsViewHeader

/**
 * Session-owned native view factories for a plugin's manifest-declared non-template views.
 * Each registration bumps the generation so Flutter builds a fresh platform view when a running
 * plugin replaces a view factory.
 */
internal class PluginViews<F : Any>(
    private val allowedNativeKeys: Set<String>,
    private val clock: () -> Long = System::nanoTime,
) {
    class Entry<F>(val key: String, val factory: F, val generation: Int)

    private val entries = linkedMapOf<String, Entry<F>>()
    private var closed = false
    private var generation = 0
    private var window = clock()
    private var changes = 0

    @Synchronized fun register(key: String, factory: F): Entry<F> {
        check(!closed) { "Plugin session has ended" }
        require(key in allowedNativeKeys) { "Unknown native plugin view: $key" }
        val now = clock()
        if (now - window >= 1_000_000_000L) {
            window = now
            changes = 0
        }
        check(changes < 8) { "At most eight view changes per second are supported" }
        changes++
        val entry = Entry(key, factory, ++generation)
        entries[key] = entry
        return entry
    }

    /** Ignored once the session ends so a plugin can unregister in stop(). */
    @Synchronized fun unregister(key: String): Boolean = !closed && entries.remove(key) != null

    @Synchronized fun get(key: String, generation: Int): Entry<F>? =
        entries[key]?.takeIf { !closed && it.generation == generation }

    @Synchronized fun snapshot(): List<Map<String, Any>> =
        entries.values.map { mapOf("key" to it.key, "generation" to it.generation) }

    @Synchronized fun close() {
        closed = true
        entries.clear()
    }

    companion object {
        const val MAX_TABS = 6
        const val MAX_ACTIONS = 3
        private val ID_PATTERN = Regex("[a-z][a-z0-9_-]{0,39}")
        private val ICON_PATTERN = Regex("mdi:[a-z0-9]+(?:-[a-z0-9]+)*")

        fun validateHeader(header: KsViewHeader): Map<String, Any?> {
            val trail = header.trail()?.trim() ?: ""
            require(trail.length <= 40) { "View header trail must be at most 40 characters" }
            val activeTab = header.activeTab()
            require(activeTab == null || activeTab.isEmpty() || activeTab.matches(ID_PATTERN)) { "Invalid view tab ID" }
            val out = linkedMapOf<String, Any?>(
                "trail" to trail,
                "canGoBack" to header.canGoBack(),
            )
            if (activeTab != null) out["activeTab"] = activeTab
            header.tabs()?.let { list ->
                require(list.size <= MAX_TABS) { "Too many plugin view tabs" }
                val seen = HashSet<String>()
                out["tabs"] = list.map { raw ->
                    val id = (raw["id"] as? String)?.trim() ?: ""
                    val label = (raw["label"] as? String)?.trim() ?: ""
                    val icon = (raw["icon"] as? String)?.trim()
                    require(id.matches(ID_PATTERN) && seen.add(id)) { "Invalid or duplicate plugin view tab ID" }
                    require(label.length in 1..32) { "Invalid plugin view tab label" }
                    require(icon == null || icon.isEmpty() || (icon.length <= 80 && icon.matches(ICON_PATTERN))) { "Invalid plugin view tab icon" }
                    buildMap<String, Any> {
                        put("id", id)
                        put("label", label)
                        if (!icon.isNullOrEmpty()) put("icon", icon)
                    }
                }
            }
            header.actions()?.let { list ->
                require(list.size <= MAX_ACTIONS) { "Too many plugin view actions" }
                val seen = HashSet<String>()
                out["actions"] = list.map { raw ->
                    val id = (raw["id"] as? String)?.trim() ?: ""
                    val label = (raw["label"] as? String)?.trim() ?: ""
                    val icon = (raw["icon"] as? String)?.trim()
                    val primary = raw["primary"] == true
                    require(id.matches(ID_PATTERN) && seen.add(id)) { "Invalid or duplicate plugin view action ID" }
                    require(label.length in 1..32) { "Invalid plugin view action label" }
                    require(icon == null || icon.isEmpty() || (icon.length <= 80 && icon.matches(ICON_PATTERN))) { "Invalid plugin view action icon" }
                    buildMap<String, Any> {
                        put("id", id)
                        put("label", label)
                        if (!icon.isNullOrEmpty()) put("icon", icon)
                        put("primary", primary)
                    }
                }
            }
            return out
        }
    }
}
