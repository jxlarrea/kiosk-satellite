// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

import java.util.Map;

/**
 * SDK 1, dashboard.card. Draws one texture card: a native dashboard card whose template has a {@code texture} block
 * naming this renderer. KS makes one renderer for each card that shows it. Every method runs on the plugin's card
 * render thread, never the main thread, and must return promptly.
 *
 * <p>A renderer draws only when asked: KS calls {@link #onFrame} once the card appears and again after
 * {@link CardSurface#requestFrame()}. To animate, request the next frame from {@code onFrame}. KS spaces frames out so
 * each card keeps to its share of the CPU: a renderer that takes longer gets fewer frames, not a slower kiosk. Frames
 * stop while the card is not on screen.
 */
public interface CardRenderer {
    /** Makes the renderer of one card. {@code args} are the template block's {@code args}, worked out. */
    interface Factory {
        CardRenderer create(CardSurface surface, Map<String, Object> args);
    }

    /** Draw a frame, for example with {@link CardSurface#lockCanvas()}. {@code frameTimeNanos} is the display's frame time. */
    void onFrame(CardSurface surface, long frameTimeNanos);

    /** The card's size in pixels changed, or its surface was made again. The next frame follows. */
    default void onResize(CardSurface surface, int width, int height) {}

    /** The block's {@code args} changed, for example with the state of an entity they read. */
    default void onArgs(CardSurface surface, Map<String, Object> args) {}

    /**
     * A touch on a block with {@code touch} on, in the surface's pixels. {@code action} is one of the
     * {@code CardSurface.TOUCH_} constants.
     */
    default void onTouch(CardSurface surface, int action, float x, float y) {}

    /** The card left the dashboard. Release what the renderer holds. */
    default void onDestroy() {}
}
