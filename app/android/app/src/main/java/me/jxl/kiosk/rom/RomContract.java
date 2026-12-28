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
 * Public constants for custom Android ROMs integrating with Kiosk Satellite.
 *
 * A ROM can place a readable JSON manifest at {@link #SYSTEM_MANIFEST_PATH},
 * {@link #PRODUCT_MANIFEST_PATH} or {@link #VENDOR_MANIFEST_PATH} and
 * optionally expose any of the Binder services in {@code me.jxl.kiosk.rom}.
 */
public final class RomContract {
    private RomContract() {}

    /** Package name of the official Kiosk Satellite release APK. */
    public static final String KIOSK_SATELLITE_PACKAGE = "me.jxl.kiosk_satellite";

    /** World-readable (0644) ROM manifest paths probed in order. */
    public static final String SYSTEM_MANIFEST_PATH = "/system/etc/kiosk-satellite/rom.json";
    public static final String PRODUCT_MANIFEST_PATH = "/product/etc/kiosk-satellite/rom.json";
    public static final String VENDOR_MANIFEST_PATH = "/vendor/etc/kiosk-satellite/rom.json";

    /** Default intent action and Binder descriptor for ROM OTA updates. */
    public static final String ACTION_UPDATE_SERVICE = "me.jxl.kiosk.rom.IRomUpdateService";

    /** Broadcast sent by the ROM updater whenever its status JSON changes. */
    public static final String ACTION_SYSTEM_UPDATE_CHANGED =
            "me.jxl.kiosk_satellite.rom.SYSTEM_UPDATE_CHANGED";

    /** Default intent action and Binder descriptor for status LEDs. */
    public static final String ACTION_LED_SERVICE = "me.jxl.kiosk.rom.IRomLedService";

    /** Default intent action and Binder descriptor for claiming volume buttons. */
    public static final String ACTION_BUTTON_SERVICE = "me.jxl.kiosk.rom.IRomButtonService";

    /** Default intent action and Binder descriptor for privileged permission grants. */
    public static final String ACTION_PERMISSION_SERVICE = "me.jxl.kiosk.rom.IRomPermissionService";

    /** Broadcast sent on Action button press and release (boolean extra "down", long "eventTime"). */
    public static final String ACTION_BUTTON_BROADCAST =
            "me.jxl.kiosk_satellite.rom.ACTION_BUTTON";

    /** Broadcast sent on arbitrary hardware button events (int "keyCode", boolean "down", long "eventTime"). */
    public static final String ACTION_BUTTON_EVENT =
            "me.jxl.kiosk_satellite.rom.BUTTON_EVENT";

    /** Broadcast sent when volume buttons are claimed (String extra "direction": "up" or "down"). */
    public static final String ACTION_VOLUME_BUTTON =
            "me.jxl.kiosk_satellite.rom.VOLUME_BUTTON";

    /** Broadcast sent when hardware microphone mute changes (boolean extra "muted"). */
    public static final String ACTION_MIC_MUTE_CHANGED =
            "me.jxl.kiosk_satellite.rom.MICROPHONE_MUTE_CHANGED";

    /**
     * Sticky or regular broadcast sent when a physical privacy switch or
     * camera shutter changes state.
     *
     * Extras:
     * - "micMuted" (boolean): whether the microphone is muted by hardware.
     * - "micHardwareLocked" (boolean): true when a physical slide switch holds
     *   the microphone muted so software cannot unmute it.
     * - "cameraBlocked" (boolean): true when a physical camera shutter or
     *   hardware gate blocks the camera.
     */
    public static final String ACTION_PRIVACY_STATE_CHANGED =
            "me.jxl.kiosk_satellite.rom.PRIVACY_STATE_CHANGED";
}
