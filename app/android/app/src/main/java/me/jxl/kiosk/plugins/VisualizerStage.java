// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

import android.graphics.RectF;

/** SDK 1, visualizer. The space a visualizer gets, in pixels of its own view. It changes with the layout and the screen. */
public final class VisualizerStage {
    private final RectF bounds;
    private final RectF focus;
    private final RectF cover;
    private final String layout;
    private final String panel;
    private final int[] colors;
    private final float intensity;

    /** Built by KS. Tests may build one. */
    public VisualizerStage(RectF bounds, RectF focus, RectF cover, String layout, String panel, int[] colors, float intensity) {
        this.bounds = bounds;
        this.focus = focus;
        this.cover = cover;
        this.layout = layout;
        this.panel = panel;
        this.colors = colors;
        this.intensity = intensity;
    }

    /** The whole view. Draw edge to edge. */
    public RectF bounds() { return new RectF(bounds); }
    /** The part no title, button or lyric covers. Center on it. */
    public RectF focus() { return new RectF(focus); }
    /** Where the album art goes, or null when the spec does not draw it. */
    public RectF cover() { return cover == null ? null : new RectF(cover); }
    /** "vertical", "horizontal" or "art_only". */
    public String layout() { return layout; }
    /** "lyrics", "queue" or null when neither is open. */
    public String panel() { return panel; }
    /** Four ARGB colors, brightest first, from the album art or the color the user picked. */
    public int[] colors() { return colors.clone(); }
    /** The Intensity setting, 0.5 to 2. The frames do not include it, so scale your movement by it. */
    public float intensity() { return intensity; }
}
