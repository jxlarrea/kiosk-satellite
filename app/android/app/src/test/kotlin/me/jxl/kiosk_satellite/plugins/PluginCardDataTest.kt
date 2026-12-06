package me.jxl.kiosk_satellite.plugins

import org.junit.Assert.*
import org.junit.Test

class PluginCardDataTest {
    private fun rejects(action: () -> Unit) {
        try { action(); fail("Expected card data rejection") } catch (_: IllegalArgumentException) {} catch (_: IllegalStateException) {}
    }

    @Test fun copiesJsonValuesAndKeepsThemByKey() {
        val ops = mutableListOf<Any?>(mapOf("type" to "circle", "r" to 10), 1, 2.5, true, null, "x")
        val store = PluginCardData()
        store.publish("scene", mapOf("ops" to ops, "level" to 0.4))
        ops.clear()
        val scene = store.snapshot()["scene"] as Map<*, *>
        assertEquals(listOf(mapOf("type" to "circle", "r" to 10L), 1L, 2.5, true, null, "x"), scene["ops"])
        assertEquals(0.4, scene["level"])
        store.remove("scene")
        assertTrue(store.snapshot().isEmpty())
    }

    @Test fun refusesWhatTemplatesCannotRead() {
        val store = PluginCardData()
        rejects { store.publish("Bad", emptyMap<String, Any>()) }
        rejects { store.publish("nan", mapOf("x" to Double.NaN)) }
        rejects { store.publish("object", mapOf("x" to Any())) }
        rejects { store.publish("long", mapOf("x" to "a".repeat(4097))) }
        var deep: Any = 1
        repeat(10) { deep = listOf(deep) }
        rejects { store.publish("deep", mapOf("x" to deep)) }
        rejects { store.publish("big", mapOf("x" to List(4000) { "a".repeat(20) })) }
        var later = 0L
        val many = PluginCardData { later += 200_000_000L; later }
        repeat(PluginCardData.MAX_KEYS) { many.publish("k$it", emptyMap<String, Any>()) }
        rejects { many.publish("one_more", emptyMap<String, Any>()) }
        // A key already there takes a new value.
        var now = 0L
        val timed = PluginCardData { now }
        repeat(PluginCardData.MAX_CHANGES) { timed.publish("k", mapOf("i" to it)) }
        rejects { timed.publish("k", emptyMap<String, Any>()) }
        now += 1_000_000_000L
        timed.publish("k", emptyMap<String, Any>())
        timed.close()
        rejects { timed.publish("k", emptyMap<String, Any>()) }
        assertTrue(timed.snapshot().isEmpty())
    }
}
