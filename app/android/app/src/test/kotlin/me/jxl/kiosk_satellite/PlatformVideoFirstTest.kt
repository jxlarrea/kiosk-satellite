package me.jxl.kiosk_satellite

import android.os.Build
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class PlatformVideoFirstTest {
    @Test
    fun defaultsToTextureOnStandardArmDevices() {
        // Galaxy Tab S8 (Snapdragon) and Echo Show 5/8 (MediaTek).
        assertNull(
            pickPlatformVideoFirstReason(
                sdkInt = Build.VERSION_CODES.TIRAMISU,
                socManufacturer = "QTI",
                socModel = "SM8450",
                manufacturer = "samsung",
                model = "SM-X700",
                supportedAbis = arrayOf("arm64-v8a", "armeabi-v7a"),
            ),
        )
        assertNull(
            pickPlatformVideoFirstReason(
                sdkInt = Build.VERSION_CODES.R,
                manufacturer = "Amazon",
                model = "AEOCH",
                supportedAbis = arrayOf("armeabi-v7a", "armeabi"),
            ),
        )
    }

    @Test
    fun usesPlatformViewOnX86AndX86_64Targets() {
        // Issue #2242: Mesa and VA-API tiled NV12 output on x86_64/x86 builds.
        assertEquals(
            "x86_64",
            pickPlatformVideoFirstReason(
                sdkInt = Build.VERSION_CODES.TIRAMISU,
                manufacturer = "Generic",
                model = "PC",
                supportedAbis = arrayOf("x86_64", "x86"),
            ),
        )
        assertEquals(
            "x86",
            pickPlatformVideoFirstReason(
                sdkInt = Build.VERSION_CODES.Q,
                manufacturer = "Generic",
                model = "x86",
                supportedAbis = arrayOf("x86"),
            ),
        )
        // x86 hosts with ARM translation layers still list x86_64/x86 in SUPPORTED_ABIS.
        assertEquals(
            "x86_64",
            pickPlatformVideoFirstReason(
                sdkInt = Build.VERSION_CODES.TIRAMISU,
                supportedAbis = arrayOf("x86_64", "x86", "arm64-v8a", "armeabi-v7a"),
            ),
        )
    }

    @Test
    fun preservesExynosPixelRomAndDebugOverrides() {
        assertEquals(
            "forced",
            pickPlatformVideoFirstReason(
                forced = true,
                supportedAbis = arrayOf("arm64-v8a"),
            ),
        )
        assertEquals(
            "ROM profile",
            pickPlatformVideoFirstReason(
                romForced = true,
                supportedAbis = arrayOf("arm64-v8a"),
            ),
        )
        assertEquals(
            "Exynos s5e8835",
            pickPlatformVideoFirstReason(
                sdkInt = Build.VERSION_CODES.S,
                socManufacturer = "Samsung",
                socModel = "s5e8835",
                manufacturer = "samsung",
                model = "SM-X510",
                supportedAbis = arrayOf("arm64-v8a"),
            ),
        )
        // Exynos check applies on Android 12 (API 31) and newer.
        assertNull(
            pickPlatformVideoFirstReason(
                sdkInt = Build.VERSION_CODES.R,
                socManufacturer = "Samsung",
                socModel = "exynos9611",
                manufacturer = "samsung",
                model = "SM-P610",
                supportedAbis = arrayOf("arm64-v8a"),
            ),
        )
        assertEquals(
            "Pixel Tablet",
            pickPlatformVideoFirstReason(
                sdkInt = Build.VERSION_CODES.UPSIDE_DOWN_CAKE,
                socManufacturer = "Google",
                manufacturer = "Google",
                model = "Pixel Tablet",
                supportedAbis = arrayOf("arm64-v8a"),
            ),
        )
    }
}
