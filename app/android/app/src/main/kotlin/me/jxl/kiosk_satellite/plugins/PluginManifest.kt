package me.jxl.kiosk_satellite.plugins

import org.json.JSONArray
import org.json.JSONObject

/** The SDK 1 package contract. Unknown capabilities never silently succeed. */
class PluginManifest(val json: JSONObject) {
    val apiVersion = json.getInt("apiVersion")
    val id: String = text(json, "id", 64).also {
        require(it.matches(Regex("[a-z][a-z0-9]*(?:-[a-z0-9]+)*"))) { "Invalid plugin ID" }
    }
    val name = text(json, "name", 80)
    val version = text(json, "version", 40).also {
        require(it.matches(Regex("[0-9]+\\.[0-9]+\\.[0-9]+(?:-[a-zA-Z0-9.-]+)?"))) { "Invalid version" }
    }
    /** The plugin's Java class, or null for a data-only plugin: files such as dashboard skins and cards, and no code. */
    val entryClass: String? = if (!json.has("entryClass")) null else text(json, "entryClass", 200).also {
        require(it.matches(Regex("[a-zA-Z_$][a-zA-Z0-9_$]*(?:\\.[a-zA-Z_$][a-zA-Z0-9_$]*)+"))) { "Invalid entry class" }
    }
    /** No code to load: enabling it makes its files available and starts nothing. */
    val dataOnly get() = entryClass == null
    val minAndroidSdk = json.getInt("minAndroidSdk")
    val settings = json.optJSONArray("settings") ?: JSONArray()
    val commands = json.optJSONArray("commands") ?: JSONArray()
    val triggers = json.optJSONArray("triggers") ?: JSONArray()
    /** Settings page buttons. Older apps ignore the key, so a plugin with buttons still installs there. */
    val buttons = json.optJSONArray("buttons") ?: JSONArray()
    val capabilities = json.getJSONArray("capabilities").let { array ->
        (0 until array.length()).map { array.getString(it) }.toSet()
    }
    /** The plugin runs on a device without a screen: it checks isHeadless() and skips its overlays and screensavers there. */
    val headless = json.opt("headless").let { value ->
        require(value == null || value is Boolean) { "Invalid headless" }
        value == true
    }
    /** The voice skin's picture in the Skin picker: an image under assets/, or null for the plugin mark. */
    val voiceSkinThumbnail: String? = json.opt("voiceSkinThumbnail").let { value ->
        if (value == null) return@let null
        require(value is String && PluginPackage.validAssetPath(value) && value.lowercase().substringAfterLast('.') in setOf("png", "jpg", "jpeg", "webp")) { "Invalid voiceSkinThumbnail" }
        require("voice.skin" in capabilities) { "voiceSkinThumbnail needs the voice.skin capability" }
        value
    }
    /** The plugin's icon: a 256 by 256 PNG under assets/ that Community Plugins shows, or null for the plugin mark. */
    val icon: String? = json.opt("icon").let { value ->
        if (value == null) return@let null
        require(value is String && PluginPackage.validAssetPath(value) && value.lowercase().endsWith(".png")) { "Invalid icon" }
        value
    }
    /** The oldest Kiosk Satellite release the plugin works on, such as 2026.10.40, or null for any release with SDK 1. */
    val minAppVersion: String? = json.opt("minAppVersion").let { value ->
        if (value == null) return@let null
        require(value is String && value.matches(APP_VERSION)) { "Invalid minAppVersion" }
        value
    }
    /** Overlays, views, visualizers and screensavers are all a device without a screen would load such a plugin for, unless it says otherwise. */
    val needsScreen get() = !headless && ("overlay" in capabilities || "overlay.system" in capabilities || "screensaver" in capabilities || "view" in capabilities || "visualizer" in capabilities)

    init {
        require(json.getInt("schemaVersion") == 1) { "Unsupported manifest schema" }
        require(apiVersion == 1) { "This plugin needs a different SDK version" }
        require(minAndroidSdk >= 24) { "Minimum Android SDK must be at least 24" }
        require(capabilities.all { it in setOf("overlay", "overlay.system", "native", "entities", "host.read", "host.control", "shizuku", "screensaver", "noise", "ha", "voice.skin", "voice.text", "voice.speak", "vision.match", "voice.match", "camera", "barcode", "microphone", "ma", "screensaver.mode", "player", "device.owner", "dashboard.skin", "dashboard.card", "dashboard.template", "view", "visualizer", "playback.audio") }) { "Unsupported plugin capability" }
        validateDashboard()
        validateViews()
        // The room's noise level and the conversation's words are host reads, opted into on their own.
        require("noise" !in capabilities || "host.read" in capabilities) { "Unsupported plugin capability" }
        require("voice.text" !in capabilities || "host.read" in capabilities) { "Unsupported plugin capability" }
        // Who Vision Match sees at the kiosk and who Voice Match hears are host reads too, each opted into on its own.
        require("vision.match" !in capabilities || "host.read" in capabilities) { "Unsupported plugin capability" }
        require("voice.match" !in capabilities || "host.read" in capabilities) { "Unsupported plugin capability" }
        // A voice skin draws overlays and follows the turn it draws.
        require("voice.skin" !in capabilities || ("overlay" in capabilities && "host.read" in capabilities)) { "Unsupported plugin capability" }
        // With no code, a plugin declares only what Kiosk Satellite reads from its files, and nothing a plugin runs.
        if (dataOnly) {
            require(capabilities.all { it in DATA_CAPABILITIES }) { "A plugin without code cannot declare this capability" }
            require(views.all { it.has("template") }) { "A plugin without code needs a template for every view" }
            require(commands.length() == 0 && triggers.length() == 0 && buttons.length() == 0) { "A plugin without code cannot declare commands, triggers or buttons" }
        }
        text(json, "description", 1000)
        text(json, "author", 120)
        text(json, "license", 120)
        require(settings.length() <= MAX_SETTINGS) { "Too many settings" }
        require(commands.length() <= 20) { "Too many commands" }
        require(triggers.length() <= 20) { "Too many triggers" }
        require(buttons.length() <= MAX_BUTTONS) { "Too many buttons" }
        validateFields(settings, 0)
        for (i in 0 until settings.length()) {
            val setting = settings.getJSONObject(i)
            if (setting.has("group")) text(setting, "group", 80)
        }
        validateButtons()
        require(!json.has("groups") || json.opt("groups") is JSONArray) { "Display groups must be an array" }
        val groups = json.optJSONArray("groups") ?: JSONArray()
        require(groups.length() <= 20) { "Too many display groups" }
        val groupNames = mutableSetOf<String>()
        val readingKeys = mutableSetOf<String>()
        val chartKeys = mutableSetOf<String>()
        val settingGroups = (0 until settings.length()).map { settings.getJSONObject(it).optString("group", "Settings") }.toSet() +
            (0 until buttons.length()).map { buttons.getJSONObject(it).optString("group", "Settings") }
        for (i in 0 until groups.length()) {
            val group = groups.getJSONObject(i)
            val title = text(group, "title", 80)
            require(title in settingGroups && groupNames.add(title)) { "Display groups must name unique settings groups" }
            if (group.has("readingsTitle")) text(group, "readingsTitle", 80)
            // "*" claims what no other group names, and "sensor.*" every reading of one type, for keys only
            // known at runtime.
            for ((kind, used, pattern, maximum) in listOf(
                GroupReferences("readings", readingKeys, "\\*|(sensor|text_sensor|binary_sensor|select|switch|number)\\.([a-z][a-z0-9_]{0,39}|\\*)", 32),
                GroupReferences("charts", chartKeys, "\\*|[a-z][a-z0-9_]{0,39}", 4)
            )) {
                if (!group.has(kind)) continue
                val references = group.getJSONArray(kind)
                require(references.length() <= maximum) { "Too many group references" }
                for (j in 0 until references.length()) {
                    val reference = references.getString(j)
                    require(reference.matches(Regex(pattern)) && used.add(reference)) { "Invalid or duplicate group reference" }
                }
            }
        }
        val ids = mutableSetOf<String>()
        for (i in 0 until commands.length()) {
            val command = commands.getJSONObject(i)
            val commandId = text(command, "id", 64)
            require(commandId.matches(Regex("[a-z][a-zA-Z0-9]*")) && ids.add(commandId)) { "Invalid or duplicate command ID" }
            text(command, "title", 80)
        }
        val triggerIds = mutableSetOf<String>()
        for (i in 0 until triggers.length()) {
            val trigger = triggers.getJSONObject(i)
            val triggerId = text(trigger, "id", 64)
            require(triggerId.matches(Regex("[a-z][a-zA-Z0-9]*")) && triggerIds.add(triggerId)) { "Invalid or duplicate trigger ID" }
            text(trigger, "title", 80)
        }
    }

