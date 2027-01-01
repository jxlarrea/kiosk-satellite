# Echo Dot (5th gen)

This guide covers the 5th generation Echo Dot (`cannoli`) from 2022 running the [Kiosk Satellite Edition of LineageOS for the Echo Dot (5th gen)](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-dot-5th-gen.md), a LineageOS 18.1 (Android 11) image tuned for Kiosk Satellite. The Dot has no screen, so Kiosk Satellite runs headless on it: a voice satellite, intercom, alarm clock, timer and speaker for Home Assistant, set up and managed entirely from the remote admin.

> [!CAUTION]
> The image is only for the Echo Dot (5th gen) without a clock display, model C2N6L4. Check the model number on the bottom of the Dot before you open it.

The [Echo Dot (2nd gen)](echo-dot.md), the [Echo Dot (3rd gen)](echo-dot-3rd-gen.md) and the [Echo (2nd gen)](echo-2nd-gen.md) have their own images and guides.

## Why This Image

- **All three microphones work together.** The image finds the direction a voice comes from, anywhere around the Dot. It then lowers noise from the other directions. Kiosk Satellite runs its own echo canceller over the result. See [Microphones](#microphones).
- **A corrected speaker.** The image evens out the speaker's sound and lifts the bass. See [Equalizer](#equalizer).
- **Kiosk Satellite is installed on first boot.** Once the Dot is on Wi-Fi, the latest Kiosk Satellite release is downloaded, installed, given every permission it needs and made the device owner. There are no adb commands to run for it and Kiosk Satellite's updates install without a confirmation.
- **System updates.** Kiosk Satellite shows new releases of the image and installs them, also from Home Assistant. See [System Updates](#system-updates).
- **The buttons reach Kiosk Satellite.** The Action button and the volume buttons come in as broadcasts from the image, with no accessibility service. See [The Buttons](#the-buttons).
- **The light ring.** Kiosk Satellite drives the ring with [LED Control](led-control.md).
- **A light sensor.** Home Assistant gets the room's light level in lux from the **Ambient light** sensor. See [ESPHome](esphome.md).
- **Steady Wi-Fi.** The Dot keeps the access point it joined instead of moving between mesh nodes, which stalls audio and drops Home Assistant.

The image's guide lists every change.

## Headless Mode

Kiosk Satellite turns headless on its own on any device whose display is a stub (the Dot reports a 1x1 display). Nothing needs to be switched on. On a headless device:

- No screen is ever drawn. There is no WebView, dashboard, screensaver, camera or camera view and the app never opens an Activity.
- The Kiosk Satellite Service starts when the device boots, whatever **Start on boot** says. The [Home Launcher](home-launcher.md) is not needed.
- Voice Satellite, the intercom, alarms, timers, the [DLNA renderer](dlna.md), the [Sendspin player](sendspin.md), ESPHome, [Fleet Management](#fleet-management) and plugins work as usual.
- Plugins that need a screen do not install. See [Plugins](#plugins).
- The remote admin leaves out every page and control that needs a screen: Web Browsing, Screensaver, Camera, Camera Streams, Kiosk Mode, Lockdown Mode, Home Launcher and App Launcher, the dashboard settings of Home Assistant, the screenshot and the screen tiles of the Overview and the display settings on the other pages.
- ESPHome leaves out the screen, screensaver, dashboard and camera entities.
- The DLNA renderer offers audio only, so Home Assistant's media browser lists only what the Dot can play.
- Intercom calls are always hands-free.
- **Remote management** stays on, since the remote admin is the only way in.
- Android is kept awake. Asleep, Android drops the Action button before the app can hear it.

## Before You Start

The Dot needs the [Kiosk Satellite Edition of LineageOS for the Echo Dot (5th gen)](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-dot-5th-gen.md) and Kiosk Satellite 2026.12.37 or newer, the first version with the microphone gain for this Dot. The Dot has no USB port on the outside, so you have to open it and solder a USB cable to test pads on its board to unlock it. Follow the image's guide to unlock the Dot, install the image and join Wi-Fi. Kiosk Satellite is then installed on its own.

Kiosk Satellite shows the Dot's model as **Amzn Echo Dot 5th Gen (KS)**.

## Setup

Open `http://<dot ip>:2324` in a browser. The image's guide shows how to find the Dot's [IP address](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-dot-5th-gen.md#after-installing). In the setup wizard, set an optional remote admin password, the Home Assistant connection, optional household users and Voice Satellite. The wizard skips the dashboard step. Then add the Dot in Home Assistant under **Settings > Devices & services**, where it shows up as discovered.

A fresh install starts with **Use real Wi-Fi MAC address** on, so the Dot's ESPHome device links with the entries your router and network integrations already have for it ([Device Identity](esphome.md#device-identity)).

The Dot starts on GMT, which also sets the time of its alarms. The image's guide shows how to set your [time zone](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-dot-5th-gen.md#time).

## Wake Word

Pick the engine with **Wake word engine** under **Voice Satellite > Wake Word**, with the **VS Wake word engine** select in Home Assistant or in the setup wizard. The Dot offers these:

| Engine | What it is |
|---|---|
| KS-Wake | The default. Kiosk Satellite's two-stage wake word engine. Its **Okay Nabu**, **Hey Jarvis**, **Alexa**, **Hey Luna**, **Ok Nova** and stop word models ship with the app. |
| vsWakeWord | Its models ship with the app. |
| microWakeWord | The engine of Home Assistant's voice hardware. Its models ship with the app and it also offers the custom models Home Assistant has. |
| openWakeWord | Its models ship with the app. |
| Amazon | The engine the Dot shipped with. It shows up only when you install Pryon's files in `/data/pryon`. See [Amazon's wake word engine](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-dot-5th-gen.md#amazons-wake-word-engine) in the image guide. |

KS-Wake, vsWakeWord, microWakeWord and openWakeWord also take your own models. See [Custom wake word models](custom-wake-words.md).

### Amazon

Kiosk Satellite reads the models the image has when it starts, so restart the Dot after you install or change the files in `/data/pryon`. If the engine does not show up, the app log lists the files the image could not read and the models it skipped.

With **Amazon** picked, a **Wake word language** select shows up under the engine. It lists the locales of the models you installed and starts on the first one in `locales.txt`. If you remove the files of the picked locale, the first one is used. **Wake word sensitivity** applies too.

Each model also has its own stop word, so **Stop word interruption** works as it does with the other engines. Saying "stop" ends a ringing timer or a reply.

Install only the models you plan to use. They share the Dot's small storage with Kiosk Satellite and its updates. See [Storage and App Updates](#storage-and-app-updates).

## Microphones

The microphones come in quiet, so Kiosk Satellite adds a 22 dB base gain under **Microphone gain** on this Dot. The slider's 0 dB is the right level for the device.

The Dot picks up voices from every side, so it does not matter which way it faces. The image listens in all directions until someone talks, then follows the voice. While music plays it stays on all directions, which keeps echo cancellation steady.

To fix the direction instead or use a single microphone, see [Voice](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-dot-5th-gen.md#voice) in the image's guide.

## Equalizer

Leave the [Equalizer](equalizer.md) off on the Dot. The image already corrects the speaker and lifts the bass, so an equalizer on top adds to both. It starts off with every band at 0 dB, unlike on the Echo Dot (2nd gen) and the Echo Dot (3rd gen), which have a preset.

To change the sound of the speaker itself, use the image's [speaker settings](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-dot-5th-gen.md#speaker).

## The Buttons

| Button | What it does |
|---|---|
| Action | Answers a ringing intercom call, stops a ringing alarm, dismisses a ringing timer or the voice turn or ends an intercom call. With none of those happening, it starts a voice command. |
| Privacy | Cuts all three microphones in hardware and lights the button's own LED. The image sets Android's microphone mute to match, so the **VS Mute** switch in Home Assistant, the remote admin and the light ring always show the real state. While privacy is on, only the button turns the microphones back on. |
| Volume up and down | Change the volume. With **Volume buttons control the player** set to **While the player is playing** under Media Player, they control the followed player or the Music Assistant group the Dot plays in instead. Each press is one step: holding a button does not repeat. |

The Action button can also run any gesture action. Add a **Button** gesture on the [Gestures](gestures.md) page for a press, a double press or a hold of the Action button. A press no gesture claims keeps the job above. The image handles the privacy and volume buttons itself, so they cannot be mapped.

[Claps](gestures.md#claps) work as well, since they only need the microphone.

## The Light Ring

The ring shows voice activity, timers, alarms, intercom calls, notifications and the microphone mute in the colors an Echo Dot uses. Each can be changed or switched off on the **LED Control** page. See [LED Control](led-control.md).

## Plugins

[Plugins](plugins.md) work on the Dot, except for the parts that need a screen:

- A plugin that publishes entities, reacts to Voice Satellite or talks to Home Assistant runs as it would anywhere else.
- A plugin built around overlays or screensavers does not install. The Plugin Manager shows **This plugin needs a screen** and keeps its Install button disabled. A fleet leader that tries to push one shows the same reason on the Dot's row.
- A plugin can declare that it also runs without a screen. It then installs and leaves out its overlays and screensavers on the Dot.
- If a plugin needs Shizuku, grant the access over ADB, since the Dot has no screen to approve it on. See [Devices without a screen](shizuku.md#devices-without-a-screen).

The **LED Control** page drives the light ring itself, so the ring needs no plugin.

## Fleet Management

The Dot can follow a [fleet](fleet.md) leader like any other kiosk, but give it a profile of its own. A leader with a screen does not offer the **Button** gesture trigger, so a profile that includes the **Gestures** category sends a gesture list without button gestures and replaces the Dot's at every sync.

- Create a profile on the leader without the **Gestures** category and assign the Dot and any other device without a screen to it. To keep the rest of the Gestures category in sync, keep the category and exclude only the **Gestures** setting, the gesture list itself.
- If the Dot only needs updates from the fleet, assign it to the built-in **Updates only** profile.

Then set up the Button gestures on the Dot's own remote admin. The other categories are safe to sync: the Dot ignores the leader's values for the settings it holds fixed, such as the screensaver switch. The equalizer stays on each device, so a leader does not turn it on for the Dot.

## Storage and App Updates

The Dot has 512 MB of flash in total, with about 130 MB free next to Kiosk Satellite and the files of Amazon's engine. App updates are downloaded into memory, so the download takes no storage. The download is deleted from memory before the install starts, so trying again after a failed install downloads the update again.

There is no **Install from file** on the Dot, since its storage is too small to hold an uploaded APK while it installs. **Install on the fleet** skips it for the same reason. Update it from GitHub, from a [custom repository](updates.md#custom-repository) or with **Update the fleet**.

## System Updates

The image updates itself from the [Echo Dot (5th gen) releases](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/releases?q=cannoli) of its repository and Kiosk Satellite shows these updates. In the remote admin, **About > System** shows the installed release of the image. Click the version to check for a newer one. When there is one, **Install** shows its release notes and starts the update. The Overview lists a new release under **Needs attention**. Home Assistant gets a **Firmware** update entity that checks and installs the same way, next to **Update** for Kiosk Satellite itself.

The image stops Android, downloads the release into memory, checks its signature and restarts to install it. The Dot is offline for a couple of minutes. Kiosk Satellite and its settings stay. The image checks for a new release a minute after every boot and Kiosk Satellite asks it again twice a day. The image's [device commands](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-dot-5th-gen.md#system-updates) do the same from adb.

## Memory

The Overview's RAM tile counts the memory Android can give out, usually about 185 MB of the Dot's 466 MB. Android keeps the rest filled with cached apps and files it gives back on demand. The image already leaves out everything that draws on a screen and the system apps the Dot does not need.

## Bluetooth

Bluetooth is on, so the [Bluetooth proxy](esphome.md) works with no setup. The Dot starts out as a Bluetooth speaker that phones can play to. To pair a phone, run `adb shell biscuit_service bt pair` and pick **Echo Dot (5th gen)** on the phone within five minutes.

To play the Dot's audio on Bluetooth headphones or a speaker instead, put them in pairing mode and run `adb shell biscuit_service bt connect '<name>'`. The Dot does one or the other, not both. `adb shell biscuit_service bt off` turns Bluetooth off and `adb shell biscuit_service bt on` turns it back on.
