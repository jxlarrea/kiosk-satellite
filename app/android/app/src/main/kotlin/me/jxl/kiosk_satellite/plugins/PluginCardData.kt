package me.jxl.kiosk_satellite.plugins

/**
 * Data a plugin publishes for its native dashboard cards and skins, which their templates read as `data.<key>`.
 * Bounded and owned by the session: never persisted or included in fleet settings. A drawing that animates is
 * animated by the app from its channels, so a plugin publishes changes of state, not frames.
 */
internal class PluginCardData(private val clock: () -> Long = System::nanoTime) {
    private val data = linkedMapOf<String, Any?>()
    private val sizes = mutableMapOf<String, Int>()
    private var closed = false
    private var window = clock()
    private var changes = 0

    @Synchronized fun publish(key: String, value: Any?) {
        check(!closed) { "Plugin session has ended" }
        require(key.matches(KEY)) { "Invalid card data key" }
        require(data.containsKey(key) || data.size < MAX_KEYS) { "At most $MAX_KEYS card data keys are supported" }
        val size = intArrayOf(0)
        val copied = copy(value, 0, size)
        require(sizes.filterKeys { it != key }.values.sum() + size[0] <= MAX_BYTES) { "Card data exceeds 64 KB" }
        budget()
        data[key] = copied
        sizes[key] = size[0]
    }

    @Synchronized fun remove(key: String) {
        check(!closed) { "Plugin session has ended" }
        budget()
        data.remove(key)
        sizes.remove(key)
    }

    /** A copy of [value] holding only JSON values, its rough encoded size added to [size]. */
    private fun copy(value: Any?, depth: Int, size: IntArray): Any? {
        require(depth <= 8) { "Card data is nested too deeply" }
        size[0] += 4
        return when (value) {
            null, is Boolean -> value
            is Number -> {
                val d = value.toDouble()
                require(d.isFinite()) { "Card data numbers must be finite" }
                size[0] += 8
                if (value is Int || value is Long || value is Short || value is Byte) value.toLong() else d
            }
            is String -> {
                require(value.length <= 4096) { "Card data strings are at most 4096 characters" }
                size[0] += value.length
                value
            }
            is Map<*, *> -> {
                require(value.size <= 256) { "Card data maps hold at most 256 entries" }
                value.entries.associate { (k, v) ->
                    require(k is String && k.length <= 64) { "Card data map keys are strings of at most 64 characters" }
                    size[0] += k.length
                    k to copy(v, depth + 1, size)
                }
            }
            is List<*> -> {
                require(value.size <= 4096) { "Card data lists hold at most 4096 items" }
                value.map { copy(it, depth + 1, size) }
            }
            is Array<*> -> copy(value.toList(), depth, size)
            is DoubleArray -> copy(value.toList(), depth, size)
            is IntArray -> copy(value.toList(), depth, size)
            else -> throw IllegalArgumentException("Card data holds only maps, lists, strings, numbers, booleans and null")
        }.also { require(size[0] <= MAX_BYTES) { "Card data exceeds 64 KB" } }
    }

    private fun budget() {
        val now = clock()
        if (now - window >= 1_000_000_000L) { window = now; changes = 0 }
        check(changes < MAX_CHANGES) { "At most $MAX_CHANGES card data changes per second are supported" }
        changes++
    }

    @Synchronized fun snapshot(): Map<String, Any?> = LinkedHashMap(data)
    @Synchronized fun close() { closed = true; data.clear(); sizes.clear() }

    companion object {
        private val KEY = Regex("[a-z][a-z0-9_]{0,39}")
        const val MAX_KEYS = 16
        const val MAX_BYTES = 65536
        const val MAX_CHANGES = 10
    }
}