    /**
     * The complete validated settings, the way the plugin receives them. A list arrives as an
     * unmodifiable `List` of `Map` rows, with every field filled in.
     */
    fun config(overrides: JSONObject): Map<String, Any> {
        val allowed = (0 until settings.length()).map { settings.getJSONObject(it).getString("key") }.toSet()
        require(overrides.keys().asSequence().all { it in allowed }) { "Unknown plugin setting" }
        val filled = JSONObject()
        for (i in 0 until settings.length()) {
            val setting = settings.getJSONObject(i)
            val key = setting.getString("key")
            filled.put(key, if (overrides.has(key)) overrides.get(key) else setting.get("default"))
        }
        val normalized = normalizeRow(settings, filled)
        return (0 until settings.length()).associate { i ->
            val key = settings.getJSONObject(i).getString("key")
            key to pluginValue(normalized.get(key))
        }
    }

    /**
     * Top-level settings that are, or hold, an action. Only the user picks an action: a plugin's own writes keep
     * these as they are saved, so a plugin decides when an action runs and never what it does.
     */
    val actionKeys: Set<String> = topLevel.filterValues(::holdsAction).keys

    private fun holdsAction(field: JSONObject): Boolean = when (field.getString("type")) {
        "action" -> true
        "list" -> field.getJSONArray("fields").let { fields -> (0 until fields.length()).any { holdsAction(fields.getJSONObject(it)) } }
        else -> false
    }

    /** [values] with each of [actionKeys] put back to its value in [saved]. */
    fun keepActions(values: JSONObject, saved: JSONObject): JSONObject = JSONObject(values.toString()).also { kept ->
        for (key in actionKeys) if (saved.has(key)) kept.put(key, saved.get(key)) else kept.remove(key)
    }

    /**
     * Whether [path] names an action setting: its key, or for a list row field the list key, a row index and the
     * field key, such as `items.2.action`.
     */
    fun isActionPath(path: String) = actionField(path, null) != null

    /** The action saved at [path] in [config], `{}` when none is chosen, or null when the row is missing. */
    fun action(config: JSONObject, path: String): JSONObject? = actionField(path, config)?.let { it as? JSONObject }

    /** Walks [path] through the declared settings and, with [config], the saved rows. Returns the value at the end, or Unit without [config]. */
    private fun actionField(path: String, config: JSONObject?): Any? {
        if (path.length > 200) return null
        val parts = path.split('.')
        var fields = topLevel
        var values = config
        var i = 0
        while (i < parts.size) {
            val field = fields[parts[i]] ?: return null
            when (field.getString("type")) {
                "action" -> {
                    if (i != parts.size - 1) return null
                    return if (values == null) Unit else values.opt(parts[i])
                }
                "list" -> {
                    val row = parts.getOrNull(i + 1)?.takeIf { it.matches(Regex("0|[1-9][0-9]?")) }?.toInt() ?: return null
                    if (values != null) values = (values.opt(parts[i]) as? JSONArray)?.optJSONObject(row) ?: return null
                    val rowFields = field.getJSONArray("fields")
                    fields = (0 until rowFields.length()).associate { rowFields.getJSONObject(it).let { f -> f.getString("key") to f } }
                    i += 2
                }
                else -> return null
            }
        }
        return null
    }

    /** Keys of the settings that admin listings mask. */
    val secretKeys: Set<String> = (0 until settings.length()).map { settings.getJSONObject(it) }
        .filter { it.getString("type") == "secret" }.map { it.getString("key") }.toSet()

    /** Non-secret top-level settings, as Fleet Management's exclusion picker lists them. */
    fun fleetSettings(): List<Map<String, String>> = (0 until settings.length())
        .map { settings.getJSONObject(it) }
        .filter { it.getString("type") != "secret" }
        .map { setting ->
            buildMap {
                put("key", setting.getString("key"))
                put("title", setting.getString("title"))
                setting.optString("description").takeIf { it.isNotEmpty() }?.let { put("description", it) }
                setting.optString("group").takeIf { it.isNotEmpty() && it != "Settings" }?.let { put("group", it) }
            }
        }

