package me.jxl.kiosk_satellite

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaFormat
import android.os.Build
import android.os.Bundle
import android.util.Size
import android.view.Surface
import kotlin.concurrent.thread

internal fun h264SurfaceFormat(size: Size, fps: Int, bitrate: Int): MediaFormat =
    MediaFormat.createVideoFormat("video/avc", size.width, size.height).apply {
        setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
        setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
        setInteger(MediaFormat.KEY_FRAME_RATE, fps)
        setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
    }

/** An H.264 encoder and the size it encodes a picture at. */
internal class H264SurfaceEncoder(val info: MediaCodecInfo, val size: Size)

/**
 * The sizes to try for a [width] x [height] picture on an encoder that needs
 * its sizes in multiples of [widthAlignment] x [heightAlignment]: the size
 * itself when it is aligned, else rounded up, then rounded down. Some encoders
 * need 16, so 1920x1080 becomes 1920x1088.
 */
internal fun alignedEncoderSizes(width: Int, height: Int, widthAlignment: Int, heightAlignment: Int): List<Pair<Int, Int>> {
    fun up(value: Int, alignment: Int) = (value + alignment - 1) / alignment * alignment
    fun down(value: Int, alignment: Int) = value / alignment * alignment
    val wa = widthAlignment.coerceAtLeast(1)
    val ha = heightAlignment.coerceAtLeast(1)
    return listOf(up(width, wa) to up(height, ha), down(width, wa) to down(height, ha))
        .filter { (w, h) -> w > 0 && h > 0 }.distinct()
}

/** Every H.264 encoder that takes surface input for [size], at the aligned size it needs. */
internal fun h264SurfaceEncoders(size: Size, fps: Int, bitrate: Int): List<H264SurfaceEncoder> =
    MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.filter { info ->
        info.isEncoder && info.supportedTypes.any { it.equals("video/avc", true) }
    }.mapNotNull { info ->
        try {
            val capabilities = info.getCapabilitiesForType("video/avc")
            val video = capabilities.videoCapabilities ?: return@mapNotNull null
            alignedEncoderSizes(size.width, size.height, video.widthAlignment, video.heightAlignment)
                .map { (width, height) -> Size(width, height) }
                .firstOrNull { capabilities.isFormatSupported(h264SurfaceFormat(it, fps, bitrate)) }
                ?.let { H264SurfaceEncoder(info, it) }
        } catch (_: Exception) { null }
    }

