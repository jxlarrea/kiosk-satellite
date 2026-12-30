package me.jxl.kiosk_satellite.plugins

import android.content.Context
import android.graphics.Bitmap
import android.graphics.RectF
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import me.jxl.kiosk.plugins.AudioFrame
import me.jxl.kiosk.plugins.VisualizerFactory
import me.jxl.kiosk.plugins.VisualizerSpec
import me.jxl.kiosk.plugins.VisualizerStage
import me.jxl.kiosk.plugins.VisualizerTrack
import me.jxl.kiosk.plugins.VisualizerView
import me.jxl.kiosk_satellite.visualizer.PlaybackAudio

/**
 * Hosts plugin visualizers as Flutter platform views on Now Playing. Dart
 * says where things are and which song plays. The sound goes from
 * PlaybackAudio straight to the view, never through Dart. Everything here
 * runs on the main thread.
 */
internal class PluginVisualizerViews(
    private val look: PluginOverlayViews,
    private val lookup: (id: String, session: String, key: String, generation: Int) -> Source?,
    /** A plugin threw from its view code. KS disables it. */
    private val failed: (id: String, session: String, error: Throwable) -> Unit,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    companion object {
        const val VIEW_TYPE = "kiosk_satellite/plugin_visualizer"
        private const val TAG = "PluginVisualizerViews"

        private fun rect(value: Any?, scale: Float): RectF? {
            val sides = (value as? List<*>)?.mapNotNull { (it as? Number)?.toFloat() }?.takeIf { it.size == 4 } ?: return null
            return RectF(sides[0] * scale, sides[1] * scale, sides[2] * scale, sides[3] * scale)
        }

        /** Dart measures in its own units over [width] of them. The view gets its own pixels. */
        fun stage(args: Map<*, *>, viewWidth: Int, viewHeight: Int): VisualizerStage {
            val width = (args["width"] as? Number)?.toFloat()?.takeIf { it > 0f } ?: viewWidth.toFloat()
            val scale = viewWidth / width
            val bounds = RectF(0f, 0f, viewWidth.toFloat(), viewHeight.toFloat())
            val colors = (args["colors"] as? List<*>)?.mapNotNull { (it as? Number)?.toInt() }?.takeIf { it.size == 4 }
                ?: listOf(-1, -1, -1, -1)
            return VisualizerStage(
                bounds, rect(args["focus"], scale) ?: RectF(bounds), rect(args["cover"], scale),
                args["layout"] as? String ?: "vertical", args["panel"] as? String,
                colors.toIntArray(), (args["intensity"] as? Number)?.toFloat() ?: 1f,
            )
        }
    }

    /** What the session published. */
    class Source(val spec: VisualizerSpec, val factory: VisualizerFactory, val microphoneSound: Boolean)

    private val main = Handler(Looper.getMainLooper())
    private val live = HashMap<Int, Hosted>()

    private inner class Hosted(val viewId: Int, val id: String, val session: String, val frame: Frame) : PlatformView {
        var content: VisualizerView? = null
        var stage: Map<*, *>? = null
        var track: Map<*, *> = emptyMap<Any, Any>()
        var cover: Bitmap? = null
        var listener: PlaybackAudio.Listener? = null
        /** What listens once the first stage is known. */
        var pending: PlaybackAudio.Listener? = null
        private var sized = 0 to 0

        override fun getView(): View = frame

        fun applyStage() {
            val view = content ?: return
            val args = stage ?: return
            if (frame.width == 0 || frame.height == 0) return
            guard { view.onStage(stage(args, frame.width, frame.height)) }
            pending?.let { pending = null; listener = it; PlaybackAudio.add(it) }
        }

        fun resized() {
            val size = frame.width to frame.height
            if (size == sized) return
            sized = size
            applyStage()
        }

        fun applyTrack() {
            val view = content ?: return
            guard {
                view.onTrack(VisualizerTrack(
                    track["title"] as? String ?: "", track["artist"] as? String ?: "", track["album"] as? String ?: "",
                    track["lyric"] as? String ?: "", (track["durationMs"] as? Number)?.toLong() ?: 0L, cover,
                ))
            }
        }

        fun heard(sound: AudioFrame) {
            val view = content ?: return
            guard { view.onAudio(sound) }
        }

        fun guard(action: () -> Unit) {
            try { action() } catch (error: Throwable) {
                Log.w(TAG, "Plugin $id visualizer failed", error)
                quiet()
                failed(id, session, error)
            }
        }

        private fun quiet() {
            pending = null
            listener?.let { PlaybackAudio.remove(it) }
            listener = null
        }

        override fun dispose() {
            live.remove(viewId)
            quiet()
            val built = content ?: return
            content = null
            guard { frame.removeAllViews() }
            guard { built.onDestroy() }
        }
    }

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *> ?: emptyMap<Any, Any>()
        val id = params["id"] as? String ?: ""
        val session = params["session"] as? String ?: ""
        val scale = (params["scale"] as? Number)?.toFloat()?.takeIf { it > 0f } ?: 1f
        val theme = params["theme"] as? Map<*, *>
        val frame = Frame(context)
        val hosted = Hosted(viewId, id, session, frame)
        frame.onSized = hosted::resized
        // Removed or replaced between Dart building it and this request.
        val source = lookup(id, session, params["key"] as? String ?: "", (params["generation"] as? Number)?.toInt() ?: -1)
            ?: return hosted
        live[viewId] = hosted
        val themed = look.themed(context, theme, scale)
        val fps = minOf(source.spec.framesPerSecond(), (params["fps"] as? Number)?.toInt() ?: 60)
        hosted.guard {
            val view = source.factory.create(themed, look.theme(themed, theme))
                ?: throw IllegalStateException("Visualizer factory returned no view")
            hosted.content = view
            frame.addView(view, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            hosted.pending = PlaybackAudio.Listener(
                source.spec.bands(), fps, source.spec.waveform(), source.spec.fft(),
                microphone = true, microphoneSound = source.microphoneSound, post = main::post, onFrame = hosted::heard,
            )
        }
        return hosted
    }

    fun setStage(viewId: Int, args: Map<*, *>) { live[viewId]?.let { it.stage = args; it.applyStage() } }
    fun setTrack(viewId: Int, args: Map<*, *>) { live[viewId]?.let { it.track = args; it.applyTrack() } }
    fun setCover(viewId: Int, cover: Bitmap?) { live[viewId]?.let { it.cover = cover; it.applyTrack() } }
    fun setPlaying(viewId: Int, playing: Boolean) { live[viewId]?.let { h -> h.guard { h.content?.onPlaying(playing) } } }

    /** The size of the space, and no touches: those are Now Playing's. */
    private class Frame(context: Context) : FrameLayout(context) {
        var onSized: (() -> Unit)? = null
        override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
            super.onSizeChanged(w, h, oldw, oldh)
            onSized?.invoke()
        }
        override fun dispatchTouchEvent(event: MotionEvent) = false
    }
}
