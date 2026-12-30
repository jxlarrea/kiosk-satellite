package me.jxl.kiosk_satellite.plugins

import android.content.Context
import android.content.res.AssetManager
import android.content.res.Configuration
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.ContextThemeWrapper
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.AbsSeekBar
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.HorizontalScrollView
import io.flutter.FlutterInjector
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.util.Collections
import java.util.LinkedHashMap
import java.util.WeakHashMap
import me.jxl.kiosk.plugins.KsTheme
import me.jxl.kiosk.plugins.KsViewContext
import me.jxl.kiosk.plugins.KsViewHeader
import me.jxl.kiosk.plugins.PluginViewFactory

/**
 * Hosts native Android plugin views inside Kiosk Satellite's shared view shell.
 * Inspects touched child views on ACTION_DOWN so scrollable lists, sliders and claimed
 * drag controls keep their touches while unclaimed drags drive Compass navigation.
 */
internal class PluginViewHost(
    assets: AssetManager,
    private val lookup: (id: String, session: String, key: String, generation: Int) -> PluginViewFactory?,
    private val failed: (id: String, session: String, error: Throwable) -> Unit,
    private val onHeader: (Map<String, Any?>) -> Unit,
    private val onClose: (Map<String, Any?>) -> Unit,
    private val onTouchHint: (Map<String, Any>) -> Unit,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    companion object {
        const val VIEW_TYPE = "kiosk_satellite/plugin_view"
        private const val TAG = "PluginViewHost"
    }

    private val main = Handler(Looper.getMainLooper())
    private val fonts = PluginFonts(assets)
    private val icons = MdiPaths { letter ->
        val asset = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset("assets/mdi/$letter.json")
        assets.open(asset).bufferedReader().use { it.readText() }
    }
    private val live = mutableListOf<Hosted>()

    private inner class ViewContextImpl(
        private val pluginId: String,
        private val session: String,
        private val viewKey: String,
        private val generation: Int,
        @Volatile var currentLayout: String,
        private val fullBleed: Boolean,
        @Volatile var currentHeaderInsetDp: Int,
        @Volatile var currentTab: String,
        @Volatile var currentUser: Map<String, Any?>,
        @Volatile var currentArgs: List<String>,
    ) : KsViewContext {
        @Volatile var disposed = false
        val claims: MutableMap<View, Pair<Boolean, Boolean>> = Collections.synchronizedMap(WeakHashMap())

        override fun key(): String = viewKey
        override fun layoutClass(): String = currentLayout
        override fun isFullBleed(): Boolean = fullBleed
        override fun headerInsetDp(): Int = currentHeaderInsetDp
        override fun activeTab(): String = currentTab
        override fun activeUser(): Map<String, Any?> = currentUser
        override fun args(): List<String> = currentArgs

        override fun setHeader(header: KsViewHeader?) {
            val validated = PluginViews.validateHeader(requireNotNull(header) { "Missing view header" })
            (validated["activeTab"] as? String)?.let { currentTab = it }
            main.post {
                if (disposed) return@post
                onHeader(mapOf(
                    "id" to pluginId,
                    "session" to session,
                    "key" to viewKey,
                    "generation" to generation,
                    "header" to validated,
                ))
            }
        }

        override fun claimTouch(view: View?, horizontal: Boolean, vertical: Boolean) {
            val target = requireNotNull(view) { "Missing claimed view" }
            if (!horizontal && !vertical) {
                claims.remove(target)
            } else {
                claims[target] = horizontal to vertical
            }
        }

        override fun close() {
            main.post {
                if (disposed) return@post
                onClose(mapOf(
                    "id" to pluginId,
                    "session" to session,
                    "key" to viewKey,
                    "generation" to generation,
                ))
            }
        }
    }

    private inner class Hosted(
        val id: String,
        val session: String,
        val key: String,
        val generation: Int,
        val factory: PluginViewFactory,
        val frame: ViewHostFrame,
        val context: Context,
        val viewContext: ViewContextImpl,
        var themeArgs: Map<*, *>?,
    ) : PlatformView {
        var content: View? = null

        override fun getView(): View = frame

        override fun dispose() {
            viewContext.disposed = true
            live.remove(this)
            val built = content ?: return
            content = null
            guard(this) { frame.removeAllViews() }
            guard(this) {
                factory.onHide(built)
                factory.onDestroy(built)
            }
        }
    }

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *> ?: emptyMap<Any, Any>()
        val id = params["id"] as? String ?: ""
        val session = params["session"] as? String ?: ""
        val key = params["key"] as? String ?: ""
        val generation = (params["generation"] as? Number)?.toInt() ?: -1
        val themeArgs = params["theme"] as? Map<*, *>
        val scale = (params["scale"] as? Number)?.toFloat()?.takeIf { it > 0f } ?: 1f
        val layoutClass = (params["layoutClass"] as? String)?.takeIf { it in setOf("roomy", "short", "narrow") } ?: "roomy"
        val fullBleed = params["fullBleed"] == true
        val headerInsetDp = (params["headerInsetDp"] as? Number)?.toInt()?.coerceAtLeast(0) ?: 0
        val activeTab = params["activeTab"] as? String ?: ""
        val user = copyUserMap(params["user"] as? Map<*, *>)
        val linkArgs = copyStringList(params["args"] as? List<*>)

        val viewContext = ViewContextImpl(
            pluginId = id,
            session = session,
            viewKey = key,
            generation = generation,
            currentLayout = layoutClass,
            fullBleed = fullBleed,
            currentHeaderInsetDp = headerInsetDp,
            currentTab = activeTab,
            currentUser = user,
            currentArgs = linkArgs,
        )
        val frame = ViewHostFrame(context, viewContext.claims, onTouchHint)
        val factory = lookup(id, session, key, generation)
            ?: return object : PlatformView {
                override fun getView(): View = frame
                override fun dispose() { viewContext.disposed = true }
            }
        val dark = themeArgs?.get("dark") as? Boolean ?: true
        val themed = ContextThemeWrapper(
            context,
            if (dark) android.R.style.Theme_DeviceDefault_NoActionBar
            else android.R.style.Theme_DeviceDefault_Light_NoActionBar,
        )
        if (scale != 1f) {
            themed.applyOverrideConfiguration(Configuration().apply {
                densityDpi = Math.round(context.resources.configuration.densityDpi * scale)
            })
        }
        val hosted = Hosted(id, session, key, generation, factory, frame, themed, viewContext, themeArgs)
        live.add(hosted)
        val ksTheme = buildTheme(themed, themeArgs)
        guard(hosted) {
            val view = factory.create(themed, ksTheme, viewContext)
                ?: throw IllegalStateException("Plugin view factory returned no view")
            hosted.content = view
            frame.addView(
                view,
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT,
                ),
            )
            factory.onShow(view, viewContext.args())
        }
        return hosted
    }

    fun setTheme(args: Map<*, *>) {
        for (hosted in live.toList()) {
            if (hosted.themeArgs == args) continue
            hosted.themeArgs = args
            val view = hosted.content ?: continue
            val ksTheme = buildTheme(hosted.context, args)
            guard(hosted) { hosted.factory.onThemeChanged(view, ksTheme) }
        }
    }

    fun updateContext(args: Map<*, *>) {
        val hosted = findHosted(args) ?: return
        val view = hosted.content ?: return
        val vc = hosted.viewContext
        val nextLayout = (args["layoutClass"] as? String)?.takeIf { it in setOf("roomy", "short", "narrow") }
        val nextInset = (args["headerInsetDp"] as? Number)?.toInt()?.coerceAtLeast(0)
        var layoutChanged = false
        if (nextLayout != null && nextLayout != vc.currentLayout) {
            vc.currentLayout = nextLayout
            layoutChanged = true
        }
        if (nextInset != null && nextInset != vc.currentHeaderInsetDp) {
            vc.currentHeaderInsetDp = nextInset
            layoutChanged = true
        }
        if (layoutChanged) {
            guard(hosted) { hosted.factory.onLayoutChanged(view, vc) }
        }
        if (args.containsKey("user")) {
            val nextUser = copyUserMap(args["user"] as? Map<*, *>)
            if (nextUser != vc.currentUser) {
                vc.currentUser = nextUser
                guard(hosted) { hosted.factory.onUserChanged(view, vc.activeUser()) }
            }
        }
        if (args["tabChanged"] == true) {
            val nextTab = args["activeTab"] as? String ?: ""
            if (nextTab != vc.currentTab) {
                vc.currentTab = nextTab
            }
            guard(hosted) { hosted.factory.onTabSelected(view, vc.currentTab) }
        }
        if (args["reshow"] == true) {
            vc.currentArgs = copyStringList(args["args"] as? List<*>)
            guard(hosted) { hosted.factory.onShow(view, vc.args()) }
        }
    }

    fun triggerAction(args: Map<*, *>) {
        val hosted = findHosted(args) ?: return
        val view = hosted.content ?: return
        val actionId = args["action"] as? String ?: return
        guard(hosted) { hosted.factory.onAction(view, actionId) }
    }

    fun triggerBack(args: Map<*, *>): Boolean {
        val hosted = findHosted(args) ?: return false
        val view = hosted.content ?: return false
        var handled = false
        guard(hosted) { handled = hosted.factory.onBack(view) }
        return handled
    }

    private fun findHosted(args: Map<*, *>): Hosted? {
        val id = args["id"] as? String ?: return null
        val session = args["session"] as? String ?: return null
        val key = args["key"] as? String ?: return null
        val generation = (args["generation"] as? Number)?.toInt()
        return live.lastOrNull {
            it.id == id && it.session == session && it.key == key &&
                (generation == null || it.generation == generation)
        }
    }

    private fun guard(hosted: Hosted, action: () -> Unit) {
        try {
            action()
        } catch (error: Throwable) {
            Log.w(TAG, "Plugin ${hosted.id} view ${hosted.key} failed", error)
            failed(hosted.id, hosted.session, error)
        }
    }

    private fun buildTheme(context: Context, args: Map<*, *>?): KsTheme {
        val colors = (args?.get("colors") as? Map<*, *>)?.entries
            ?.mapNotNull { (role, value) ->
                (role as? String)?.let { name -> (value as? Number)?.let { name to it.toInt() } }
            }
            ?.toMap() ?: emptyMap()
        return KsTheme(
            args?.get("dark") as? Boolean ?: true,
            context.resources.displayMetrics.density,
            colors,
            fonts,
            icons,
        )
    }

    private fun copyUserMap(raw: Map<*, *>?): Map<String, Any?> {
        if (raw == null) return Collections.emptyMap()
        val copy = LinkedHashMap<String, Any?>()
        for ((k, v) in raw) {
            if (k is String) copy[k] = v
        }
        return Collections.unmodifiableMap(copy)
    }

    private fun copyStringList(raw: List<*>?): List<String> {
        if (raw.isNullOrEmpty()) return Collections.emptyList()
        return Collections.unmodifiableList(raw.mapNotNull { it as? String })
    }

    private class ViewHostFrame(
        context: Context,
        private val claims: Map<View, Pair<Boolean, Boolean>>,
        private val onTouchHint: (Map<String, Any>) -> Unit,
    ) : FrameLayout(context) {
        override fun dispatchTouchEvent(ev: MotionEvent): Boolean {
            if (ev.actionMasked == MotionEvent.ACTION_DOWN) {
                onTouchHint(probeTouch(this, ev.x, ev.y, claims))
            }
            return super.dispatchTouchEvent(ev)
        }
    }
}

