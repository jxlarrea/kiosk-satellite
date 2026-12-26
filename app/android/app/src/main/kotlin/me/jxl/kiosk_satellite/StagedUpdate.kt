package me.jxl.kiosk_satellite

import android.util.Log
import java.io.File
import java.io.IOException

/**
 * Whether a downloaded update waits in RAM instead of storage.
 *
 * The image of the 5th generation Echo Dot links the app's cache/updates to a
 * tmpfs, since its storage cannot hold the download next to the installer's
 * own copy. An APK left there takes about 100 MB of the device's 465 MB of
 * RAM until it is deleted, so there it goes as soon as the installer has its
 * copy. Everywhere else the file stays: a declined install reuses it (issue
 * #170) and a refused silent install goes through the confirm screen with it
 * (issue #768).
 */
object StagedUpdate {
    private const val TAG = "StagedUpdate"
    private val MEMORY = setOf("tmpfs", "ramfs")

    fun inMemory(path: File): Boolean = try {
        // The canonical path follows the image's link to the real folder.
        inMemory(path.canonicalPath, File("/proc/self/mounts").readLines())
    } catch (e: IOException) {
        Log.w(TAG, "could not tell where updates are staged: $e")
        false
    }

    /** [mounts] as /proc/self/mounts lists them. The deepest mount holding
     *  [path] decides, and of two on one folder the later covers the other. */
    internal fun inMemory(path: String, mounts: List<String>): Boolean {
        var deepest = -1
        var type = ""
        for (line in mounts) {
            val fields = line.split(' ')
            if (fields.size < 3) continue
            val folder = fields[1].trimEnd('/')
            if (path != folder && !path.startsWith("$folder/")) continue
            if (folder.length < deepest) continue
            deepest = folder.length
            type = fields[2]
        }
        return type in MEMORY
    }

    /** Called once the installer holds a full copy of [apk], before the commit. */
    fun release(apk: File) {
        if (!inMemory(apk)) return
        if (apk.delete()) Log.i(TAG, "deleted ${apk.name} from memory before the install")
        else Log.w(TAG, "could not delete ${apk.name} from memory")
    }
}
