// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

import android.content.Context;
import android.widget.FrameLayout;

/**
 * SDK 1, visualizer. The view of one visualizer. Draw in onDraw and call invalidate from onAudio, or add child views.
 * Every callback runs on the Android main thread. The view is transparent over the blurred album art and KS draws its
 * words and buttons on top. Touches stay with KS.
 */
public abstract class VisualizerView extends FrameLayout {
    public VisualizerView(Context context) {
        super(context);
        setWillNotDraw(false);
    }

    /** The space, the colors or the intensity changed. Called before the first frame. */
    public void onStage(VisualizerStage stage) {}
    /** The song, its cover or the lyric line changed. */
    public void onTrack(VisualizerTrack track) {}
    /** Music started or paused. Frames stop shortly after a pause, so let the drawing settle. */
    public void onPlaying(boolean playing) {}
    /** The sound being heard now. A frame that arrives while this call still runs is skipped. */
    public void onAudio(AudioFrame frame) {}
    /** KS removed the view. Stop its animations and drop references to it. */
    public void onDestroy() {}
}
