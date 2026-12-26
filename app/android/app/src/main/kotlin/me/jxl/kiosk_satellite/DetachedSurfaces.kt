package me.jxl.kiosk_satellite

import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.SurfaceControl
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import io.flutter.embedding.android.FlutterView

/**
 * Takes the layer of a removed platform view off the screen when Android 11
 * leaves it there (issue #2163).
 *
 * On Android 11 a removed SurfaceView does not remove its layer itself. It
 * leaves that to a callback from the render thread on a later frame, which
 * holds the callback only weakly. Flutter drops a platform view right after
 * removing it, so a garbage collection before that frame takes the callback
 * too and the last video frame stays on screen, over everything Flutter
 * draws, until the window is gone. So a removed view stays referenced here
 * for a moment, and a layer it still has after that is removed.
 */
class DetachedSurfaces : ViewGroup.OnHierarchyChangeListener, View.OnAttachStateChangeListener {
    private val handler = Handler(Looper.getMainLooper())

    fun watch(flutter: FlutterView) {
        if (Build.VERSION.SDK_INT != Build.VERSION_CODES.R) return
        flutter.setOnHierarchyChangeListener(this)
    }

    // Flutter puts the platform view into its wrapper before it adds the
    // wrapper to the FlutterView, so the SurfaceView is in there already.
    override fun onChildViewAdded(parent: View, child: View) = track(child)

    override fun onChildViewRemoved(parent: View, child: View) {}

    private fun track(view: View) {
        if (view is SurfaceView) {
            view.removeOnAttachStateChangeListener(this)
            view.addOnAttachStateChangeListener(this)
        } else if (view is ViewGroup) {
            for (i in 0 until view.childCount) track(view.getChildAt(i))
        }
    }

    override fun onViewAttachedToWindow(view: View) {}

    override fun onViewDetachedFromWindow(view: View) {
        // The pending message is what keeps the view referenced.
        handler.postDelayed({ sweep(view as SurfaceView) }, SWEEP_MS)
    }

    private fun sweep(view: SurfaceView) {
        if (view.isAttachedToWindow) return
        // Android clears this once it has removed the layer.
        val layer = view.surfaceControl?.takeIf { it.isValid } ?: return
        Log.w("DetachedSurfaces", "removed a layer left behind by ${view.javaClass.simpleName}")
        SurfaceControl.Transaction().reparent(layer, null).apply()
    }

    private companion object {
        /** Far longer than a frame, even on a kiosk that is catching up. */
        const val SWEEP_MS = 1_000L
    }
}
