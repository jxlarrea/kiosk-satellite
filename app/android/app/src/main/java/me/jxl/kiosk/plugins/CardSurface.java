// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

import android.graphics.Canvas;
import android.view.Surface;

/** SDK 1, dashboard.card. The surface of one texture card, which KS shows in the card. */
public interface CardSurface {
    int TOUCH_DOWN = 0;
    int TOUCH_MOVE = 1;
    int TOUCH_UP = 2;
    int TOUCH_CANCEL = 3;

    /** The surface's width in pixels. */
    int width();
    /** The surface's height in pixels. */
    int height();
    /** Pixels per dp, the kiosk's UI scale included. */
    float density();

    /**
     * A hardware canvas over the whole surface, or null while the surface is gone, for example while KS is in the
     * background. Draw everything each frame, then call {@link #unlockCanvasAndPost}.
     */
    Canvas lockCanvas();
    /** Shows what was drawn on a canvas from {@link #lockCanvas()}. */
    void unlockCanvasAndPost(Canvas canvas);

    /**
     * The surface itself, for a renderer that draws with OpenGL ES, or null while it is gone. It can change after
     * {@link CardRenderer#onResize}: make the EGL surface again then.
     */
    Surface surface();

    /** Asks for another {@link CardRenderer#onFrame}, as soon as the card's CPU share allows. */
    void requestFrame();

    /** The shortest time between frames the card's CPU share allows now, in nanoseconds. */
    long frameIntervalNanos();
}
