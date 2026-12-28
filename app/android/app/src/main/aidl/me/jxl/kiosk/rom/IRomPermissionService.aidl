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
 * Optional privileged permission-grant service exposed by a custom ROM.
 *
 * Allows stripped custom ROMs that omit com.android.settings to re-grant
 * Kiosk Satellite's runtime permissions, AppOps, battery exemption and bound
 * services on demand. Implementations MUST verify that Binder.getCallingUid()
 * belongs to me.jxl.kiosk_satellite signed with the official release key.
 */
interface IRomPermissionService {
    /**
     * Grant the requested Kiosk Satellite permission keys (for example
     * "microphone", "camera", "notifications", "batteryOptimizations",
     * "overlay", "location", "bluetoothScan", "bluetoothConnect",
     * "writeSettings", "allFiles", "usageAccess", "notificationAccess",
     * "deviceAdmin", "uiGuard"), or all Kiosk Satellite grants when empty.
     */
    boolean grantPermissions(in String[] keys);
}
