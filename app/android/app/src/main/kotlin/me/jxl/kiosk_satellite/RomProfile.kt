package me.jxl.kiosk_satellite

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import me.jxl.kiosk.rom.IRomPermissionService
import me.jxl.kiosk.rom.RomContract
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * Metadata, hardware flags and integration endpoints declared by a custom ROM.
 *
 * Read from `/system/etc/kiosk-satellite/rom.json` (falling back to `/product`
 * and `/vendor`) and merged with `ro.kiosk_satellite.*` system properties.
 * Existing Kiosk Satellite Edition images for Echo devices (`ro.biscuit.ota`
 * and `ro.echo.ota`) synthesize into the same profile when no manifest file is
 * present so every device path reads one model.
 */
data class RomIdentity(
    val id: String? = null,
    val name: String? = null,
    val device: String? = null,
    val version: String? = null,
    val buildDate: String? = null,
    val maintainer: String? = null,
    val maintainerUrl: String? = null,
    val website: String? = null,
    val repository: String? = null,
    val guideUrl: String? = null,
    val license: String? = null,
) {
    val hasAny: Boolean
        get() = !name.isNullOrBlank() ||
            !device.isNullOrBlank() ||
            !version.isNullOrBlank() ||
            !buildDate.isNullOrBlank() ||
            !maintainer.isNullOrBlank() ||
            !website.isNullOrBlank() ||
            !repository.isNullOrBlank() ||
            !guideUrl.isNullOrBlank() ||
            !license.isNullOrBlank()

    fun toMap(): Map<String, Any?> = mapOf(
        "id" to id,
        "name" to name,
        "device" to device,
        "version" to version,
        "buildDate" to buildDate,
        "maintainer" to maintainer,
        "maintainerUrl" to maintainerUrl,
        "website" to website,
        "repository" to repository,
        "guideUrl" to guideUrl,
        "license" to license,
    )
}

data class RomHardwareConfig(
    val headless: Boolean? = null,
    val hasBattery: Boolean? = null,
    val brightnessMin: Int? = null,
    val brightnessMax: Int? = null,
    val disableImpeller: Boolean? = null,
    val legacyWebView: Boolean? = null,
    val hybridPluginOverlays: Boolean? = null,
    val platformVideoFirst: Boolean? = null,
    val fixedMicCapture: Boolean? = null,
    val micBaseGainDb: Double? = null,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "headless" to headless,
        "hasBattery" to hasBattery,
        "brightnessMin" to brightnessMin,
        "brightnessMax" to brightnessMax,
        "disableImpeller" to disableImpeller,
        "legacyWebView" to legacyWebView,
        "hybridPluginOverlays" to hybridPluginOverlays,
        "platformVideoFirst" to platformVideoFirst,
        "fixedMicCapture" to fixedMicCapture,
        "micBaseGainDb" to micBaseGainDb,
    )
}

data class RomOtaConfig(
    val enabled: Boolean = true,
    val packageName: String? = null,
    val descriptor: String = RomContract.ACTION_UPDATE_SERVICE,
    val changedAction: String = RomContract.ACTION_SYSTEM_UPDATE_CHANGED,
    val rebootMode: String? = null,
    val supportsCustomUrl: Boolean = false,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "enabled" to enabled,
        "package" to packageName,
        "descriptor" to descriptor,
        "changedAction" to changedAction,
        "rebootMode" to rebootMode,
        "supportsCustomUrl" to supportsCustomUrl,
    )
}

data class RomLedConfig(
    val packageName: String? = null,
    val descriptor: String = RomContract.ACTION_LED_SERVICE,
    val id: String? = null,
    val name: String? = null,
    val pixels: Int? = null,
    val layout: String? = null,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "package" to packageName,
        "descriptor" to descriptor,
        "id" to id,
        "name" to name,
        "pixels" to pixels,
        "layout" to layout,
    )
}

