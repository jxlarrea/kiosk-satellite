# Custom Android ROM Integration Guide

This guide covers how to integrate a custom Android ROM (such as a LineageOS or AOSP port for a smart display, wall panel, smart clock or smart speaker) with Kiosk Satellite.

By adopting the manifest and service contracts below, a custom ROM can:

- Display ROM details, links and version information in **Settings > About > System** on both the device and the Remote Admin.
- Expose signed over-the-air (OTA) ROM updates through Kiosk Satellite and Home Assistant's **Firmware** update entity.
- Pre-configure hardware-specific defaults, pinned settings, renderer flags, calibrated microphone base gain and speaker equalizer presets.
- Drive status LED rings, edge light bars and single RGB indicators through Kiosk Satellite's **LED Control** engine.
- Forward hardware buttons, volume-button player claims and physical microphone or camera privacy switch states.
- Pre-grant all required Android permissions and Device Owner privileges without on-screen prompts.

The Binder service interfaces and public constants under `app/android/app/src/main/aidl/me/jxl/kiosk/rom/` and `app/android/app/src/main/java/me/jxl/kiosk/rom/` are licensed under the **Apache License 2.0** so open-source and custom ROM trees can copy and implement them freely.

---

## Licensing and Commercial Devices

Kiosk Satellite is licensed under [CC BY-NC-ND 4.0](../LICENSE) and is free for personal, non-commercial use. The KS-AEC echo cancellation engine and neural model inside the APK are covered by the [Kiosk Satellite KS-AEC License](../KS-AEC-LICENSE.md).

Follow these rules when building or distributing a ROM:

1. **Never redistribute modified Kiosk Satellite builds.** Do not patch, repackage, re-sign or extract libraries or models (such as `libks_aec.so` or wake word assets) from the Kiosk Satellite APK.
2. **Do not bundle an APK inside `system.img`, `product.img` or `vendor.img`.** Kiosk Satellite ships frequent releases, so an APK baked into a ROM partition is outdated almost immediately, consumes `/system` space on tight flash layouts and complicates architecture-split updates. Instead, download the official release into `/data/app` during setup or let the user provide the APK.
3. **Commercial devices and commercial marketing require a separate license.** A commercial hardware maker or commercial ROM vendor may include an option in the device's out-of-box setup (OOBE) that lets the end user download and install the unmodified official Kiosk Satellite APK from GitHub for personal, non-commercial use. However, **commercial vendors are not permitted to advertise, market or promote their device alongside Kiosk Satellite** (or use the Kiosk Satellite name, logo or badges on product pages, store listings, packaging or promotional material) without a separate license. Contact the author for inquiries.

---

## "Works with Kiosk Satellite" Badges

Non-commercial community custom ROM projects are welcome to add a **Works with Kiosk Satellite** badge to their repository README and device documentation.

All badges are pure vector SVGs with outlined text paths so they render identically across GitHub, GitLab, documentation sites and mobile browsers. Three layouts are available in light and dark variants under [`assets/badges/`](../assets/badges/):

### Standard Badge (56 px tall)

Recommended for the top of a custom ROM README or installation section. Uses `<picture>` so GitHub automatically switches between the dark and light badge to match the reader's theme:

```html
<a href="https://kiosksatellite.com">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/jxlarrea/kiosk-satellite/main/assets/badges/works-with-kiosk-satellite-dark.svg">
    <img alt="Works with Kiosk Satellite" src="https://raw.githubusercontent.com/jxlarrea/kiosk-satellite/main/assets/badges/works-with-kiosk-satellite.svg" height="56">
  </picture>
</a>
```

Plain Markdown (light or dark directly):

```markdown
[![Works with Kiosk Satellite](https://raw.githubusercontent.com/jxlarrea/kiosk-satellite/main/assets/badges/works-with-kiosk-satellite.svg)](https://kiosksatellite.com)
```

### Compact Shield Badge (28 px tall)

Designed to sit inline next to release, Android version and license shields:

```html
<a href="https://kiosksatellite.com">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/jxlarrea/kiosk-satellite/main/assets/badges/works-with-kiosk-satellite-compact-dark.svg">
    <img alt="Works with Kiosk Satellite" src="https://raw.githubusercontent.com/jxlarrea/kiosk-satellite/main/assets/badges/works-with-kiosk-satellite-compact.svg" height="28">
  </picture>
</a>
```

### Vertical Stacked Badge (105 px tall)

Designed for documentation sidebars and device comparison grids:

```html
<a href="https://kiosksatellite.com">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/jxlarrea/kiosk-satellite/main/assets/badges/works-with-kiosk-satellite-vertical-dark.svg">
    <img alt="Works with Kiosk Satellite" src="https://raw.githubusercontent.com/jxlarrea/kiosk-satellite/main/assets/badges/works-with-kiosk-satellite-vertical.svg" height="105">
  </picture>
</a>
```

---

## Loading Kiosk Satellite During OOBE

