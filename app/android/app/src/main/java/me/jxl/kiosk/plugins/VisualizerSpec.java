// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

/** SDK 1, visualizer. What a visualizer draws and which data it needs. */
public final class VisualizerSpec {
    private boolean drawsCover;
    private int bands = 64;
    private int framesPerSecond = 60;
    private boolean waveform;
    private boolean fft;
    private String thumbnail;

    /**
     * The visualizer draws the album art itself, at the stage's cover place. Off by default: KS then shows a small
     * cover beside the title when Show album art is on.
     */
    public VisualizerSpec drawsCover(boolean draws) { this.drawsCover = draws; return this; }
    /** Spectrum bands per channel, 16 to 256. 64 by default. */
    public VisualizerSpec bands(int bands) { this.bands = bands; return this; }
    /** Frames a second at most, 10 to 60. 60 by default. */
    public VisualizerSpec framesPerSecond(int fps) { this.framesPerSecond = fps; return this; }
    /** Fill in the waveform. Off by default. */
    public VisualizerSpec waveform(boolean on) { this.waveform = on; return this; }
    /** Fill in the raw FFT. Off by default. */
    public VisualizerSpec fft(boolean on) { this.fft = on; return this; }
    /** Picture for the picker, a PNG, JPEG or WebP under assets/ of at most 256 KB. 16:10 fits best. */
    public VisualizerSpec thumbnail(String asset) { this.thumbnail = asset; return this; }

    public boolean drawsCover() { return drawsCover; }
    public int bands() { return bands; }
    public int framesPerSecond() { return framesPerSecond; }
    public boolean waveform() { return waveform; }
    public boolean fft() { return fft; }
    public String thumbnail() { return thumbnail; }
}