data class RomButtonConfig(
    val actionBroadcast: Boolean = false,
    val volumeClaim: Boolean = false,
    val volumePackage: String? = null,
    val volumeDescriptor: String = RomContract.ACTION_BUTTON_SERVICE,
    val privacyBroadcast: Boolean = false,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "actionBroadcast" to actionBroadcast,
        "volumeClaim" to volumeClaim,
        "volumePackage" to volumePackage,
        "volumeDescriptor" to volumeDescriptor,
        "privacyBroadcast" to privacyBroadcast,
    )
}

data class RomPermissionServiceConfig(
    val packageName: String? = null,
    val descriptor: String = RomContract.ACTION_PERMISSION_SERVICE,
) {
    fun toMap(): Map<String, Any?> = mapOf(
        "package" to packageName,
        "descriptor" to descriptor,
    )
}

data class RomPrivacyState(
    val micMuted: Boolean = false,
    val micHardwareLocked: Boolean = false,
    val cameraBlocked: Boolean = false,
) {
    fun toMap(): Map<String, Any> = mapOf(
        "micMuted" to micMuted,
        "micHardwareLocked" to micHardwareLocked,
        "cameraBlocked" to cameraBlocked,
    )
}

data class RomProfile(
    val id: String? = null,
    val rom: RomIdentity? = null,
    val hardware: RomHardwareConfig = RomHardwareConfig(),
    val ota: RomOtaConfig? = null,
    val leds: RomLedConfig? = null,
    val buttons: RomButtonConfig = RomButtonConfig(),
    val permissions: RomPermissionServiceConfig? = null,
    val defaults: Map<String, Any?> = emptyMap(),
    val equalizerPreset: Map<String, Any?> = emptyMap(),
    val pinned: Map<String, Any?> = emptyMap(),
    val hidden: List<String> = emptyList(),
) {
    val isPresent: Boolean
        get() = (rom?.hasAny == true) ||
            ota != null ||
            leds != null ||
            permissions != null ||
            defaults.isNotEmpty() ||
            equalizerPreset.isNotEmpty() ||
            pinned.isNotEmpty() ||
            hidden.isNotEmpty() ||
            hardware != RomHardwareConfig() ||
            buttons != RomButtonConfig()

    fun toMap(): Map<String, Any?> = mapOf(
        "present" to isPresent,
        "id" to (id ?: rom?.id),
        "rom" to rom?.takeIf { it.hasAny }?.toMap(),
        "hardware" to hardware.toMap(),
        "ota" to ota?.toMap(),
        "leds" to leds?.toMap(),
        "buttons" to buttons.toMap(),
        "permissions" to permissions?.toMap(),
        "defaults" to defaults,
        "equalizerPreset" to equalizerPreset,
        "pinned" to pinned,
        "hidden" to hidden,
    )

    companion object {
        private const val TAG = "RomProfile"

        val DEFAULT_MANIFEST_FILES: List<File> = listOf(
            File(RomContract.SYSTEM_MANIFEST_PATH),
            File(RomContract.PRODUCT_MANIFEST_PATH),
            File(RomContract.VENDOR_MANIFEST_PATH),
        )

        @Volatile private var cached: RomProfile? = null

        val current: RomProfile
            get() = cached ?: load().also { cached = it }

        internal fun resetCacheForTests(override: RomProfile? = null) {
            cached = override
        }

        fun load(
            files: List<File> = DEFAULT_MANIFEST_FILES,
            property: (String) -> String = Headless::property,
            sdkInt: Int = Build.VERSION.SDK_INT,
            codename: String = Build.DEVICE ?: "",
        ): RomProfile {
            val manifestText = files.firstNotNullOfOrNull { file ->
                try {
                    if (file.isFile && file.canRead()) file.readText() else null
                } catch (e: Exception) {
                    Log.w(TAG, "could not read ${file.path}: $e")
                    null
                }
            }
            val parsed = if (!manifestText.isNullOrBlank()) {
                try {
                    parseJson(manifestText, property)
                } catch (e: Exception) {
                    Log.w(TAG, "invalid rom.json: $e")
                    RomProfile()
                }
            } else {
                synthesizeEcho(property, sdkInt, codename) ?: RomProfile()
            }
            return mergeProperties(parsed, property)
        }

        internal fun parseJson(
            raw: String,
            property: (String) -> String = { "" },
        ): RomProfile {
            val root = JSONObject(raw)
            val romObj = root.optJSONObject("rom")
            val versionProp = romObj?.optNonBlank("versionProperty")
            val buildDateProp = romObj?.optNonBlank("buildDateProperty")
            val resolvedVersion = versionProp?.let { property(it).trim().ifEmpty { null } }
                ?: romObj?.optNonBlank("version")
            val resolvedBuildDate = buildDateProp?.let { property(it).trim().ifEmpty { null } }
                ?: romObj?.optNonBlank("buildDate")
            val romId = romObj?.optNonBlank("id") ?: root.optNonBlank("id")
            val identity = if (romObj != null || romId != null) {
                RomIdentity(
                    id = romId,
                    name = romObj?.optNonBlank("name"),
                    device = romObj?.optNonBlank("device") ?: romObj?.optNonBlank("model"),
                    version = resolvedVersion,
                    buildDate = resolvedBuildDate,
                    maintainer = romObj?.optNonBlank("maintainer") ?: romObj?.optNonBlank("author"),
                    maintainerUrl = romObj?.optNonBlank("maintainerUrl") ?: romObj?.optNonBlank("authorUrl"),
                    website = romObj?.optNonBlank("website"),
                    repository = romObj?.optNonBlank("repository") ?: romObj?.optNonBlank("sourceUrl"),
                    guideUrl = romObj?.optNonBlank("guideUrl") ?: romObj?.optNonBlank("documentationUrl"),
                    license = romObj?.optNonBlank("license"),
                )
            } else {
                null
            }

            val hwObj = root.optJSONObject("hardware")
            val legacyBoth = hwObj?.optNullableBoolean("legacyRenderer")
            val hardware = RomHardwareConfig(
                headless = hwObj?.optNullableBoolean("headless"),
                hasBattery = hwObj?.optNullableBoolean("hasBattery"),
                brightnessMin = hwObj?.optNullableInt("brightnessMin"),
                brightnessMax = hwObj?.optNullableInt("brightnessMax"),
                disableImpeller = hwObj?.optNullableBoolean("disableImpeller") ?: legacyBoth,
                legacyWebView = hwObj?.optNullableBoolean("legacyWebView") ?: legacyBoth,
                hybridPluginOverlays = hwObj?.optNullableBoolean("hybridPluginOverlays"),
                platformVideoFirst = hwObj?.optNullableBoolean("platformVideoFirst"),
                fixedMicCapture = hwObj?.optNullableBoolean("fixedMicCapture"),
                micBaseGainDb = hwObj?.optNullableDouble("micBaseGainDb"),
            )

            val otaObj = root.optJSONObject("ota")
            val ota = if (otaObj != null && otaObj.optBoolean("enabled", true)) {
                RomOtaConfig(
                    enabled = true,
                    packageName = otaObj.optNonBlank("package"),
                    descriptor = otaObj.optNonBlank("descriptor") ?: RomContract.ACTION_UPDATE_SERVICE,
                    changedAction = otaObj.optNonBlank("changedAction")
                        ?: RomContract.ACTION_SYSTEM_UPDATE_CHANGED,
                    rebootMode = otaObj.optNonBlank("rebootMode"),
                    supportsCustomUrl = otaObj.optBoolean("supportsCustomUrl", false),
                )
            } else {
                null
            }

            val ledsObj = root.optJSONObject("leds")
            val leds = if (ledsObj != null && ledsObj.optBoolean("enabled", true)) {
                RomLedConfig(
                    packageName = ledsObj.optNonBlank("package"),
                    descriptor = ledsObj.optNonBlank("descriptor") ?: RomContract.ACTION_LED_SERVICE,
                    id = ledsObj.optNonBlank("id"),
                    name = ledsObj.optNonBlank("name"),
                    pixels = ledsObj.optNullableInt("pixels")?.takeIf { it > 0 },
                    layout = ledsObj.optNonBlank("layout")?.lowercase(),
                )
            } else {
                null
            }

            val btnObj = root.optJSONObject("buttons")
            val buttons = if (btnObj != null) {
                RomButtonConfig(
                    actionBroadcast = btnObj.optBoolean("actionBroadcast", false),
                    volumeClaim = btnObj.optBoolean("volumeClaim", false),
                    volumePackage = btnObj.optNonBlank("volumePackage") ?: ota?.packageName,
                    volumeDescriptor = btnObj.optNonBlank("volumeDescriptor")
                        ?: RomContract.ACTION_BUTTON_SERVICE,
                    privacyBroadcast = btnObj.optBoolean("privacyBroadcast", false),
                )
            } else {
                RomButtonConfig()
            }

            val permObj = root.optJSONObject("permissions")
            val permissions = if (permObj != null && permObj.optBoolean("enabled", true)) {
                RomPermissionServiceConfig(
                    packageName = permObj.optNonBlank("package") ?: ota?.packageName,
                    descriptor = permObj.optNonBlank("descriptor")
                        ?: RomContract.ACTION_PERMISSION_SERVICE,
                )
            } else {
                null
            }

            return RomProfile(
                id = romId,
                rom = identity,
                hardware = hardware,
                ota = ota,
                leds = leds,
                buttons = buttons,
                permissions = permissions,
                defaults = jsonObjectToMap(root.optJSONObject("defaults")),
                equalizerPreset = jsonObjectToMap(root.optJSONObject("equalizerPreset")),
                pinned = jsonObjectToMap(root.optJSONObject("pinned")),
                hidden = jsonArrayToStrings(root.optJSONArray("hidden")),
            )
        }

        private fun synthesizeEcho(
            property: (String) -> String,
            sdkInt: Int,
            codename: String,
        ): RomProfile? {
            val isBiscuit = property("ro.biscuit.ota") == "1"
            val isEcho = !isBiscuit && property("ro.echo.ota") == "1"
            if (!isBiscuit && !isEcho) return null

            val cm14 = isBiscuit && sdkInt < 30
            val repo = if (cm14) {
                "https://github.com/jxlarrea/lineageos-biscuit-kiosk-satellite"
            } else {
                "https://github.com/jxlarrea/lineageos-echo-kiosk-satellite"
            }
            val version = property(if (isBiscuit) "ro.biscuit.release" else "ro.echo.release")
                .trim().ifEmpty { null }
            val lineageVersion = property("ro.lineage.build.version").trim().ifEmpty { "18.1" }
            val title = if (cm14) {
                "CyanogenMod 14.1 Kiosk Satellite Edition"
            } else {
                "LineageOS $lineageVersion Kiosk Satellite Edition"
            }
            val deviceModel = echoDeviceModel(codename)
                ?: property("ro.product.model")
                    .replace("(KS)", "")
                    .trim()
                    .ifEmpty { null }
            val guideUrl = if (cm14) null else echoGuideUrl(codename)
            val baseGain = when (codename) {
                "crown", "athena" -> 16.0
                "cronos", "checkers" -> 12.0
                "biscuit" -> 3.0
                "donut" -> 24.0
                "radar" -> 2.0
                "cannoli" -> 22.0
                else -> null
            }
            return RomProfile(
                id = if (isBiscuit) "biscuit" else "echo",
                rom = RomIdentity(
                    id = if (isBiscuit) "biscuit" else "echo",
                    name = title,
                    device = deviceModel,
                    version = version,
                    maintainer = "Xavier Larrea",
                    maintainerUrl = "https://github.com/jxlarrea",
                    repository = repo,
                    guideUrl = guideUrl,
                    license = "Apache-2.0",
                ),
                hardware = RomHardwareConfig(
                    fixedMicCapture = true,
                    micBaseGainDb = baseGain,
                ),
                buttons = RomButtonConfig(
                    actionBroadcast = property("ro.biscuit.action_broadcast") == "1",
                    volumeClaim = property("ro.biscuit.volume_claim") == "1",
                ),
            )
        }

        private fun mergeProperties(
            base: RomProfile,
            property: (String) -> String,
        ): RomProfile {
            fun prop(key: String): String? = property(key).trim().ifEmpty { null }
            fun boolProp(key: String): Boolean? = when (prop(key)?.lowercase()) {
                "1", "true", "yes" -> true
                "0", "false", "no" -> false
                else -> null
            }
            fun intProp(key: String): Int? = prop(key)?.toIntOrNull()
            fun doubleProp(key: String): Double? = prop(key)?.toDoubleOrNull()

            val pId = prop("ro.kiosk_satellite.rom.id")
            val pName = prop("ro.kiosk_satellite.rom.name")
            val pDevice = prop("ro.kiosk_satellite.rom.device")
                ?: prop("ro.kiosk_satellite.rom.model")
            val pVersion = prop("ro.kiosk_satellite.rom.version")
            val pBuildDate = prop("ro.kiosk_satellite.rom.build_date")
            val pMaintainer = prop("ro.kiosk_satellite.rom.maintainer")
            val pMaintainerUrl = prop("ro.kiosk_satellite.rom.maintainer_url")
            val pWebsite = prop("ro.kiosk_satellite.rom.website")
            val pRepo = prop("ro.kiosk_satellite.rom.repository")
            val pGuide = prop("ro.kiosk_satellite.rom.guide_url")
            val pLicense = prop("ro.kiosk_satellite.rom.license")

            val mergedRom = if (base.rom != null ||
                listOf(
                    pId,
                    pName,
                    pDevice,
                    pVersion,
                    pBuildDate,
                    pMaintainer,
                    pWebsite,
                    pRepo,
                    pGuide,
                    pLicense,
                ).any { it != null }
            ) {
                val r = base.rom ?: RomIdentity()
                r.copy(
                    id = pId ?: r.id,
                    name = pName ?: r.name,
                    device = pDevice ?: r.device,
                    version = pVersion ?: r.version,
                    buildDate = pBuildDate ?: r.buildDate,
                    maintainer = pMaintainer ?: r.maintainer,
                    maintainerUrl = pMaintainerUrl ?: r.maintainerUrl,
                    website = pWebsite ?: r.website,
                    repository = pRepo ?: r.repository,
                    guideUrl = pGuide ?: r.guideUrl,
                    license = pLicense ?: r.license,
                )
            } else {
                null
            }

            val legacyBoth = boolProp("ro.kiosk_satellite.legacy_renderer")
            val hw = base.hardware
            val mergedHw = hw.copy(
                headless = boolProp("ro.kiosk_satellite.headless") ?: hw.headless,
                hasBattery = boolProp("ro.kiosk_satellite.has_battery") ?: hw.hasBattery,
                brightnessMin = intProp("ro.kiosk_satellite.brightness_min") ?: hw.brightnessMin,
                brightnessMax = intProp("ro.kiosk_satellite.brightness_max") ?: hw.brightnessMax,
                disableImpeller = boolProp("ro.kiosk_satellite.disable_impeller")
                    ?: hw.disableImpeller
                    ?: if (legacyBoth == true) true else null,
                legacyWebView = boolProp("ro.kiosk_satellite.legacy_webview")
                    ?: hw.legacyWebView
                    ?: if (legacyBoth == true) true else null,
                hybridPluginOverlays = boolProp("ro.kiosk_satellite.hybrid_plugin_overlays")
                    ?: hw.hybridPluginOverlays,
                platformVideoFirst = boolProp("ro.kiosk_satellite.platform_video_first")
                    ?: hw.platformVideoFirst,
                fixedMicCapture = boolProp("ro.kiosk_satellite.fixed_mic_capture")
                    ?: hw.fixedMicCapture,
                micBaseGainDb = doubleProp("ro.kiosk_satellite.mic_base_gain_db")
                    ?: hw.micBaseGainDb,
            )

            val otaProp = boolProp("ro.kiosk_satellite.ota")
            val mergedOta = when {
                otaProp == false -> null
                base.ota != null -> base.ota
                otaProp == true -> RomOtaConfig(
                    packageName = prop("ro.kiosk_satellite.ota.package"),
                )
                else -> null
            }

            val btn = base.buttons
            val mergedButtons = btn.copy(
                actionBroadcast = boolProp("ro.kiosk_satellite.action_broadcast") ?: btn.actionBroadcast,
                volumeClaim = boolProp("ro.kiosk_satellite.volume_claim") ?: btn.volumeClaim,
                privacyBroadcast = boolProp("ro.kiosk_satellite.privacy_broadcast") ?: btn.privacyBroadcast,
            )

            return base.copy(
                id = pId ?: base.id ?: mergedRom?.id,
                rom = mergedRom,
                hardware = mergedHw,
                ota = mergedOta,
                buttons = mergedButtons,
            )
        }

        internal fun echoDeviceModel(codename: String): String? = when (codename) {
            "radar" -> "Echo (2nd gen)"
            "biscuit" -> "Echo Dot (2nd gen)"
            "donut" -> "Echo Dot (3rd gen)"
            "cannoli" -> "Echo Dot (5th gen)"
            "checkers" -> "Echo Show 5 (1st gen)"
            "cronos" -> "Echo Show 5 (2nd gen)"
            "crown" -> "Echo Show 8 (1st gen)"
            "athena" -> "Echo Show 8 (2nd gen)"
            else -> null
        }

        private fun echoGuideUrl(codename: String): String? {
            val doc = when (codename) {
                "radar" -> "echo-2nd-gen.md"
                "biscuit" -> "echo-dot.md"
                "donut" -> "echo-dot-3rd-gen.md"
                "cannoli" -> "echo-dot-5th-gen.md"
                "checkers" -> "echo-show-5-1st-gen.md"
                "cronos" -> "echo-show-5.md"
                "crown" -> "echo-show-8.md"
                "athena" -> "echo-show-8-2nd-gen.md"
                else -> return null
            }
            return "https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/$doc"
        }

        private fun JSONObject.optNonBlank(key: String): String? =
            if (!has(key) || isNull(key)) null else optString(key, "").trim().ifEmpty { null }

        private fun JSONObject.optNullableBoolean(key: String): Boolean? =
            if (!has(key) || isNull(key)) null else when (val v = opt(key)) {
                is Boolean -> v
                is String -> when (v.trim().lowercase()) {
                    "true", "1" -> true
                    "false", "0" -> false
                    else -> null
                }
                is Number -> v.toInt() != 0
                else -> null
            }

        private fun JSONObject.optNullableInt(key: String): Int? =
            if (!has(key) || isNull(key)) null else when (val v = opt(key)) {
                is Number -> v.toInt()
                is String -> v.trim().toIntOrNull()
                else -> null
            }

        private fun JSONObject.optNullableDouble(key: String): Double? =
            if (!has(key) || isNull(key)) null else when (val v = opt(key)) {
                is Number -> v.toDouble()
                is String -> v.trim().toDoubleOrNull()
                else -> null
            }

        private fun jsonObjectToMap(obj: JSONObject?): Map<String, Any?> {
            if (obj == null) return emptyMap()
            val out = LinkedHashMap<String, Any?>()
            val keys = obj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                if (obj.isNull(k)) continue
                when (val v = obj.opt(k)) {
                    is Boolean, is Int, is Long, is Double, is Float, is String -> out[k] = v
                    is JSONArray -> out[k] = jsonArrayToStrings(v)
                }
            }
            return out
        }

        private fun jsonArrayToStrings(arr: JSONArray?): List<String> {
            if (arr == null) return emptyList()
            val out = ArrayList<String>(arr.length())
            for (i in 0 until arr.length()) {
                val s = arr.optString(i, "").trim()
                if (s.isNotEmpty()) out.add(s)
            }
            return out
        }
    }
}