Because Kiosk Satellite should not be pre-bundled in the ROM image, the preferred onboarding flow is for the ROM's first-boot setup wizard (or first-boot bootstrapper on headless speakers) to install the latest unmodified APK into `/data/app` once the device is configured.

### 1. Wait for Network and Clock Synchronization First

Many out-of-life smart displays and smart speakers have no coin-cell RTC battery and boot with the system clock set to 1970. HTTPS requests to `api.github.com` and `github.com` will fail certificate validation until NTP updates the system clock. Ensure your OOBE or boot installer waits for a valid system year (2026 or later) after joining Wi-Fi or Ethernet before starting HTTPS downloads.

### 2. Support Both Internet and Restricted-Network Installations

Offer three ways for the end user to load Kiosk Satellite:

1. **Direct GitHub Download (Recommended default):**
   - Query `https://api.github.com/repos/jxlarrea/kiosk-satellite/releases/latest`.
   - Read `ro.product.cpu.abi` (`arm64-v8a`, `armeabi-v7a` or `x86_64`) and pick the matching `kiosk-satellite-<tag>.<abi>.apk` asset URL. Fall back to the universal `kiosk-satellite-<tag>.apk` only if no architecture match is found. Picking the architecture split saves over 50 MB of download and `/data` space and matches what Kiosk Satellite's own updater selects later ([APK Downloads](updates.md#apk-downloads)).
   - Verify the downloaded file's SHA-256 against the asset's `digest` field in GitHub's release JSON before calling `pm install -r`.
2. **Custom Repository URL (Local Mirror on an Isolated VLAN):**
   - Kiosks on an IoT VLAN with no internet access often mirror releases on a local NAS using Kiosk Satellite's [Custom Repository](updates.md#custom-repository) folder layout (`releases.json` + APKs).
   - Let the user enter their local mirror folder URL in OOBE, install the newest matching APK from `releases.json` and pass that folder URL into Kiosk Satellite after installation through `.ProvisionActivity` so future self-updates automatically check the same local mirror:
     ```sh
     am start -n me.jxl.kiosk_satellite/.ProvisionActivity \
       --es ks.provision '{"update.source":"custom","update.custom_url":"http://nas.local/kiosk"}'
     ```
3. **User-Loaded APK (Fully Air-Gapped Devices):**
   - Allow the user to skip automatic download and load the unmodified official APK themselves via a temporary local LAN browser upload page in your OOBE (`http://<device-ip>:8080`), USB storage or `adb install kiosk-satellite.apk`. Many wall-mounted panels and smart speakers hide or lack accessible USB data ports once installed, so a simple LAN upload page in OOBE avoids requiring disassembly or ADB for air-gapped users.

---

## System Permissions and Device Owner Setup

A dedicated kiosk ROM should grant Kiosk Satellite every permission it needs automatically so the user never has to tap through Android permission dialogs or hunt through system settings screens.

### Reconcile on `ACTION_PACKAGE_ADDED` and at Boot

Do not tie permission grants exclusively to the OOBE GitHub download step. If an air-gapped user skips the OOBE download and sideloads `kiosk-satellite.apk` later over `adb` or LAN upload, those grants still need to happen automatically. Run your grant helper:

- Whenever `Intent.ACTION_PACKAGE_ADDED` or `ACTION_PACKAGE_REPLACED` fires for `me.jxl.kiosk_satellite`.
- Idempotently on `sys.boot_completed=1` so accidentally revoked AppOps are restored cleanly.

### Verify the Official Signing Certificate First

Before automatically assigning `dpm set-device-owner` or privileged AppOps to `me.jxl.kiosk_satellite`, verify that the installed package's signing certificate SHA-256 matches the official Kiosk Satellite release signing certificate. This prevents a spoofed APK sharing the same package name from gaining Device Owner privileges on the ROM.

### Complete Permission and Device Owner Sequence

Order matters during first installation:

1. **Runtime permissions (`pm grant`):**
   - All Android versions: `RECORD_AUDIO`, `CAMERA` (when the hardware has a camera), `ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION`.
   - Android 10 (API 29) and newer: `ACCESS_BACKGROUND_LOCATION`.
   - Android 12 (API 31) and newer: `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`.
   - Android 13 (API 33) and newer: `POST_NOTIFICATIONS`, `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`.
   - Android 12 (API 32) and older: `READ_EXTERNAL_STORAGE`.
   - Android 10 (API 29) and older: `WRITE_EXTERNAL_STORAGE`.
   - Optional: `READ_LOGS` if the ROM includes a hardware presence daemon whose output Kiosk Satellite reads from logd.
2. **Enable the OS-wide Location switch (`location_mode = 3`):**
   - Even when `BLUETOOTH_SCAN` and `ACCESS_FINE_LOCATION` are granted, Android delivers zero BLE scan results to Kiosk Satellite's Bluetooth proxy when the global Location switch is off:
     ```sh
     settings put secure location_mode 3
     ```
