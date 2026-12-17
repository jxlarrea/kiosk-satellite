package me.jxl.kiosk_satellite

import android.content.Context
import android.os.Build

/**
 * The LEGACY (HAL1) cameras on this system build whose gralloc cannot allocate
 * the flexible YUV_420_888 buffer that CameraX ImageAnalysis asks for (issue
 * #1992, a Galaxy Tab Pro 10.1 on LineageOS 14.1).
 *
 * When a LEGACY camera session fails before its first frame, its camera id is
 * recorded here so the immediate retry and every later open on the same system
 * build skip ImageAnalysis and read frames from a SurfaceTexture Preview
 * instead. A new system build starts clean in case its HAL or gralloc changed.
 */
internal class CameraLegacyAnalysis(
    private val build: String,
    private val read: () -> String?,
    private val write: (String) -> Unit,
) {
    private fun cameras(): List<String> {
        val lines = read()?.lines() ?: return emptyList()
        return if (lines.firstOrNull() == build) lines.drop(1) else emptyList()
    }

    fun marked(camera: String): Boolean = camera in cameras()

    fun remember(camera: String): Boolean {
        val known = cameras()
        if (camera in known) return false
        write((listOf(build) + known + camera).joinToString("\n"))
        return true
    }

    companion object {
        private const val PREFS = "camera_legacy_analysis"
        private const val KEY = "cameras"

        fun of(context: Context): CameraLegacyAnalysis {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            return CameraLegacyAnalysis(
                Build.FINGERPRINT,
                { prefs.getString(KEY, null) },
                { prefs.edit().putString(KEY, it).apply() },
            )
        }
    }
}
