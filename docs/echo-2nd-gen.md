# Echo (2nd gen)

This guide covers the 2nd generation Echo (`radar`) from 2017 running the [Kiosk Satellite Edition of LineageOS for the Echo (2nd gen)](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-2nd-gen.md), a LineageOS 18.1 (Android 11) image tuned for Kiosk Satellite. The Echo has no screen, so Kiosk Satellite runs headless on it: a voice satellite, intercom, alarm clock, timer and speaker for Home Assistant, set up and managed entirely from the remote admin.

> [!CAUTION]
> The image is only for the Echo (2nd gen), model XC56PY. Check the model number on the bottom of the Echo first. Do not use the [Echo Dot (2nd gen)](echo-dot.md) image on it. That image starts on an Echo, but it leaves the tweeter silent and the Echo sounds muffled.

## Why This Image

- **Both speaker drivers play.** The image sends the high frequencies to the tweeter and the rest to the woofer. It also evens out the speaker's sound and lifts the bass. See [Equalizer](#equalizer).
- **All seven microphones work together.** The image finds the direction a voice comes from, anywhere around the Echo. It then lowers noise from the other directions. Kiosk Satellite runs its own echo canceller over the result. This needs image 2026.12.2 or newer. See [Microphones](#microphones).
- **Kiosk Satellite is installed on first boot.** Once the Echo is on Wi-Fi, the latest Kiosk Satellite release is downloaded, installed, given every permission it needs and made the device owner. There are no adb commands to run for it and Kiosk Satellite's updates install without a confirmation.
- **System updates.** Kiosk Satellite shows new releases of the image and installs them, also from Home Assistant. See [System Updates](#system-updates).
- **The buttons reach Kiosk Satellite.** The Action button and the volume buttons come in as broadcasts from the image, with no accessibility service. See [The Buttons](#the-buttons).
- **The light ring.** Kiosk Satellite drives the ring with [LED Control](led-control.md).
- **The line out jack.** With something plugged in, the Echo plays through the jack and its own speaker is off.
- **Steady Wi-Fi.** The Echo keeps the access point it joined instead of moving between mesh nodes, which stalls audio and drops Home Assistant.
- **More free memory.** The image leaves out everything that draws on a screen. With Kiosk Satellite running, about 235 MB of the Echo's 490 MB stays available.

The image's guide lists every change.

## Headless Mode

Kiosk Satellite turns headless on its own on any device whose display is a stub (the Echo reports a 1x1 display). Nothing needs to be switched on. On a headless device:

- No screen is ever drawn. There is no WebView, dashboard, screensaver, camera or camera view, and the app never opens an Activity.
- The Kiosk Satellite Service starts when the device boots, whatever **Start on boot** says. The [Home Launcher](home-launcher.md) is not needed.
- Voice Satellite, the intercom, alarms, timers, the [DLNA renderer](dlna.md), the [Sendspin player](sendspin.md), ESPHome, [Fleet Management](#fleet-management) and plugins work as usual.
- Plugins that need a screen do not install. See [Plugins](#plugins).
- The remote admin leaves out every page and control that needs a screen: Web Browsing, Screensaver, Camera, Camera Streams, Kiosk Mode, Lockdown Mode, Home Launcher and App Launcher, the dashboard settings of Home Assistant, the screenshot and the screen tiles of the Overview and the display settings on the other pages.
- ESPHome leaves out the screen, screensaver, dashboard and camera entities.
- The DLNA renderer offers audio only, so Home Assistant's media browser lists only what the Echo can play.
- Intercom calls are always hands-free.
- **Remote management** stays on, since the remote admin is the only way in.
- Android is kept awake. Asleep, Android drops the Action button before the app can hear it.

## Before You Start

The Echo needs the [Kiosk Satellite Edition of LineageOS for the Echo (2nd gen)](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-2nd-gen.md) and Kiosk Satellite 2026.12.34 or newer, the first version with the microphone gain for this Echo. Follow the image's guide to unlock the Echo, install the image and join Wi-Fi. Kiosk Satellite is then installed on its own.

If your router offers separate 2.4 GHz and 5 GHz networks, join the 5 GHz one. Bluetooth and 2.4 GHz Wi-Fi share one radio on the Echo, so voice audio can reach Home Assistant late on 2.4 GHz.

The Echo names itself `echo-gen-2-ks` and the last three characters of its serial, `echo-gen-2-ks-50d` for example, so it shows up under its own name on your router. Kiosk Satellite shows its model as **Amzn Echo 2nd Gen (KS)**.

## Setup

Open `http://<echo ip>:2324` in a browser. The image's guide shows how to find the Echo's [IP address](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-2nd-gen.md#after-installing). In the setup wizard, set an optional remote admin password, the Home Assistant connection, optional household users and Voice Satellite. The wizard skips the dashboard step. Then add the Echo in Home Assistant under **Settings > Devices & services**, where it shows up as discovered.

A fresh install starts with **Use real Wi-Fi MAC address** on, so the Echo's ESPHome device links with the entries your router and network integrations already have for it ([Device Identity](esphome.md#device-identity)).

The Echo starts on GMT, which also sets the time of its alarms. The image's guide shows how to set your [time zone](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-2nd-gen.md#time).

## Wake Word

Pick the engine with **Wake word engine** under **Voice Satellite > Wake Word**, with the **VS Wake word engine** select in Home Assistant or in the setup wizard. The Echo offers these:

| Engine | What it is |
|---|---|
| KS-Wake | The default. Kiosk Satellite's two-stage wake word engine. Its **Okay Nabu**, **Hey Jarvis**, **Alexa**, **Hey Luna**, **Ok Nova** and stop word models ship with the app. |
| vsWakeWord | Its models ship with the app. |
| microWakeWord | The engine of Home Assistant's voice hardware. Its models ship with the app, and it also offers the custom models Home Assistant has. |
| openWakeWord | Its models ship with the app. |
| Amazon | The engine the Echo shipped with. It shows up only when you install Pryon's files in `/data/pryon`. See [Amazon's wake word engine](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-2nd-gen.md#amazons-wake-word-engine) in the image guide. |

KS-Wake, vsWakeWord, microWakeWord and openWakeWord also take your own models. See [Custom wake word models](custom-wake-words.md).

### Amazon

Kiosk Satellite reads the models the image has when it starts, so restart the Echo after you install or change the files in `/data/pryon`. If the engine does not show up, the app log lists the files the image could not read and the models it skipped.

With **Amazon** picked, a **Wake word language** select shows up under the engine. It lists the locales of the models you installed and starts on the first one in `locales.txt`. If you remove the files of the picked locale, the first one is used. **Wake word sensitivity** applies too.

Each model also has its own stop word, so **Stop word interruption** works as it does with the other engines. Saying "stop" ends a ringing timer or a reply.

## Microphones

Image 2026.12.2 and newer combine all seven microphones. The Echo picks up voices from every side, so it does not matter which way it faces. The image listens in all directions until someone talks, then follows the voice and lowers noise from the other directions. While music plays it stays on all directions, which keeps echo cancellation steady. Older images record from one microphone.

To fix the direction instead or use a single microphone, see [Voice](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-2nd-gen.md#voice) in the image's guide.

The microphones come in quiet, so Kiosk Satellite adds a 2 dB base gain under **Microphone gain** on this Echo. The slider's 0 dB is the right level for the device. A gain you set on an older version goes back to 0 dB once.

If the wake word is barely heard, one of the microphones may be weak. The image's guide shows how to [check each one](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-2nd-gen.md#voice).

## Equalizer

Leave the [Equalizer](equalizer.md) off on the Echo. The image already corrects the speaker and lifts the bass, so an equalizer on top adds to both. It starts off with every band at 0 dB, unlike on the Echo Dots, which have a preset.

To change the sound of the speaker itself, such as the bass or the level of the tweeter, use the image's [speaker settings](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-2nd-gen.md#speaker).

## The Buttons

| Button | What it does |
|---|---|
| Action | Answers a ringing intercom call, stops a ringing alarm, dismisses a ringing timer or the voice turn or ends an intercom call. With none of those happening, it starts a voice command. |
| Microphone | Mutes and unmutes Voice Satellite. The mute follows the Echo's microphone mute both ways, so the button, the **VS Mute** switch in Home Assistant and the remote admin always agree. The light ring shows it. |
| Volume up and down | Change the volume. With **Volume buttons control the player** set to **While the player is playing** under Media Player, they control the followed player or the Music Assistant group the Echo plays in instead. Each press is one step: holding a button does not repeat. |

The Action button can also run any gesture action. Add a **Button** gesture on the [Gestures](gestures.md) page for a press, a double press or a hold of the Action button. A press no gesture claims keeps the job above. The image handles the microphone and volume buttons itself, so they cannot be mapped.

[Claps](gestures.md#claps) work as well, since they only need the microphone.

## The Light Ring

The ring shows voice activity, timers, alarms, intercom calls, notifications and the microphone mute in the colors an Echo uses. Each can be changed or switched off on the **LED Control** page. See [LED Control](led-control.md).

## Plugins

[Plugins](plugins.md) work on the Echo, except for the parts that need a screen:

- A plugin that publishes entities, reacts to Voice Satellite or talks to Home Assistant runs as it would anywhere else.
- A plugin built around overlays or screensavers does not install. The Plugin Manager shows **This plugin needs a screen** and keeps its Install button disabled. A fleet leader that tries to push one shows the same reason on the Echo's row.
- A plugin can declare that it also runs without a screen. It then installs and leaves out its overlays and screensavers on the Echo.
- If a plugin needs Shizuku, grant the access over ADB, since the Echo has no screen to approve it on. See [Devices without a screen](shizuku.md#devices-without-a-screen).

The **LED Control** page drives the light ring itself, so the ring needs no plugin.

## Fleet Management

The Echo can follow a [fleet](fleet.md) leader like any other kiosk, but give it a profile of its own. A leader with a screen does not offer the **Button** gesture trigger, so a profile that includes the **Gestures** category sends a gesture list without button gestures and replaces the Echo's at every sync.

- Create a profile on the leader without the **Gestures** category and assign the Echo and any other device without a screen to it. To keep the rest of the Gestures category in sync, keep the category and exclude only the **Gestures** setting, the gesture list itself.
- If the Echo only needs updates from the fleet, assign it to the built-in **Updates only** profile.

Then set up the Button gestures on the Echo's own remote admin. The other categories are safe to sync: the Echo ignores the leader's values for the settings it holds fixed, such as the screensaver switch. The equalizer stays on each device, so a leader does not turn it on for the Echo.

## System Updates

The image updates itself from the [Echo (2nd gen) releases](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/releases?q=radar) of its repository, and Kiosk Satellite shows these updates. In the remote admin, **About > System** shows the installed release of the image. Click the version to check for a newer one. When there is one, **Install** shows its release notes and starts the update. The Overview lists a new release under **Needs attention**. Home Assistant gets a **Firmware** update entity that checks and installs the same way, next to **Update** for Kiosk Satellite itself.

The image downloads the release, checks its signature and then restarts twice to install it, once for each slot. The Echo is offline for about a minute each time. Kiosk Satellite and its settings stay. The image checks for a new release a minute after every boot, and Kiosk Satellite asks it again twice a day. The image's [device commands](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-2nd-gen.md#system-updates) do the same from adb.

## Memory

The Overview's RAM tile counts the memory Android can give out, usually about 0.23 GB on the Echo. Android keeps the rest filled with cached apps and files it gives back on demand. The image already leaves out everything that draws on a screen and the system apps the Echo does not need.

## Bluetooth

Bluetooth is on, so the [Bluetooth proxy](esphome.md) works with no setup. The Echo starts out as a Bluetooth speaker that phones can play to. To pair a phone, run `adb shell biscuit_service bt pair` and pick **Echo (2nd gen)** on the phone within five minutes.

To play the Echo's audio on Bluetooth headphones or a speaker instead, put them in pairing mode and run `adb shell biscuit_service bt connect '<name>'`. The Echo does one or the other, not both. `adb shell biscuit_service bt off` turns Bluetooth off and `adb shell biscuit_service bt on` turns it back on. The image's guide covers [Bluetooth](https://github.com/jxlarrea/lineageos-echo-kiosk-satellite/blob/main/docs/echo-2nd-gen.md#bluetooth) in full.