3. **Special AppOps (Check `appops get` before setting!):**
   - Grant `SYSTEM_ALERT_WINDOW`, `WRITE_SETTINGS`, `GET_USAGE_STATS`, `REQUEST_INSTALL_PACKAGES`, `MANAGE_EXTERNAL_STORAGE` (API 30+) and `SCHEDULE_EXACT_ALARM` (API 31 to 32).
   - **Important FUSE caveat:** On FUSE shared storage, calling `appops set me.jxl.kiosk_satellite REQUEST_INSTALL_PACKAGES allow` unconditionally kills the target app process even when the mode is already `allow`. Always check `appops get` first:
     ```sh
     for op in MANAGE_EXTERNAL_STORAGE SYSTEM_ALERT_WINDOW WRITE_SETTINGS GET_USAGE_STATS REQUEST_INSTALL_PACKAGES; do
       if ! appops get me.jxl.kiosk_satellite "$op" 2>/dev/null | grep -q ": allow"; then
         appops set me.jxl.kiosk_satellite "$op" allow 2>/dev/null
       fi
     done
     ```
4. **Doze and Wi-Fi lock exemptions:**
   - Exempt Kiosk Satellite from Doze battery optimizations:
     ```sh
     dumpsys deviceidle whitelist +me.jxl.kiosk_satellite
     ```
   - On **Android 14 (API 34) and newer**, restore true high-performance Wi-Fi locks while the screen is off (Android 14+ otherwise downgrades `WIFI_MODE_FULL_HIGH_PERF` locks to screen-on-only mode, causing Wi-Fi and ESPHome drops after screen off):
     ```sh
     device_config set_sync_disabled_for_tests persistent
     device_config put wifi high_perf_lock_deprecated false
     ```
   - Never ship or enable third-party service blockers such as MediaTek DuraSpeed (`settings put global setting.duraspeed.enabled 0` and `persist.vendor.duraspeed.app.on=0`).
5. **Assign Device Owner BEFORE binding Notification or Accessibility services:**
   - Ensure the ROM creates zero default user accounts in `AccountManager` and sets no competing profile owner, otherwise `dpm set-device-owner` will fail.
   - Set Device Owner before enabling `MediaSessionListener` or `KioskAccessibilityService`. Enabling either service starts the Kiosk Satellite process immediately. Kiosk Satellite's very first boot checks Device Owner status to claim the Home Launcher role silently and read the factory Wi-Fi MAC address via `DevicePolicyManager.getWifiMacAddress()`:
     ```sh
     if ! dumpsys device_policy | grep -A3 "Device Owner" | grep -q "package="; then
       dpm set-device-owner me.jxl.kiosk_satellite/.KioskAdminReceiver
     fi
     ```
6. **Enable Notification Listener and System UI Guard:**
   - Allow `MediaSessionListener` so Now Playing can track local media sessions:
     ```sh
     cmd notification allow_listener me.jxl.kiosk_satellite/me.jxl.kiosk_satellite.MediaSessionListener
     ```
   - On **screened** devices, append `me.jxl.kiosk_satellite/me.jxl.kiosk_satellite.KioskAccessibilityService` to `secure:enabled_accessibility_services` and set `secure:accessibility_enabled` to `1`. Skip this on headless devices that broadcast hardware buttons directly.

### Optional Privileged Permission Service for Stripped ROMs (`IRomPermissionService`)

Slim custom ROMs for 512 MB or 1 GB devices often strip `com.android.settings` to save storage and RAM. Kiosk Satellite automatically checks whether each special-access Settings screen resolves on the ROM and displays an ADB command instead of a broken Grant button when `com.android.settings` is absent.

If your stripped ROM also exposes `me.jxl.kiosk.rom.IRomPermissionService` (verifying that `Binder.getCallingUid()` belongs to the official signed `me.jxl.kiosk_satellite` package), Kiosk Satellite delegates permission requests from the Setup Wizard, on-device **Permissions Manager** and **Remote Admin** directly to your service so grants work with one tap and no Android Settings app installed.

### `/system/etc/permissions/` Feature XMLs

1. **Declare only hardware physically present on the board.** If a smart clock has no camera, omit `android.hardware.camera` and `android.hardware.camera.front` (or remove inherited tablet defaults with `<unavailable-feature>`). Kiosk Satellite queries `PackageManager.hasSystemFeature` to omit Camera and Nearby Devices permission rows and prevent CameraX initialization hangs caused by phantom camera feature flags.
2. **Prune unused phone and tablet services from `system_server`.** Adding an `/etc/permissions/kiosk-rom.xml` file with `<unavailable-feature>` entries keeps unused framework services out of RAM:
   ```xml
   <permissions>
       <unavailable-feature name="android.software.autofill" />
       <unavailable-feature name="android.software.backup" />
       <unavailable-feature name="android.software.companion_device_setup" />
       <unavailable-feature name="android.software.print" />
       <unavailable-feature name="android.software.picture_in_picture" />
       <unavailable-feature name="android.software.managed_users" />
       <unavailable-feature name="android.hardware.telephony" />
   </permissions>
   ```

