package me.jxl.kiosk_satellite

import kotlin.math.abs

/** Overlay changes can reuse both the encoder and connected viewers. */
internal fun sameRtspVideoConfiguration(previous: Map<*, *>, next: Map<*, *>): Boolean =
    previous.filterKeys { it !in rtspOverlayKeys } == next.filterKeys { it !in rtspOverlayKeys }

private val rtspOverlayKeys = setOf("dateTime", "dateTimeBackground", "dateTime24h")

/** Video changes need new parameter sets but keep the same listening endpoint. */
internal fun sameRtspEndpoint(previous: Map<*, *>, next: Map<*, *>): Boolean {
    val videoKeys = setOf("width", "height", "fps", "bitrate", "camera", "analysis") + rtspOverlayKeys
    return previous.filterKeys { it !in videoKeys } == next.filterKeys { it !in videoKeys }
}

/** Select an advertised sensor range, never a fabricated fixed frame rate. */
internal fun streamingFpsRange(ranges: List<IntRange>, target: Int): IntRange? =
    ranges.minWithOrNull(compareBy<IntRange>(
        { if (target in it) 0 else 1 },
        { abs(it.last - target) },
        { abs(it.first - target) },
    ))

/** Remember a working fallback across viewer reconnects for each camera. */
internal class CameraCapturePolicy(
    private val nowMs: () -> Long = { System.nanoTime() / 1_000_000L },
    private val workingStreamMs: Long = WORKING_STREAM_MS,
    private val exhaustedCooldownMs: Long = EXHAUSTED_COOLDOWN_MS,
) {
    private val levels = mutableMapOf<String, Int>()
    private val workingLevels = mutableMapOf<String, Int>()
    private val exhaustedAt = mutableMapOf<String, Long>()

    fun reset() {
        levels.clear()
        workingLevels.clear()
        exhaustedAt.clear()
    }

    fun level(camera: String): Int {
        val current = levels[camera] ?: 0
        if (current < EXHAUSTED_LEVEL) return current
        val since = exhaustedAt[camera]
        if (since != null && nowMs() - since >= exhaustedCooldownMs) {
            exhaustedAt.remove(camera)
            val restored = workingLevels[camera] ?: 0
            if (restored == 0) levels.remove(camera) else levels[camera] = restored
            return restored
        }
        return current
    }

    fun exhausted(camera: String): Boolean = level(camera) >= EXHAUSTED_LEVEL

    fun exhaustedRemainingMs(camera: String): Long {
        if (!exhausted(camera)) return 0L
        val since = exhaustedAt[camera] ?: return 0L
        return (exhaustedCooldownMs - (nowMs() - since)).coerceAtLeast(0L)
    }

    fun noteWorking(camera: String, usedLevel: Int = level(camera)) {
        if (usedLevel in 0 until EXHAUSTED_LEVEL) {
            workingLevels[camera] = minOf(workingLevels[camera] ?: usedLevel, usedLevel)
        }
    }

    fun advance(camera: String, streamedMs: Long = 0L): Boolean {
        val current = level(camera)
        if (current >= EXHAUSTED_LEVEL) return false
        if (streamedMs >= workingStreamMs) {
            noteWorking(camera, current)
            return true
        }
        val next = current + 1
        levels[camera] = next
        if (next >= EXHAUSTED_LEVEL) {
            exhaustedAt[camera] = nowMs()
        }
        return true
    }

    companion object {
        const val EXHAUSTED_LEVEL = 3
        const val WORKING_STREAM_MS = 15_000L
        const val EXHAUSTED_COOLDOWN_MS = 120_000L
    }
}
