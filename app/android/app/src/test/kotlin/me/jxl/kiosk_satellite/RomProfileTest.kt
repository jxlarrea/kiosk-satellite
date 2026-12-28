package me.jxl.kiosk_satellite

import android.app.Application
import android.content.Context
import android.content.Intent
import me.jxl.kiosk.rom.RomContract
import me.jxl.kiosk_satellite.leds.RomLedDevice
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [30], manifest = Config.NONE, application = Application::class)
class RomProfileTest {
    @get:Rule
    val temp = TemporaryFolder()

    private lateinit var context: Application

    @Before
    fun setUp() {
        context = RuntimeEnvironment.getApplication()
        RomProfile.resetCacheForTests(null)
    }

    @After
    fun tearDown() {
        RomProfile.resetCacheForTests(null)
    }

    @Test
    fun emptyEnvironmentProducesNonPresentProfile() {
        val missing = temp.root.resolve("missing.json")
        val profile = RomProfile.load(
            files = listOf(missing),
            property = props(),
            sdkInt = 30,
            codename = "generic",
        )
        assertFalse(profile.isPresent)
        assertNull(profile.rom)
        assertNull(profile.ota)
        assertNull(profile.leds)
        assertNull(profile.permissions)
    }

    @Test
    fun parsesManifestAndResolvesDynamicVersionProperties() {
        val file = temp.newFile("rom.json")
        file.writeText(
            """
            {
              "rom": {
                "id": "thinksmart-lineage",
                "name": "LineageOS 20 for Smart Displays",
                "device": "Lenovo ThinkSmart View",
                "versionProperty": "ro.thinksmart.release",
                "buildDateProperty": "ro.build.date.utc",
                "maintainer": "Jane Doe",
                "maintainerUrl": "https://github.com/janedoe",
                "website": "https://example.org/thinksmart",
                "repository": "https://github.com/janedoe/android_device_lenovo_cd18781y",
                "guideUrl": "https://example.org/thinksmart/docs",
                "license": "Apache-2.0"
              },
              "hardware": {
                "hasBattery": false,
                "brightnessMin": 4,
                "brightnessMax": 1023,
                "legacyRenderer": true,
                "hybridPluginOverlays": true,
                "platformVideoFirst": true,
                "fixedMicCapture": true,
                "micBaseGainDb": 9.5
              },
              "ota": {
                "package": "org.thinksmart.romservice",
                "rebootMode": "seamless",
                "supportsCustomUrl": true
              },
              "leds": {
                "package": "org.thinksmart.romservice",
                "id": "status_led",
                "name": "Front LED",
                "pixels": 1,
                "layout": "single"
              },
              "buttons": {
                "actionBroadcast": true,
                "volumeClaim": true,
                "privacyBroadcast": true
              },
              "permissions": {
                "enabled": true
              },
              "defaults": {
                "esphome.real_mac": true,
                "home.enabled": true
              },
              "equalizerPreset": {
                "audio.equalizer_enabled": true,
                "audio.equalizer_bass": 2
              },
              "pinned": {
                "audio.mic_capture_mode": "mic"
              },
              "hidden": [
                "audio.mic_capture_mode",
                "audio.mic_capture_format"
              ]
            }
            """.trimIndent(),
        )

        val profile = RomProfile.load(
            files = listOf(file),
            property = props(
                "ro.thinksmart.release" to "2026.12.01",
                "ro.build.date.utc" to "2026-12-01",
            ),
        )

        assertTrue(profile.isPresent)
        assertEquals("thinksmart-lineage", profile.id)
        val rom = profile.rom!!
        assertEquals("LineageOS 20 for Smart Displays", rom.name)
        assertEquals("Lenovo ThinkSmart View", rom.device)
        assertEquals("2026.12.01", rom.version)
        assertEquals("2026-12-01", rom.buildDate)
        assertEquals("Jane Doe", rom.maintainer)
        assertEquals("https://github.com/janedoe", rom.maintainerUrl)
        assertEquals("https://example.org/thinksmart", rom.website)
        assertEquals("https://example.org/thinksmart/docs", rom.guideUrl)
        assertEquals("Apache-2.0", rom.license)

        assertEquals(false, profile.hardware.hasBattery)
        assertEquals(4, profile.hardware.brightnessMin)
        assertEquals(1023, profile.hardware.brightnessMax)
        assertEquals(true, profile.hardware.disableImpeller)
        assertEquals(true, profile.hardware.legacyWebView)
        assertEquals(true, profile.hardware.hybridPluginOverlays)
        assertEquals(true, profile.hardware.platformVideoFirst)
        assertEquals(true, profile.hardware.fixedMicCapture)
        assertEquals(9.5, profile.hardware.micBaseGainDb!!, 0.001)

        val ota = profile.ota!!
        assertEquals("org.thinksmart.romservice", ota.packageName)
        assertEquals(RomContract.ACTION_UPDATE_SERVICE, ota.descriptor)
        assertEquals("seamless", ota.rebootMode)
        assertTrue(ota.supportsCustomUrl)

        val leds = profile.leds!!
        assertEquals("status_led", leds.id)
        assertEquals(1, leds.pixels)
        assertEquals("single", leds.layout)

        assertTrue(profile.buttons.actionBroadcast)
        assertTrue(profile.buttons.volumeClaim)
        assertEquals("org.thinksmart.romservice", profile.buttons.volumePackage)
        assertTrue(profile.buttons.privacyBroadcast)

        assertEquals("org.thinksmart.romservice", profile.permissions?.packageName)
        assertEquals(true, profile.defaults["esphome.real_mac"])
        assertEquals(2, profile.equalizerPreset["audio.equalizer_bass"])
        assertEquals("mic", profile.pinned["audio.mic_capture_mode"])
        assertEquals(
            listOf("audio.mic_capture_mode", "audio.mic_capture_format"),
            profile.hidden,
        )
    }

