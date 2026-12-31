package me.jxl.kiosk_satellite.plugins

import android.app.AppOpsManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.graphics.Rect
import android.hardware.display.DisplayManager
import android.hardware.input.InputManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.DisplayMetrics
import android.util.Log
import android.view.Display
import android.view.Gravity
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.FrameLayout
import android.window.OnBackInvokedCallback
import android.window.OnBackInvokedDispatcher
import me.jxl.kiosk.plugins.OverlayFactory
import me.jxl.kiosk_satellite.ActivityState
import me.jxl.kiosk_satellite.overlayWindowType

/**
 * Plugin overlays over other apps (showSystemOverlay). Each one is a window
 * of its own with the draw-over-apps grant, so it needs neither the kiosk's
 * Activity nor Flutter's view of it. That is what lets a plugin show again
 * after Android restarted only the service.
 *
 * These windows sit above the whole Activity, so nothing the kiosk draws can
 * cover them: not the screensaver, the PIN pad or the lockdown shield's Flutter
 * half. They hide while the kiosk is in front and while Lockdown Mode is on.
 * A hidden overlay keeps its view, so a dashboard in it need not load again.
 *
 * Everything runs on the main thread but [state] and [setLook].
 */
internal class PluginSystemOverlayWindows(
    context: Context,
    private val look: PluginOverlayViews,
    private val headless: Boolean,
    /** A plugin threw from its view code. */
    private val failed: (id: String, token: String, error: Throwable) -> Unit,
    /** Back or a touch outside asks to close an overlay. */
    private val closed: (id: String, token: String, key: String, generation: Int) -> Unit,
    /** [state] changed. */
    private val changed: (Map<String, Any>) -> Unit,
) {
    private companion object { const val TAG = "PluginSystemOverlays" }

    private val app: Context = context.applicationContext ?: context
    private val main = Handler(Looper.getMainLooper())
    private val touchscreen = app.packageManager.hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)

    private class Wanted(val id: String, val entries: List<PluginOverlays.Entry<OverlayFactory>>)

    private inner class Shown(
        val id: String,
        val token: String,
        val entry: PluginOverlays.Entry<OverlayFactory>,
        val root: Root,
        /** The context the plugin's view was built with. */
        val context: Context,
        val content: View,
    )

    private val wanted = LinkedHashMap<String, Wanted>()
    private val shown = LinkedHashMap<String, Shown>()
    private var watching = false
    private var reported: String? = null

    @Volatile private var mode = "light"
    @Volatile private var light: Map<*, *>? = null
    @Volatile private var dark: Map<*, *>? = null
    @Volatile private var scale = 1f
    @Volatile private var locked = false

    /** The palette and scale the live views were drawn with. */
    private var drawnTheme: Map<*, *>? = null
    private var drawnScale = 1f

    /**
     * Dart's theme choice with both palettes, the UI scale and whether
     * Lockdown Mode is on. It arrives before the first plugin starts and
     * after each change, with or without a screen for Flutter to draw on.
     */
    fun setLook(args: Map<String, Any?>) {
        mode = args["mode"] as? String ?: "light"
        light = args["light"] as? Map<*, *>
        dark = args["dark"] as? Map<*, *>
        scale = (args["scale"] as? Number)?.toFloat()?.takeIf { it > 0f } ?: 1f
        locked = args["locked"] == true
        main.post { apply() }
    }

    /** Whether system overlays can show right now, and why not. Any thread. */
    fun state(): Map<String, Any> = systemOverlayBlock(headless, granted(), locked, ActivityState.inFront)
        .let { mapOf("available" to (it == null), "reason" to (it ?: "")) }

    /** One session's overlays, bottom first. An empty list ends the session's windows. */
    fun update(id: String, token: String, entries: List<PluginOverlays.Entry<OverlayFactory>>) {
        if (entries.isEmpty()) wanted.remove(token) else wanted[token] = Wanted(id, entries)
        apply()
    }

    private fun granted() = Settings.canDrawOverlays(app)

    /** The first plugin that declares overlay.system starts. Nothing is watched before that. */
    fun start() {
        if (watching || headless) return
        watching = true
        ActivityState.onChange = { apply() }
        try {
            app.getSystemService(AppOpsManager::class.java).startWatchingMode(
                AppOpsManager.OPSTR_SYSTEM_ALERT_WINDOW, app.packageName,
            ) { _, _ -> main.post { apply() } }
        } catch (error: Exception) {
            // The next change of the kiosk's own state looks again.
            Log.w(TAG, "Cannot watch the overlay grant: $error")
        }
        apply()
    }

    private fun theme(): Map<*, *>? {
        val night = app.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        return if (mode == "dark" || (mode == "system" && night)) dark else light
    }

    private fun apply() {
        if (!watching) return
        val block = systemOverlayBlock(headless, granted(), locked, ActivityState.inFront)
        if (reported != (block ?: "")) {
            val first = reported == null
            reported = block ?: ""
            // The plugin reads the state it starts with.
            if (!first) changed(mapOf("available" to (block == null), "reason" to (block ?: "")))
        }

        val live = LinkedHashMap<String, Pair<String, PluginOverlays.Entry<OverlayFactory>>>()
        for ((token, session) in wanted) for (entry in session.entries) live["$token/${entry.key}@${entry.generation}"] = session.id to entry
        for ((name, window) in shown.toList()) {
            if (name in live) continue
            shown.remove(name)
            // A session that ended takes its overlays with it at once.
            remove(window, fade = window.token in wanted && window.entry.spec.exit != PluginOverlays.NONE)
        }
        val palette = theme()
        val factor = scale
        if (factor != drawnScale) {
            // The density is fixed when a view is built.
            shown.values.toList().forEach { remove(it, fade = false) }
            shown.clear()
        } else if (palette != drawnTheme) {
            for (window in shown.values.toList()) {
                guard(window.id, window.token) { window.entry.factory.onThemeChanged(window.content, look.theme(window.context, palette)) }
            }
        }
        drawnScale = factor
        drawnTheme = palette

        for (window in shown.values) window.root.visibility = if (block == null) View.VISIBLE else View.GONE
        if (block != null) return
        for ((name, overlay) in live) {
            if (name in shown) continue
            val (id, entry) = overlay
            add(id, name.substringBefore('/'), entry, palette, factor)?.let { shown[name] = it }
        }
    }

    private fun add(id: String, token: String, entry: PluginOverlays.Entry<OverlayFactory>, palette: Map<*, *>?, factor: Float): Shown? {
        val base = windowContext()
        val context = look.themed(base, palette, factor)
        var built: View? = null
        guard(id, token) {
            built = entry.factory.create(context, look.theme(context, palette)) ?: throw IllegalStateException("Overlay factory returned no view")
        }
        val content = built ?: return null
        val spec = entry.spec
        val root = Root(context, base, entry) { closed(id, token, entry.key, entry.generation) }
        val window = Shown(id, token, entry, root, context, content)
        try {
            root.addView(content, FrameLayout.LayoutParams(
                if (spec.width == PluginOverlays.WRAP) FrameLayout.LayoutParams.WRAP_CONTENT else FrameLayout.LayoutParams.MATCH_PARENT,
                if (spec.height == PluginOverlays.WRAP) FrameLayout.LayoutParams.WRAP_CONTENT else FrameLayout.LayoutParams.MATCH_PARENT,
            ))
            root.attach()
        } catch (error: IllegalStateException) {
            // The view already sits in another window. That is the plugin's mistake.
            guard(id, token) { throw error }
            guard(id, token) { entry.factory.onDestroy(content) }
            return null
        } catch (error: Exception) {
            // The grant went away a moment ago. The next change tries again.
            Log.w(TAG, "Overlay ${entry.key} of $id refused: $error")
            guard(id, token) { entry.factory.onDestroy(content) }
            return null
        }
        return window
    }

    private fun remove(window: Shown, fade: Boolean) {
        val end = Runnable {
            window.root.detach()
            guard(window.id, window.token) {
                window.root.removeAllViews()
                window.entry.factory.onDestroy(window.content)
            }
        }
        if (!fade || window.root.visibility != View.VISIBLE) { end.run(); return }
        window.root.leaving = true
        window.root.animate().alpha(0f).setDuration(window.entry.spec.duration.toLong()).withEndAction(end).start()
    }

    private fun guard(id: String, token: String, action: () -> Unit) {
        try { action() } catch (error: Throwable) {
            Log.w(TAG, "Plugin $id system overlay failed", error)
            failed(id, token, error)
        }
    }

    private fun display(): Display = app.getSystemService(DisplayManager::class.java).getDisplay(Display.DEFAULT_DISPLAY)

    /** From Android 11 a window context has the display's own metrics. The app's can follow the kiosk's Activity. */
    private fun windowContext(): Context =
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) app
        else app.createDisplayContext(display()).createWindowContext(overlayWindowType(), null)

    /** The window's view: it sizes the plugin's view and hears Back and touches outside. */
    private inner class Root(
        context: Context,
        private val base: Context,
        private val entry: PluginOverlays.Entry<OverlayFactory>,
        private val close: () -> Unit,
    ) : FrameLayout(context) {
        private val windows = base.getSystemService(WindowManager::class.java)
        private val spec = entry.spec
        var leaving = false
        private var asked = false
        private var limit = Rect()
        private var back: Any? = null

        private val params = WindowManager.LayoutParams(
            0, 0, overlayWindowType(),
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED or
                (if (spec.focusable) 0 else WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE) or
                (if (spec.touchable) 0 else WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE) or
                (if (spec.closeOnOutsideTouch) WindowManager.LayoutParams.FLAG_WATCH_OUTSIDE_TOUCH else 0),
            PixelFormat.TRANSLUCENT,
        ).apply {
            title = "Kiosk Satellite plugin overlay: ${entry.key}"
            // Android 12 drops a touch that would pass through a window more solid than this.
            if (!spec.touchable && touchscreen && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                app.getSystemService(InputManager::class.java)?.let { alpha = it.maximumObscuringOpacityForTouch }
            }
        }

        init {
            // Without a touchscreen Android focuses a view in any window and draws a gray box over it,
            // even in a window that never gets a key.
            if (!spec.focusable) descendantFocusability = FOCUS_BLOCK_DESCENDANTS
        }

        fun attach() {
            place()
            if (spec.enter != PluginOverlays.NONE) alpha = 0f
            windows.addView(this, params)
            if (spec.enter != PluginOverlays.NONE) animate().alpha(1f).setDuration(spec.duration.toLong()).start()
        }

        fun detach() {
            animate().cancel()
            try { windows.removeViewImmediate(this) } catch (_: Exception) { }
        }

        private fun place() {
            val area = area()
            val density = resources.displayMetrics.density
            val box = systemOverlayBox(spec, area.width(), area.height(), density)
            limit = Rect(0, 0, box.maxWidth, box.maxHeight)
            params.width = box.width
            params.height = box.height
            params.gravity = box.gravity
            params.x = box.x
            params.y = box.y
        }

        /** The display less the system bars it shows, where Android lays the window out. */
        @Suppress("DEPRECATION")
        private fun area(): Rect {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val metrics = windows.maximumWindowMetrics
                val bars = metrics.windowInsets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
                return Rect(0, 0, metrics.bounds.width() - bars.left - bars.right, metrics.bounds.height() - bars.top - bars.bottom)
            }
            val metrics = DisplayMetrics().also(display()::getMetrics)
            return Rect(0, 0, metrics.widthPixels, metrics.heightPixels)
        }

        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) = super.onMeasure(
            within(widthMeasureSpec, spec.width, limit.width()),
            within(heightMeasureSpec, spec.height, limit.height()),
        )

        /** A wrapped side stops at the insets. */
        private fun within(measure: Int, side: Int, most: Int): Int =
            if (side != PluginOverlays.WRAP || MeasureSpec.getMode(measure) == MeasureSpec.EXACTLY) measure
            else MeasureSpec.makeMeasureSpec(
                if (MeasureSpec.getMode(measure) == MeasureSpec.UNSPECIFIED) most else minOf(most, MeasureSpec.getSize(measure)),
                MeasureSpec.AT_MOST,
            )

        override fun onConfigurationChanged(newConfig: Configuration?) {
            super.onConfigurationChanged(newConfig)
            place()
            if (isAttachedToWindow) try { windows.updateViewLayout(this, params) } catch (_: Exception) { }
            // The system theme may have turned dark.
            main.post { apply() }
        }

        override fun dispatchTouchEvent(event: MotionEvent): Boolean {
            if (event.actionMasked == MotionEvent.ACTION_OUTSIDE) {
                if (spec.closeOnOutsideTouch) ask()
                return true
            }
            return leaving || super.dispatchTouchEvent(event)
        }

        /**
         * Android 13 and newer can hand Back to a callback instead of sending its key. The key goes through the
         * same path then, so the plugin's view still sees it first.
         */
        override fun onAttachedToWindow() {
            super.onAttachedToWindow()
            if (!spec.focusable || Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
            val callback = OnBackInvokedCallback {
                dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_BACK))
                dispatchKeyEvent(KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_BACK))
            }
            findOnBackInvokedDispatcher()?.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, callback)
            back = callback
        }

        override fun onDetachedFromWindow() {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                (back as? OnBackInvokedCallback)?.let { findOnBackInvokedDispatcher()?.unregisterOnBackInvokedCallback(it) }
            }
            back = null
            super.onDetachedFromWindow()
        }

        override fun dispatchKeyEvent(event: KeyEvent): Boolean {
            if (leaving) return true
            // The plugin's view goes first, for a Back that belongs to a page in it.
            if (super.dispatchKeyEvent(event)) return true
            if (event.keyCode != KeyEvent.KEYCODE_BACK || !spec.closeOnBack) return false
            if (event.action == KeyEvent.ACTION_UP && !event.isCanceled) ask()
            return true
        }

        /** Once: the plugin hears one close however many touches land before it is gone. */
        private fun ask() {
            if (asked || leaving) return
            asked = true
            close()
        }
    }
}

