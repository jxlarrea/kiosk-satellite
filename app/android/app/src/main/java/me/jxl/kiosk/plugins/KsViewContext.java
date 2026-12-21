// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

import android.view.View;
import java.util.List;
import java.util.Map;

/**
 * SDK 1, view. Host context and controls for one mounted native plugin view: layout class, full-bleed header
 * clearance, active tab, active user profile, live header updates and touch claims against Compass swipes.
 */
public interface KsViewContext {
    /** Tablet or large display (at least 640 dp wide and 600 dp tall). */
    String LAYOUT_ROOMY = "roomy";
    /** Wide and short display under 600 dp tall, such as Echo Show 5 in landscape. */
    String LAYOUT_SHORT = "short";
    /** Narrow display under 640 dp wide, such as a phone in portrait. */
    String LAYOUT_NARROW = "narrow";

    /** The view's key from the plugin manifest. */
    String key();

    /** Current responsive layout class: {@link #LAYOUT_ROOMY}, {@link #LAYOUT_SHORT} or {@link #LAYOUT_NARROW}. */
    String layoutClass();

    /** True when the manifest sets layout to "full_bleed" so the view runs edge-to-edge behind the floating header. */
    boolean isFullBleed();

    /**
     * Top inset in dp occupied by the floating header in full-bleed mode, or 0 in standard mode where the host
     * already places the view below the header bar.
     */
    int headerInsetDp();

    /** Currently selected header tab ID, or an empty string when the view has no tabs. */
    String activeTab();

    /** Active kiosk user profile: id, name, isGuest, color, personEntity and role. */
    Map<String, Object> activeUser();

    /** Path arguments passed when the view was opened from a ks://view link, empty otherwise. */
    List<String> args();

    /** Update the host-drawn header bar (trail, back button, tabs, active tab or actions). Safe from any thread. */
    void setHeader(KsViewHeader header);

    /**
     * Mark an interactive child view whose horizontal or vertical drags belong to the plugin rather than Compass
     * navigation, such as a custom canvas, pad or range control. Standard scrollable views and SeekBars are
     * detected automatically.
     */
    void claimTouch(View view, boolean horizontal, boolean vertical);

    /** Close this view, returning to the Compass center when placed on a side arm. Safe from any thread. */
    void close();
}
