# Shizuku

**Settings > Device > Shizuku** lets Kiosk Satellite request Android permissions and self update through a running Shizuku service.

## Connect

1. Install and start Shizuku using its [official setup guide](https://shizuku.rikka.app/guide/setup/).
2. Open **Settings > Device > Shizuku** and tap **Shizuku access**.
3. Approve the request on the kiosk. If the device has no screen, [grant access over ADB](#devices-without-a-screen) instead. If you previously denied access permanently, allow Kiosk Satellite in the Shizuku app.
4. Tap **Test connection** to read the helper's process identity. This test does not change device settings.

KS supports Shizuku server API 13 and later. A service started through ADB normally runs as Android's shell user and must be started again after a reboot. Root access requires a rooted device and Shizuku running as root. KS does not root the device or start Shizuku automatically.

## Devices without a screen

An Echo Dot and other [headless](echo-dot.md#headless-mode) devices have no screen to approve the request on, so set everything up over ADB:

1. Download the APK from [Shizuku's releases](https://github.com/RikkaApps/Shizuku/releases) and install it:

   ```bash
   adb install shizuku.apk
   ```

2. Grant Kiosk Satellite access:

   ```bash
   adb shell pm grant me.jxl.kiosk_satellite moe.shizuku.manager.permission.API_V23
   ```

3. Start Shizuku:

   ```bash
   adb shell 'p=$(pm path moe.shizuku.privileged.api | sed s/package://); $(dirname $p)/lib/*/libshizuku.so'
   ```

   It ends with `shizuku_starter exit with 0`.

4. Open **Settings > Device > Shizuku** in the remote admin and click **Test**.

Shizuku only reads the grant when it starts. If it was already running at step 2, run step 3 again. The grant stays after a reboot, but Shizuku has to be started again with step 3.

Shizuku started this way runs as the shell user. Some plugins need it to run as root, such as the ones that play AirPlay 2 in sync with other speakers. On the Echo Dot and Echo (2nd gen) images, turn on root ADB before step 3:

```bash
adb shell biscuit_service adb root on
adb root
```

If you use ADB over Wi-Fi, run `adb connect <device ip>` again after `adb root`. Root ADB has to stay on for as long as Shizuku runs as root. ADB on these images accepts any computer without asking, so anyone on your network can then take full control of the device. Only do this on a network you trust.

Kiosk Satellite itself does not need Shizuku on these images. It is already the device owner with every permission it needs, so updates and **Restart Device** work without it.

## Updates

The **Install updates through Shizuku** toggle sits below Connection. Enable it to install KS updates without tapping Allow or Install on the kiosk. It is off by default and saves immediately on both the device and Remote Admin. Fleet management does not sync this preference.

Shizuku must be running and authorized when you start an update. If the connection is unavailable or the installation fails, KS reports the error without opening a confirmation prompt. Turn the toggle off to restore regular installation and optional update helper behavior. It does not change when KS checks for releases or automatically start installing them. See [Shizuku updates](updates.md#shizuku-updates) for installation and relaunch details.

## Permission actions

Each action runs only when tapped and targets Kiosk Satellite's own package. Opening the page does not grant permissions or execute commands.

| Action | Purpose |
| --- | --- |
| Grant all permissions | Grant every missing permission listed in Permissions Manager, including permissions for features that are currently off. Existing grants are skipped. |
| Microphone | Allow microphone usage for wake word detection, speech to text and intercom calls. |
| Unrestricted battery | Let the process run in the background without being paused or killed. |
| Camera | Let motion detection and snapshots use the camera. |
| Nearby devices | Allow Bluetooth scanning, connections and beacon advertising. |
| Notifications | Allow the Kiosk Satellite Service's ongoing notification. |
| Display over other apps | Let KS bring itself back to the foreground. |
| Modify system settings | Let brightness changes adjust the real display brightness. |
| System UI guard | Enable KS's accessibility service while preserving the other enabled accessibility services. |
| Device admin | Activate KS's existing device admin receiver so it can turn the screen off. This does not make KS a device owner. |
| All files access | Let File Manager browse shared storage. |
| Usage access | Let the Foreground app sensor identify other apps. |
| Location | Let pages, Bluetooth scanning and location sensors use the device position. |

KS checks Android's permission state after each request. A successful command alone is not treated as proof that Android granted access. Use **Permissions Manager** to review current grants or finish requests that the device rejected. Disabled location services and manufacturer-specific restrictions may still require manual setup. A rejected grant does not stop the batch from attempting the remaining permissions. System UI guard updates Android's [enabled accessibility services setting](https://developer.android.com/reference/android/provider/Settings.Secure#ENABLED_ACCESSIBILITY_SERVICES). Device admin uses Android's [`dpm set-active-admin` command](https://developer.android.com/tools/adb#dpm).

The Device page offers predefined actions. It does not accept arbitrary command text or commands targeting other apps. Permission changes take effect immediately and are not synchronized by fleet management.

## Plugins

SDK 1 plugins can declare the optional `shizuku` capability and use the same authorized connection. See the [SDK Shizuku reference and example](https://github.com/jxlarrea/kiosk-satellite-plugins/blob/main/docs/shizuku.md).

The Shizuku permission belongs to KS. Installed plugins run inside KS and are not isolated from its privileges. Grant access only if you trust KS, your installed plugins and anyone who can run the kiosk's ESPHome actions in Home Assistant. A plugin's own commands can do more than the predefined Device actions.

## Home Assistant

With **Expose kiosk entities** on, the `shizuku_command` ESPHome action runs a shell command through this connection from a Home Assistant automation or script and answers with its exit code and output. See [Run a Shizuku command](esphome.md#run-a-shizuku-command).

## Remote API

Authenticated admin clients can use these commands:

| Command | Parameters | Result |
| --- | --- | --- |
| `getShizukuState` | None | Availability, permission status and backend UID/version when connected. |
| `requestShizukuPermission` | None | Requests the approval prompt on the kiosk and returns the current state. Read the state again after approval. On a [device without a screen](#devices-without-a-screen) it opens no prompt and fails with the adb command to run instead. |
| `runShizukuAction` | `action` | Runs one of the actions below. |
| `runShizukuCommand` | `command`, `timeout` | Runs a shell command line, as `adb shell` would, and returns `exit_code`, `stdout`, `stderr`, `timed_out` and `truncated`. `timeout` is in seconds, up to 25, and 0 is 10. It fails with the reason when Shizuku is not installed, not running, too old or not allowed. |

Allowed action IDs are `identity`, `reboot`, `grantAll`, `microphone`, `batteryUnrestricted`, `camera`, `bluetooth`, `notification`, `displayOverOtherApps`, `writeSettings`, `uiGuard`, `deviceAdmin`, `allFiles`, `usageAccess`, `notificationAccess` and `location`. The batch includes all 13 permissions regardless of feature settings and skips existing grants. `runShizukuAction` takes no package names or shell commands. Use `runShizukuCommand` for those.

`identity` and `reboot` return `exitCode`, `stdout`, `stderr`, `timedOut` and `truncated`. `reboot` restarts the device through the shell user's `reboot` command. It is what the Restart Device entry in [Quick Controls](drawer-menu.md), the remote admin tile and the ESPHome button use on a kiosk that is not the device owner. A Shizuku started over ADB does not survive the reboot, so start it again afterwards. Permission actions return a `results` list with `key`, `ok` and `error` for each requested permission. An empty list means all permissions were already held. Inspect individual results because Android can reject some grants while accepting others. Fleet credentials cannot invoke these commands.