    /**
     * Applies [incoming] settings from a fleet leader over [saved]. Settings the leader omitted,
     * such as unshared secrets or settings excluded by the profile, keep their local value or
     * fall back to the manifest default.
     */
    fun fleetMerged(saved: JSONObject, incoming: JSONObject): Map<String, Any> =
        config(merged(kept(saved), incoming))

    /** A saved config with each secret replaced by [SECRET_SET] or an empty string. */
    fun masked(config: JSONObject): JSONObject = JSONObject(config.toString()).also { masked ->
        for (key in secretKeys) if (masked.has(key)) masked.put(key, if (masked.optString(key).isEmpty()) "" else SECRET_SET)
    }

    /**
     * Admin edits send the masked listing back. A secret that is omitted or
     * still reads [SECRET_SET] keeps its saved value.
     */
    fun unmasked(values: JSONObject, saved: JSONObject): JSONObject = JSONObject(values.toString()).also { merged ->
        for (key in secretKeys) {
            if (merged.has(key) && merged.opt(key) != SECRET_SET) continue
            if (saved.has(key)) merged.put(key, saved.get(key)) else merged.remove(key)
        }
    }

    /**
     * The string settings and list row fields whose choices the plugin publishes. A row field
     * goes by the dotted path of keys from its top-level list, such as `panels.tiles.sensor`.
     */
    val choiceKeys: Set<String> = choicePaths(settings, "")

    private fun choicePaths(fields: JSONArray, prefix: String): Set<String> = (0 until fields.length()).flatMap { i ->
        val field = fields.getJSONObject(i)
        val path = prefix + field.getString("key")
        when {
            field.has("choices") -> listOf(path)
            field.getString("type") == "list" -> choicePaths(field.getJSONArray("fields"), "$path.")
            else -> emptyList()
        }
    }.toSet()

    fun hasButton(id: String) = button(id) != null

    /** Whether a button or a top-level setting shows with the saved [config]. */
    fun buttonVisible(id: String, config: JSONObject) = button(id)?.let { visible(it, config, topLevel) } == true
    fun settingVisible(key: String, config: JSONObject) = topLevel[key]?.let { visible(it, config, topLevel) } == true

    /** Whether the choices at [path] can be refreshed: the setting, or the list holding the row field, shows. */
    fun choicesVisible(path: String, config: JSONObject) = path in choiceKeys && settingVisible(path.substringBefore('.'), config)

    /**
     * The saved settings with [values] written over them. Keys left out keep
     * their saved value, secrets included. The result still goes through [config].
     */
    fun merged(saved: JSONObject, values: JSONObject): JSONObject = JSONObject(saved.toString()).also { merged ->
        for (key in values.keys()) merged.put(key, values.get(key))
    }

    /**
     * The saved settings a new version of the plugin keeps: the settings it still declares, with list rows keeping
     * only the fields it still declares. A choice its select no longer offers is left out, so the setting goes back
     * to its default and the update installs. A setting whose type changed still fails in [config].
     */
    fun kept(saved: JSONObject): JSONObject = JSONObject().also { kept ->
        for ((key, setting) in topLevel) if (saved.has(key)) keptValue(setting, saved.get(key))?.let { kept.put(key, it) }
    }

    /** [value] as the new version keeps it. Null for a choice that [setting], a select, no longer offers. */
    private fun keptValue(setting: JSONObject, value: Any): Any? {
        val type = setting.getString("type")
        if (type == "select" && value is String) {
            val options = setting.getJSONArray("options")
            return value.takeIf { (0 until options.length()).any { i -> options.opt(i) == value } }
        }
        if (type != "list" || value !is JSONArray) return value
        val fields = setting.getJSONArray("fields")
        val byKey = (0 until fields.length()).associate { fields.getJSONObject(it).let { f -> f.getString("key") to f } }
        return JSONArray().also { rows ->
            for (i in 0 until value.length()) {
                val row = value.get(i)
                if (row !is JSONObject) rows.put(row)
                else rows.put(JSONObject().also { out ->
                    for ((key, field) in byKey) if (row.has(key)) keptValue(field, row.get(key))?.let { out.put(key, it) }
                })
            }
        }
    }

    /** Checks each value in [values] against its own setting, leaving out rules that depend on other settings. */
    fun checkValues(values: JSONObject) {
        val fields = topLevel
        for (key in values.keys()) normalize(fields[key] ?: throw IllegalArgumentException("Unknown plugin setting"), values.get(key), enforce = false)
    }

    private val topLevel get() = (0 until settings.length()).associate { settings.getJSONObject(it).let { f -> f.getString("key") to f } }
    private fun button(id: String) = (0 until buttons.length()).map { buttons.getJSONObject(it) }.firstOrNull { it.getString("id") == id }

    fun hasCommand(id: String) = (0 until commands.length()).any { commands.getJSONObject(it).getString("id") == id }
    fun hasTrigger(id: String) = (0 until triggers.length()).any { triggers.getJSONObject(it).getString("id") == id }

    /**
     * Checks one level of settings: the top level, or the fields of a list row. [depth] counts the
     * lists around it, so a top-level list may hold one nested list and no deeper. A condition can
     * only name a field declared before it, which keeps conditions from looping.
     */
    private fun validateFields(fields: JSONArray, depth: Int) {
        val earlier = mutableMapOf<String, JSONObject>()
        for (i in 0 until fields.length()) {
            val field = fields.getJSONObject(i)
            val key = text(field, "key", 64)
            require(key.matches(Regex("[a-zA-Z][a-zA-Z0-9_]*")) && key !in earlier) { "Invalid or duplicate setting key" }
            text(field, "title", 80)
            if (field.has("description")) text(field, "description", 400)
            val type = field.getString("type")
            require(depth == 0 || (type != "secret" && !field.has("group"))) { "Invalid list setting" }
            require(type != "list" || depth < 2) { "Invalid list setting" }
            if (field.has("required")) {
                require(depth > 0 && field.get("required") is Boolean && (type in TEXT_TYPES || type == "action")) { "Invalid list setting" }
            }
            if (field.has("visibleWhen")) validateCondition(field.get("visibleWhen"), earlier)
            // The plugin lists the choices at runtime, for a setting or a list row field alike.
            // Older apps show a setting's as a text field and reject a row field's.
            if (field.has("choices")) require(type == "string" && field.get("choices") == "plugin") { "Invalid choices setting" }
            // What the picker says before the plugin lists any choices, such as what to set up first.
            if (field.has("emptyText")) {
                require(field.has("choices")) { "Invalid choices setting" }
                text(field, "emptyText", 200)
            }
            // A number shows as a slider, or as a typed field for a wide range or an exact value.
            if (field.has("input")) require(type == "number" && field.get("input") in setOf("slider", "field")) { "Invalid input" }
            // The entity domains the picker offers, as a card's entity setting names them. Older apps list every entity.
            if (field.has("domains")) {
                require(type == "entity") { "Only entity settings take domains" }
                require(validDomains(field.opt("domains"))) { "Invalid setting domains" }
            }
            if (type == "list") validateList(field, depth)
            // Row fields may leave out their default. The type supplies one.
            normalize(field, if (depth == 0) field.get("default") else defaultOf(field), enforce = false)
            // A default in a published manifest is not a secret.
            require(type != "secret" || field.get("default") == "") { "Secret settings must default to an empty string" }
            // The user picks every action. A manifest cannot pick one in advance.
            require(type != "action" || (if (depth == 0) field.get("default") else defaultOf(field)).let { it is JSONObject && it.length() == 0 }) { "Action settings must default to {}" }
            earlier[key] = field
        }
    }

