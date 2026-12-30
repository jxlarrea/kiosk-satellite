// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

/**
 * SDK 1, visualizer and playback.audio. One look at the music, up to 60 times a second. It is measured before the volume
 * and ducking and arrives as its sound is heard, not when it was decoded. The arrays are reused once the callback
 * returns, so copy what you keep.
 */
public final class AudioFrame {
    /** The music this device plays. */
    public static final String PLAYBACK = "playback";
    /** The music in the room, heard through the microphone while it plays on another speaker. */
    public static final String MICROPHONE = "microphone";

    /** What a frame is made from. KS fills one in. Tests may too. */
    public static final class Values {
        public String source = PLAYBACK;
        public long timestampNanos;
        public int sampleRate = 48000;
        public float gain = 1f;
        public float rmsLeft, rmsRight, peakLeft, peakRight, loudness;
        public float bass, mid, treble;
        public float onset, beatPhase, bpm;
        public boolean beat, downbeat;
        public float[] spectrumLeft = new float[0], spectrumRight = new float[0];
        public float[] waveformLeft = new float[0], waveformRight = new float[0];
        public float[] fftLeft = new float[0], fftRight = new float[0];
    }

    private final String source;
    private final long timestampNanos;
    private final int sampleRate;
    private final float gain;
    private final float rmsLeft, rmsRight, peakLeft, peakRight, loudness;
    private final float bass, mid, treble;
    private final float onset, beatPhase, bpm;
    private final boolean beat, downbeat;
    private final float[] spectrumLeft, spectrumRight, waveformLeft, waveformRight, fftLeft, fftRight;

    public AudioFrame(Values v) {
        source = v.source;
        timestampNanos = v.timestampNanos;
        sampleRate = v.sampleRate;
        gain = v.gain;
        rmsLeft = v.rmsLeft;
        rmsRight = v.rmsRight;
        peakLeft = v.peakLeft;
        peakRight = v.peakRight;
        loudness = v.loudness;
        bass = v.bass;
        mid = v.mid;
        treble = v.treble;
        onset = v.onset;
        beatPhase = v.beatPhase;
        bpm = v.bpm;
        beat = v.beat;
        downbeat = v.downbeat;
        spectrumLeft = v.spectrumLeft;
        spectrumRight = v.spectrumRight;
        waveformLeft = v.waveformLeft;
        waveformRight = v.waveformRight;
        fftLeft = v.fftLeft;
        fftRight = v.fftRight;
    }

    /** PLAYBACK or MICROPHONE. */
    public String source() { return source; }
    /** When this sound is heard, on the System.nanoTime() clock. */
    public long timestampNanos() { return timestampNanos; }
    /** The rate of the waveform in Hz. The raw FFT reaches half of it. */
    public int sampleRate() { return sampleRate; }
    /** What the levels, waveform and FFT were multiplied by: 1 for playback, the automatic boost for the microphone. */
    public float gain() { return gain; }

    /** RMS level of the left channel, 0 to 1. */
    public float rmsLeft() { return rmsLeft; }
    /** RMS level of the right channel, 0 to 1. */
    public float rmsRight() { return rmsRight; }
    /** Highest sample of the left channel, 0 to 1. */
    public float peakLeft() { return peakLeft; }
    /** Highest sample of the right channel, 0 to 1. */
    public float peakRight() { return peakRight; }
    /** How loud it sounds next to the rest of the song, 0 to 1. */
    public float loudness() { return loudness; }

    /** The low end of both channels, 0 to 1. */
    public float bass() { return bass; }
    /** The middle of both channels, 0 to 1. */
    public float mid() { return mid; }
    /** The high end of both channels, 0 to 1. */
    public float treble() { return treble; }

    /** Strength of the last hit, 1 as it lands and falling to 0. */
    public float onset() { return onset; }
    /** True on the first frame of a beat. */
    public boolean beat() { return beat; }
    /** True on a beat that sounds like the first of its bar. A best guess. */
    public boolean downbeat() { return downbeat; }
    /** Runs from 0 to 1 between beats, 0 while the tempo is unknown. */
    public float beatPhase() { return beatPhase; }
    /** Beats per minute, 0 while the tempo is unknown. */
    public float bpm() { return bpm; }

    /** Left channel by frequency from low to high, 0 to 1. Leveled, so quiet and loud songs fill the same range. */
    public float[] spectrumLeft() { return spectrumLeft; }
    /** Right channel by frequency from low to high, 0 to 1. */
    public float[] spectrumRight() { return spectrumRight; }
    /** The last 1,024 samples of the left channel, -1 to 1. Empty unless you asked for the waveform. */
    public float[] waveformLeft() { return waveformLeft; }
    /** The last 1,024 samples of the right channel, -1 to 1. Empty unless you asked for the waveform. */
    public float[] waveformRight() { return waveformRight; }
    /** 1,024 FFT magnitudes of the left channel, 1 for a full scale tone. Empty unless you asked for the FFT. */
    public float[] fftLeft() { return fftLeft; }
    /** 1,024 FFT magnitudes of the right channel, 1 for a full scale tone. Empty unless you asked for the FFT. */
    public float[] fftRight() { return fftRight; }
}
