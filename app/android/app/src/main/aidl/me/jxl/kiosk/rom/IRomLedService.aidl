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
 * Status LED controller exposed by a custom Android ROM.
 *
 * Kiosk Satellite renders animations in Dart and streams RGB frames to the
 * ROM service so hardware rings, linear light bars and single RGB indicators
 * work without device-specific animation code.
 */
interface IRomLedService {
    /**
     * Describe the LED hardware as a JSON object:
     * - id (String): stable identifier, e.g. "status_bar"
     * - name (String): human-readable label, e.g. "Status light bar"
     * - pixels (int): number of addressable RGB LEDs (1 or more)
     * - layout (String): "ring", "strip" or "single"
     */
    String describe();

    /**
     * Paint one frame across all LEDs as {@code 6 * pixels} uppercase hex
     * characters ("RRGGBB" per pixel in order).
     */
    boolean setFrame(String rgbHex);

    /** Turn all status LEDs off. */
    boolean clear();
}
