# Battery Saver Mode

Dedicated wall-mounted kiosks stay plugged in around the clock, so Kiosk Satellite holds system locks by default to keep Wi-Fi responsive, answer multicast discovery, run timers on schedule and listen for wake words while the screen is off. On battery-powered hardware such as handheld smart remotes, portable displays and unplugged tablets, those same locks keep the Wi-Fi chip, audio subsystem and processor from entering deep sleep.

**Battery Saver Mode** under **Settings > Device > Battery Saver Mode** (and under **Device > Battery Saver Mode** in the remote admin) lets you pick which locks and background features step aside so the device can suspend cleanly while idle.

All Battery Saver Mode preferences stay local to each device. [Fleet management](fleet.md) never copies them between kiosks, so wall-powered panels and battery-powered remotes can share a fleet profile without affecting each other's power settings.

> [!WARNING]
> Some Battery Saver options may cause the Remote Admin to become inaccessible due to deep sleep or Wi-Fi being put into power savings mode. Physical access to the kiosk may be needed to wake the screen again.


## Master Controls and Dock Behavior

| Setting | Default | What it does |
| --- | --- | --- |
| Enable Battery Saver Mode | Off | Applies the selected options in the **Settings** group below. |
| Show in Quick Controls | Off | Opens [Quick Controls items](drawer-menu.md) so you can show a Battery Saver Mode toggle in the Quick Controls view. |
| Disable when plugged in | Off | Turns off Battery Saver Mode while external power is connected and the battery is at or above **Minimum battery level**. |
| Minimum battery level | 80% | Battery charge percentage required on external power before Battery Saver Mode pauses. |

You can also toggle Battery Saver Mode directly from:

