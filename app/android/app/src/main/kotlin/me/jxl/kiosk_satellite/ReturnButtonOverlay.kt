package me.jxl.kiosk_satellite

import android.annotation.SuppressLint
import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Rect
import android.graphics.drawable.GradientDrawable
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.DisplayMetrics
import android.util.Log
import android.view.Display
import android.view.Gravity
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.ImageView
import kotlin.math.hypot
import kotlin.math.roundToInt

/**
 * The App Launcher's return button (issue #2076): a round button with the
 * Kiosk Satellite mark over the app the kiosk opened, for devices with no
 * Home key and no gesture navigation. A tap reports back to Dart, which
 * brings the kiosk forward. A drag moves the button and the spot is kept for
 * the next app.
 *
 * It rides the same draw-over-apps grant as [TouchWatchOverlay]. An app that
 * hides overlays with setHideOverlayWindows hides it too.
 *
 * The window spans the whole display's coordinates and the spot is stored
 * as a fraction of the room the button has, so a rotation or a display of
 * another size puts it in the matching place and never off screen.
 */
object ReturnButtonOverlay {
    private const val TAG = "ReturnButtonOverlay"
    private const val PREFS = "return_button"
    private const val SIZE_DP = 52f
    private const val MARGIN_DP = 8f

    /** On the right edge, clear of the corners where apps have buttons. */
    private const val DEFAULT_X = 1f
    private const val DEFAULT_Y = 0.7f

    /** How long the button stays at full strength after it was touched. */
    private const val DIM_AFTER_MS = 4000L
    private const val DIM_ALPHA = 0.4f

    private val main = Handler(Looper.getMainLooper())
    private var button: ReturnButton? = null

    /** Add the button. True when it is up. Main thread only. */
    fun show(context: Context, onTap: () -> Unit): Boolean {
        if (button != null) return true
        return try {
            val added = ReturnButton(windowContext(context), onTap)
            added.attach()
            button = added
            true
        } catch (e: Exception) {
            // No grant, or one revoked a moment ago.
            Log.w(TAG, "return button refused: $e")
            false
        }
    }

    /** Main thread only. */
    fun hide() {
        val b = button ?: return
        button = null
        b.detach()
    }

    /** Window operations must run on the main thread. */
    fun post(block: () -> Unit) = main.post(block)

    /**
     * From Android 11 a window context reports the metrics of the display
     * as it is now. The application context can follow the kiosk Activity,
     * whose orientation may not be the other app's.
     */
    private fun windowContext(context: Context): Context {
        val app = context.applicationContext
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return app
        return app.createDisplayContext(defaultDisplay(app))
            .createWindowContext(overlayWindowType(), null)
    }

    private fun defaultDisplay(context: Context): Display =
        context.getSystemService(DisplayManager::class.java)
            .getDisplay(Display.DEFAULT_DISPLAY)

    @SuppressLint("ViewConstructor")
    private class ReturnButton(
        private val host: Context,
        private val onTap: () -> Unit,
    ) : ImageView(host) {
        private val windows = host.getSystemService(WindowManager::class.java)
        private val prefs = host.applicationContext
            .getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        private val density = host.resources.displayMetrics.density
        private val size = (SIZE_DP * density).roundToInt()
        private val slop = ViewConfiguration.get(host).scaledTouchSlop
        private val dim = Runnable {
            animate().alpha(DIM_ALPHA).setDuration(600).start()
        }

        private var area = Rect()
        private var dragging = false
        private var downX = 0f
        private var downY = 0f
        private var startX = 0
        private var startY = 0

        private val params = WindowManager.LayoutParams(
            size,
            size,
            overlayWindowType(),
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS or
                WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.LEFT
            title = "Kiosk Satellite return button"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                fitInsetsTypes = 0
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }

        init {
            setImageResource(R.drawable.ic_return_kiosk)
            scaleType = ScaleType.CENTER
            contentDescription = "Kiosk Satellite"
            // Dark with a light rim, so it shows over any app.
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(0xD91C1C1E.toInt())
                setStroke(density.roundToInt().coerceAtLeast(1), 0x59FFFFFF)
            }
            setColorFilter(Color.WHITE)
            setOnClickListener { onTap() }
        }

        fun attach() {
            place()
            alpha = 0f
            windows.addView(this, params)
            wake()
        }

        fun detach() {
            removeCallbacks(dim)
            animate().cancel()
            try {
                windows.removeViewImmediate(this)
            } catch (_: Exception) {
            }
        }

