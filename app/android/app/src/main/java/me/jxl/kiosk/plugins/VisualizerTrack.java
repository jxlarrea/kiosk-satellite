// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

import android.graphics.Bitmap;

/** SDK 1, visualizer. The song that plays. */
public final class VisualizerTrack {
    private final String title;
    private final String artist;
    private final String album;
    private final String lyric;
    private final long durationMs;
    private final Bitmap cover;

    /** Built by KS. Tests may build one. */
    public VisualizerTrack(String title, String artist, String album, String lyric, long durationMs, Bitmap cover) {
        this.title = title;
        this.artist = artist;
        this.album = album;
        this.lyric = lyric;
        this.durationMs = durationMs;
        this.cover = cover;
    }

    public String title() { return title; }
    public String artist() { return artist; }
    public String album() { return album; }
    /** The synchronized lyric line being sung, or an empty string. */
    public String lyric() { return lyric; }
    /** Length in milliseconds, 0 when unknown. */
    public long durationMs() { return durationMs; }
    /** The album art, or null while it loads or when there is none. Do not recycle it. */
    public Bitmap cover() { return cover; }
}