---

## ROM Manifest and System Properties (`rom.json` + `ro.kiosk_satellite.*`)

Place a world-readable (`0644`) JSON file at one of these paths (checked in order):

1. `/system/etc/kiosk-satellite/rom.json`
2. `/product/etc/kiosk-satellite/rom.json`
3. `/vendor/etc/kiosk-satellite/rom.json`

Using a JSON file under `/etc/kiosk-satellite/rom.json` avoids Android 7 and 8's 91-byte `SystemProperties` value length limit and requires zero custom `untrusted_app` SELinux `get_prop` rules under enforcing SELinux. Dynamic build values (such as the ROM version or build date) can still come from `ro.kiosk_satellite.*` or your own build properties referenced via `versionProperty` and `buildDateProperty`.

### Complete `rom.json` Example

```json
{
  "schemaVersion": 1,
  "rom": {
    "id": "thinksmart-lineage",
    "name": "LineageOS 20 for Smart Displays",
    "device": "Lenovo ThinkSmart View",
    "versionProperty": "ro.kiosk_satellite.rom.version",
    "version": "2026.12.1",
    "buildDate": "2026-12-28",
    "maintainer": "Jane Doe",
    "maintainerUrl": "https://github.com/example",
    "website": "https://example.com/thinksmart",
    "repository": "https://github.com/example/android_device_lenovo_cd18781y",
    "guideUrl": "https://github.com/example/android_device_lenovo_cd18781y/blob/main/README.md",
    "license": "Apache-2.0"
  },
  "hardware": {
    "headless": false,
    "hasBattery": false,
    "brightnessMin": 2,
    "brightnessMax": 1023,
    "disableImpeller": true,
    "legacyWebView": false,
    "hybridPluginOverlays": false,
    "platformVideoFirst": false,
    "fixedMicCapture": true,
    "micBaseGainDb": 10
  },
  "ota": {
    "enabled": true,
    "package": "org.example.rom.service",
    "descriptor": "me.jxl.kiosk.rom.IRomUpdateService",
    "changedAction": "me.jxl.kiosk_satellite.rom.SYSTEM_UPDATE_CHANGED",
    "rebootMode": "single",
    "supportsCustomUrl": true
  },
  "leds": {
    "enabled": true,
    "package": "org.example.rom.service",
    "descriptor": "me.jxl.kiosk.rom.IRomLedService",
    "id": "status_bar",
    "name": "Status light bar",
    "pixels": 4,
    "layout": "strip"
  },
  "buttons": {
    "actionBroadcast": true,
    "volumeClaim": true,
    "volumePackage": "org.example.rom.service",
    "volumeDescriptor": "me.jxl.kiosk.rom.IRomButtonService",
    "privacyBroadcast": true
  },
  "permissions": {
    "enabled": true,
    "package": "org.example.rom.service",
    "descriptor": "me.jxl.kiosk.rom.IRomPermissionService"
  },
  "defaults": {
    "esphome.real_mac": true,
    "home.enabled": true,
    "sendspin.fullscreen_layout": "horizontal",
    "voice.reactive_bar": false,
    "browser.render_scale": 100
  },
  "equalizerPreset": {
    "audio.equalizer_enabled": true,
    "audio.equalizer_bass": 2,
    "audio.equalizer_low_mid": 1,
    "audio.equalizer_mid": -2,
    "audio.equalizer_high_mid": -4,
    "audio.equalizer_treble": 0,
    "audio.equalizer_preamp": false,
    "audio.media_volume": 85,
    "audio.intercom_volume": 100
  },
  "pinned": {
    "audio.mic_capture_mode": "mic",
    "audio.mic_capture_format": "auto",
    "audio.software_echo_cancellation": true,
    "audio.echo_cancellation_method": "gtcrn"
  },
  "hidden": [
    "audio.mic_capture_mode",
    "audio.mic_capture_format",
    "audio.software_echo_cancellation"
  ]
}
```

### `rom`: Showing ROM Details in `Settings > About > System`

Whenever `rom` has at least one field (or an OTA service is active), Kiosk Satellite renders the **System** section at the top of **Settings > About** on the device and **About** in the Remote Admin. It also includes `rom` in `/api/info` and `/api/health`.

| Field | Property Equivalent | Purpose |
| --- | --- | --- |
| `id` | `ro.kiosk_satellite.rom.id` | Stable identifier used for first-run default and preset markers |
| `name` | `ro.kiosk_satellite.rom.name` | Display name shown on the **ROM** row and Home Assistant's **Firmware** entity |
| `device` | `ro.kiosk_satellite.rom.device` | Optional **Device model** row (useful when one ROM project supports multiple hardware models) |
| `version` | `ro.kiosk_satellite.rom.version` | Installed ROM release (or read dynamically from `versionProperty`) |
| `buildDate` | `ro.kiosk_satellite.rom.build_date` | Optional build date row (or read dynamically from `buildDateProperty`) |
| `maintainer` | `ro.kiosk_satellite.rom.maintainer` | Optional **Author** row |
| `maintainerUrl` | `ro.kiosk_satellite.rom.maintainer_url` | Optional link on the **Author** row |
| `website` | `ro.kiosk_satellite.rom.website` | Optional **Website** row |
| `repository` | `ro.kiosk_satellite.rom.repository` | **Source code** link (displays the GitHub icon for `https://github.com/` URLs) |
| `guideUrl` | `ro.kiosk_satellite.rom.guide_url` | Optional **Documentation** link |
| `license` | `ro.kiosk_satellite.rom.license` | Optional **License** row (for example `Apache-2.0`) |

