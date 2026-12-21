// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * SDK 1, view. Updates the host-drawn header bar of a plugin view: the eyebrow trail, sub-step back button,
 * mode tabs and action buttons. Tabs or actions left untouched keep their manifest defaults.
 */
public final class KsViewHeader {
    private String trail;
    private boolean canGoBack;
    private String activeTab;
    private List<Map<String, Object>> tabs;
    private List<Map<String, Object>> actions;

    public static KsViewHeader create() { return new KsViewHeader(); }

    /** Optional label shown after a dot in the eyebrow, such as a detail step name. Null or empty clears it. */
    public KsViewHeader trail(String trail) { this.trail = trail; return this; }

    /**
     * When true, the top bar offers a back arrow and system back calls {@link PluginViewFactory#onBack} before
     * leaving the view.
     */
    public KsViewHeader canGoBack(boolean canGoBack) { this.canGoBack = canGoBack; return this; }

    /** Select the tab with this ID. Null leaves the current tab selected. */
    public KsViewHeader activeTab(String tabId) { this.activeTab = tabId; return this; }

    /** Add a mode tab to this header override. Calling this replaces the manifest's tab list, up to six tabs. */
    public KsViewHeader addTab(String id, String label) { return addTab(id, label, null); }

    /** Add a mode tab with an optional MDI icon name such as "mdi:calendar-today", up to six tabs. */
    public KsViewHeader addTab(String id, String label, String icon) {
        if (tabs == null) tabs = new ArrayList<>();
        Map<String, Object> entry = new LinkedHashMap<>();
        entry.put("id", id);
        entry.put("label", label);
        if (icon != null && !icon.isEmpty()) entry.put("icon", icon);
        tabs.add(Collections.unmodifiableMap(entry));
        return this;
    }

    /** Hide all mode tabs for this header state, for example while showing a detail sub-step. */
    public KsViewHeader clearTabs() {
        tabs = new ArrayList<>();
        return this;
    }

    /** Add a header action button, up to three actions. Primary actions move to a floating button on narrow screens. */
    public KsViewHeader addAction(String id, String label, String icon, boolean primary) {
        if (actions == null) actions = new ArrayList<>();
        Map<String, Object> entry = new LinkedHashMap<>();
        entry.put("id", id);
        entry.put("label", label);
        if (icon != null && !icon.isEmpty()) entry.put("icon", icon);
        entry.put("primary", primary);
        actions.add(Collections.unmodifiableMap(entry));
        return this;
    }

    /** Hide all header action buttons for this header state. */
    public KsViewHeader clearActions() {
        actions = new ArrayList<>();
        return this;
    }

    public String trail() { return trail; }
    public boolean canGoBack() { return canGoBack; }
    public String activeTab() { return activeTab; }
    /** Null when tabs were not overridden on this header object, or an unmodifiable list when overridden. */
    public List<Map<String, Object>> tabs() {
        return tabs == null ? null : Collections.unmodifiableList(tabs);
    }
    /** Null when actions were not overridden on this header object, or an unmodifiable list when overridden. */
    public List<Map<String, Object>> actions() {
        return actions == null ? null : Collections.unmodifiableList(actions);
    }
}