    /**
     * A button runs plugin code from the settings page. Its condition may name
     * any top-level setting, since buttons sit apart from the settings list.
     */
    /**
     * Full-screen views the plugin offers for Compass navigation, Quick Controls and ks://view links.
     * A plugin declares `view` exactly when it lists views.
     */
    val views: List<JSONObject> get() =
        json.optJSONArray("views")?.let { array -> (0 until array.length()).map { array.getJSONObject(it) } } ?: emptyList()

    /** Keys of views drawn by a native Android PluginViewFactory rather than a JSON template. */
    val nativeViewKeys: Set<String> get() =
        views.filter { !it.has("template") }.map { it.getString("key") }.toSet()

    private fun validateViews() {
        if (!json.has("views")) {
            require("view" !in capabilities) { "view capability needs views" }
            return
        }
        val array = json.opt("views") as? JSONArray
        require(array != null && array.length() > 0) { "Invalid plugin views" }
        require("view" in capabilities) { "views needs the view capability" }
        require(array.length() <= MAX_VIEWS) { "Too many plugin views" }
        val keys = mutableSetOf<String>()
        for (i in 0 until array.length()) {
            val view = array.optJSONObject(i)
            requireNotNull(view) { "Invalid plugin view" }
            require(view.keys().asSequence().all { it in VIEW_KEYS }) { "Unsupported plugin view entry" }
            val key = text(view, "key", 40)
            require(key.matches(Regex("[a-z][a-z0-9-]*")) && keys.add(key)) { "Invalid or duplicate plugin view key" }
            text(view, "title", 40)
            if (view.has("icon")) {
                require(text(view, "icon", 80).matches(Regex("mdi:[a-z0-9]+(?:-[a-z0-9]+)*"))) { "Invalid plugin view icon" }
            }
            if (view.has("layout")) {
                require(view.get("layout") in setOf("standard", "full_bleed")) { "Invalid plugin view layout" }
            }
            if (view.has("template")) {
                val file = text(view, "template", 240)
                require(PluginPackage.validAssetPath(file) && file.endsWith(".json")) { "Invalid plugin view template" }
            }
            if (view.has("quickControls")) {
                require(view.get("quickControls") is Boolean) { "Invalid plugin view quickControls" }
            }
            if (view.has("tabs")) {
                val tabs = view.optJSONArray("tabs") ?: throw IllegalArgumentException("Invalid plugin view tabs")
                require(tabs.length() <= PluginViews.MAX_TABS) { "Too many plugin view tabs" }
                val tabIds = mutableSetOf<String>()
                for (j in 0 until tabs.length()) {
                    val tab = tabs.optJSONObject(j) ?: throw IllegalArgumentException("Invalid plugin view tab")
                    require(tab.keys().asSequence().all { it in setOf("id", "label", "icon") }) { "Unsupported plugin view tab entry" }
                    val tabId = text(tab, "id", 40)
                    require(tabId.matches(Regex("[a-z][a-z0-9_-]*")) && tabIds.add(tabId)) { "Invalid or duplicate plugin view tab ID" }
                    text(tab, "label", 32)
                    if (tab.has("icon")) {
                        require(text(tab, "icon", 80).matches(Regex("mdi:[a-z0-9]+(?:-[a-z0-9]+)*"))) { "Invalid plugin view tab icon" }
                    }
                }
            }
            if (view.has("actions")) {
                val actions = view.optJSONArray("actions") ?: throw IllegalArgumentException("Invalid plugin view actions")
                require(actions.length() <= PluginViews.MAX_ACTIONS) { "Too many plugin view actions" }
                val actionIds = mutableSetOf<String>()
                for (j in 0 until actions.length()) {
                    val action = actions.optJSONObject(j) ?: throw IllegalArgumentException("Invalid plugin view action")
                    require(action.keys().asSequence().all { it in setOf("id", "label", "icon", "primary") }) { "Unsupported plugin view action entry" }
                    val actionId = text(action, "id", 40)
                    require(actionId.matches(Regex("[a-z][a-z0-9_-]*")) && actionIds.add(actionId)) { "Invalid or duplicate plugin view action ID" }
                    text(action, "label", 32)
                    if (action.has("icon")) {
                        require(text(action, "icon", 80).matches(Regex("mdi:[a-z0-9]+(?:-[a-z0-9]+)*"))) { "Invalid plugin view action icon" }
                    }
                    if (action.has("primary")) {
                        require(action.get("primary") is Boolean) { "Invalid plugin view action primary flag" }
                    }
                }
            }
        }
    }

    /**
     * The native dashboard skins the plugin brings, under `dashboard.skins`: each a key, a name, a skin file and
     * the fonts it writes in, all under assets/. A plugin declares `dashboard.skin` exactly when it lists skins.
     */
    val dashboardSkins: List<JSONObject> get() =
        json.optJSONObject("dashboard")?.optJSONArray("skins")?.let { array -> (0 until array.length()).map { array.getJSONObject(it) } } ?: emptyList()