    @Test
    fun systemPropertiesOverrideManifestAndWorkStandalone() {
        val missing = temp.root.resolve("missing.json")
        val profile = RomProfile.load(
            files = listOf(missing),
            property = props(
                "ro.kiosk_satellite.rom.id" to "prop-rom",
                "ro.kiosk_satellite.rom.name" to "Custom Wall Panel OS",
                "ro.kiosk_satellite.rom.version" to "1.4.0",
                "ro.kiosk_satellite.headless" to "0",
                "ro.kiosk_satellite.has_battery" to "false",
                "ro.kiosk_satellite.legacy_renderer" to "1",
                "ro.kiosk_satellite.ota" to "1",
                "ro.kiosk_satellite.ota.package" to "com.panel.ota",
            ),
        )

        assertTrue(profile.isPresent)
        assertEquals("prop-rom", profile.id)
        assertEquals("Custom Wall Panel OS", profile.rom?.name)
        assertEquals("1.4.0", profile.rom?.version)
        assertEquals(false, profile.hardware.headless)
        assertEquals(false, profile.hardware.hasBattery)
        assertEquals(true, profile.hardware.disableImpeller)
        assertEquals(true, profile.hardware.legacyWebView)
        assertEquals("com.panel.ota", profile.ota?.packageName)
    }

    @Test
    fun synthesizesExistingEchoImagesWhenNoManifestExists() {
        val missing = temp.root.resolve("missing.json")
        val show = RomProfile.load(
            files = listOf(missing),
            property = props(
                "ro.echo.ota" to "1",
                "ro.echo.release" to "2026.11.10",
            ),
            sdkInt = 30,
            codename = "crown",
        )
        assertEquals("echo", show.id)
        assertEquals("LineageOS 18.1 Kiosk Satellite Edition", show.rom?.name)
        assertEquals("Echo Show 8 (1st gen)", show.rom?.device)
        assertEquals("2026.11.10", show.rom?.version)
        assertEquals(
            "https://github.com/jxlarrea/lineageos-echo-kiosk-satellite",
            show.rom?.repository,
        )
        assertEquals(
            "https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-show-8.md",
            show.rom?.guideUrl,
        )
        assertEquals(16.0, show.hardware.micBaseGainDb!!, 0.001)

        val expectedDevices = mapOf(
            "radar" to "Echo (2nd gen)",
            "biscuit" to "Echo Dot (2nd gen)",
            "donut" to "Echo Dot (3rd gen)",
            "cannoli" to "Echo Dot (5th gen)",
            "checkers" to "Echo Show 5 (1st gen)",
            "cronos" to "Echo Show 5 (2nd gen)",
            "crown" to "Echo Show 8 (1st gen)",
            "athena" to "Echo Show 8 (2nd gen)",
        )
        for ((codename, modelName) in expectedDevices) {
            assertEquals(modelName, RomProfile.echoDeviceModel(codename))
        }

        val cm14Dot = RomProfile.load(
            files = listOf(missing),
            property = props(
                "ro.biscuit.ota" to "1",
                "ro.biscuit.release" to "2026.10.5",
                "ro.biscuit.action_broadcast" to "1",
            ),
            sdkInt = 25,
            codename = "biscuit",
        )
        assertEquals("biscuit", cm14Dot.id)
        assertEquals("CyanogenMod 14.1 Kiosk Satellite Edition", cm14Dot.rom?.name)
        assertEquals("Echo Dot (2nd gen)", cm14Dot.rom?.device)
        assertNull(cm14Dot.rom?.guideUrl)
        assertEquals(
            "https://github.com/jxlarrea/lineageos-biscuit-kiosk-satellite",
            cm14Dot.rom?.repository,
        )
        assertTrue(cm14Dot.buttons.actionBroadcast)
        assertEquals(3.0, cm14Dot.hardware.micBaseGainDb!!, 0.001)
    }