ROM metadata works with or without an OTA service. When no OTA service is present, **Settings > About > System** displays the ROM details and omits the **Updates** row.

### `hardware`: Native Quirks and Hardware Calibration

| Field | Property Equivalent | What It Controls |
| --- | --- | --- |
| `headless` | `ro.kiosk_satellite.headless` | Forces true headless mode (software engine init, no Activity, no EGL context, screen wake lock held and display UI hidden). Useful on headless boards or speakers whose kernel registers a dummy > 64 px framebuffer. Devices with a stub `< 64 px` display enter headless mode automatically. |
| `hasBattery` | `ro.kiosk_satellite.has_battery` | Set to `false` on mains-powered smart displays or PoE panels whose kernel battery HAL reports a fake `100%` battery. Suppresses battery sensors and hides **Battery Saver Mode**. |
| `brightnessMin`, `brightnessMax` | `ro.kiosk_satellite.brightness_min`, `ro.kiosk_satellite.brightness_max` | Overrides inaccurate Android framework backlight bounds (such as a `1..1023` or `1..4095` sysfs range when framework resources still declare `0..255`). |
| `disableImpeller` | `ro.kiosk_satellite.disable_impeller` | Uses Flutter's legacy Skia renderer from first boot (recommended for GPUs like Adreno 506 on Mesa freedreno where Impeller runs at half frame rate without crashing). |
| `legacyWebView` | `ro.kiosk_satellite.legacy_webview` | Renders WebViews through a texture instead of hybrid composition (needed on pre-Android 10 GPUs with BGRA/RGBA `ImageReader` mismatches). Setting `ro.kiosk_satellite.legacy_renderer=1` enables both `disableImpeller` and `legacyWebView`. |
| `hybridPluginOverlays` | `ro.kiosk_satellite.hybrid_plugin_overlays` | Places native plugin overlays in the Android view tree instead of an `ImageReader` texture (prevents main-thread deadlocks on slow GPUs such as PowerVR GE8300). |
| `platformVideoFirst` | `ro.kiosk_satellite.platform_video_first` | Renders video players on a `SurfaceView` instead of an external Flutter texture (prevents graphics buffer leaks or uncropped decoder padding lines on certain SoCs). |
| `fixedMicCapture` | `ro.kiosk_satellite.fixed_mic_capture` | Locks built-in microphone capture to 16 kHz mono on `AudioSource.MIC` and disables the silence fallback ladder. Enable this whenever a hardware mute/privacy button feeds digital zeros on `MIC`, so Kiosk Satellite does not mistake mute silence for a broken capture format and switch to `VOICE_COMMUNICATION`. |
| `micBaseGainDb` | `ro.kiosk_satellite.mic_base_gain_db` | Hardware make-up gain in dB (`-24` to `+48`) applied *after* echo cancellation. Calibrate this so quiet room floor sits around `-54 dBFS` and normal speech at 1 meter lands around `-24 dBFS` when the user's **Microphone gain** slider is at `0 dB`. |

### `defaults`, `equalizerPreset`, `pinned` and `hidden`

- **`defaults`**: Applied **once** on a fresh installation (`firstRun`), before intent provisioning. Users, restored backups and Fleet sync can change these freely afterward. Common defaults for custom kiosk ROMs include:
  - `"esphome.real_mac": true` (when the ROM disables per-network Wi-Fi MAC randomization so Home Assistant merges the ESPHome device with router integrations)
  - `"home.enabled": true` (on screened kiosks)
  - `"voice.reactive_bar": false` (on weaker quad-core A35/A53 SoCs)
  - `"sendspin.fullscreen_layout": "horizontal"` (on wide smart displays)
  - `"browser.render_scale": 75` (on high-DPI panels paired with weak GPUs)
- **`equalizerPreset`**: Applied **once** whenever the user's 5-band speaker equalizer is still untouched (`audio.equalizer_enabled == false` and all five bands at `0 dB`), along with matching `audio.media_volume` or `audio.intercom_volume` levels.
- **`pinned`**: Enforced on every start and re-applied if changed by a configuration import or Fleet sync. Reserve `pinned` strictly for immutable hardware truths of your ROM (such as pinning `audio.mic_capture_mode` to `"mic"`, `audio.software_echo_cancellation` to `true` and `audio.echo_cancellation_method` to `"gtcrn"` for **KS-AEC** when your audio HAL guarantees raw, linear capture).
- **`hidden`**: Hides inapplicable setting keys from both the on-device settings UI and Remote Admin.