    /**
     * The native dashboard cards the plugin brings, under `dashboard.cards`: each a key, a name, a template file
     * under assets/ and the settings the card editors show for it. A plugin declares `dashboard.card` exactly
     * when it lists cards.
     */
    val dashboardCards: List<JSONObject> get() =
        json.optJSONObject("dashboard")?.optJSONArray("cards")?.let { array -> (0 until array.length()).map { array.getJSONObject(it) } } ?: emptyList()

    private fun validateDashboard() {
        val dashboard = json.opt("dashboard") ?: run {
            require("dashboard.skin" !in capabilities) { "dashboard.skin needs dashboard.skins" }
            require("dashboard.card" !in capabilities) { "dashboard.card needs dashboard.cards" }
            require("dashboard.template" !in capabilities) { "dashboard.template needs dashboard.templates" }
            return
        }
        require(dashboard is JSONObject) { "Invalid dashboard" }
        require(dashboard.keys().asSequence().all { it in setOf("skins", "cards", "templates") }) { "Unsupported dashboard entry" }
        validateDashboardCards(dashboard.opt("cards"))
        validateDashboardTemplates(dashboard.opt("templates"), dashboard.optJSONArray("skins"))
        val skins = dashboard.optJSONArray("skins")
        require((skins != null && skins.length() > 0) == ("dashboard.skin" in capabilities)) { "dashboard.skins needs the dashboard.skin capability" }
        if (skins == null) return
        require(skins.length() <= 8) { "Too many dashboard skins" }
        val keys = mutableSetOf<String>()
        for (i in 0 until skins.length()) {
            val skin = skins.getJSONObject(i)
            require(skin.keys().asSequence().all { it in setOf("key", "name", "skin", "fonts") }) { "Unsupported dashboard skin entry" }
            val key = text(skin, "key", 40)
            require(key.matches(Regex("[a-z][a-z0-9-]*")) && keys.add(key)) { "Invalid or duplicate dashboard skin key" }
            text(skin, "name", 40)
            val file = text(skin, "skin", 240)
            require(PluginPackage.validAssetPath(file) && file.endsWith(".json")) { "Invalid dashboard skin file" }
            val fonts = skin.optJSONArray("fonts") ?: JSONArray()
            require(fonts.length() <= 4) { "Too many dashboard skin fonts" }
            for (j in 0 until fonts.length()) {
                val font = fonts.getString(j)
                require(PluginPackage.validAssetPath(font) && font.lowercase().substringAfterLast('.') in setOf("ttf", "otf")) { "Invalid dashboard skin font" }
            }
        }
    }

    /**
     * The dashboards the plugin offers to start from, under `dashboard.templates`: each a key, a name, a template file
     * filled with the person's entities, and an optional description, preview image and skin of its own.
     */
    val dashboardTemplates: List<JSONObject> get() =
        json.optJSONObject("dashboard")?.optJSONArray("templates")?.let { array -> (0 until array.length()).map { array.getJSONObject(it) } } ?: emptyList()

    private fun validateDashboardTemplates(value: Any?, skins: JSONArray?) {
        val templates = value as? JSONArray
        require(value == null || (templates != null && templates.length() > 0)) { "Invalid dashboard templates" }
        require((templates != null) == ("dashboard.template" in capabilities)) { "dashboard.templates needs the dashboard.template capability" }
        if (templates == null) return
        require(templates.length() <= 8) { "Too many dashboard templates" }
        val skinKeys = (0 until (skins?.length() ?: 0)).map { skins!!.getJSONObject(it).optString("key") }.toSet()
        val keys = mutableSetOf<String>()
        for (i in 0 until templates.length()) {
            val template = templates.optJSONObject(i)
            requireNotNull(template) { "Invalid dashboard template" }
            require(template.keys().asSequence().all { it in setOf("key", "name", "description", "template", "preview", "skin") }) { "Unsupported dashboard template entry" }
            val key = text(template, "key", 40)
            require(key.matches(Regex("[a-z][a-z0-9-]*")) && keys.add(key)) { "Invalid or duplicate dashboard template key" }
            text(template, "name", 40)
            if (template.has("description")) text(template, "description", 120)
            val file = text(template, "template", 240)
            require(PluginPackage.validAssetPath(file) && file.endsWith(".json")) { "Invalid dashboard template file" }
            if (template.has("preview")) {
                val preview = text(template, "preview", 240)
                require(PluginPackage.validAssetPath(preview) && preview.lowercase().substringAfterLast('.') in setOf("png", "jpg", "jpeg", "webp")) { "Invalid dashboard template preview" }
            }
            if (template.has("skin")) require(text(template, "skin", 40) in skinKeys) { "A dashboard template's skin is one of the plugin's own skins" }
        }
    }

    private fun validateDashboardCards(value: Any?) {
        val cards = value as? JSONArray
        require(value == null || (cards != null && cards.length() > 0)) { "Invalid dashboard cards" }
        require((cards != null && cards.length() > 0) == ("dashboard.card" in capabilities)) { "dashboard.cards needs the dashboard.card capability" }
        if (cards == null) return
        require(cards.length() <= 16) { "Too many dashboard cards" }
        val keys = mutableSetOf<String>()
        for (i in 0 until cards.length()) {
            val card = cards.optJSONObject(i)
            requireNotNull(card) { "Invalid dashboard card" }
            require(card.keys().asSequence().all { it in CARD_KEYS }) { "Unsupported dashboard card entry" }
            val key = text(card, "key", 40)
            require(key.matches(Regex("[a-z][a-z0-9-]*")) && keys.add(key)) { "Invalid or duplicate dashboard card key" }
            text(card, "name", 40)
            if (card.has("description")) text(card, "description", 120)
            if (card.has("icon")) require(text(card, "icon", 80).matches(Regex("mdi:[a-z0-9-]+"))) { "Invalid dashboard card icon" }
            if (card.has("group")) require(card.get("group") in setOf("controls", "information", "layout")) { "Invalid dashboard card group" }
            val file = text(card, "template", 240)
            require(PluginPackage.validAssetPath(file) && file.endsWith(".json")) { "Invalid dashboard card template" }
            // The card's own popup: a second template shown in a sheet by the popup action, with the card's settings.
            if (card.has("popup")) {
                val popup = card.optJSONObject("popup")
                require(popup != null && popup.opt("template") is String && popup.keys().asSequence().all { it in setOf("template", "name", "icon") }) { "Invalid dashboard card popup" }
                val popupFile = text(popup, "template", 240)
                require(PluginPackage.validAssetPath(popupFile) && popupFile.endsWith(".json")) { "Invalid dashboard card popup" }
                if (popup.has("name")) text(popup, "name", 40)
                if (popup.has("icon")) require(text(popup, "icon", 80).matches(Regex("mdi:[a-z0-9-]+"))) { "Invalid dashboard card popup" }
            }
            if (card.has("size")) {
                val size = card.optJSONObject("size")
                // Rows may be "auto": the card is as tall as what its template draws.
                require(size != null && size.keys().asSequence().all { it == "columns" || it == "rows" } &&
                    listOf("columns", "rows").all { !size.has(it) || size.get(it).let { n -> (n is Int && n in 1..12) || (it == "rows" && n == "auto") } }) { "Invalid dashboard card size" }
            }
            validateCardSettings(card.opt("settings"))
        }
    }

