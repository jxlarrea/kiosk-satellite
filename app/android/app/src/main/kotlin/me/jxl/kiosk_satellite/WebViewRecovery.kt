package me.jxl.kiosk_satellite

import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import android.view.ViewGroup
import android.webkit.WebView
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Terminates a stuck renderer and releases its view after Flutter detaches it. */
class WebViewRecovery(private val engine: FlutterEngine) {
    private val handler = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(
        engine.dartExecutor.binaryMessenger, "kiosk_satellite/webview_recovery",
    )

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "prepare") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val id = call.argument<Int>("viewId")
            val root = id?.let { engine.platformViewsController.getPlatformViewById(it) }
            val view = root?.let { findWebView(it) }
            if (view != null) prepare(view)
            result.success(null)
        }
    }

    private fun findWebView(view: View): WebView? {
        if (view is WebView) return view
        if (view is ViewGroup) {
            for (i in 0 until view.childCount) {
                findWebView(view.getChildAt(i))?.let { return it }
            }
        }
        return null
    }

    private fun prepare(view: WebView) {
        // If the renderer exited before disposal began, the plugin may
        // receive neither a renderer callback nor a finished blank page.
        // Let Flutter dispose its channels before this fallback runs.
        view.addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
            override fun onViewAttachedToWindow(v: View) {}

            override fun onViewDetachedFromWindow(v: View) {
                view.removeOnAttachStateChangeListener(this)
                handler.post {
                    view.destroy()
                    Log.i("KSWebViewRecovery", "Destroyed detached failed WebView")
                }
            }
        })
        // A new WebView can share the old renderer. Terminate it before
        // creating the replacement even when Android sent no hang callback.
        if (WebViewFeature.isFeatureSupported(WebViewFeature.GET_WEB_VIEW_RENDERER) &&
            WebViewFeature.isFeatureSupported(WebViewFeature.WEB_VIEW_RENDERER_TERMINATE)) {
            val terminated = WebViewCompat.getWebViewRenderProcess(view)?.terminate() == true
            Log.w("KSWebViewRecovery", "Renderer termination requested: $terminated")
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }
}
