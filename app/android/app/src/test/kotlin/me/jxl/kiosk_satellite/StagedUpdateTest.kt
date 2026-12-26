package me.jxl.kiosk_satellite

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class StagedUpdateTest {
    // From the Echo Dot (5th gen).
    private val dot = listOf(
        "/dev/root / ext4 ro,seclabel,relatime 0 0",
        "tmpfs /mnt tmpfs rw,seclabel,nosuid,nodev,noexec,relatime,mode=755,gid=1000 0 0",
        "tmpfs /mnt/vendor/ks-updates tmpfs rw,seclabel,size=163840k,mode=777 0 0",
        "ubi0:userdata /data ubifs rw,seclabel,nosuid,nodev,noatime,ubi=0,vol=12 0 0",
        "ubi0:userdata /data/user/0 ubifs rw,seclabel,nosuid,nodev,noatime,ubi=0,vol=12 0 0",
        "tmpfs /data_mirror tmpfs rw,seclabel,nosuid,nodev,noexec,mode=700,gid=1000 0 0",
    )

    @Test
    fun findsTheFolderTheImageKeepsInMemory() {
        assertTrue(StagedUpdate.inMemory("/mnt/vendor/ks-updates", dot))
        assertTrue(StagedUpdate.inMemory("/mnt/vendor/ks-updates/update.apk", dot))
    }

    @Test
    fun leavesStorageAlone() {
        val cache = "/data/user/0/me.jxl.kiosk_satellite/cache/updates/update.apk"
        assertFalse(StagedUpdate.inMemory(cache, dot))
        // Android 11 and newer mount a tmpfs above the app data folders.
        assertFalse(
            StagedUpdate.inMemory(
                cache,
                dot + "tmpfs /data/user tmpfs rw,seclabel 0 0" +
                    "/dev/dm-5 /data/user/0 f2fs rw,seclabel 0 0",
            ),
        )
        assertFalse(StagedUpdate.inMemory("/mnt2/update.apk", dot))
        assertFalse(StagedUpdate.inMemory(cache, emptyList()))
    }

    @Test
    fun theLaterMountOnAFolderWins() {
        val twice = dot + "/dev/block/sda /mnt/vendor/ks-updates ext4 rw 0 0"
        assertFalse(StagedUpdate.inMemory("/mnt/vendor/ks-updates/update.apk", twice))
    }
}