    /** The settings of a plugin card: rows the card editors draw, each storing its value under its key on the card. */
    private fun validateCardSettings(value: Any?) {
        if (value == null) return
        val settings = value as? JSONArray
        require(settings != null && settings.length() <= 24) { "Invalid or too many dashboard card settings" }
        val keys = mutableSetOf<String>()
        for (i in 0 until settings.length()) {
            val row = settings.optJSONObject(i)
            requireNotNull(row) { "Invalid dashboard card setting" }
            require(row.keys().asSequence().all { it in CARD_SETTING_KEYS }) { "Unsupported dashboard card setting entry" }
            val key = text(row, "key", 32)
            require(key.matches(Regex("[a-z][a-z0-9_]*")) && key !in CARD_RESERVED_KEYS && keys.add(key)) { "Invalid or duplicate dashboard card setting key" }
            val type = text(row, "type", 16)
            require(type in CARD_SETTING_TYPES) { "Unsupported dashboard card setting type" }
            text(row, "name", 40)
            // The title of the group of the card's settings it is in. Without one it is in the card's own.
            if (row.has("group")) text(row, "group", 40)
            if (row.has("placeholder")) text(row, "placeholder", 120)
            // A list of rows, each with the fields of a plugin's own list setting, kept on the card. Its rows
            // are edited where the card is, so they take no action, no choices from code and no list inside.
            if (type == "list") {
                require(!row.has("default") && !row.has("domains") && !row.has("options")) { "Invalid dashboard card list setting" }
                validateList(row, 1)
                val fields = row.getJSONArray("fields")
                require((0 until fields.length()).all { fields.getJSONObject(it).let { f -> f.getString("type") != "action" && !f.has("choices") } }) { "Invalid dashboard card list setting" }
            } else {
                require(CARD_LIST_KEYS.none { row.has(it) }) { "Only list settings take fields" }
            }
            if (row.has("domains")) {
                require(type == "entity" || type == "entities") { "Only entity settings take domains" }
                require(validDomains(row.opt("domains"))) { "Invalid dashboard card setting domains" }
            }
            for (bound in listOf("min", "max", "step")) {
                if (!row.has(bound)) continue
                require(type == "number") { "Only number settings take $bound" }
                val n = row.get(bound)
                require(n is Int && n in -100000..100000 && (bound != "step" || n >= 1)) { "Invalid dashboard card setting $bound" }
            }
            if (type == "select") {
                val options = row.optJSONArray("options")
                require(options != null && options.length() in 1..24) { "A select setting needs 1 to 24 options" }
                for (j in 0 until options.length()) {
                    val option = options.optJSONObject(j)
                    require(option != null && option.keys().asSequence().all { it == "value" || it == "label" }) { "Invalid dashboard card setting option" }
                    text(option, "value", 64)
                    text(option, "label", 40)
                }
            } else {
                require(!row.has("options")) { "Only select settings take options" }
            }
            if (row.has("default")) {
                val d = row.get("default")
                require(when (type) {
                    "switch" -> d is Boolean
                    "number" -> d is Int && d in -100000..100000
                    "entities" -> d is JSONArray && d.length() <= 24 && (0 until d.length()).all { d.opt(it).let { e -> e is String && e.length <= 255 } }
                    else -> d is String && d.length <= 2000
                }) { "Invalid dashboard card setting default" }
            }
        }
    }

    private fun validateButtons() {
        val ids = mutableSetOf<String>()
        for (i in 0 until buttons.length()) {
            val button = buttons.get(i)
            require(button is JSONObject) { "Invalid button" }
            val id = text(button, "id", 64)
            require(id.matches(Regex("[a-z][a-zA-Z0-9]*")) && ids.add(id)) { "Invalid or duplicate button ID" }
            text(button, "title", 80)
            text(button, "label", 40)
            if (button.has("description")) text(button, "description", 400)
            if (button.has("group")) text(button, "group", 80)
            if (button.has("visibleWhen")) validateCondition(button.get("visibleWhen"), topLevel)
            if (button.has("confirm")) {
                val confirm = button.get("confirm")
                require(confirm is JSONObject && confirm.keys().asSequence().all { it in setOf("title", "message", "confirmLabel") }) { "Invalid button confirmation" }
                text(confirm, "title", 80)
                text(confirm, "message", 1000)
                text(confirm, "confirmLabel", 40)
            }
        }
    }

    private fun validateList(field: JSONObject, depth: Int) {
        val fields = field.opt("fields")
        require(fields is JSONArray && fields.length() in 1..MAX_LIST_FIELDS) { "Invalid list setting" }
        validateFields(fields, depth + 1)
        val byKey = (0 until fields.length()).associate { fields.getJSONObject(it).let { f -> f.getString("key") to f } }
        if (field.has("maxItems")) require(field.get("maxItems").let { it is Int && it in 1..MAX_LIST_ITEMS }) { "Invalid list setting" }
        if (field.has("minItems")) require(field.get("minItems").let { it is Int && it in 0..maxItems(field) }) { "Invalid list setting" }
        if (field.has("addTitle")) text(field, "addTitle", 40)
        if (field.has("duplicate")) require(field.get("duplicate") is Boolean) { "Invalid list setting" }
        val row = field.opt("row") ?: return
        require(row is JSONObject && row.keys().asSequence().all { it in setOf("title", "subtitle", "icon") }) { "Invalid list setting" }
        fun typeOf(key: Any?) = (key as? String)?.let { byKey[it]?.getString("type") }
        // A row's title is text. Its second line can also say what an action does or name the rows of a nested list.
        if (row.has("title")) require(typeOf(row.get("title")).let { it != null && it != "list" && it != "action" }) { "Invalid list setting" }
        if (row.has("icon")) require(byKey[row.opt("icon") as? String]?.getString("type") == "icon") { "Invalid list setting" }
        if (row.has("subtitle")) {
            val subtitle = row.get("subtitle")
            val keys = if (subtitle is JSONArray) (0 until subtitle.length()).map { subtitle.get(it) } else listOf(subtitle)
            require(keys.size in 1..4 && keys.all { typeOf(it) != null }) { "Invalid list setting" }
        }
    }