/** Why no system overlay can show right now, or null when they can. */
internal fun systemOverlayBlock(headless: Boolean, granted: Boolean, locked: Boolean, inFront: Boolean): String? = when {
    headless -> "no_screen"
    !granted -> "permission"
    locked -> "lockdown"
    inFront -> "foreground"
    else -> null
}

/** A system overlay's window: sizes and distances in pixels, measured from the edges [gravity] names. */
internal data class SystemOverlayBox(
    val width: Int,
    val height: Int,
    val gravity: Int,
    val x: Int,
    val y: Int,
    /** The most room a wrapped side has. */
    val maxWidth: Int,
    val maxHeight: Int,
)

/** Turn an overlay's dp placement into a window on an area of [areaWidth] by [areaHeight] pixels. */
internal fun systemOverlayBox(spec: PluginOverlays.Placement, areaWidth: Int, areaHeight: Int, density: Float): SystemOverlayBox {
    fun px(dp: Int) = Math.round(dp * density)
    val (left, top, right, bottom) = spec.insets.map(::px)
    val maxWidth = (areaWidth - left - right).coerceAtLeast(1)
    val maxHeight = (areaHeight - top - bottom).coerceAtLeast(1)
    // A side with no inset follows the area, such as when a system bar goes away.
    fun side(value: Int, most: Int, area: Int) = when (value) {
        PluginOverlays.WRAP -> WindowManager.LayoutParams.WRAP_CONTENT
        PluginOverlays.FILL -> if (most == area) WindowManager.LayoutParams.MATCH_PARENT else most
        else -> px(value).coerceAtMost(most)
    }
    val atLeft = spec.anchor.endsWith("left")
    val atRight = spec.anchor.endsWith("right")
    val atTop = spec.anchor.startsWith("top")
    val atBottom = spec.anchor.startsWith("bottom")
    val dx = px(spec.offsetX)
    val dy = px(spec.offsetY)
    return SystemOverlayBox(
        width = side(spec.width, maxWidth, areaWidth),
        height = side(spec.height, maxHeight, areaHeight),
        gravity = (if (atLeft) Gravity.LEFT else if (atRight) Gravity.RIGHT else Gravity.CENTER_HORIZONTAL) or
            (if (atTop) Gravity.TOP else if (atBottom) Gravity.BOTTOM else Gravity.CENTER_VERTICAL),
        x = if (atLeft) left + dx else if (atRight) right - dx else (left - right) / 2 + dx,
        y = if (atTop) top + dy else if (atBottom) bottom - dy else (top - bottom) / 2 + dy,
        maxWidth = maxWidth,
        maxHeight = maxHeight,
    )
}
