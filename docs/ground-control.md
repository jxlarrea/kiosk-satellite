# Ground Control

Navigate to **Settings > Ground Control**, under the **Kiosk Satellite** heading.

[Kiosk Satellite Ground Control](https://github.com/jxlarrea/kiosk-satellite-ground-control) is a companion service for Kiosk Satellite. It runs on a computer or server in your home and handles the voice and vision processing that kiosks don't have the computing power for. Install it as a Home Assistant app or run it in Docker on a CPU or an NVIDIA GPU.

Ground Control currently has three components. [Voice Match](voice-match.md) does speaker voice recognition, trimming and isolation. [Vision Match](vision-match.md) does Face Detection, Hand Gestures and Face Recognition with the device's camera. [Fleet Management](fleet.md#fleet-management-with-ground-control) provides Settings Sync and Automatic Backups across your kiosks.

Ground Control is off by default.

## Setup

1. Install Kiosk Satellite Ground Control as a Home Assistant app, or run its Docker container.
2. Turn on **Enable Ground Control**. Kiosks on the same network find it on their own. For Ground Control on another network, enter its address, such as `192.168.1.10:10900`. Without a port, the address uses 10900. For Ground Control behind a reverse proxy, enter its URL, such as `https://gc.example.com`. A URL without a port uses 443 for `https` and 80 for `http`.
3. The kiosk signs in with the Home Assistant token it already has. The first time, the status row shows **Waiting for approval**: open the Ground Control app and choose **Approve** next to the kiosk on the Overview or the Kiosks page. The status row then shows **Connected** and the people enrolled.
4. Tap **Open** on the **Ground Control app** row to add people and enroll them. As a Home Assistant app, it opens the app's page in Home Assistant. A Docker container opens its own web page.
5. Turn on the features you want under **Settings > Ground Control**: **Voice Match**, **Vision Match** and **Fleet Management**.

## Settings

| Setting | Default | What it does |
| --- | --- | --- |
| Enable Ground Control | off | Connects the kiosk to Kiosk Satellite Ground Control. |
| Address | empty | Empty finds Ground Control on the network. Enter `host:port` for Ground Control on another network. |

## Features

Each feature Ground Control runs has its own page on the Ground Control page below Connection.

| Feature | What it does |
| --- | --- |
| Voice Match | Recognition, Trimming and Isolation. See [Voice Match](voice-match.md). |
| Vision Match | Face Detection, Hand Gestures and Face Recognition. See [Vision Match](vision-match.md). |
| Fleet Management | Settings Sync and Automatic Backups. See [Fleet Management with Ground Control](fleet.md#fleet-management-with-ground-control). |

## Settings That Work With Ground Control

Some settings outside Settings > Ground Control only work with Ground Control. One example is **Detect faces** under **Settings > Screensaver > Face Detection > Ground Control Vision Match**. These rows have a **GC** tag after their title with Vision Match's face icon, Voice Match's voice icon or Fleet Management's hub icon. They appear only while that feature is on. Tap the tag to see what it means. The Vision Match page lists its linked settings with their values under **Used in other settings**, and **Settings > Fleet Management** shows a **Ground Control Fleet Sync** section while Fleet Management is enabled in Ground Control. Tap any linked row to go to that setting.

## Status

| Status | Meaning |
| --- | --- |
| Connected | Signed in. The row lists the people enrolled. |
| Searching | Looking for Ground Control on the network. |
| Connecting | Ground Control was found or its address entered, and the kiosk is signing in. |
| Not reachable | The address does not answer. The kiosk tries again after 2 seconds, then waits longer each time, up to a minute. |
| Waiting for Home Assistant | Ground Control can't connect to Home Assistant to check the kiosk's token, such as while Home Assistant restarts. The kiosk tries again as often as with **Not reachable**. Needs Ground Control 2026.12.17 or newer. |
| Sign-in refused | Home Assistant refused the kiosk's token. Check the token under **Settings > Home Assistant**. After 5 minutes the kiosk checks the token with Home Assistant. If the token is good, it connects to Ground Control again. |
| Waiting for approval | The kiosk connected for the first time. Approve it on the Kiosks page of the Ground Control app. |
| Declined | The kiosk was declined, or its access removed, in the Ground Control app. Approve it on the Kiosks page. |
| Not accepted | Ground Control only accepts Kiosk Satellite releases. A build made from the source code without the release key can't connect. |

With [ESPHome](esphome.md#diagnostics) enabled, the **Ground Control** diagnostic text sensor reports this same status in Home Assistant while **Enable Ground Control** is on.

While the kiosk is connected, three more rows describe the Ground Control it is connected to:

| Row | What it shows |
| --- | --- |
| Version | The Ground Control version. |
| Architecture | The CPU architecture of the machine Ground Control runs on: `amd64` or `aarch64`. |
| Runs on | **CUDA**, **OpenVINO** or **Vulkan** when Ground Control runs models on a GPU, named after the image it uses. **CPU** otherwise. |

**Architecture** and **Runs on** need Ground Control 2026.11.10 or newer. Up to Ground Control 2026.11.16 the row shows **CUDA** or **CPU** only.

The **Features** tab of each kiosk's page in the Ground Control app also shows which Voice Match, Vision Match and Fleet Management features each kiosk has turned on under **Settings > Ground Control**.
