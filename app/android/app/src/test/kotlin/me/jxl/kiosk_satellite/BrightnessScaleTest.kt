package me.jxl.kiosk_satellite

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class BrightnessScaleTest {
    @Test
    fun mapsLevelsOntoTheHistoricalScale() {
        val scale = BrightnessScale.default
        assertEquals(255, scale.toRaw(1.0))
        assertEquals(128, scale.toRaw(0.5))
        assertEquals(0, scale.toRaw(0.0))
        // The slider's two stops below 1% are the two raw values there.
        assertEquals(1, scale.toRaw(0.004))
        assertEquals(2, scale.toRaw(0.008))
        assertEquals(1.0, scale.toLevel(255))
        assertEquals(0.0, scale.toLevel(0))
    }

    @Test
    fun mapsLevelsOntoAWiderPanel() {
        // The realme panel of issue #270: full brightness is 2047, and the
        // 255 the app used to write is a tenth of what the caller asked for.
        val scale = BrightnessScale(0, 2047)
        assertEquals(2047, scale.toRaw(1.0))
        assertEquals(1535, scale.toRaw(0.75))
        assertEquals(0, scale.toRaw(0.0))
        assertEquals(1.0, scale.toLevel(2047))
        assertEquals(0.125, scale.toLevel(255), 0.001)
    }

    @Test
    fun readsAndWritesAreInverses() {
        for (scale in listOf(
            BrightnessScale.default, BrightnessScale(0, 2047), BrightnessScale(4, 1023),
        )) {
            for (level in listOf(0.0, 0.01, 0.25, 0.5, 0.75, 1.0)) {
                assertEquals(level, scale.toLevel(scale.toRaw(level)), 0.002)
            }
        }
    }

    @Test
    fun clampsOutOfRangeValues() {
        val scale = BrightnessScale(10, 1023)
        assertEquals(1023, scale.toRaw(2.0))
        assertEquals(10, scale.toRaw(-1.0))
        // Below the panel's own minimum, including the zero the black
        // screensaver writes: dark, not a level.
        assertEquals(0.0, scale.toLevel(0))
        assertEquals(1.0, scale.toLevel(4096))
    }

    @Test
    fun zeroStopsAtThePanelFloor() {
        // Never under the floor: the panel cannot show it and the framework
        // wedges on the attempt.
        assertEquals(20, BrightnessScale(20, 255).toRaw(0.0))
    }

    @Test
    fun takesTheRangeADeviceReports() {
        assertEquals(BrightnessScale(0, 2047), BrightnessScale.of(0, 2047))
        assertEquals(BrightnessScale(4, 1023), BrightnessScale.of(4, 1023))
    }

    @Test
    fun fallsBackWhenADeviceReportsNonsense() {
        assertEquals(BrightnessScale.default, BrightnessScale.of(null, null))
        assertEquals(BrightnessScale.default, BrightnessScale.of(0, 0))
        assertEquals(BrightnessScale.default, BrightnessScale.of(0, -1))
        assertEquals(BrightnessScale.default, BrightnessScale.of(0, 1_000_000))
        // A minimum that swallows most of the scale is not a minimum.
        assertEquals(BrightnessScale(0, 255), BrightnessScale.of(200, 255))
    }

    @Test
    fun widensToAValueTheScaleCallsImpossible() {
        assertEquals(
            BrightnessScale(0, 1400), BrightnessScale.default.widenedTo(1400),
        )
        assertNull(BrightnessScale.default.widenedTo(255))
        assertNull(BrightnessScale(0, 2047).widenedTo(1024))
    }

    @Test
    fun aXiaomiTabletOnAndroid13OrNewerOverstatesAWideMaximum() {
        // Redmi Pad 2 on Android 16 (issue #1430) and Xiaomi Pad 5 on
        // Android 13: the constant is wide and Android converts on 255.
        assertTrue(BrightnessScale.overstates(4095, "Xiaomi", 36))
        assertTrue(BrightnessScale.overstates(2047, "Xiaomi", 33))
        assertTrue(BrightnessScale.overstates(4095, "xiaomi", 34))
    }

    @Test
    fun aMaximumOf255IsNotOverstated() {
        // Redmi Pad SE on Android 15 reports 255.
        assertFalse(BrightnessScale.overstates(255, "Xiaomi", 35))
        assertFalse(BrightnessScale.overstates(null, "Xiaomi", 35))
    }

    @Test
    fun otherVendorsAndOlderXiaomiBuildsKeepTheirWideMaximum() {
        // The realme of issue #270 means its 3604, and Xiaomi builds up to
        // Android 12 widened the setting in the framework itself.
        assertFalse(BrightnessScale.overstates(3604, "realme", 30))
        assertFalse(BrightnessScale.overstates(3604, "realme", 36))
        assertFalse(BrightnessScale.overstates(2047, "Xiaomi", 29))
        assertFalse(BrightnessScale.overstates(2047, "Xiaomi", 32))
        assertFalse(BrightnessScale.overstates(4095, null, 36))
    }

    @Test
    fun aPixel9UsesTheRangeOfAndroidsOwnSlider() {
        // Pixel 9 Pro (issue #1970): the constants say 10..255, Android's
        // slider runs from 1 to 156 and a write above 156 is put back.
        val pro = BrightnessScale.known("Google", "Pixel 9 Pro")
        assertEquals(BrightnessScale(1, 156), pro)
        assertEquals(1, pro!!.toRaw(0.0))
        assertEquals(79, pro.toRaw(0.5))
        assertEquals(156, pro.toRaw(1.0))
        assertEquals(
            BrightnessScale(1, 156), BrightnessScale.known("google", "Pixel 9 Pro XL"),
        )
        // The sunlight boost of the Pixel 9 starts higher, at 0.67.
        assertEquals(BrightnessScale(1, 171), BrightnessScale.known("Google", "Pixel 9"))
    }

    @Test
    fun aPixel9InSunlightReadsAsFull() {
        // Android's adaptive brightness stores up to 255 in sunlight.
        val pro = BrightnessScale.known("Google", "Pixel 9 Pro")!!
        assertEquals(1.0, pro.toLevel(255))
        assertEquals(1.0, pro.toLevel(156))
        assertEquals(0.0, pro.toLevel(1))
    }

    @Test
    fun otherDevicesHaveNoKnownScale() {
        assertNull(BrightnessScale.known("Google", "Pixel 8 Pro"))
        assertNull(BrightnessScale.known("Google", "Pixel 9a"))
        assertNull(BrightnessScale.known("Google", "Pixel 9 Pro Fold"))
        assertNull(BrightnessScale.known("samsung", "SM-X700"))
        assertNull(BrightnessScale.known("Xiaomi", "Pixel 9 Pro"))
        assertNull(BrightnessScale.known(null, null))
    }
}
