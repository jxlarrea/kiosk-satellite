package me.jxl.kiosk_satellite.sendspin

import android.app.Application
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.PlaybackState
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [29], manifest = Config.NONE, application = Application::class)
class SendspinMediaSessionTest {
    private fun actions(commands: List<String>, durationMs: Long = 180_000) =
        SendspinMediaSession.actionsFor(commands, durationMs)

    @Test fun playAndPauseTogetherAlsoOfferTheToggle() {
        assertEquals(
            PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE,
            actions(listOf("play", "pause")),
        )
        assertEquals(PlaybackState.ACTION_PLAY, actions(listOf("play")))
    }

    @Test fun transportCommandsMapToTheirActions() {
        assertEquals(
            PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS or
                PlaybackState.ACTION_STOP,
            actions(listOf("next", "previous", "stop", "shuffle", "repeat_all")),
        )
    }

    @Test fun seekNeedsAKnownDuration() {
        assertEquals(PlaybackState.ACTION_SEEK_TO, actions(listOf("seek")))
        assertEquals(0L, actions(listOf("seek"), durationMs = 0))
        assertEquals(0L, actions(listOf("seek"), durationMs = -1))
    }

    @Test fun aServerThatNeverReportedGetsTheTransportBasics() {
        assertEquals(
            listOf("play", "pause", "next", "previous"),
            SendspinMediaSession.effectiveCommands(emptyList()),
        )
        assertEquals(listOf("play"), SendspinMediaSession.effectiveCommands(listOf("play")))
    }

    @Test fun buttonsShowTheToggleForTheCurrentState() {
        val all = listOf("play", "pause", "next", "previous")
        assertEquals(listOf("previous", "pause", "next"), SendspinMediaSession.buttonsFor(all, playing = true))
        assertEquals(listOf("previous", "play", "next"), SendspinMediaSession.buttonsFor(all, playing = false))
        assertEquals(listOf("play"), SendspinMediaSession.buttonsFor(listOf("play"), playing = false))
        assertEquals(emptyList<String>(), SendspinMediaSession.buttonsFor(listOf("play"), playing = true))
    }

    @Test fun applySessionMetadataFallsBackWithoutBitmapWhenParcelBlobFails() {
        val art = Bitmap.createBitmap(16, 16, Bitmap.Config.ARGB_8888)
        val withArt = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, "Midnight City")
            .putString(MediaMetadata.METADATA_KEY_ARTIST, "M83")
            .putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, art)
            .build()
        val withoutArt = {
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, "Midnight City")
                .putString(MediaMetadata.METADATA_KEY_ARTIST, "M83")
                .build()
        }

        var accepted: MediaMetadata? = null
        val keptArt = SendspinMediaSession.applySessionMetadata(
            setMetadata = { candidate ->
                if (candidate.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART) != null) {
                    throw RuntimeException("Could not copy bitmap to parcel blob.")
                }
                accepted = candidate
            },
            withArtwork = withArt,
            withoutArtwork = withoutArt,
        )

        assertFalse(keptArt)
        assertNotNull(accepted)
        assertEquals("Midnight City", accepted?.getString(MediaMetadata.METADATA_KEY_TITLE))
        assertEquals("M83", accepted?.getString(MediaMetadata.METADATA_KEY_ARTIST))
        assertNull(accepted?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART))

        var normalAccepted: MediaMetadata? = null
        assertTrue(
            SendspinMediaSession.applySessionMetadata(
                setMetadata = { normalAccepted = it },
                withArtwork = withArt,
                withoutArtwork = withoutArt,
            ),
        )
        assertNotNull(normalAccepted?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART))
    }
}