For security, credentials and access-control keys (`ha.url`, `ha.token`, `remote.password`, `remote.enabled`, `kiosk.pin`, `lockdown.pin`, `users.*`, `tls.*`, `fleet.*`, `update.source`, `update.custom_url` and API tokens) are ignored if listed in `rom.json`.

---

## Binder Services and Broadcast Contracts

All AIDL definitions live in [`app/android/app/src/main/aidl/me/jxl/kiosk/rom/`](../app/android/app/src/main/aidl/me/jxl/kiosk/rom/) under Apache-2.0. Services may run inside `system_server` or inside a standalone privileged system APK in `/system/priv-app/`.

### 1. ROM OTA Updates (`IRomUpdateService`)

Expose an exported service answering intent action `me.jxl.kiosk.rom.IRomUpdateService`. Alternatively declare a custom `package` and `descriptor` under `ota` in `rom.json` or set `ro.kiosk_satellite.ota=1`.

- **`String status()`**: Return a JSON object with:
  ```json
  {
    "current": "2026.12.1",
    "latest": "2026.12.2",
    "available": true,
    "notes": "# Version 2026.12.2\n\n- Improved Wi-Fi stability.",
    "url": "https://github.com/example/rom/releases/tag/v2026.12.2",
    "state": "idle",
    "progress": 0.45,
    "error": "",
    "checkError": "",
    "checked": 1766890000000,
    "rebootMode": "single",
    "customUrl": ""
  }
  ```
  - Valid `state` values: `"idle"`, `"checking"`, `"downloading"`, `"verifying"`, `"installing"`, `"reboot_required"` (for seamless A/B `update_engine` ROMs once background slot writing completes) and `"failed"`.
  - Valid `rebootMode` values: `"single"` (single recovery reboot), `"dual"` (two reboots) or `"seamless"` (background A/B installation while the kiosk stays online, followed by `"reboot_required"`).
- **`boolean check()`**: Start an asynchronous release check and broadcast `me.jxl.kiosk_satellite.rom.SYSTEM_UPDATE_CHANGED` when `status()` changes.
- **`boolean install()`**: Verify the caller (`Binder.getCallingUid()` is root, system, shell, Device Owner or the official signed `me.jxl.kiosk_satellite` package), download the OTA package, **verify its cryptographic signature** against a public key baked into `/system/etc/` and start installation.
- **`boolean completeReboot()`**: Reboot into the updated slot when `state` is `"reboot_required"`.
- **`boolean setCustomUrl(String url)`**: Optional. When `ota.supportsCustomUrl` is `true` in `rom.json`, Kiosk Satellite displays a **ROM update feed URL** row in **Settings > Device > Updates** so offline VLAN users can point ROM updates at a local web server without `adb`.

When a ROM updater is active, Kiosk Satellite hides stock Android's `SystemUpdatePolicy` controls, checks the ROM updater every 12 hours, displays available updates in **About > System** and **Overview > Needs attention** and exposes a **Firmware** update entity in Home Assistant through ESPHome.

### 2. Status LEDs (`IRomLedService`)

Expose an exported service answering `me.jxl.kiosk.rom.IRomLedService` (and optionally declare static metadata under `leds` in `rom.json`):

- **`String describe()`**: Return `{"id":"status_ring","name":"Light ring","pixels":12,"layout":"ring"}`.
  - Supported `layout` values: `"ring"` (circular loop where pixel 0 neighbors `pixels - 1`), `"strip"` (linear light bar on a smart display or PoE wall tablet) and `"single"` (1-pixel RGB indicator).
- **`boolean setFrame(String rgbHex)`**: Paint `6 * pixels` uppercase hex characters (`RRGGBB` per LED). Run hardware I/O asynchronously and drop stale intermediate frames if the underlying I2C/SPI LED controller is busy.
- **`boolean clear()`**: Turn all LEDs off.

Once detected, Kiosk Satellite automatically enables the **LED Control** settings page and exposes the three **LED Control** light and effect entities in Home Assistant ([LED Control](led-control.md)).

### 3. Hardware Buttons and Physical Privacy Switches

