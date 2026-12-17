package me.jxl.kiosk_satellite

import android.graphics.Bitmap
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.SurfaceTexture
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.os.Handler
import android.os.HandlerThread
import android.util.Size
import android.view.Surface
import androidx.camera.core.ImageInfo
import androidx.camera.core.ImageProxy
import androidx.camera.core.impl.TagBundle
import androidx.camera.core.impl.utils.ExifData
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executor
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Reusable RGBA-to-YUV_420_888 frame holder for cameras whose gralloc cannot
 * allocate a CPU-readable YUV_420_888 ImageReader (issue #1992).
 *
 * OpenGL's glReadPixels writes bottom-up RGBA_8888 into [rgbaBuffer] on the GL
 * thread while [inFlight] holds the slot. The analyzer thread then flips the
 * rows into top-down sensor space and fills planar I420 [Y, U, V] buffers
 * matching the BT.601 studio-swing math in [VisionInput] and [HandTracker], so
 * every ImageProxy consumer (motion grid, face detection, hand tracking,
 * Ground Control, plugins, preview and snapshots) reads it unchanged.
 */
internal class RgbaYuvFrame(
    val width: Int,
    val height: Int,
) {
    private val inFlight = AtomicBoolean(false)
    private val chromaWidth = (width + 1) / 2
    private val chromaHeight = (height + 1) / 2
    private val ySize = width * height
    private val chromaSize = chromaWidth * chromaHeight

    val rgbaBuffer: ByteBuffer = ByteBuffer.allocateDirect(ySize * 4).order(ByteOrder.nativeOrder())
    private val rgbaBytes = ByteArray(ySize * 4)
    private val yBytes = ByteArray(ySize)
    private val uBytes = ByteArray(chromaSize)
    private val vBytes = ByteArray(chromaSize)
    private val yBuffer: ByteBuffer = ByteBuffer.allocateDirect(ySize)
    private val uBuffer: ByteBuffer = ByteBuffer.allocateDirect(chromaSize)
    private val vBuffer: ByteBuffer = ByteBuffer.allocateDirect(chromaSize)

    fun tryAcquire(): Boolean = inFlight.compareAndSet(false, true)

    fun release() {
        inFlight.set(false)
    }

    /** Converts [rgbaBuffer] (bottom-up GL row order when [flipVertical] is true) into an [ImageProxy]. */
    fun toImageProxy(
        timestampNs: Long,
        rotationDegrees: Int,
        flipVertical: Boolean = true,
    ): ImageProxy {
        val src = rgbaBuffer.duplicate()
        src.position(0)
        src.limit(ySize * 4)
        src.get(rgbaBytes, 0, ySize * 4)
        convertRgbaToI420(rgbaBytes, width, height, flipVertical, yBytes, uBytes, vBytes)
        yBuffer.clear()
        yBuffer.put(yBytes)
        yBuffer.flip()
        uBuffer.clear()
        uBuffer.put(uBytes)
        uBuffer.flip()
        vBuffer.clear()
        vBuffer.put(vBytes)
        vBuffer.flip()
        return Proxy(timestampNs, rotationDegrees, flipVertical)
    }

    private inner class Proxy(
        private val frameTimestampNs: Long,
        private val frameRotationDegrees: Int,
        private val flipVertical: Boolean,
    ) : ImageProxy {
        private val frameWidth = this@RgbaYuvFrame.width
        private val frameHeight = this@RgbaYuvFrame.height
        private val closed = AtomicBoolean(false)
        private var crop = Rect(0, 0, frameWidth, frameHeight)
        private val planeArray = arrayOf<ImageProxy.PlaneProxy>(
            Plane(yBuffer, ySize, frameWidth),
            Plane(uBuffer, chromaSize, chromaWidth),
            Plane(vBuffer, chromaSize, chromaWidth),
        )
        private val info = object : ImageInfo {
            override fun getTagBundle(): TagBundle = TagBundle.emptyBundle()
            override fun getTimestamp(): Long = frameTimestampNs
            override fun getRotationDegrees(): Int = frameRotationDegrees
            override fun getSensorToBufferTransformMatrix(): Matrix = Matrix()
            override fun populateExifData(exifBuilder: ExifData.Builder) {
                exifBuilder.setImageWidth(frameWidth).setImageHeight(frameHeight)
            }
        }

        override fun close() {
            if (closed.compareAndSet(false, true)) release()
        }

        override fun getCropRect(): Rect = Rect(crop)

        override fun setCropRect(rect: Rect?) {
            crop = if (rect == null) {
                Rect(0, 0, frameWidth, frameHeight)
            } else {
                Rect(
                    rect.left.coerceIn(0, frameWidth),
                    rect.top.coerceIn(0, frameHeight),
                    rect.right.coerceIn(0, frameWidth),
                    rect.bottom.coerceIn(0, frameHeight),
                )
            }
        }

        override fun getFormat(): Int = ImageFormat.YUV_420_888
        override fun getHeight(): Int = frameHeight
        override fun getWidth(): Int = frameWidth
        override fun getPlanes(): Array<ImageProxy.PlaneProxy> = planeArray
        override fun getImageInfo(): ImageInfo = info

        @androidx.camera.core.ExperimentalGetImage
        override fun getImage(): android.media.Image? = null

        override fun toBitmap(): Bitmap {
            val pixels = IntArray(ySize)
            for (y in 0 until frameHeight) {
                val srcRow = if (flipVertical) frameHeight - 1 - y else y
                var srcIdx = srcRow * frameWidth * 4
                var dstIdx = y * frameWidth
                for (x in 0 until frameWidth) {
                    val r = rgbaBytes[srcIdx].toInt() and 0xFF
                    val g = rgbaBytes[srcIdx + 1].toInt() and 0xFF
                    val b = rgbaBytes[srcIdx + 2].toInt() and 0xFF
                    pixels[dstIdx++] = -0x1000000 or (r shl 16) or (g shl 8) or b
                    srcIdx += 4
                }
            }
            return Bitmap.createBitmap(pixels, frameWidth, frameHeight, Bitmap.Config.ARGB_8888)
        }
    }

    private class Plane(
        private val source: ByteBuffer,
        private val size: Int,
        private val stride: Int,
    ) : ImageProxy.PlaneProxy {
        override fun getRowStride(): Int = stride
        override fun getPixelStride(): Int = 1
        override fun getBuffer(): ByteBuffer = source.duplicate().apply {
            position(0)
            limit(size)
        }
    }

    companion object {
        internal fun convertRgbaToI420(
            rgba: ByteArray,
            width: Int,
            height: Int,
            flipVertical: Boolean,
            yOut: ByteArray,
            uOut: ByteArray,
            vOut: ByteArray,
        ) {
            val chromaWidth = (width + 1) / 2
            for (y in 0 until height) {
                val srcRow = if (flipVertical) height - 1 - y else y
                var srcIdx = srcRow * width * 4
                var yIdx = y * width
                val evenRow = (y and 1) == 0
                var uvIdx = (y shr 1) * chromaWidth
                for (x in 0 until width) {
                    val r = rgba[srcIdx].toInt() and 0xFF
                    val g = rgba[srcIdx + 1].toInt() and 0xFF
                    val b = rgba[srcIdx + 2].toInt() and 0xFF
                    yOut[yIdx++] = (((66 * r + 129 * g + 25 * b + 128) shr 8) + 16)
                        .coerceIn(0, 255).toByte()
                    if (evenRow && (x and 1) == 0) {
                        uOut[uvIdx] = (((-38 * r - 74 * g + 112 * b + 128) shr 8) + 128)
                            .coerceIn(0, 255).toByte()
                        vOut[uvIdx] = (((112 * r - 94 * g - 18 * b + 128) shr 8) + 128)
                            .coerceIn(0, 255).toByte()
                        uvIdx++
                    }
                    srcIdx += 4
                }
            }
        }
    }
}

/**
 * Offscreen OpenGL ES 2.0 framebuffer tap that renders an external camera
 * texture in unrotated, unmirrored sensor space and dispatches YUV_420_888
 * [ImageProxy] frames to [analysisExecutor] when [shouldSample] asks for one.
 *
 * Shared by [CameraPreviewAnalysis] (standalone Preview session) and
 * [CameraRtspGlBridge] (when RTSP or intercom video already owns the single
 * CameraX Preview use case).
 */
internal class GlAnalysisTap(
    val size: Size,
    initialTransform: RtspVideoTransform,
    initialRotationDegrees: Int,
    private val shouldSample: (Long) -> Boolean,
    private val analysisExecutor: Executor,
    private val onFrame: (ImageProxy) -> Unit,
) {
    private val frame = RgbaYuvFrame(size.width, size.height)
    private val vertices = ByteBuffer.allocateDirect(16 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
    @Volatile private var rotationDegrees = initialRotationDegrees
    private var fboId = 0
    private var colorTextureId = 0
    private var program = 0
    private var positionLoc = -1
    private var coordinatesLoc = -1
    private var transformLoc = -1
    private var initialized = false

    init {
        applySensorTransform(initialTransform)
    }

    /** Updates the camera transform and the clockwise rotation reported on emitted frames. GL thread. */
    fun updateTransform(transform: RtspVideoTransform, reportedRotationDegrees: Int) {
        rotationDegrees = reportedRotationDegrees
        applySensorTransform(transform)
    }

    private fun applySensorTransform(value: RtspVideoTransform) {
        // Rotation 0 keeps the framebuffer in unrotated, unmirrored sensor
        // coordinates (matching ImageAnalysis), while reportedRotationDegrees
        // carries the display-relative rotation to CameraRotation.of(image).
        val uv = value.copy(rotationDegrees = 0).textureCoordinates()
        vertices.position(0)
        for (i in 0..3) {
            vertices.put(if (i % 2 == 0) -1f else 1f)
            vertices.put(if (i < 2) -1f else 1f)
            vertices.put(uv[i * 2])
            vertices.put(uv[i * 2 + 1])
        }
        vertices.position(0)
    }

    /** Initializes GL objects on the caller's current EGL thread. */
    fun initialize() {
        if (initialized) return
        val vertex = compileShader(GLES20.GL_VERTEX_SHADER, VERTEX_SHADER)
        val fragment = try {
            compileShader(GLES20.GL_FRAGMENT_SHADER, FRAGMENT_SHADER)
        } catch (e: Exception) {
            GLES20.glDeleteShader(vertex)
            throw e
        }
        try {
            program = GLES20.glCreateProgram()
            GLES20.glAttachShader(program, vertex)
            GLES20.glAttachShader(program, fragment)
            GLES20.glLinkProgram(program)
            val linked = IntArray(1)
            GLES20.glGetProgramiv(program, GLES20.GL_LINK_STATUS, linked, 0)
            check(linked[0] != 0) { "Preview analysis shader link: ${GLES20.glGetProgramInfoLog(program)}" }
        } finally {
            GLES20.glDeleteShader(vertex)
            GLES20.glDeleteShader(fragment)
        }
        positionLoc = GLES20.glGetAttribLocation(program, "position")
        coordinatesLoc = GLES20.glGetAttribLocation(program, "coordinates")
        transformLoc = GLES20.glGetUniformLocation(program, "transform")

        val textures = IntArray(1)
        GLES20.glGenTextures(1, textures, 0)
        colorTextureId = textures[0]
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, colorTextureId)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexImage2D(
            GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA,
            size.width, size.height, 0,
            GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null,
        )
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, 0)

        val fbos = IntArray(1)
        GLES20.glGenFramebuffers(1, fbos, 0)
        fboId = fbos[0]
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fboId)
        GLES20.glFramebufferTexture2D(
            GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0,
            GLES20.GL_TEXTURE_2D, colorTextureId, 0,
        )
        val status = GLES20.glCheckFramebufferStatus(GLES20.GL_FRAMEBUFFER)
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
        check(status == GLES20.GL_FRAMEBUFFER_COMPLETE) {
            "Preview analysis framebuffer incomplete: 0x${status.toString(16)}"
        }
        initialized = true
    }

    /** Samples [externalTextureId] when due and dispatches an [ImageProxy] onto [analysisExecutor]. GL thread. */
    fun sample(externalTextureId: Int, stMatrix: FloatArray, timestampNs: Long, sampleClockNs: Long = System.nanoTime()) {
        if (!shouldSample(sampleClockNs) || !frame.tryAcquire()) return
        try {
            if (!initialized) initialize()
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fboId)
            GLES20.glViewport(0, 0, size.width, size.height)
            GLES20.glUseProgram(program)
            GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
            GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, externalTextureId)
            vertices.position(0)
            GLES20.glVertexAttribPointer(positionLoc, 2, GLES20.GL_FLOAT, false, 16, vertices)
            GLES20.glEnableVertexAttribArray(positionLoc)
            vertices.position(2)
            GLES20.glVertexAttribPointer(coordinatesLoc, 2, GLES20.GL_FLOAT, false, 16, vertices)
            GLES20.glEnableVertexAttribArray(coordinatesLoc)
            GLES20.glUniformMatrix4fv(transformLoc, 1, false, stMatrix, 0)
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
            GLES20.glPixelStorei(GLES20.GL_PACK_ALIGNMENT, 1)
            frame.rgbaBuffer.clear()
            GLES20.glReadPixels(
                0, 0, size.width, size.height,
                GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, frame.rgbaBuffer,
            )
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
            val glErr = GLES20.glGetError()
            check(glErr == GLES20.GL_NO_ERROR) { "Preview analysis GL error 0x${glErr.toString(16)}" }
            val rot = rotationDegrees
            try {
                analysisExecutor.execute {
                    val proxy = try {
                        frame.toImageProxy(timestampNs, rot)
                    } catch (e: Throwable) {
                        frame.release()
                        return@execute
                    }
                    try {
                        onFrame(proxy)
                    } finally {
                        proxy.close()
                    }
                }
            } catch (_: RejectedExecutionException) {
                frame.release()
            }
        } catch (e: Throwable) {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
            frame.release()
            throw e
        }
    }

    /** Releases GL objects on the caller's current EGL thread. */
    fun release() {
        if (!initialized) return
        initialized = false
        if (fboId != 0) GLES20.glDeleteFramebuffers(1, intArrayOf(fboId), 0)
        if (colorTextureId != 0) GLES20.glDeleteTextures(1, intArrayOf(colorTextureId), 0)
        if (program != 0) GLES20.glDeleteProgram(program)
        fboId = 0
        colorTextureId = 0
        program = 0
    }

    private companion object {
        const val VERTEX_SHADER = """
            attribute vec4 position;
            attribute vec2 coordinates;
            uniform mat4 transform;
            varying vec2 uv;
            void main() {
                gl_Position = position;
                uv = (transform * vec4(coordinates, 0.0, 1.0)).xy;
            }
        """
        const val FRAGMENT_SHADER = """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            uniform samplerExternalOES camera;
            varying vec2 uv;
            void main() { gl_FragColor = texture2D(camera, uv); }
        """

        fun compileShader(type: Int, source: String): Int {
            val id = GLES20.glCreateShader(type)
            GLES20.glShaderSource(id, source)
            GLES20.glCompileShader(id)
            val compiled = IntArray(1)
            GLES20.glGetShaderiv(id, GLES20.GL_COMPILE_STATUS, compiled, 0)
            if (compiled[0] == 0) {
                val reason = GLES20.glGetShaderInfoLog(id)
                GLES20.glDeleteShader(id)
                error("Preview analysis shader compile: $reason")
            }
            return id
        }
    }
}

