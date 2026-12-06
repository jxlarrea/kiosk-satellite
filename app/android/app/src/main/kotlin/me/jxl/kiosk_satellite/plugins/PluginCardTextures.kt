package me.jxl.kiosk_satellite.plugins

import android.graphics.Canvas
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.SystemClock
import android.view.Choreographer
import android.view.Surface
import io.flutter.view.TextureRegistry
import me.jxl.kiosk.plugins.CardRenderer
import me.jxl.kiosk.plugins.CardSurface
import me.jxl.kiosk_satellite.releaseAlways
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

/**
 * Texture cards: native dashboard cards a plugin draws into a surface that Flutter shows as a texture. Each plugin
 * that has some on screen gets a render thread of its own, so a slow renderer holds up its own cards only.
 *
 * Frames are drawn on request, timed and spaced out to keep each card within its share of a CPU core: [CARD_SHARE]
 * of one, and [TOTAL_SHARE] for all the cards drawing at once ([SMALL_CARD_SHARE] and [SMALL_TOTAL_SHARE] on a device
 * with about 1 GB of memory). A renderer that throws, or spends [STALL_MS] on one call, fails its plugin, which KS then
 * turns off, as with overlays. Surfaces are made and released on the main thread.
 */
internal class PluginCardTextures(
    private val textures: () -> TextureRegistry?,
    /** A renderer threw or stalled: KS turns the plugin off. */
    private val failed: (id: String, token: String, error: Throwable) -> Unit,
    /** The device has about 1 GB of memory. */
    private val small: () -> Boolean,
) {
    companion object {
        const val MAX_RENDERERS = 8
        const val MAX_INSTANCES = 24
        const val CARD_SHARE = 0.30
        const val TOTAL_SHARE = 0.60
        const val SMALL_CARD_SHARE = 0.15
        const val SMALL_TOTAL_SHARE = 0.30
        const val STALL_MS = 3_000L
        private val KEY = Regex("[a-z][a-z0-9_-]{0,39}")
    }

    private val main = Handler(Looper.getMainLooper())

    /** The renderers each plugin session publishes, by session token and key. */
    private val renderers = ConcurrentHashMap<String, ConcurrentHashMap<String, CardRenderer.Factory>>()

    /** Each plugin session's render thread, made with its first card. */
    private val threads = ConcurrentHashMap<String, HandlerThread>()

    /** The cards on screen, by texture id. */
    private val instances = ConcurrentHashMap<Long, Instance>()

    fun publish(token: String, key: String, factory: CardRenderer.Factory) {
        require(key.matches(KEY)) { "Invalid card renderer key" }
        val own = renderers.getOrPut(token) { ConcurrentHashMap() }
        require(own.containsKey(key) || own.size < MAX_RENDERERS) { "At most $MAX_RENDERERS card renderers are supported" }
        own[key] = factory
    }

    fun remove(token: String, key: String) {
        renderers[token]?.remove(key)
        main.post { for (i in instances.values.filter { it.token == token && it.key == key }) i.dispose() }
    }

    fun keys(token: String): List<String> = renderers[token]?.keys?.sorted() ?: emptyList()

    /** The session ended: its cards stop and its thread ends once they have. */
    fun close(token: String) {
        renderers.remove(token)
        main.post {
            for (i in instances.values.filter { it.token == token }) i.dispose()
            threads.remove(token)?.quitSafely()
        }
    }

    /** A card appeared: a texture for it, whose id Dart shows. Main thread. */
    fun create(id: String, token: String, key: String, width: Int, height: Int, density: Float, args: Map<String, Any?>): Long {
        check(Looper.myLooper() == Looper.getMainLooper())
        val factory = renderers[token]?.get(key) ?: throw IllegalStateException("No card renderer $key")
        check(instances.size < MAX_INSTANCES) { "At most $MAX_INSTANCES texture cards are supported" }
        val registry = textures() ?: throw IllegalStateException("Textures are unavailable")
        val thread = threads.getOrPut(token) { HandlerThread("plugin-card-$id").apply { start() } }
        val instance = Instance(id, token, key, registry.createSurfaceProducer(), Handler(thread.looper), density)
        instances[instance.textureId] = instance
        instance.start(factory, width, height, args)
        watch()
        return instance.textureId
    }

    fun resize(texture: Long, width: Int, height: Int) = instances[texture]?.resize(width, height)
    fun args(texture: Long, args: Map<String, Any?>) = instances[texture]?.args(args)
    fun visible(texture: Long, visible: Boolean) = instances[texture]?.visible(visible)
    fun touch(texture: Long, action: Int, x: Float, y: Float) = instances[texture]?.touch(action, x, y)
    fun dispose(texture: Long) = instances[texture]?.dispose()

    /** How each card draws, for the remote admin and tests. */
    fun stats(): List<Map<String, Any>> = instances.values.map { it.stats() }

    /** The share of a core each drawing card may use now. */
    private fun share(): Double {
        val now = SystemClock.uptimeMillis()
        val drawing = instances.values.count { now - it.lastFrameAt < 1_000 }.coerceAtLeast(1)
        val (card, total) = if (small()) SMALL_CARD_SHARE to SMALL_TOTAL_SHARE else CARD_SHARE to TOTAL_SHARE
        return minOf(card, total / drawing)
    }

    // A renderer that never returns cannot be stopped, but its plugin can. Main thread, while cards are up.
    private var watching = false
    private val watchdog = object : Runnable {
        override fun run() {
            val now = SystemClock.uptimeMillis()
            for (i in instances.values) {
                val started = i.callStartedAt
                if (started > 0 && now - started > STALL_MS) i.fail(IllegalStateException("Card renderer ${i.key} stalled"))
            }
            if (instances.isEmpty()) watching = false else main.postDelayed(this, 1_000)
        }
    }

    private fun watch() {
        if (watching) return
        watching = true
        main.postDelayed(watchdog, 1_000)
    }

    private inner class Instance(
        val id: String,
        val token: String,
        val key: String,
        private val producer: TextureRegistry.SurfaceProducer,
        private val handler: Handler,
        private val density: Float,
    ) : CardSurface {
        val textureId: Long = producer.id()

        @Volatile private var width = 1
        @Volatile private var height = 1
        @Volatile private var surface: Surface? = null
        @Volatile private var shown = true
        @Volatile private var gone = false
        @Volatile var callStartedAt = 0L
        @Volatile var lastFrameAt = 0L

        // Render thread only.
        private var renderer: CardRenderer? = null
        private var wanted = false
        private var scheduled = false
        private var choreographer: Choreographer? = null
        private var averageNanos = 0.0
        private var lastFrameStart = 0L
        private var intervalNanos = 0L
        private val frameTimes = ArrayDeque<Long>()

        /** Held while the renderer draws, so the surface is not taken from under it. */
        private val drawing = ReentrantLock()

        private val frame = Choreographer.FrameCallback { time -> onVsync(time) }

        fun start(factory: CardRenderer.Factory, w: Int, h: Int, args: Map<String, Any?>) {
            width = w.coerceIn(1, 4096)
            height = h.coerceIn(1, 4096)
            producer.setSize(width, height)
            producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
                override fun onSurfaceAvailable() {
                    surface = producer.surface
                    handler.post { call { renderer?.onResize(this@Instance, width, height) }; requestFrame() }
                }

                override fun onSurfaceCleanup() {
                    // The renderer finishes its frame first, unless it is stuck.
                    if (drawing.tryLock(200, TimeUnit.MILLISECONDS)) {
                        try { surface = null } finally { drawing.unlock() }
                    } else {
                        surface = null
                    }
                }
            })
            surface = producer.surface
            handler.post {
                @Suppress("UNCHECKED_CAST")
                call { renderer = factory.create(this, args as Map<String, Any>) }
                requestFrame()
            }
        }

        fun resize(w: Int, h: Int) {
            val nw = w.coerceIn(1, 4096)
            val nh = h.coerceIn(1, 4096)
            if (nw == width && nh == height) return
            width = nw
            height = nh
            producer.setSize(nw, nh)
            surface = producer.surface
            handler.post { call { renderer?.onResize(this, nw, nh) }; requestFrame() }
        }

        fun args(args: Map<String, Any?>) = handler.post {
            @Suppress("UNCHECKED_CAST")
            call { renderer?.onArgs(this, args as Map<String, Any>) }
        }

        fun visible(visible: Boolean) {
            shown = visible
            if (visible) handler.post { if (wanted) schedule() }
        }

        fun touch(action: Int, x: Float, y: Float) = handler.post { call { renderer?.onTouch(this, action, x, y) } }

        /** Main thread. */
        fun dispose() {
            if (gone) return
            gone = true
            instances.remove(textureId)
            handler.post {
                choreographer?.removeFrameCallback(frame)
                val r = renderer
                renderer = null
                if (r != null) call(always = true) { r.onDestroy() }
                main.post {
                    drawing.withLock { surface = null }
                    producer.releaseAlways()
                }
            }
        }

        fun fail(error: Throwable) {
            main.post {
                dispose()
                failed(id, token, error)
            }
        }

        /** Runs a renderer callback on the render thread, timed for the watchdog. Only onDestroy runs once the card is gone. */
        private inline fun call(always: Boolean = false, block: () -> Unit) {
            if (gone && !always) return
            callStartedAt = SystemClock.uptimeMillis()
            try {
                block()
            } catch (error: Throwable) {
                fail(error)
            } finally {
                callStartedAt = 0L
            }
        }

        // CardSurface, called by the renderer on the render thread.

        override fun width() = width
        override fun height() = height
        override fun density() = density
        override fun surface(): Surface? = surface

        override fun lockCanvas(): Canvas? {
            val s = surface ?: return null
            drawing.lock()
            return try {
                if (s !== surface || !s.isValid) { drawing.unlock(); null } else s.lockHardwareCanvas()
            } catch (error: Throwable) {
                drawing.unlock()
                null
            }
        }

        override fun unlockCanvasAndPost(canvas: Canvas) {
            try {
                surface?.unlockCanvasAndPost(canvas)
            } finally {
                if (drawing.isHeldByCurrentThread) drawing.unlock()
            }
        }

        override fun requestFrame() {
            if (Looper.myLooper() != handler.looper) {
                handler.post { requestFrame() }
                return
            }
            wanted = true
            schedule()
        }

        override fun frameIntervalNanos(): Long = intervalNanos

        private fun schedule() {
            if (scheduled || gone || !shown) return
            scheduled = true
            (choreographer ?: Choreographer.getInstance().also { choreographer = it }).postFrameCallback(frame)
        }

        private fun onVsync(time: Long) {
            scheduled = false
            if (gone || !shown || !wanted) return
            // Too soon for the card's share of the CPU: the next vsync.
            if (lastFrameStart != 0L && time - lastFrameStart < intervalNanos) {
                schedule()
                return
            }
            wanted = false
            lastFrameStart = time
            val start = System.nanoTime()
            call { renderer?.onFrame(this, time) }
            if (drawing.isHeldByCurrentThread) drawing.unlock()
            val spent = (System.nanoTime() - start).toDouble()
            averageNanos = if (averageNanos == 0.0) spent else averageNanos * 0.8 + spent * 0.2
            intervalNanos = (averageNanos / share()).toLong()
            lastFrameAt = SystemClock.uptimeMillis()
            synchronized(frameTimes) {
                frameTimes.addLast(lastFrameAt)
                while (frameTimes.isNotEmpty() && lastFrameAt - frameTimes.first() > 1_000) frameTimes.removeFirst()
            }
            if (wanted) schedule()
        }

        fun stats(): Map<String, Any> = mapOf(
            "plugin" to id,
            "renderer" to key,
            "texture" to textureId,
            "width" to width,
            "height" to height,
            "fps" to synchronized(frameTimes) { frameTimes.count { SystemClock.uptimeMillis() - it <= 1_000 } },
            "frameMs" to averageNanos / 1e6,
            "intervalMs" to intervalNanos / 1e6,
            "share" to share(),
            "shown" to shown,
        )
    }
}