/**
 * Exposes [RomProfile], hardware privacy switch state and privileged ROM
 * permission grants to Dart over `kiosk_satellite/rom`.
 */
class RomBridge(
    context: Context,
    messenger: BinaryMessenger,
    private val profile: RomProfile = RomProfile.current,
) {
    companion object {
        private const val TAG = "RomBridge"
        const val CHANNEL = "kiosk_satellite/rom"
        private const val BIND_WAIT_MS = 3000L

        @Volatile
        var privacyState: RomPrivacyState = RomPrivacyState()
            private set
    }

    private val appContext = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val worker = HandlerThread("ks-rom").apply { start() }
    private val handler = Handler(worker.looper)
    private val channel = MethodChannel(messenger, CHANNEL)

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action != RomContract.ACTION_PRIVACY_STATE_CHANGED) return
            val next = RomPrivacyState(
                micMuted = intent.getBooleanExtra("micMuted", privacyState.micMuted),
                micHardwareLocked = intent.getBooleanExtra(
                    "micHardwareLocked",
                    privacyState.micHardwareLocked,
                ),
                cameraBlocked = intent.getBooleanExtra(
                    "cameraBlocked",
                    privacyState.cameraBlocked,
                ),
            )
            if (next == privacyState) return
            privacyState = next
            main.post {
                try {
                    channel.invokeMethod("privacyChanged", next.toMap())
                } catch (_: Exception) {
                }
            }
        }
    }

    init {
        try {
            val filter = IntentFilter(RomContract.ACTION_PRIVACY_STATE_CHANGED)
            val sticky = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                appContext.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                appContext.registerReceiver(receiver, filter)
            }
            if (sticky != null) {
                privacyState = RomPrivacyState(
                    micMuted = sticky.getBooleanExtra("micMuted", false),
                    micHardwareLocked = sticky.getBooleanExtra("micHardwareLocked", false),
                    cameraBlocked = sticky.getBooleanExtra("cameraBlocked", false),
                )
            }
        } catch (e: Exception) {
            Log.w(TAG, "could not register privacy receiver: $e")
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "profile" -> result.success(profile.toMap())
                "privacyState" -> result.success(privacyState.toMap())
                "hasPermissionService" -> result.success(resolvePermissionIntent() != null)
                "grantPermissions" -> {
                    val keys = call.argument<List<String>>("which") ?: emptyList()
                    handler.post {
                        val granted = grantThroughRom(keys)
                        main.post { result.success(granted) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    fun hasPermissionService(): Boolean = resolvePermissionIntent() != null

    private fun resolvePermissionIntent(): Intent? {
        val cfg = profile.permissions
        val candidates = buildList {
            if (cfg != null) {
                add(
                    Intent(cfg.descriptor).apply {
                        if (!cfg.packageName.isNullOrBlank()) setPackage(cfg.packageName)
                    },
                )
            }
            add(Intent(RomContract.ACTION_PERMISSION_SERVICE))
        }
        for (intent in candidates) {
            val resolved = try {
                appContext.packageManager.resolveService(intent, 0)
            } catch (_: Exception) {
                null
            }
            if (resolved?.serviceInfo != null) {
                return Intent(intent).setComponent(
                    ComponentName(
                        resolved.serviceInfo.packageName,
                        resolved.serviceInfo.name,
                    ),
                )
            }
        }
        return null
    }

    private fun grantThroughRom(keys: List<String>): Boolean {
        val intent = resolvePermissionIntent() ?: return false
        val latch = CountDownLatch(1)
        var binder: IBinder? = null
        val connection = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
                binder = service
                latch.countDown()
            }

            override fun onServiceDisconnected(name: ComponentName?) {}
        }
        var bound = false
        return try {
            bound = appContext.bindService(intent, connection, Context.BIND_AUTO_CREATE)
            if (!bound || !latch.await(BIND_WAIT_MS, TimeUnit.MILLISECONDS)) return false
            val service = IRomPermissionService.Stub.asInterface(binder ?: return false)
            service.grantPermissions(keys.toTypedArray())
        } catch (e: Exception) {
            Log.w(TAG, "ROM permission grant failed: $e")
            false
        } finally {
            if (bound) {
                try {
                    appContext.unbindService(connection)
                } catch (_: Exception) {
                }
            }
        }
    }
}