/**
 * Walks visible views hit at (x, y) from deepest child up to [root] and answers with the same
 * {h, v, top, bottom} flags that the dashboard WebView reports to Compass navigation.
 */
internal fun probeTouch(
    root: View,
    x: Float,
    y: Float,
    claims: Map<View, Pair<Boolean, Boolean>>,
): Map<String, Any> {
    val hit = ArrayList<View>(8)
    collectHitViews(root, x, y, hit)
    var h = false
    var v = false
    var top = true
    var bottom = true
    for (view in hit) {
        claims[view]?.let { (claimH, claimV) ->
            if (claimH) h = true
            if (claimV) {
                v = true
                top = false
                bottom = false
            }
        }
        if (!h && (view is AbsSeekBar || view is HorizontalScrollView || view is EditText ||
                view.javaClass.name.contains("ViewPager"))) {
            h = true
        }
        if (!h && (view.canScrollHorizontally(-1) || view.canScrollHorizontally(1))) {
            h = true
        }
        if (top && view.canScrollVertically(-1)) {
            top = false
        }
        if (bottom && view.canScrollVertically(1)) {
            bottom = false
        }
    }
    return mapOf("h" to h, "v" to v, "top" to top, "bottom" to bottom)
}

private fun collectHitViews(view: View, x: Float, y: Float, out: MutableList<View>) {
    if (view.visibility != View.VISIBLE || view.width <= 0 || view.height <= 0) return
    if (x < 0f || y < 0f || x >= view.width || y >= view.height) return
    if (view is ViewGroup) {
        val scrollX = view.scrollX.toFloat()
        val scrollY = view.scrollY.toFloat()
        for (i in view.childCount - 1 downTo 0) {
            val child = view.getChildAt(i) ?: continue
            if (child.visibility != View.VISIBLE) continue
            val childX = x + scrollX - child.left - child.translationX
            val childY = y + scrollY - child.top - child.translationY
            val before = out.size
            collectHitViews(child, childX, childY, out)
            if (out.size > before) {
                // Keep walking ancestors of the deepest hit branch.
                out.add(view)
                return
            }
        }
    }
    out.add(view)
}