* **Remote Administration Overview > Quick controls:** Tap the **Battery Saver** tile. If **Wi-Fi lock** or **CPU wake lock** is enabled, Remote Administration asks for confirmation first because the web console may become unreachable once the screen turns off.
* **Home Assistant automations:** Call the `esphome.<node name>_set_battery_saver` [ESPHome action](esphome.md#set-battery-saver-mode) with `enabled: true` or `enabled: false`. If **ESPHome connection**, **Wi-Fi lock** or **CPU wake lock** is enabled, the device can disconnect from Home Assistant while asleep, so `enabled: false` can only arrive once the screen wakes or external power pauses Battery Saver Mode.
* **Quick Controls:** Enable **Battery Saver Mode** under **Settings > Device > User Interface > Quick Controls items** (or tap **Show in Quick Controls** on the Battery Saver Mode page). When Kiosk Mode is locked or a non-admin user is active, **Quick controls** on that role under [Users & Roles](users.md) controls access.

Turning on **Disable when plugged in** is useful for tablets and remotes that rest on a charging dock:

* When you lift the device off the dock, Battery Saver Mode activates immediately and applies your selected power rules.
* When you place the device back on the dock, Battery Saver Mode stays active until the battery reaches **Minimum battery level** so charging is not slowed down by background work, then pauses automatically. Once paused, background listening, mDNS advertising, Wi-Fi locks and other enabled features run just as they do on a wall-powered kiosk.

## Settings Reference

Under the **Settings** heading, you choose which system locks to release and which background features to pause while Battery Saver Mode is active.

| Setting | Default | Scope | Primary side effects |
| --- | --- | --- | --- |
| Multicast lock | On | Always while active (mDNS timers also pause when screen is off) | Stops fleet advertising, `.local` hostname resolution and automatic mDNS or SSDP discovery for ESPHome, AirPlay, Sendspin and ONVIF. |
| Wi-Fi lock | On | Always while active | Allows the OS to put Wi-Fi into power saving or drop the Wi-Fi connection while the screen is off. Remote Administration may become unavailable.  |
| CPU wake lock | On | While screen is off | Allows the SoC to enter deep sleep. Keepalive timers pause, which can drop Remote Administration access, Home Assistant and ESPHome sessions until wake. |
| Audio lock | On | While screen is off or another app is in front | Closes the microphone and releases the `AudioIn` wake lock. No background listening for Voice Satellite, clap gestures or adaptive volume. |
| Bluetooth scanning | On | While screen is off | Pauses Bluetooth proxy LE scanning until the screen turns on. |
| Bluetooth beacon | On | While screen is off | Pauses iBeacon BLE advertising until the screen turns on. |
| GPS location | On | While screen is off | Pauses GPS hardware updates until the screen wakes. |
| Dashboard WebView | On | While screen is off | Pauses dashboard rendering and JavaScript timers. Browser sessions pause until wake. |
| Camera detection | Off | While screen is off | Pauses camera capture for motion, face and hand detection. Camera sensors stop updating and cannot wake the screen. |
| ESPHome connection | Off | While screen is off | Stops the ESPHome API server so Home Assistant keepalive pings cannot wake the radio. All ESPHome entities and built-in Voice Satellite disconnect until wake. |

## Detailed Behavior and Manufacturer Differences

Android manufacturers customize Wi-Fi power saving, multicast filtering, audio HAL wake locks and background scheduling heavily. Each option below can behave differently depending on the chipset and Android build.

### Multicast Lock

Normally, Kiosk Satellite holds `WifiManager.MulticastLock` entries for [fleet discovery](fleet.md) (`ks:fleet-mdns`), the [ESPHome server](esphome.md) (`ks:btproxy-mdns`), [AirPlay](sendspin.md) (`ks:airplay-mdns`), [Sendspin](sendspin.md) (`KioskSatellite_NSD`) and [ONVIF camera discovery](camera.md) (`camera-onvif`). While any multicast lock is held, the Wi-Fi firmware forwards every multicast and mDNS packet on your LAN to the host processor. On a home network with chatty smart-home devices, speakers and printers, multicast traffic wakes the CPU continuously and prevents deep sleep.

With **Multicast lock** enabled in Battery Saver Mode:

* All Kiosk Satellite multicast locks are released immediately and periodic mDNS broadcast timers pause while the screen is off.
* Other kiosks will not discover this device in **Switch kiosk**. There is no fleet advertising while the lock is released.
* `.local` hostname resolution for Remote Administration stops answering multicast queries on most Android Wi-Fi drivers. Direct connections using the device's IP address continue to work as long as Wi-Fi stays connected.
* Automatic discovery in Home Assistant or Music Assistant for ESPHome, AirPlay, Sendspin and ONVIF may not find the device until Battery Saver Mode is turned off or paused on a charger. Already-configured direct IP integrations remain unaffected by multicast filtering alone.
* On Ethernet devices and a small number of custom ROMs that do not program hardware multicast filters, multicast packets may still reach the kernel even without a lock.

### Wi-Fi Lock

By default, the [Kiosk Satellite Service](permissions.md#the-kiosk-satellite-service) holds a high-performance Wi-Fi lock (`ks:screen-off-wifi`) and Sendspin holds a low-latency lock while connected so the Wi-Fi radio stays responsive when the display turns off.

With **Wi-Fi lock** enabled in Battery Saver Mode, both locks are released:

* **Samsung One UI tablets and phones:** Often disconnect Wi-Fi completely or enter deep radio sleep 10 to 30 minutes after the screen turns off. ESPHome, Home Assistant, Remote Administration and ADB over Wi-Fi drop until the screen turns on.
* **Lenovo and MediaTek devices:** Commonly stay associated to the access point using DTIM beacon sleep, adding hundreds of milliseconds of latency or dropping periodic keepalive replies so Home Assistant entities briefly flap unavailable.
* **Android 14 and newer:** Stock Android 14 already downgrades high-performance Wi-Fi locks when the screen is off unless overridden through `device_config` (see [Keeping Wi-Fi Awake on Android 14 and Newer](permissions.md#keeping-wi-fi-awake-on-android-14-and-newer)). Releasing the lock ensures neither mode remains held.

### CPU Wake Lock

The foreground service normally holds a partial wake lock (`ks:service`) while the screen is off when **Keep the CPU awake while the screen is off** is enabled under **Settings > Device > Kiosk Satellite Service**.

With **CPU wake lock** enabled in Battery Saver Mode:

* The `ks:service` partial wake lock is released without changing your saved **Keep the CPU awake while the screen is off** preference. Internal screen-off health and history timers also stand down.
* Once no other wake locks remain, the Linux kernel can suspend the SoC between hardware interrupts, cutting idle battery drain from several percent per hour to near zero on most hardware.
* While the processor is suspended, Dart and Java timers do not advance on wall-clock schedule. WebSocket and ESPHome keepalives pause during deep sleep, so Home Assistant may mark the ESPHome device or browser session unavailable until the screen turns back on.

### Audio Lock

Whenever an Android app keeps an `AudioRecord` capture stream open, Android's audio server holds a kernel partial wake lock (`AudioIn`) on the app's behalf. Even with **Keep listening in the background** turned off under Voice Satellite, wake word detection on a dark screen, [adaptive volume](adaptive-volume.md) room-noise sampling or [clap gestures](gestures.md) keep the capture stream open and block deep sleep.

With **Audio lock** enabled in Battery Saver Mode:

* Kiosk Satellite closes its microphone capture stream whenever the screen turns off or another app moves in front of the kiosk, releasing the `AudioIn` wake lock.
* There is no microphone listening in the background or with the screen off for Voice Satellite, clap gestures or adaptive volume.
* As soon as you wake the screen with Kiosk Satellite visible, microphone capture and wake word detection resume automatically. Active voice turns and intercom calls already in progress are not cut off mid-turn.

### Bluetooth Scanning

When the [Bluetooth proxy](esphome.md#bluetooth-proxy) is enabled, BLE scanning wakes the Bluetooth stack and processor as nearby advertisements arrive and rotates scan sessions every two minutes.

With **Bluetooth scanning** enabled in Battery Saver Mode:

* BLE scanning and its watchdog and session rotation timers pause when the screen turns off and resume when the screen wakes.
* Nearby Bluetooth sensors and locks are not relayed through this kiosk while the screen is dark. If you have stationary ESP32 proxies or wall-mounted kiosks nearby, Home Assistant will use those proxies instead.

### Bluetooth Beacon

When [iBeacon](esphome.md#ibeacon) is enabled under **Settings > ESPHome > iBeacon**, BLE advertising transmits periodic beacon frames while active.

With **Bluetooth beacon** enabled in Battery Saver Mode, BLE iBeacon transmissions stop when the screen turns off and resume automatically when the screen wakes. Turn this option off if a portable kiosk still needs to broadcast its beacon while its display is dark.

### GPS Location

When the [GPS sensor](esphome.md#gps-sensor) is enabled under ESPHome, Android's GNSS receiver wakes on your configured interval to compute a location fix.

With **GPS location** enabled in Battery Saver Mode, location requests stop while the screen is off and resume when the screen turns on. Home Assistant retains the last reported coordinates while the screen is dark.

### Dashboard WebView

On web dashboards, Chromium runs JavaScript timers, custom Lovelace elements and WebSocket handlers even when the display is off.

With **Dashboard WebView** enabled in Battery Saver Mode:

* Kiosk Satellite hides the dashboard WebView and pauses Chromium's page and timer queues while the screen is off.
* Web dashboards stop processing updates while dark. When the screen wakes, Chromium resumes and Kiosk Satellite checks the Home Assistant connection immediately so the dashboard catches up.
* Native dashboards do not use a WebView and are unaffected by this option.

### Camera Detection

Keeping the device camera open with the screen off for [motion detection, face detection](camera.md), [hand gestures](gestures.md#show-fingers) or [Vision Match](vision-match.md) powers the camera sensor, ISP and neural inference continuously, which draws substantial battery power.

**Camera detection** is off by default in Battery Saver Mode so motion or face wake keeps working unless you choose to pause it. Turning it on stops camera capture whenever the screen turns off (except during an active RTSP viewer session or video intercom call). While paused, camera motion and presence entities do not update and the camera cannot wake the screen.

### ESPHome Connection

Even after releasing the multicast, Wi-Fi, CPU and audio locks, devices whose Wi-Fi driver stays associated in low-power DTIM mode still receive unicast TCP packets. Home Assistant's ESPHome integration sends a ping over TCP every 20 seconds to every connected ESPHome node, which wakes the Wi-Fi chip and kernel three times a minute.

**ESPHome connection** is off by default so devices that want to stay reachable when awake on the network keep their server up. Turning it on stops Kiosk Satellite's ESPHome server when the screen turns off (once any active voice turn or announcement finishes) and starts it again when the screen wakes:

* While the screen is off, there is no ESPHome connection to Home Assistant.
* All ESPHome entities, notifications, spoken announcements, Bluetooth proxy traffic and built-in Voice Satellite sessions report unavailable in Home Assistant until the screen turns back on, at which point Home Assistant reconnects automatically.

## Verifying Deep Sleep Over ADB

To confirm that your device releases all locks when the screen is off with Battery Saver Mode enabled, turn off the display, wait 15 seconds and inspect Wi-Fi and power state over USB ADB (or review `batterystats` after unplugging):

```
adb shell dumpsys wifi | grep -E "ks:|KioskSatellite"
adb shell dumpsys power | grep -A 15 "Wake Locks:"
```

With **Multicast lock**, **Wi-Fi lock**, **CPU wake lock** and **Audio lock** enabled in Battery Saver Mode and the screen off, Kiosk Satellite holds zero Wi-Fi locks, zero multicast locks and zero partial wake locks.
