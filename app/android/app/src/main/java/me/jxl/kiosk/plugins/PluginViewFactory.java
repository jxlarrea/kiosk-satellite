// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

import android.content.Context;
import android.view.View;
import java.util.List;
import java.util.Map;

/**
 * SDK 1, view. Builds and updates a native Android view hosted inside Kiosk Satellite's shared view shell.
 * Every callback runs on the Android main thread.
 */
public interface PluginViewFactory {
    /** Build and return the body view for this plugin view. */
    View create(Context context, KsTheme theme, KsViewContext viewContext);

    /** The kiosk theme changed, for example between light and dark. Restyle the view. */
    default void onThemeChanged(View view, KsTheme theme) {}

    /** The view's layout class or full-bleed header inset changed. */
    default void onLayoutChanged(View view, KsViewContext viewContext) {}

    /** The active user profile changed, for example from the eyebrow switcher. */
    default void onUserChanged(View view, Map<String, Object> user) {}

    /** The user picked a mode tab in the host header bar. */
    default void onTabSelected(View view, String tabId) {}

    /** The user tapped an action button in the host header bar or narrow floating action button. */
    default void onAction(View view, String actionId) {}

    /**
     * System back or the header back arrow was pressed while {@link KsViewHeader#canGoBack()} is true.
     * Return true when the view stepped back internally, or false to close the view.
     */
    default boolean onBack(View view) { return false; }

    /** The view is now visible on screen, with any path arguments from a ks://view link. */
    default void onShow(View view, List<String> args) {}

    /** The view left the screen. Pause animations or timers until it shows again or is destroyed. */
    default void onHide(View view) {}

    /** Kiosk Satellite disposed the view. Stop animations and clear references to the view. */
    default void onDestroy(View view) {}
}