    private fun validateCondition(condition: Any, earlier: Map<String, JSONObject>) {
        require(condition is JSONObject) { "Invalid setting condition" }
        val target = earlier[condition.opt("key") as? String]
        require(target != null && target.getString("type") !in setOf("list", "secret", "action")) { "Invalid setting condition" }
        val tests = condition.keys().asSequence().filter { it != "key" }.toList()
        require(tests.size == 1 && tests[0] in setOf("equals", "notEquals", "notEmpty")) { "Invalid setting condition" }
        if (tests[0] == "notEmpty") {
            require(condition.get("notEmpty") == true) { "Invalid setting condition" }
            return
        }
        val expected = expectedValues(condition.get(tests[0]))
        require(expected.size in 1..32 && expected.all { it is String || it is Boolean || it is Number }) { "Invalid setting condition" }
    }

    /** Whether [field] shows, given the other values on its level. A field under a hidden one hides too. */
    private fun visible(field: JSONObject, values: JSONObject, fields: Map<String, JSONObject>): Boolean {
        val condition = field.optJSONObject("visibleWhen") ?: return true
        val target = fields.getValue(condition.getString("key"))
        if (!visible(target, values, fields)) return false
        val value = values.opt(target.getString("key"))
        return when {
            condition.has("notEmpty") -> when (value) {
                is String -> value.isNotEmpty()
                is Boolean -> value
                else -> value != null && value != JSONObject.NULL
            }
            condition.has("equals") -> expectedValues(condition.get("equals")).any { same(value, it) }
            else -> expectedValues(condition.get("notEquals")).none { same(value, it) }
        }
    }

    private fun expectedValues(value: Any): List<Any> =
        if (value is JSONArray) (0 until value.length()).map { value.get(it) } else listOf(value)

    private fun same(value: Any?, expected: Any) =
        if (value is Number && expected is Number) value.toDouble() == expected.toDouble() else value == expected

    /**
     * Validates [value] for [setting] and returns it in its stored form. A list comes back as a
     * JSONArray of complete rows. [enforce] applies the checks that only count while the setting
     * shows: a required field must be filled in, a list must have its minimum number of rows.
     */
    private fun normalize(setting: JSONObject, value: Any, enforce: Boolean): Any {
        if (setting.getString("type") != "list") {
            val stored = if (value is Map<*, *>) JSONObject(value) else value
            validateValue(setting, stored)
            val empty = when (stored) {
                is String -> stored.isBlank()
                is JSONObject -> stored.length() == 0
                else -> false
            }
            if (enforce && setting.optBoolean("required") && empty) throw IllegalArgumentException("Fill in every required field")
            return stored
        }
        val rows = when (value) {
            is JSONArray -> value
            is Collection<*> -> JSONArray(value)
            else -> throw IllegalArgumentException("Expected a list setting")
        }
        val minimum = if (enforce) setting.optInt("minItems", 0) else 0
        require(rows.length() in minimum..maxItems(setting)) { "Too many or too few list items" }
        val fields = setting.getJSONArray("fields")
        val normalized = JSONArray()
        for (i in 0 until rows.length()) {
            val row = when (val raw = rows.get(i)) {
                is JSONObject -> raw
                is Map<*, *> -> JSONObject(raw)
                else -> throw IllegalArgumentException("Expected a list setting")
            }
            normalized.put(normalizeRow(fields, row))
        }
        require(normalized.toString().length <= MAX_LIST_CHARS) { "List settings must be at most 32 KB" }
        return normalized
    }

    /** One complete level of values, in field order: unknown keys rejected, missing ones defaulted. */
    private fun normalizeRow(fields: JSONArray, row: JSONObject): JSONObject {
        val byKey = (0 until fields.length()).associate { fields.getJSONObject(it).let { f -> f.getString("key") to f } }
        require(row.keys().asSequence().all { it in byKey }) { "Unknown plugin setting" }
        val filled = JSONObject()
        for ((key, field) in byKey) filled.put(key, if (row.has(key)) row.get(key) else defaultOf(field))
        val normalized = JSONObject()
        for ((key, field) in byKey) normalized.put(key, normalize(field, filled.get(key), visible(field, filled, byKey)))
        return normalized
    }

    /** A field's own default, or its type's when a row field leaves it out. */
    private fun defaultOf(field: JSONObject): Any {
        if (field.has("default")) return field.get("default")
        return when (field.getString("type")) {
            "boolean" -> false
            "number" -> field.getDouble("min").let { if (it == Math.floor(it)) it.toLong() else it }
            "select" -> field.getJSONArray("options").getString(0)
            "color" -> "#FFFFFF"
            "list" -> JSONArray()
            "action" -> JSONObject()
            else -> ""
        }
    }

    private fun maxItems(setting: JSONObject) = setting.optInt("maxItems", MAX_LIST_ITEMS)

    /** The plugin's copy of a stored value, read-only like the settings map around it. */
    private fun pluginValue(value: Any): Any = when (value) {
        is JSONArray -> java.util.Collections.unmodifiableList((0 until value.length()).map { pluginValue(value.get(it)) })
        is JSONObject -> java.util.Collections.unmodifiableMap(LinkedHashMap<String, Any>().also { map ->
            for (key in value.keys()) map[key] = pluginValue(value.get(key))
        })
        else -> value
    }

