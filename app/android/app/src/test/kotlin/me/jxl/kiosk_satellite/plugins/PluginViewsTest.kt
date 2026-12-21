package me.jxl.kiosk_satellite.plugins

import java.io.ByteArrayOutputStream
import java.nio.file.Files
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import me.jxl.kiosk.plugins.KsViewHeader
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class PluginViewsTest {
    private fun baseManifest(dataOnly: Boolean = false): JSONObject = JSONObject()
        .put("schemaVersion", 1)
        .put("apiVersion", 1)
        .put("id", "view-test")
        .put("name", "View Test")
        .put("version", "1.0.0")
        .put("minAndroidSdk", 24)
        .put("description", "Tests plugin views")
        .put("author", "Test")
        .put("license", "Apache-2.0")
        .put("capabilities", JSONArray().put("view"))
        .apply {
            if (!dataOnly) put("entryClass", "example.test.TestPlugin")
        }

    private fun rejects(action: () -> Unit) {
        try {
            action()
            fail("Expected IllegalArgumentException")
        } catch (_: IllegalArgumentException) {
            // Expected.
        }
    }

    @Test fun manifestValidatesViewEntriesAndDataOnlyTemplates() {
        val valid = baseManifest().put("views", JSONArray()
            .put(JSONObject()
                .put("key", "board")
                .put("title", "Board")
                .put("icon", "mdi:view-dashboard-outline")
                .put("layout", "standard")
                .put("quickControls", true)
                .put("tabs", JSONArray()
                    .put(JSONObject().put("id", "today").put("label", "Today").put("icon", "mdi:calendar-today"))
                    .put(JSONObject().put("id", "week").put("label", "Week")))
                .put("actions", JSONArray()
                    .put(JSONObject().put("id", "add").put("label", "Add").put("icon", "mdi:plus").put("primary", true))))
            .put(JSONObject()
                .put("key", "canvas")
                .put("title", "Canvas")
                .put("layout", "full_bleed"))
            .put(JSONObject()
                .put("key", "summary")
                .put("title", "Summary")
                .put("template", "views/summary.json")))

        val manifest = PluginManifest(valid)
        assertEquals(3, manifest.views.size)
        assertEquals(setOf("board", "canvas"), manifest.nativeViewKeys)
        assertTrue(manifest.needsScreen)

        // Data-only plugins may declare view only when every view names a template.
        val dataOnlyValid = baseManifest(dataOnly = true).put("views", JSONArray()
            .put(JSONObject()
                .put("key", "summary")
                .put("title", "Summary")
                .put("template", "views/summary.json")))
        val dataManifest = PluginManifest(dataOnlyValid)
        assertTrue(dataManifest.dataOnly)
        assertTrue(dataManifest.nativeViewKeys.isEmpty())

        rejects {
            PluginManifest(baseManifest(dataOnly = true).put("views", JSONArray()
                .put(JSONObject().put("key", "native-only").put("title", "Native"))))
        }
        // Capability and array must match.
        rejects { PluginManifest(baseManifest()) }
        rejects {
            PluginManifest(baseManifest()
                .put("capabilities", JSONArray())
                .put("views", JSONArray().put(JSONObject().put("key", "board").put("title", "Board"))))
        }
        // At most four views.
        rejects {
            val five = JSONArray()
            for (i in 1..5) five.put(JSONObject().put("key", "v$i").put("title", "View $i"))
            PluginManifest(baseManifest().put("views", five))
        }
        // Duplicate keys and invalid layouts are rejected.
        rejects {
            PluginManifest(baseManifest().put("views", JSONArray()
                .put(JSONObject().put("key", "dup").put("title", "One"))
                .put(JSONObject().put("key", "dup").put("title", "Two"))))
        }
        rejects {
            PluginManifest(baseManifest().put("views", JSONArray()
                .put(JSONObject().put("key", "bad").put("title", "Bad").put("layout", "floating"))))
        }
    }

    @Test fun packageExtractsAndValidatesTemplateViewAssets() {
        val manifestJson = baseManifest(dataOnly = true).put("views", JSONArray()
            .put(JSONObject()
                .put("key", "chores")
                .put("title", "Chores")
                .put("template", "views/chores.json")))

        fun buildZip(templateBody: String?): ByteArray {
            val out = ByteArrayOutputStream()
            ZipOutputStream(out).use { zip ->
                zip.putNextEntry(ZipEntry("kiosk-satellite-plugin.json"))
                zip.write(manifestJson.toString().toByteArray())
                zip.putNextEntry(ZipEntry("LICENSE"))
                zip.write("Apache-2.0".toByteArray())
                if (templateBody != null) {
                    zip.putNextEntry(ZipEntry("assets/views/chores.json"))
                    zip.write(templateBody.toByteArray())
                }
            }
            return out.toByteArray()
        }

        val root = Files.createTempDirectory("plugin-view-pkg").toFile()
        try {
            val extracted = PluginPackage.extract(buildZip("""{"type":"column","children":[]}"""), java.io.File(root, "ok"))
            assertEquals(1, extracted.views.size)
            rejects { PluginPackage.extract(buildZip(null), java.io.File(root, "missing")) }
            rejects { PluginPackage.extract(buildZip("not json"), java.io.File(root, "invalid")) }
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun nativeViewRegistryAndHeaderValidationEnforceLimits() {
        var now = 0L
        val registry = PluginViews<String>(setOf("board", "canvas")) { now }
        val first = registry.register("board", "factory1")
        assertEquals(1, first.generation)
        assertEquals("factory1", registry.get("board", 1)?.factory)

        val second = registry.register("board", "factory2")
        assertEquals(2, second.generation)
        assertNull(registry.get("board", 1))
        assertEquals("factory2", registry.get("board", 2)?.factory)

        rejects { registry.register("undeclared", "factory") }

        val header = KsViewHeader.create()
            .trail("Item 1")
            .canGoBack(true)
            .activeTab("today")
            .addTab("today", "Today", "mdi:calendar-today")
            .addAction("save", "Save", "mdi:check", true)
        val validated = PluginViews.validateHeader(header)
        assertEquals("Item 1", validated["trail"])
        assertEquals(true, validated["canGoBack"])
        assertEquals("today", validated["activeTab"])
        assertEquals(1, (validated["tabs"] as List<*>).size)
        assertEquals(1, (validated["actions"] as List<*>).size)

        // Leaving tabs and actions unset preserves manifest defaults (omitted from override map).
        val minimal = PluginViews.validateHeader(KsViewHeader.create().trail("Details").canGoBack(true))
        assertFalse(minimal.containsKey("tabs"))
        assertFalse(minimal.containsKey("actions"))

        rejects { PluginViews.validateHeader(KsViewHeader.create().trail("x".repeat(41))) }
        rejects { PluginViews.validateHeader(KsViewHeader.create().addTab("Bad Id", "Today")) }

        assertTrue(registry.unregister("board"))
        registry.close()
        assertFalse(registry.unregister("canvas"))
    }
}
