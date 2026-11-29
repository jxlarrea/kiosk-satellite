package me.jxl.kiosk_satellite

import android.content.Context
import android.util.Log

/**
 * Lets a custom ROM put Kiosk Satellite on the legacy renderers from the
 * first start (issue #1646).
 *
 * Some GPUs run Impeller's OpenGL ES backend at half the frame rate of Skia
 * without ever crashing (the Adreno 506 in the Lenovo ThinkSmart View on
 * Mesa freedreno), so [RendererGuard]'s crash net never trips and the whole
 * onboarding runs on the slow renderer. A ROM that knows its GPU sets
 * `ro.kiosk_satellite.legacy_renderer=1` and both `render.disable_impeller`
 * and `render.legacy_webview` are turned on before the engine exists.
 *
 * It applies once per install, the way [WebViewCompositingGuard]'s probe
 * does, so both settings UIs show what the device runs and a person can
 * still turn either one off. Clearing the app's data applies it again.
 */
object RomRenderer {
    private const val TAG = "RomRenderer"
    const val PROPERTY = "ro.kiosk_satellite.legacy_renderer"

    private const val PREFS = "FlutterSharedPreferences"
    private const val DISABLE_IMPELLER = "flutter.ks.render.disable_impeller"
    private const val DISABLED_BY = "flutter.ks.render.disabled_by"
    private const val LEGACY_WEBVIEW = "flutter.ks.render.legacy_webview"
    private const val APPLIED = "flutter.ks.render.rom_legacy_applied"

    fun requested(property: (String) -> String): Boolean = property(PROPERTY) == "1"

    /** Call before [RendererGuard.engineArgs] reads the setting. */
    fun apply(context: Context, property: (String) -> String = Headless::property) {
        if (!requested(property)) return
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (prefs.getBoolean(APPLIED, false)) return
        // commit(), not apply(): the engine reads these a moment from now.
        prefs.edit()
            .putBoolean(DISABLE_IMPELLER, true)
            .putString(DISABLED_BY, "rom")
            .putBoolean(LEGACY_WEBVIEW, true)
            .putBoolean(APPLIED, true)
            .commit()
        Log.i(TAG, "$PROPERTY is set; using the legacy renderers")
    }
}