- **Action and Custom Buttons:** Broadcast `me.jxl.kiosk_satellite.rom.ACTION_BUTTON` (or `me.jxl.kiosk_satellite.rom.BUTTON_EVENT` with `int` extra `"keyCode"`, `boolean` extra `"down"` and `long` extra `"eventTime"` on the `uptimeMillis` clock) and set `"actionBroadcast": true` in `rom.json` (or `ro.kiosk_satellite.action_broadcast=1`). Button presses work even with the display off and require no AccessibilityService.
- **Claimable Volume Buttons:** Implement `me.jxl.kiosk.rom.IRomButtonService` (`claimVolumeButtons(IBinder token, boolean claimed)`) and set `"volumeClaim": true` in `rom.json`. While claimed and while `token` is alive (use `token.linkToDeath` so a process exit releases the claim automatically), broadcast `me.jxl.kiosk_satellite.rom.VOLUME_BUTTON` with `String` extra `"direction"` (`"up"` or `"down"`) instead of adjusting local stream volume. This lets physical volume buttons steer a followed Home Assistant or Music Assistant speaker group.
- **Physical Privacy Switches and Camera Shutters:** Broadcast sticky intent `me.jxl.kiosk_satellite.rom.PRIVACY_STATE_CHANGED` with:
  - `"micMuted"` (`boolean`): Whether hardware currently mutes the microphone.
  - `"micHardwareLocked"` (`boolean`): `true` when a physical slide switch or hardware latch holds the microphone muted so software cannot unmute it. Kiosk Satellite syncs **VS Mute** to `true` and refuses software unmute attempts with a clear message until the physical switch is opened.
  - `"cameraBlocked"` (`boolean`): `true` when a physical camera shutter or hardware gate blocks the camera.

---

## Preferred OS, Audio, Memory and Storage Targets

### 1. Microphone and Audio HAL (Most Important)

Voice Satellite wake word detection over loud music, barge-in and Voice Match speaker recognition rely on **KS-AEC**, Kiosk Satellite's hybrid adaptive Kalman and neural acoustic echo canceller. To get maximum far-field performance:

- **Deliver raw, linear, time-invariant PCM on `AudioSource.MIC`.** Do not attach vendor acoustic echo cancellation (AEC), automatic gain control (AGC), noise suppression (NS), comfort-noise injection or silence noise-gating in the audio HAL or DSP firmware. Vendor adaptive filters and AGC gain pumping distort the acoustic echo path and degrade KS-AEC cancellation by 20 to 40 dB.
- **Multi-microphone arrays and beamforming:** If the device has multiple microphones (2, 3, 4 or 7 capsules) and your audio HAL runs beamforming in `audio_hw`:
  - Keep all spatial filters strictly linear time-invariant during speaker playback.
  - **Freeze beam steering (or lock onto a fixed omnidirectional blend) whenever speaker playback is active.** If an adaptive voice tracker switches beam directions mid-song, the speaker-to-mic impulse response jumps abruptly and forces the echo canceller to re-converge.
  - Keep `in_read()` execution time constant across idle and playback (for example, evaluating probe beams unconditionally with NEON) so capture delivery timestamps never jitter.
- **Speaker protection and hardware EQ:** Any speaker high-pass filter or frequency correction in the audio HAL must be strictly linear time-invariant (no dynamic bass boost or per-beat compressor) with enough headroom below the amplifier's PVDD rail that full-scale chimes never hard-clip.
- **Warm speaker amplifier standby:** If the board's DAC/I2S/class-D amp chops the first 30 to 80 ms of wake chimes when waking from standby, keep output standby long (`ro.audio.flinger_standbytime_ms=4294967295` for the built-in speaker while letting Bluetooth outputs idle normally) or prime silent periods on `pcm_open`.
- **Bypass Android's safe-volume cap on line-out builds:** Set `audio.safemedia.bypass=true` on devices with an aux jack and no screen prompt so Android does not clamp volume at two-thirds.

### 2. RAM Budgets and Memory Tuning

| Device Class | Minimum Physical RAM | Recommended Physical RAM | Target Idle `MemAvailable` Before KS |
| --- | --- | --- | --- |
| **Headless speaker / audio satellite** | **512 MB** (+ ~240 MB LZ4/LZO zram) | **512 MB to 1 GB** | **>= 220 to 250 MB** |
| **Screened kiosk (Native Dashboards / light HA views)** | **1 GB** (+ 512 MB zram, stripped OS) | **2 GB+** | **>= 500 MB** (1 GB) / **>= 1.0 GB** (2 GB) |
| **Screened kiosk (Heavy WebView + Camera RTSP + Vision Match)** | **2 GB** | **3 to 4 GB+** | **>= 1.2 GB** |

*Note: Devices with only 256 MB DRAM cannot fit an Android runtime, Zygote and Kiosk Satellite.*

Build flags that recover 100 to 300 MB of usable RAM on dedicated kiosk ROMs:

- **Strip unused AOSP apps and services:** Omit `Calendar`, `Contacts`, `Email`, `Messaging`, `Browser2`, `Gallery2`, `Music`, `Camera2`, `PrintSpooler`, live wallpapers and unused Bluetooth profiles (`pbap`, `map`, `sap`, `opp`). Override unused telemetry daemons (`statsd`, `incidentd`, `traced_perf`, `mediametrics` with `persist.media.metrics.enabled=0`).
- **Keep cached background processes to 1:**
  ```makefile
  PRODUCT_SYSTEM_DEFAULT_PROPERTIES += \
      ro.config.max_cached_processes=1 \
      ro.config.oomadj_update_quick=false
  ```
