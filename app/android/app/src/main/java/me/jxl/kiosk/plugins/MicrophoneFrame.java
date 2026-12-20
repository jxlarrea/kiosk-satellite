// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

/**
 * SDK 1, microphone. One chunk of 16-bit signed little-endian PCM from openMicrophone, after echo cancellation,
 * noise suppression and microphone gain. The data belongs to the plugin.
 */
public final class MicrophoneFrame {
    private final int sampleRate;
    private final int channels;
    private final long timestampNanos;
    private final byte[] data;

    public MicrophoneFrame(int sampleRate, int channels, long timestampNanos, byte[] data) {
        this.sampleRate = sampleRate;
        this.channels = channels;
        this.timestampNanos = timestampNanos;
        this.data = data;
    }

    /** Sample rate in Hz (16000). */
    public int sampleRate() { return sampleRate; }
    /** Channel count (1, mono). */
    public int channels() { return channels; }
    /** Samples per channel in this frame. */
    public int sampleCount() { return channels > 0 ? data.length / (2 * channels) : 0; }
    /** Capture time of the first sample on the System.nanoTime() clock. */
    public long timestampNanos() { return timestampNanos; }
    /** 16-bit signed little-endian PCM bytes (sampleCount * channels * 2). */
    public byte[] data() { return data; }
    /** 16-bit signed PCM samples (-32768 to 32767) unpacked into a new array. */
    public short[] samples() {
        int count = data.length / 2;
        short[] out = new short[count];
        for (int i = 0, b = 0; i < count; i++, b += 2) {
            out[i] = (short) ((data[b] & 0xff) | (data[b + 1] << 8));
        }
        return out;
    }
}
