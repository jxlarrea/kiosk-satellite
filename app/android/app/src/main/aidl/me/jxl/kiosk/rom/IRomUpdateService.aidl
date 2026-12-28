/*
 * Copyright 2026 Xavier Larrea
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

package me.jxl.kiosk.rom;

/**
 * Over-the-air system update interface exposed by a custom Android ROM.
 *
 * Broadcast {@code me.jxl.kiosk_satellite.rom.SYSTEM_UPDATE_CHANGED} (or the
 * custom action named in {@code rom.json}) whenever the status JSON changes.
 */
interface IRomUpdateService {
    /**
     * Current updater state as a JSON object:
     * - current (String): installed ROM version, e.g. "2026.12.1"
     * - latest (String): newest available version, or current when up to date
     * - available (boolean): true when a newer release can be installed
     * - notes (String): markdown release notes for available releases
     * - url (String): release web page URL
     * - state (String): "idle", "checking", "downloading", "verifying",
     *   "installing", "reboot_required" or "failed"
     * - progress (number, optional): 0.0 to 1.0 while downloading or installing
     * - error (String): why the last install failed, or ""
     * - checkError (String): why the last check failed, or ""
     * - checked (long): epoch milliseconds when the release source last answered
     * - rebootMode (String, optional): "single", "dual" or "seamless"
     * - customUrl (String, optional): custom OTA feed URL currently active, or ""
     */
    String status();

    /** Start checking for a newer ROM release. Returns false if busy. */
    boolean check();

    /**
     * Download, verify and install the newest ROM release.
     * The ROM service must verify the caller is authorized (root, system, shell,
     * device owner or the official signed Kiosk Satellite package).
     */
    boolean install();

    /**
     * Reboot to finish switching slots when {@code state} is "reboot_required"
     * on a seamless A/B update_engine ROM.
     */
    boolean completeReboot();

    /**
     * Point the ROM updater at a custom offline release feed URL, or "" to
     * return to the ROM's default release feed.
     */
    boolean setCustomUrl(String url);
}