/** One surface encoder and graphics bridge shared by every RTSP viewer. */
class CameraRtspEncoder(
    private val fps: Int,
    private val bitrate: Int,
    private val onConfig: (List<ByteArray>) -> Unit,
    private val onFrame: (List<ByteArray>, Long) -> Unit,
    private val diagnosticSession: String = "encoder",
    private val overlayContext: android.content.Context? = null,
    private val dateTime: Boolean = false,
    private val dateTimeBackground: Boolean = false,
    private val dateTime24Hour: Boolean = false,
    private val onError: (String) -> Unit,
) {
    @Volatile private var running = true
    @Volatile private var codec: MediaCodec? = null
    private var input: Surface? = null
    private var graphics: CameraRtspGlBridge? = null
    private var drain: Thread? = null
    @Volatile var isClosed = false
        private set
    var codecName = ""
        private set
    var actualSize = ""
        private set
    var captureSize: Size? = null
        private set

    /** What the encoder sends, once it has started. */
    var outputSize: Size? = null
        private set

    /** The picture size before the encoder's alignment, once it has started. */
    var pictureSize: Size? = null
        private set
    var software = false
        private set

    /**
     * The surface the camera draws [inputSize] frames into. [scaled] is the
     * picture to encode before the transform turns it, for a camera that
     * hands over more than was asked for (see [videoPictureSize]).
     */
    internal fun surface(
        inputSize: Size,
        transform: RtspVideoTransform,
        scaled: Size = inputSize,
        analysisTap: GlAnalysisTap? = null,
    ): Surface {
        check(codec == null)
        val (width, height) = transform.outputDimensions(scaled.width, scaled.height)
        val picture = Size(width, height)
        fun hardware(info: MediaCodecInfo): Boolean =
            if (Build.VERSION.SDK_INT >= 29) info.isHardwareAccelerated
            else !info.name.startsWith("OMX.google.") && !info.name.startsWith("c2.android.")
        val candidates = h264SurfaceEncoders(picture, fps, bitrate).sortedBy { if (hardware(it.info)) 0 else 1 }
        var lastFailure: Exception? = null
        for (candidate in candidates) {
            val chosen = candidate.info
            val size = candidate.size
            val aligned = if (size != picture) " (aligned from $picture)" else ""
            var attempt: MediaCodec? = null
            var attemptSurface: Surface? = null
            var attemptGraphics: CameraRtspGlBridge? = null
            try {
                val encoder = MediaCodec.createByCodecName(chosen.name).also { attempt = it }
                encoder.configure(h264SurfaceFormat(size, fps, bitrate), null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                val output = encoder.createInputSurface().also { attemptSurface = it }
                encoder.start()
                val bridge = CameraRtspGlBridge(
                    output, inputSize, size, transform, fps, diagnosticSession, analysisTap, onError,
                ).also { attemptGraphics = it }
                val cameraInput = bridge.surface()
                bridge.updateOverlay(overlayContext, dateTime, dateTimeBackground, dateTime24Hour)
                codec = encoder
                input = output
                graphics = bridge
                codecName = chosen.name
                actualSize = "${size.width}x${size.height}"
                outputSize = size
                pictureSize = picture
                captureSize = inputSize
                software = !hardware(chosen)
                CameraDiagnostics.record(diagnosticSession, "encoder selected",
                    "codec=$codecName, software=$software, resolution=$size$aligned, fps=$fps, bitrate=$bitrate, cameraInput=SurfaceTexture")
                drain = thread(name = "camera-rtsp-encode") { drain(encoder) }
                return cameraInput
            } catch (e: Exception) {
                lastFailure = e
                CameraDiagnostics.record(diagnosticSession, "encoder candidate failed",
                    "codec=${chosen.name}, software=${!hardware(chosen)}, resolution=$size$aligned", true, e)
                try { attemptGraphics?.close() } catch (_: Exception) { }
                try { attempt?.stop() } catch (_: Exception) { }
                try { attempt?.release() } catch (_: Exception) { }
                attemptSurface?.release()
            }
        }
        isClosed = true
        throw IllegalStateException("No H.264 encoder could start at $picture and $fps fps", lastFailure)
    }

    internal fun updateOverlay(enabled: Boolean, background: Boolean, use24Hour: Boolean) {
        graphics?.updateOverlay(overlayContext, enabled, background, use24Hour)
    }

    internal fun updateTransform(transform: RtspVideoTransform) {
        graphics?.updateTransform(transform)
    }

    internal fun updateAnalysisTransform(transform: RtspVideoTransform, reportedRotationDegrees: Int) {
        graphics?.updateAnalysisTransform(transform, reportedRotationDegrees)
    }

    internal fun setPreview(surface: Surface?) {
        graphics?.setPreview(surface)
    }

    internal fun snapshot(done: (ByteArray?, String?) -> Unit) {
        val bridge = graphics
        if (bridge == null) done(null, "Video is not ready for a snapshot")
        else bridge.snapshot(done)
    }

    fun keyFrame() {
        try { codec?.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) }) }
        catch (_: Exception) { }
    }

    private fun drain(encoder: MediaCodec) {
        val info = MediaCodec.BufferInfo()
        var firstFrame = true
        try {
            while (running) {
                val index = encoder.dequeueOutputBuffer(info, 100_000)
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    CameraDiagnostics.record(diagnosticSession, "encoder format", "codec=$codecName, resolution=$actualSize, fps=$fps")
                    for (key in arrayOf("csd-0", "csd-1")) {
                        val buffer = encoder.outputFormat.getByteBuffer(key) ?: continue
                        val bytes = ByteArray(buffer.remaining()); buffer.get(bytes)
                        onConfig(nals(bytes))
                    }
                } else if (index >= 0) {
                    val buffer = encoder.getOutputBuffer(index)
                    if (buffer != null && info.size > 0) {
                        buffer.position(info.offset); buffer.limit(info.offset + info.size)
                        val bytes = ByteArray(info.size); buffer.get(bytes)
                        val units = nals(bytes)
                        onConfig(units)
                        if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                            if (firstFrame) {
                                firstFrame = false
                                CameraDiagnostics.record(diagnosticSession, "first encoded frame", "codec=$codecName, resolution=$actualSize, " +
                                    "bytes=${info.size}, keyFrame=${info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0}")
                            }
                            onFrame(units, info.presentationTimeUs)
                        }
                    }
                    encoder.releaseOutputBuffer(index, false)
                }
            }
        } catch (e: Exception) {
            if (running) {
                CameraDiagnostics.record(diagnosticSession, "encoder stopped unexpectedly", "codec=$codecName, resolution=$actualSize", true, e)
                onError("H.264 encoder stopped: ${e.message}")
            }
        }
    }


    /** Call after CameraX releases the camera surface, off the main thread. */
    @Synchronized fun close() {
        if (isClosed) return
        graphics?.close()
        graphics = null
        running = false
        if (Thread.currentThread() !== drain) drain?.join(1500)
        try { codec?.stop() } catch (_: Exception) { }
        try { codec?.release() } catch (_: Exception) { }
        codec = null
        input?.release()
        input = null
        isClosed = true
    }

    companion object {
        fun nals(bytes: ByteArray): List<ByteArray> {
            val starts = mutableListOf<Pair<Int, Int>>()
            var i = 0
            while (i + 2 < bytes.size) {
                if (bytes[i] == 0.toByte() && bytes[i + 1] == 0.toByte()) {
                    val n = if (bytes[i + 2] == 1.toByte()) 3 else
                        if (i + 3 < bytes.size && bytes[i + 2] == 0.toByte() && bytes[i + 3] == 1.toByte()) 4 else 0
                    if (n > 0) { starts.add(i to n); i += n; continue }
                }
                i++
            }
            if (starts.isEmpty()) return listOf(bytes)
            return starts.mapIndexed { index, (offset, prefix) ->
                bytes.copyOfRange(offset + prefix, if (index + 1 < starts.size) starts[index + 1].first else bytes.size)
            }
        }
    }
}
