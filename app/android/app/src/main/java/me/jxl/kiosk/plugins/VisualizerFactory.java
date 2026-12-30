// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

import android.content.Context;

/** SDK 1, visualizer. Builds the view of a visualizer each time Now Playing shows it, on the Android main thread. */
public interface VisualizerFactory {
    /** The context's density includes the kiosk's UI scale. */
    VisualizerView create(Context context, KsTheme theme);
}