- **Compile framework and system apps ahead of time (`speed`):** AOT-compiled oat pages are file-backed and reclaimable by the kernel under pressure, whereas JIT code occupies dirty anonymous RAM in every process:
  ```makefile
  PRODUCT_SYSTEM_SERVER_COMPILER_FILTER := speed
  PRODUCT_DEX_PREOPT_DEFAULT_COMPILER_FILTER := speed
  ```
- **Java heap sizing:** On 2 GB+ screened devices, set `dalvik.vm.heapgrowthlimit` to at least `192m` or `256m` so ExoPlayer has headroom to buffer high-bitrate video in the Media screensaver. Tighten heap free-space retention with `dalvik.vm.heaptargetutilization=0.9` and `dalvik.vm.heapmaxfree=4m`.
- **Headless GL preload:** On headless ROMs with no GPU, set `ro.zygote.disable_gl_preload=true` so Zygote does not load SwiftShader into every process.

### 3. Storage Budgets and Update Staging

- **APK and installed size:** Architecture-split APKs (`arm64-v8a`, `armeabi-v7a`, `x86_64`) are roughly **50 MB** (the universal APK is ~105 MB), carrying bundled wake word models, KS-AEC, face/hand vision models and the Remote Admin UI. Installed footprint in `/data` with native libraries, dex/vdex and WebView caches is typically **250 to 450 MB** on screened kiosks and **110 to 160 MB** on headless speakers.
- **Self-update headroom:** Android's `PackageInstaller` copies the downloaded APK into `/data/app/vmdl*.tmp/` before replacing the existing installation, requiring roughly **2.5x the APK size free in `/data`** during an update.
- **Recommended free `/data` space:**
  - **Headless ROMs:** **>= 500 MB free `/data`** (1 GB+ preferred).
  - **Screened ROMs:** **>= 1.5 to 2 GB free `/data`** to comfortably hold Kiosk Satellite updates, Chromium System WebView updates, photo screensaver caches and ROM OTA staging in `/data/system/`.
- **Tight raw-NAND workaround (`< 512 MB` userdata):** On 512 MB SPI-NAND devices where `/data` is ~200 to 256 MB compressed UBIFS, mount a 160 MB `tmpfs` at `/mnt/vendor/ks-updates` (owned by `<ks_uid>:system`, mode `2770`) and symlink `/data/user/0/me.jxl.kiosk_satellite/cache/updates` to `/mnt/vendor/ks-updates`. Staging the download in `tmpfs` uses zero RAM while idle, avoids doubling flash writes during self-updates and leaves `/data` free for `PackageInstallerSession`. Also increase `app_integrity_verification_timeout` (`settings put global app_integrity_verification_timeout 300000`) or disable rule-less `AppIntegrityManager` re-parses on slow flash under swap pressure.
- **eMMC flash health telemetry:** Kiosk Satellite reads `/sys/block/mmcblk*/device/life_time` and `pre_eol_info` whenever readable (`0444` permissions and SELinux read access) and surfaces flash wear percentage and health (`Normal`, `Warning`, `Urgent`) in Remote Admin and `/api/health`.

### 4. System WebView, Root Certificates, Wi-Fi and Power

- **Modern Chromium System WebView (Screened ROMs):** Home Assistant's frontend uses modern Web Components, ES2022+ syntax, CSS container queries and WebRTC. Do not ship the outdated stock WebView bundled inside older Android 8 to 12 AOSP source trees. Bundle a current standalone Chromium System WebView (**Chromium 110 minimum, 120 or newer recommended**) signed so future ROM updates or user WebView updates can upgrade it cleanly.
- **Omitting WebView on Headless ROMs:** Headless ROMs never open a WebView and can save ~150 MB in `/system` by omitting the WebView APK while keeping `libwebviewchromium_loader` and `libwebviewchromium_plat_support` in `PRODUCT_PACKAGES` (required by `public.libraries.txt` at process startup).
- **Root CA Certificates:** Older Android 8, 9 and 10 trees lack newer root certificates such as **Let's Encrypt ISRG Root X1 and ISRG Root X2**. Update `/system/etc/security/cacerts` so GitHub downloads and Home Assistant HTTPS connections succeed out of the box.
- **Wi-Fi Stability and Identity:**
  - Disable Wi-Fi power saving on mains-powered hardware so mDNS discovery, ESPHome events, Intercom calls and Sendspin synchronized audio never drop packets when the screen turns off.
  - Avoid overly aggressive background roaming thresholds on older Wi-Fi drivers that stall audio streams while scanning mesh nodes.
  - Disable per-network Wi-Fi MAC randomization by default on dedicated kiosk ROMs and set a recognizable DHCP hostname (such as `<device>-ks-<serial-tail>`).
- **Lockscreen and Power:**
  - Disable the keyguard lockscreen by default (`def_lockscreen_disabled = true`) and keep the device awake on AC power so reboots after power outages or night-time updates always land directly on the kiosk dashboard without waiting behind a swipe lockscreen.