    @Test
    fun romRendererAppliesIndependentFlagsOncePerInstall() {
        val prefs = context.getSharedPreferences(
            "FlutterSharedPreferences",
            Context.MODE_PRIVATE,
        )
        prefs.edit().clear().commit()

        val profile = RomProfile(
            hardware = RomHardwareConfig(
                disableImpeller = false,
                legacyWebView = true,
                hybridPluginOverlays = true,
            ),
        )
        RomRenderer.apply(context, property = props(), profile = profile)

        assertFalse(prefs.getBoolean("flutter.ks.render.disable_impeller", true))
        assertNull(prefs.getString("flutter.ks.render.disabled_by", null))
        assertTrue(prefs.getBoolean("flutter.ks.render.legacy_webview", false))
        assertTrue(prefs.getBoolean("flutter.ks.render.hybrid_plugin_overlays", false))

        // When a user flips legacy_webview off, a second boot must not overwrite it.
        prefs.edit().putBoolean("flutter.ks.render.legacy_webview", false).commit()
        RomRenderer.apply(
            context,
            property = props("ro.kiosk_satellite.legacy_renderer" to "1"),
            profile = profile,
        )
        assertFalse(prefs.getBoolean("flutter.ks.render.legacy_webview", true))
    }

    @Test
    fun romLedLayoutNormalizesAndParsesDynamicDescription() {
        assertEquals("single", RomLedDevice.normalizeLayout("ring", 1))
        assertEquals("ring", RomLedDevice.normalizeLayout("RING", 12))
        assertEquals("strip", RomLedDevice.normalizeLayout("unknown", 6))

        val intent = Intent(RomContract.ACTION_LED_SERVICE)
        val parsed = RomLedDevice.parseDescription(
            context = context,
            intent = intent,
            cfg = null,
            rawJson = """{"id":"bar","name":"Top Light Bar","pixels":8,"layout":"strip"}""",
        )
        assertNotNull(parsed)
        assertEquals("bar", parsed!!.id)
        assertEquals("Top Light Bar", parsed.name)
        assertEquals(8, parsed.pixels)
        assertEquals("strip", parsed.layout)

        assertNull(
            RomLedDevice.parseDescription(
                context = context,
                intent = intent,
                cfg = null,
                rawJson = """{"pixels":0}""",
            ),
        )
    }

    @Test
    fun romBrightnessScaleOverridesOnlyWhenDeclared() {
        assertNull(BrightnessScale.rom(null, null, fallbackMin = 10, fallbackMax = 255))
        assertEquals(
            BrightnessScale(4, 1023),
            BrightnessScale.rom(4, 1023, fallbackMin = 10, fallbackMax = 255),
        )
        assertEquals(
            BrightnessScale(10, 2047),
            BrightnessScale.rom(null, 2047, fallbackMin = 10, fallbackMax = 255),
        )
    }

    private fun props(vararg entries: Pair<String, String>): (String) -> String {
        val map = entries.toMap()
        return { key -> map[key] ?: "" }
    }
}