    private fun validateValue(setting: JSONObject, value: Any) {
        when (setting.getString("type")) {
            "string", "secret" -> require(value is String && value.length <= 512) { "Text settings must be at most 512 characters" }
            "entity" -> require(value is String && (value.isEmpty() || (value.length <= 255 && value.matches(Regex("[a-z0-9_]+\\.[a-z0-9_]+"))))) { "Expected a Home Assistant entity ID" }
            "icon" -> require(value is String && (value.isEmpty() || (value.length <= 80 && value.matches(Regex("mdi:[a-z0-9]+(?:-[a-z0-9]+)*"))))) { "Expected an MDI icon name" }
            // The path Home Assistant navigates by, the way the dashboard picker stores it.
            "dashboard" -> require(value is String && (value.isEmpty() || (value.length <= 255 && value.matches(Regex("/?[A-Za-z0-9_.~-]+(?:/[A-Za-z0-9_.~-]+)*"))))) { "Expected a dashboard path" }
            "cameraView" -> require(value is String && (value.isEmpty() || value.matches(Regex("[A-Za-z0-9_-]{1,64}")))) { "Expected a camera view ID" }
            // What the user picked in the action chooser, the object a gesture runs, or {} for none.
            "action" -> require(value is JSONObject && validAction(value)) { "Expected an action" }
            "boolean" -> require(value is Boolean) { "Expected a boolean setting" }
            "color" -> require(value is String && value.matches(Regex("#[a-fA-F0-9]{6}"))) { "Expected an RGB hex color" }
            "number" -> {
                require(value is Number) { "Expected a numeric setting" }
                val min = setting.getDouble("min")
                val max = setting.getDouble("max")
                val step = setting.optDouble("step", 1.0)
                val number = (value as Number).toDouble()
                // A slider has at most 10000 stops and ends on one. A typed field has no such limit.
                val steps = (max - min) / step
                val slider = setting.optString("input", "slider") == "slider"
                require(min.isFinite() && max.isFinite() && min < max && step.isFinite() && step > 0 &&
                    (!slider || (steps in 1.0..10000.0 && kotlin.math.abs(steps - kotlin.math.round(steps)) < 0.00001)) && number.isFinite() && number in min..max) { "Numeric setting is outside its range" }
                require(kotlin.math.abs((number - min) / step - kotlin.math.round((number - min) / step)) < 0.00001) { "Numeric setting does not match its step" }
            }
            "select" -> {
                val options = setting.getJSONArray("options")
                require(options.length() in 1..32 && value is String) { "Invalid selection setting" }
                val choices = (0 until options.length()).map { options.getString(it) }
                require(choices.all { it.isNotBlank() && it.length <= 80 } && choices.toSet().size == choices.size && value in choices) { "Unknown selection option" }
            }
            else -> throw IllegalArgumentException("Unsupported setting type")
        }
    }

    private fun validAction(value: JSONObject): Boolean {
        if (value.length() == 0) return true
        val keys = value.keys().asSequence().toList()
        return keys.size <= 16 && keys.all { it.matches(Regex("[a-zA-Z][a-zA-Z0-9_]{0,31}")) } &&
            (value.opt("type") as? String)?.matches(Regex("[a-z][a-z_]{0,31}")) == true &&
            value.toString().length <= MAX_ACTION_CHARS
    }

    private data class GroupReferences(val kind: String, val used: MutableSet<String>, val pattern: String, val maximum: Int)

    companion object {
        /** The capabilities a data-only plugin can declare: those Kiosk Satellite serves from the plugin's files. */
        val DATA_CAPABILITIES: Set<String> = setOf("dashboard.skin", "dashboard.card", "dashboard.template", "view")
        const val MAX_VIEWS = 4
        private val VIEW_KEYS = setOf("key", "title", "icon", "layout", "template", "quickControls", "tabs", "actions")
        private val CARD_KEYS = setOf("key", "name", "description", "icon", "group", "template", "size", "settings", "popup")
        /** What only a card's list setting takes, as a plugin's own list setting does. */
        private val CARD_LIST_KEYS = setOf("fields", "row", "addTitle", "maxItems", "minItems", "duplicate")
        private val CARD_SETTING_KEYS = setOf("key", "type", "name", "group", "default", "placeholder", "options", "domains", "min", "max", "step") + CARD_LIST_KEYS
        private val CARD_SETTING_TYPES = setOf("text", "number", "switch", "entity", "entities", "select", "color", "icon", "template", "list")
        /** Card fields the dashboard itself stores, which a plugin card's settings cannot take over. */
        private val CARD_RESERVED_KEYS = setOf("type", "grid_options", "visibility", "tap_action", "hold_action", "double_tap_action", "view_layout", "layout_options", "background_color")

        /** Settings per plugin. Display groups keep a long list navigable. */
        const val MAX_SETTINGS = 50
        const val MAX_BUTTONS = 20
        /** A list counts as one setting. These bound its rows. */
        const val MAX_LIST_FIELDS = 32
        const val MAX_LIST_ITEMS = 32
        const val MAX_LIST_CHARS = 32 * 1024
        /** An action holds a few IDs, or a service call with its data. */
        const val MAX_ACTION_CHARS = 4096
        /** The types a list field can mark as required. */
        val TEXT_TYPES = setOf("string", "entity", "icon", "dashboard", "cameraView")

        /** Whether [value] lists 1 to 8 Home Assistant entity domains, such as `["binary_sensor", "lock"]`. */
        fun validDomains(value: Any?): Boolean = value is JSONArray && value.length() in 1..8 &&
            (0 until value.length()).all { value.opt(it).let { d -> d is String && d.matches(Regex("[a-z_]{1,32}")) } }
        /** Stands in for a saved secret, the same marker core password settings use. */
        const val SECRET_SET = "__set__"
        /** A Kiosk Satellite release: year, month and the release within the month, without padding. */
        private val APP_VERSION = Regex("[0-9]{4}\\.(?:[1-9]|1[0-2])\\.(?:0|[1-9][0-9]{0,3})")

        /**
         * Whether the running release [current], such as 2026.10.39 or a
         * build of it, is [required] or newer. A version that is not a
         * release, such as a local build's, never holds a plugin back.
         */
        fun appVersionAtLeast(current: String, required: String): Boolean {
            val running = Regex("^([0-9]+)\\.([0-9]+)\\.([0-9]+)").find(current)?.groupValues?.drop(1)?.map { it.toLong() } ?: return true
            val needed = required.split('.').map { it.toLong() }
            for (i in 0 until 3) if (running[i] != needed[i]) return running[i] > needed[i]
            return true
        }

        fun text(json: JSONObject, key: String, limit: Int): String {
            val value = json.get(key)
            require(value is String && value.isNotBlank() && value.length <= limit) { "Invalid $key" }
            return value
        }
    }
}

fun jsonValue(value: Any?): Any? = when (value) {
    JSONObject.NULL, null -> null
    is JSONObject -> value.keys().asSequence().associateWith { jsonValue(value.get(it)) }
    is JSONArray -> (0 until value.length()).map { jsonValue(value.get(it)) }
    else -> value
}