/**
 * Standalone offscreen SurfaceTexture consumer for CameraX Preview when a
 * LEGACY camera cannot allocate a YUV_420_888 ImageAnalysis buffer (issue #1992).
 */
internal class CameraPreviewAnalysis(
    private val inputSize: Size,
    outputSize: Size,
    initialTransform: RtspVideoTransform,
    initialRotationDegrees: Int,
    shouldSample: (Long) -> Boolean,
    analysisExecutor: Executor,
    private val diagnosticSession: String,
    private val onAlive: () -> Unit = {},
    private val onError: (String) -> Unit,
    onFrame: (ImageProxy) -> Unit,
) {
    private val thread = HandlerThread("camera-preview-gl").apply { start() }
    private val handler = Handler(thread.looper)
    private val closing = AtomicBoolean(false)
    private val stopped = CountDownLatch(1)
    @Volatile var isClosed = false
        private set

    private val tap = GlAnalysisTap(
        outputSize, initialTransform, initialRotationDegrees,
        shouldSample, analysisExecutor, onFrame,
    )
    private var display = EGL14.EGL_NO_DISPLAY
    private var context = EGL14.EGL_NO_CONTEXT
    private var pbuffer = EGL14.EGL_NO_SURFACE
    private var textureId = 0
    private var texture: SurfaceTexture? = null
    private var cameraSurface: Surface? = null
    private val matrix = FloatArray(16)
    private var failed = false

    fun surface(): Surface {
        val ready = CountDownLatch(1)
        var failure: Throwable? = null
        check(handler.post {
            try {
                if (!closing.get()) initialize()
            } catch (e: Throwable) {
                failure = e
            } finally {
                ready.countDown()
            }
        }) { "The preview analysis worker is stopped" }
        try {
            check(ready.await(5, TimeUnit.SECONDS)) { "Preview analysis initialization timed out" }
            failure?.let { throw IllegalStateException("Preview analysis initialization failed", it) }
            return checkNotNull(cameraSurface) { "Preview analysis initialization was cancelled" }
        } catch (e: Exception) {
            close()
            throw e
        }
    }

    fun updateTransform(transform: RtspVideoTransform, reportedRotationDegrees: Int) {
        if (!closing.get()) {
            handler.post {
                if (!closing.get()) tap.updateTransform(transform, reportedRotationDegrees)
            }
        }
    }

    private fun initialize() {
        display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        check(display != EGL14.EGL_NO_DISPLAY) { "No EGL display" }
        val version = IntArray(2)
        check(EGL14.eglInitialize(display, version, 0, version, 1)) { "EGL initialization failed" }
        val configs = arrayOfNulls<EGLConfig>(1)
        val count = IntArray(1)
        val attributes = intArrayOf(
            EGL14.EGL_RED_SIZE, 8,
            EGL14.EGL_GREEN_SIZE, 8,
            EGL14.EGL_BLUE_SIZE, 8,
            EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
            EGL14.EGL_NONE,
        )
        check(EGL14.eglChooseConfig(display, attributes, 0, configs, 0, 1, count, 0) && count[0] > 0) {
            "No pbuffer EGL configuration"
        }
        context = EGL14.eglCreateContext(
            display, configs[0], EGL14.EGL_NO_CONTEXT,
            intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0,
        )
        check(context != EGL14.EGL_NO_CONTEXT) { "EGL context creation failed" }
        pbuffer = EGL14.eglCreatePbufferSurface(
            display, configs[0],
            intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE), 0,
        )
        check(pbuffer != EGL14.EGL_NO_SURFACE) { "EGL pbuffer creation failed" }
        check(EGL14.eglMakeCurrent(display, pbuffer, pbuffer, context)) { "EGL makeCurrent failed" }
        tap.initialize()

        val names = IntArray(1)
        GLES20.glGenTextures(1, names, 0)
        textureId = names[0]
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        texture = SurfaceTexture(textureId).also {
            it.setDefaultBufferSize(inputSize.width, inputSize.height)
            it.setOnFrameAvailableListener({ source -> onCameraFrame(source) }, handler)
            cameraSurface = Surface(it)
        }
        CameraDiagnostics.record(
            diagnosticSession, "preview analysis ready",
            "cameraInput=SurfaceTexture, input=$inputSize, output=${tap.size}",
        )
    }

    private fun onCameraFrame(source: SurfaceTexture) {
        if (closing.get() || failed) return
        try {
            source.updateTexImage()
            onAlive()
            val nowNs = System.nanoTime()
            val timestamp = source.timestamp.takeIf { it > 0 } ?: nowNs
            source.getTransformMatrix(matrix)
            tap.sample(textureId, matrix, timestamp, nowNs)
        } catch (e: Exception) {
            failed = true
            CameraDiagnostics.record(diagnosticSession, "preview analysis failure", "size=${tap.size}", true, e)
            onError("Preview frame analysis failed: ${e.message}")
        }
    }

    fun close() {
        if (closing.compareAndSet(false, true)) {
            handler.post {
                try {
                    release()
                } finally {
                    isClosed = true
                    stopped.countDown()
                    thread.quitSafely()
                }
            }
        }
        if (Thread.currentThread() !== thread && !stopped.await(3, TimeUnit.SECONDS)) {
            isClosed = true
            CameraDiagnostics.record(diagnosticSession, "preview analysis close timeout", "size=${tap.size}", true)
        }
    }

    private fun release() {
        texture?.setOnFrameAvailableListener(null)
        cameraSurface?.release()
        cameraSurface = null
        texture?.release()
        texture = null
        if (context != EGL14.EGL_NO_CONTEXT) {
            tap.release()
            if (textureId != 0) GLES20.glDeleteTextures(1, intArrayOf(textureId), 0)
            textureId = 0
        }
        if (display != EGL14.EGL_NO_DISPLAY) {
            EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
            if (pbuffer != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, pbuffer)
            if (context != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display, context)
            EGL14.eglTerminate(display)
        }
        pbuffer = EGL14.EGL_NO_SURFACE
        context = EGL14.EGL_NO_CONTEXT
        display = EGL14.EGL_NO_DISPLAY
        EGL14.eglReleaseThread()
    }
}