        /** Full strength now and dimmed again once left alone. */
        private fun wake() {
            removeCallbacks(dim)
            animate().alpha(1f).setDuration(150).start()
            postDelayed(dim, DIM_AFTER_MS)
        }

        /** Put the button at its stored spot on the display as it is now. */
        private fun place() {
            area = freeArea()
            params.x = returnButtonOffset(
                prefs.getFloat("x", DEFAULT_X), area.left, area.right, size)
            params.y = returnButtonOffset(
                prefs.getFloat("y", DEFAULT_Y), area.top, area.bottom, size)
        }

        private fun moveTo(x: Int, y: Int) {
            params.x = x.coerceIn(area.left, maxOf(area.left, area.right - size))
            params.y = y.coerceIn(area.top, maxOf(area.top, area.bottom - size))
            update()
        }

        private fun update() {
            if (!isAttachedToWindow) return
            try {
                windows.updateViewLayout(this, params)
            } catch (_: Exception) {
            }
        }

        private fun save() {
            prefs.edit()
                .putFloat("x", returnButtonFraction(
                    params.x, area.left, area.right, size))
                .putFloat("y", returnButtonFraction(
                    params.y, area.top, area.bottom, size))
                .apply()
        }

        /** The display less its system bars, its cutout and a margin. */
        @Suppress("DEPRECATION")
        private fun freeArea(): Rect {
            val free: Rect
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val metrics = windows.maximumWindowMetrics
                val insets = metrics.windowInsets.getInsetsIgnoringVisibility(
                    WindowInsets.Type.systemBars() or
                        WindowInsets.Type.displayCutout())
                free = Rect(
                    insets.left,
                    insets.top,
                    metrics.bounds.width() - insets.right,
                    metrics.bounds.height() - insets.bottom,
                )
            } else {
                val display = defaultDisplay(host)
                val real = DisplayMetrics().also(display::getRealMetrics)
                // The app area leaves out the navigation bar, which is the
                // difference between the two on the right or at the bottom.
                val app = DisplayMetrics().also(display::getMetrics)
                val res = host.resources
                val bar = res.getIdentifier(
                    "status_bar_height", "dimen", "android")
                free = Rect(
                    0,
                    if (bar != 0) res.getDimensionPixelSize(bar) else 0,
                    minOf(real.widthPixels, app.widthPixels),
                    minOf(real.heightPixels, app.heightPixels),
                )
            }
            val margin = (MARGIN_DP * density).roundToInt()
            free.inset(margin, margin)
            return free
        }

        override fun onConfigurationChanged(newConfig: Configuration?) {
            super.onConfigurationChanged(newConfig)
            // Rotated: the same spot on the display's new shape.
            dragging = false
            place()
            update()
        }

        override fun onLayout(
            changed: Boolean, left: Int, top: Int, right: Int, bottom: Int,
        ) {
            super.onLayout(changed, left, top, right, bottom)
            // At the screen's edge a drag would start Android's back
            // gesture instead.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                systemGestureExclusionRects =
                    listOf(Rect(0, 0, right - left, bottom - top))
            }
        }

        @SuppressLint("ClickableViewAccessibility") // performClick on a tap.
        override fun onTouchEvent(event: MotionEvent): Boolean {
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    wake()
                    removeCallbacks(dim)
                    dragging = false
                    downX = event.rawX
                    downY = event.rawY
                    startX = params.x
                    startY = params.y
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = event.rawX - downX
                    val dy = event.rawY - downY
                    if (!dragging && hypot(dx, dy) > slop) dragging = true
                    if (dragging) {
                        moveTo(startX + dx.roundToInt(), startY + dy.roundToInt())
                    }
                }
                MotionEvent.ACTION_UP -> {
                    if (dragging) save() else performClick()
                    dragging = false
                    wake()
                }
                MotionEvent.ACTION_CANCEL -> {
                    if (dragging) save()
                    dragging = false
                    wake()
                }
            }
            return true
        }
    }
}

/** Where a [size] px button at [fraction] of the way from [min] to [max] starts. */
internal fun returnButtonOffset(
    fraction: Float, min: Int, max: Int, size: Int,
): Int {
    val room = (max - size - min).coerceAtLeast(0)
    return min + (fraction.coerceIn(0f, 1f) * room).roundToInt()
}

/** The inverse of [returnButtonOffset], for storing where a drag ended. */
internal fun returnButtonFraction(
    offset: Int, min: Int, max: Int, size: Int,
): Float {
    val room = max - size - min
    if (room <= 0) return 0f
    return ((offset - min).toFloat() / room).coerceIn(0f, 1f)
}
