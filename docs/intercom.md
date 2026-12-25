# Intercom

Kiosks on the same network can talk to each other. Pick a kiosk from [Quick Controls](drawer-menu.md) or [Compass navigation](navigation.md) to ring it or announce to every kiosk at once. Each kiosk decides how it answers: ring, answer on its own after a chime or not at all. Voice travels straight between the two kiosks through a dedicated intercom listener. Older kiosks use their remote admin port. No server and no Home Assistant sit in the path. Home Assistant sees the state through ESPHome.

Configure it under **Settings, Intercom** on the kiosk, or the **Intercom** tab in the remote admin.

## Requirements

The intercom does not need [Fleet Management](fleet.md). Kiosks that are not in a fleet can call each other. Every kiosk on the intercom needs these three settings under Settings, Device, Remote Administration:

| Setting | Needed |
| --- | --- |
| **Remote management** | On. Calls and status checks between kiosks go through the remote admin. |
| **Admin password** | Set. The remote admin does not serve without one. Each kiosk can have its own password. |
| **Find other kiosks** | On, which is the default. If it is off the kiosk is not announced on the network, its **Kiosks** list stays empty and the Intercom entry leaves Quick Controls. |

If one of them is missing, the Intercom page shows **The intercom needs the remote admin** at the top.

## How kiosks find each other

The **Kiosks** list has two sources:

| Source | How it works |
| --- | --- |
| Network discovery | Each kiosk announces itself over mDNS and listens for the others. Multicast has to pass between the kiosks, so they need to be on the same network segment or behind an mDNS reflector. See [Kiosk switcher](remote-api.md#kiosk-switcher) for the details. |
| Saved fleet members | Kiosks in the same fleet keep each other's addresses. They stay listed and are probed even when their mDNS announcements do not get through. |

If the three settings are on and some kiosks are still missing from the list, mDNS is not reaching them. Check that every access point and switch passes multicast between the kiosks. If the network cannot be fixed, put the kiosks in a fleet so they are listed by their saved addresses:

1. On one kiosk open **Settings, Fleet Management** and select **Lead this fleet**.
2. Tap **Add a kiosk**. If the other kiosk is not discovered, choose **Add by IP** and enter its IP address and remote admin port.
3. Pick the **Updates only** profile so every kiosk keeps its own settings. Send the invitation and accept it on the other kiosk.
4. Paste the same intercom key on every kiosk. The Updates only profile does not sync it.

The kiosks still have to reach each other's remote admin port. A fleet does not relay calls.

## Setup

1. Turn on **Enable intercom**. The kiosk makes an **Intercom key** the first time.
2. Give every other kiosk the same key. In a fleet the leader syncs it as a credential and nothing needs typing. Outside a fleet, copy the key from the box and paste it on the other kiosk through **Change key**.
3. The **Kiosks** list includes discovered kiosks and saved fleet members with a status word. A kiosk reads **Ready** once its admin endpoint answers with intercom on, the same key and matching encryption settings. If a kiosk is missing from the list, see [How kiosks find each other](#how-kiosks-find-each-other).

| Status | Meaning |
| --- | --- |
| Ready | The intercom is on there with the same key. |
| Intercom off | The kiosk is on the network but its intercom is off, or it runs a version without one. |
| Different key | Its intercom is on with another key. Paste this kiosk's key there, or the other way around. |
| Encryption mismatch | The kiosks have different encryption settings. Enable **Encrypt communications** on both kiosks for encrypted calls. |
| Do not disturb | It is on the intercom but refuses calls right now. |
| Unreachable | The kiosk is discovered or saved in the fleet but its admin port does not answer from here. It remains listed so later probes can detect its return. |
| Offline | The kiosk is no longer discovered and is not in the saved fleet directory. |

**Change key** opens a dialog to paste a key from another kiosk or **Regenerate** a fresh one. A new key cuts this kiosk off from the others until they get it too.

## Placing a call

The **Intercom** entry in [Quick Controls](drawer-menu.md) opens the **Call a kiosk** screen, full screen like the app launcher: **Announce to all** at the top, then every kiosk as a row with its name and status. Press the call button on a Ready kiosk to call it. Kiosks with the intercom off, on Do not disturb, on another key or offline stay on the list dimmed with the reason and have no buttons. The X, back, HOME or the screensaver closes the screen.

The call takes the whole screen: the kiosk's name, Calling and Cancel. Nothing plays until the other side answers. Busy, Do not disturb, no answer and a different key end the call with one line on the screen.

The **Open Call a kiosk** [gesture action](gestures.md) opens the same screen and **Call a kiosk** rings one kiosk picked when the gesture was set up. Unchecking Intercom under [Quick Controls items](drawer-menu.md) takes the entry out of Quick Controls while keeping gestures available. Each role's **Intercom** permission under [Users & Roles](users.md) controls whether non-admin users and locked **Guest** kiosks can use the intercom.

## A call coming in

| Answer mode | What happens |
| --- | --- |
| Ring | The ring sound plays every four seconds with Decline and Answer on screen for as long as **Ring for** says. Then the call counts as missed and a toast offers Call back. |
| Answer automatically | One chime, a three second countdown with Decline on screen, then the call opens on its own. The call screen always shows: nobody is listened to without the kiosk saying who is there. |
| Do not disturb | Nothing rings. The caller sees Do not disturb. |

A kiosk in [Lockdown Mode](kiosk.md#lockdown-mode) answers as Do not disturb. A kiosk already in a call answers Busy. A call wakes a dark screen and draws over the screensaver, which picks up where it was once the call ends.

The **Ring sound** is a built-in telephone ring by default, or a file from the same sounds folder as the [notification sound](esphome.md#sounds), put there with the Add a sound row on the device or the remote admin. Either plays at the **Ring volume**, 70% by default and apart from the media volume. Before the setting existed the ring played at the notification volume, so an updated kiosk starts on that level.

### Exceptions to the answer mode

A list under **Answer mode** names the callers it treats differently. Each answer mode has its own list and only the list of the current mode counts, so switching modes never makes a caller that has to ring open on its own.

| Answer mode | List | What it does |
| --- | --- | --- |
| Ring | **Answer automatically for** | Calls from these kiosks open on their own after the chime and the countdown. Every other call rings. |
| Answer automatically | **Always ring for** | These callers ring as they do under Ring. Every other call opens on its own. |
| Do not disturb | None | Nobody gets through. |

Both lists start empty and offer the kiosks from the **Kiosks** list. **Always ring for** also offers **Callers that are not kiosks**. Pick it to answer calls between rooms automatically while a door phone still rings. It covers every caller missing from the Kiosks list and every call a plugin on this kiosk places, such as a SIP door phone in Kiosk Phone. A kiosk that has not been found on the network yet also counts as one, so its calls ring until it is.

Announcements do not use the lists. **Accept announcements** decides about those.

## In a call

| Talk mode | How it works |
| --- | --- |
| Push to talk | The default. One wide **Hold to talk** button and End. Held, this kiosk sends and the far kiosk hears you. Released, this kiosk listens. It never needs echo cancellation to work, so it is the safe choice on every device. |
| Hands free | The microphone stays open for the whole call with a Mute button. It leans on the kiosk's echo canceller, the same one the wake word listens through. Sound near this kiosk can come through quieter while the other side talks, more so at a high intercom volume. If the other kiosk hears itself back, use push to talk. |

Each kiosk picks its own talk mode. **Intercom volume** under Screen & Audio, beside the media and assistant volumes, is the share of the master volume the other kiosk's voice and announcements play at, 60% by default. Hands free calls work better at a lower intercom volume: the other side's voice leaves less echo for this kiosk to remove.

During a call the kiosk holds the screensaver, the dashboard rotation and the return to home timer the way a voice turn does, ducks the music the same way and pauses wake word detection, so neither voice triggers the assistant. End on either side closes both. The screen shows the call's length for ten seconds with Call again and Close.

**Maximum call duration** ends a live call or announcement after 1 to 60 minutes, Unlimited by default. Each kiosk counts on its own, so the shorter limit ends the call for both, and the call screen reads Maximum call duration reached.

**Hang up call when pressing this button** picks a hardware button that ends the call: Volume up, Volume down, Mute or Help. It ends a call being placed, a live call and either end of an announcement. Outside a call the button keeps its usual job. It is a pick of this device's hardware, so Fleet Management never syncs it.

**Hang up button while ringing** shows once a button is picked and sets what the button does while a call rings here: **Accept** answers the call, **Decline** declines it and **Ignore**, the default, leaves the button its usual job until the call is live. With Accept, a single button handles the whole call: press to answer, press again to hang up. A button only works when Android sees it: `adb shell getevent -l` lists the keys a device reports, and a key the device's key layout leaves unmapped never reaches the app.

**Hang up call by saying** ends a call with a word: **Stop word**, **Wake word** or **Stop word or wake word**. It is **Disabled** by default. Saying the picked word ends a call being placed, a live call and either end of an announcement. During a call the wake word only ends the call and starts no voice command. A ringing call and a spoken announcement from Home Assistant are left alone.

> [!WARNING]
> The stop word and the wake word will most likely trigger during a regular conversation and end the call. Two people talk near an open microphone for the whole call, and the other side's voice plays on the speaker beside it. Only enable this if you truly need to hang up by voice. A [clap or a hand gesture](gestures.md) and a hardware button end a call without false triggers.

Both words need wake word detection running on the kiosk, and the stop word also needs **Stop word interruption** on under **Settings > Voice Satellite > Wake Word**. **Stop word** is the lighter pick for an Echo Show 5 or an Echo Dot: only the stop word model runs during the call, while **Wake word** keeps the wake word models running. With a timer or an alarm ringing, the stop word dismisses it and the call stays. If the alarm's **Stop word action** is **Ignore**, the stop word ends the call and the alarm keeps ringing. Each room decides for itself, so Fleet Management leaves the setting out of a new profile.

Voice is raw 16 kHz audio over one WebSocket per call, about 256 kbit/s each way on the local network, and reaches the other kiosk in roughly a quarter of a second.

## Call buttons

**Call buttons** puts up to 3 buttons of this kiosk's own on the screen of the kiosk it calls, such as **Open gate** on a kiosk by the gate. Each button has a label, an optional icon and an action picked from the same list as the [gesture actions](gestures.md), such as a Home Assistant service, script or event. The buttons show above the call controls on the other kiosk while the call rings and during the call. A tap there runs the action on this kiosk, the one that placed the call, and the button shows a check once the action ran or an error mark if it failed. A call coming in never shows this kiosk's own buttons, and a broadcast carries none.

The buttons belong to the kiosk they are set up on, so Fleet Management never syncs them. A kiosk on an older version takes the call without the buttons.

## Video calls

**Video calls** under **Settings > Intercom > Video** is on by default. To send video a kiosk also needs **Enable camera** on. A kiosk with that off, or without a camera, still shows video from others but sends none. Turn off **Video calls** to keep a kiosk to voice only. A device without a screen never takes video.

On the roster, a kiosk that takes video has a video button beside its call button. Press it to call with your camera on. You see your own picture while the call rings, and so does the person at the other kiosk. They can answer with **Voice only** or **Video**, or decline.

Your camera goes on when you press video on the roster, tap a `ks://intercom/<kiosk id>/video` [dashboard link](dashboard-links.md), press **Video** on a ringing call or press **Camera** during a call. A hardware button, Home Assistant and the remote admin always answer with the camera off. **Answer automatically** does too unless you turn on **Answer with camera on**.

**Answer with camera on** appears under **Settings > Intercom > Answer** when **Answer mode** is **Answer automatically** or a kiosk is picked in **Answer automatically for**. It is off by default. With it on, a call from a kiosk with its camera on opens with this kiosk's camera on as well, so people at the other kiosk can see the room with nobody at this kiosk pressing anything. The countdown reads **Camera on in 3 s**, and pressing **Voice only** or **Decline** stops the camera from turning on. A voice call stays voice only. The setting needs **Enable camera** and is never synced by Fleet Management.

Any call can add video later: press **Camera** while you talk.

On a device with a front and a back camera, **Switch camera** appears under the kiosk's name while the camera sends. Tap the screen to show it. The picture pauses for a moment while the camera changes. If the other camera does not start, the call goes back to the one it was using. The next call starts on the camera picked under **Settings > Camera**. Motion detection and the other camera features use the same camera as the call until it ends. While the camera sends, your own picture stays in the corner of the screen.

The other kiosk's picture fills the screen on a black background. The controls, the kiosk's name and the call's length show when the call connects, then hide after 3 seconds. Tap the screen or press a button to see them again. A tap on a hidden button only brings the controls back. With **Push to talk**, tap the screen to show **Hold to talk**, which stays up for as long as you hold it. They stay on screen while a call rings. If the other kiosk turns its camera off, the call goes back to the voice screen. If the picture stops arriving, the last frame dims and the screen says the video is reconnecting. The voice carries on.

**Video quality** sets what this kiosk sends: Low is 640 x 480 at 15 frames a second, Medium is 640 x 480 at 24 and High is 1280 x 720 at 30. If the camera supplies a larger picture than that, it is scaled down to fit inside it, so a 16:9 picture goes out at 640 x 360 on Low and Medium. Higher quality uses more CPU. Motion detection and the other camera features keep running during a call.

RTSP and ONVIF streaming stop while this kiosk's camera is sending in a call, and start again when it stops. Connected viewers are dropped and have to reconnect, which most clients do on their own. The **RTSP Streaming** setting stays on throughout. A kiosk that only receives video, or is on a voice call, keeps streaming.

Turn a kiosk during a call and its picture restarts at the new shape, with a short gap in the video.

The dashboard stops drawing during a video call and picks up where it was when the call ends. Video is not available in announcements.

## Announce to all

**Announce to all** is one way: every Ready kiosk gets your voice at once, whatever its own talk mode, and nothing comes back. With push to talk you hold, speak and let go, and the line under the name says who hears you. With hands free the microphone stays open, with Mute, until Done. Kiosks on Do not disturb, with Accept announcements off or in a call are skipped and the screen names who is getting it.

On the receiving kiosks the screen says who is announcing. The ring plays once before the voice. **Reply** calls the sender back as a normal call, **Dismiss** closes it, and it also closes on its own a few seconds after the sender is done. Receivers do not hear each other: an announcement is not a group call.

**Accept announcements** under Answer, on by default, is the receiver's switch. Off, the kiosk refuses Announce to all. Spoken announcements from Home Assistant are a feature of their own under [ESPHome, Announcements](esphome.md#announcements), and need no other kiosk.

## The remote admin

The Intercom tab carries the same settings and the Kiosks card, without Call buttons. While a call is live a card at the top names the other kiosk with the length and **End call**. A video call adds a Video tag. The remote admin cannot see the picture or turn a camera on. The remote admin never answers a call: a browser only opens the microphone on a secure origin, and the remote admin is plain http. The Overview gets a **Do not disturb** tile that flips the answer mode and back.

## Home Assistant

The [ESPHome](esphome.md) device carries an **Intercom enabled** switch, and with the intercom on five more entities.

| Entity | Type | Values |
| --- | --- | --- |
| **Intercom** | text sensor | `idle`, `calling`, `ringing`, `in_call`, `broadcasting`, `listening`, `missed`. Missed holds for a minute after a call nobody answered, so an automation can flash a light when the bedroom does not pick up. |
| **Intercom kiosk** | text sensor | The other kiosk's name during a call and the caller's during the minute of missed, else empty. |
| **Intercom do not disturb** | switch | The answer mode's Do not disturb as a switch. |
| **Intercom answer mode** | select | Ring, Answer automatically, Do not disturb. |
| **Intercom volume** | number | 0 to 100%, the same slider as **Intercom volume** under Screen & Audio. A change during a call takes effect right away. |

ESPHome actions put a call through from an automation or a dashboard button. `esphome.<node name>_intercom_call` rings another kiosk from this one, named by its `kiosk` argument, the kiosk's name as the Kiosks card lists it, any case or its IP address. The call then runs the way one placed from Quick Controls does: this kiosk's Talk mode, the other kiosk's Answer mode and the Intercom sensor follows it. The action answers with the `id` and `kiosk` it rang through `response_variable` and reports an error when the intercom is off here, no kiosk goes by that name, this kiosk is already in a call or the other kiosk refused with its reason (off, on another key, Do not disturb or busy). `esphome.<node name>_intercom_hangup` ends the call, cancels one still ringing or closes an announcement and reports an error when there is none. `esphome.<node name>_intercom_answer` and `esphome.<node name>_intercom_decline` answer or decline the call ringing on this kiosk, the same as its on-screen buttons, so a kiosk without a screen can be picked up from Home Assistant. Both report an error when nothing is ringing.

```yaml
- action: esphome.kitchen_tablet_intercom_call
  data:
    kiosk: Bedroom
```

Home Assistant cannot talk on a call: the kiosks hold the microphones. To speak on a kiosk from Home Assistant, use the [announce action](esphome.md#announcements) under ESPHome. On the [remote API](remote-api.md) the same two are `intercomCall {kiosk}` and `intercomHangup`.

Automations can follow calls through the `esphome.kiosk_satellite_intercom` [event](events.md#intercom). Apps on the kiosk itself, like Tasker or MacroDroid, can use [Android Broadcasts](android-broadcasts.md#intercom) instead.

## Calling by voice

Ask the kiosk you are talking to for a call, like "call the kitchen" or "call the Echo Show 8", and it rings that kiosk. This goes through an LLM conversation agent (Qwen, Gemma, Gemini, Claude, OpenAI or any other agent that can control Home Assistant) and a script that Kiosk Satellite ships as a blueprint, so it works in any language the agent speaks.

The built-in **Home Assistant** conversation agent does not work for this, since it cannot fill in the script's fields. An LLM agent with **Prefer handling commands locally** turned on works fine.

> [!NOTE]
> The long-lived token under **Settings, Home Assistant** must belong to a Home Assistant administrator. This applies to every request the script handles, including questions such as "Which kiosks can I call?". Calls started on the kiosk work with any user's token. The kiosk listens for the script over its own Home Assistant connection. Home Assistant only lets administrators fire and follow the events the script runs on.

1. Import the blueprint:

    [![Open your Home Assistant instance and show the blueprint import dialog with a specific blueprint pre-filled.](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/redirect/blueprint_import/?blueprint_url=https%3A%2F%2Fgithub.com%2Fjxlarrea%2Fkiosk-satellite%2Fblob%2Fmain%2Fblueprints%2Fscript%2Fkiosk_satellite_intercom.yaml)

2. Create a script from it. It has no settings.
3. Expose the script to Assist under **Settings, Voice assistants, Expose**.

Name the kiosk the way you think of it: its name, the name its device has in Home Assistant or the area Home Assistant puts it in. "Call the master bedroom" finds the kiosk in the Master Bedroom area. The kiosk checks the other kiosk first, and the agent tells you when it is on Do not disturb, has its intercom off or cannot be reached. When the name fits several kiosks, like two kiosks in one room, the agent asks which one, and "which kiosks can I call?" lists them with their areas. The call rings once the agent has finished its answer, so the reply is never cut off. A [realtime conversation](voice-satellite.md#realtime-conversations) ends right after its answer instead of waiting out its closing silence.

Wake word detection pauses for the whole call, so the kiosk cannot hear "hang up". To end a call without touching the screen, map claps or Show fingers to the **End the intercom call** [gesture action](gestures.md), or pick a hardware button under **Hang up call when pressing this button**. **Hang up call by saying** ends a call with the stop word or the wake word. Read the warning under [In a call](#in-a-call) before turning it on. The **Accept intercom call** and **Decline intercom call** gesture actions answer a ringing call the same way.

The call goes out from the kiosk you are talking to. A request typed into Home Assistant's own chat reaches no kiosk until it names the one that should call, as in "call the kitchen from the bedroom kiosk", which matches the kiosk's device name or ESPHome name.

The script works from automations too. Set `caller` to the kiosk that should place the call, and the call rings at once:

```yaml
action: script.kiosk_satellite_intercom
data:
  action: call
  kiosk: Kitchen
  caller: Bedroom
response_variable: result
```

## Fleet Management

The Intercom category syncs like the others. The key travels only as a credential, on by default in new profiles, so a fleet shares one key without anyone typing it. The intercom volume stays out of new profiles like the other volumes. So does the answer mode, so Do not disturb on one kiosk never mutes the rest of the fleet. The two lists of [exceptions to the answer mode](#exceptions-to-the-answer-mode) stay out with it. Add **Answer mode** and the lists back to a profile to share them. **Hang up call by saying** stays out of new profiles too, since it belongs on the kiosks that need it.

## Remote API

The intercom's routes sit in front of the admin login. Every one of them except the identity carries a bearer token signed with the intercom key for that one call, good for a minute and once.

| Endpoint | Method | Description |
| --- | --- | --- |
| `/api/intercom/identity` | GET | `{id, name, version, enabled, key, dnd, video, resume, endpoint: {port, tls}}`. `key` is the first eight hex digits of the key's SHA-256, what the status words compare. `resume` is true on a kiosk that takes the `resume` signal. Public, one probe a second per client. |
| `/api/intercom/call` | POST | `{call, kind: call or broadcast, from: {id, name, address, port, version, tls, reconnects}, video: {camera}, actions}` answers `{status, video, reconnects}`: `ringing`, `auto`, `listening`, `busy`, `dnd`, `off`, 409 with `status: tls` for incompatible encryption or 403 for another key. Plaintext requests are refused with 426 when encryption is required. |
| `/api/intercom/call/<id>` | POST | `{action}`: `answer`, `decline`, `missed` from the callee, `cancel` and `hangup` from the caller. A tap on one of the caller's buttons sends `{action: custom, id}` from the callee. A side whose network changed sends `{action: resume, from: {port, tls}}`, see [Resuming a call](#resuming-a-call). |
| `/api/intercom/audio/<id>` | WebSocket | `?token=` as above. Binary frames are 80 ms of PCM16 mono 16 kHz from the sender's microphone. Text frames: `{"type": "talk", "on": true}` and `{"type": "end"}`. |
| `/api/intercom/video/<id>` | WebSocket | `?token=` as above. Opened by the caller as soon as the call rings, when both kiosks take video. Binary frames carry one H.264 frame in Annex B form after a 9 byte header: flags (bit 0 marks a key frame, which carries its SPS and PPS), width and height as 16 bit values and the capture time in milliseconds as a 32 bit value, all big endian. Text frames: `{"type": "camera", "on": true}`, `{"type": "ack", "n": 12}` for each frame received and `{"type": "key"}` to ask for a key frame. A sender with six frames unacknowledged drops frames until the next key frame. |

### Caller buttons

A kiosk sends its [Call buttons](#call-buttons) this way. A caller that bridges something else into the intercom, such as a plugin that turns a door station's SIP call into an intercom call, can put up to 3 buttons of its own on the call screen with `actions` on `/api/intercom/call`:

```json
"actions": [{"id": "gate", "label": "Open gate", "icon": "mdi:gate-open"}]
```

`id` and `label` are required. `label` is cut to 40 characters and `icon` is any Material Design Icons name, a touch icon without one. The buttons show above the call controls while the call rings and during the call, on a call coming in only. A tap sends `POST /api/intercom/call/<id>` `{"action": "custom", "id": "gate"}` to the caller's `from.address` and `from.port`, with a bearer token like the other signals. A kiosk caller runs the button's action and answers 200 if it ran. The button shows a check when the caller answers 200 and an error mark otherwise, then returns to normal after 3 seconds. The buttons are in the call's `actions` in `intercomStatus`, each with its `state` (`idle`, `sending`, `done` or `failed`), and the remote admin shows them beside **End call**.

Both pages use the commands `intercomStatus`, `intercomKiosks`, `intercomCall {id}` or `{kiosk}` (a name or address), `intercomBroadcast`, `intercomHangup`, `intercomTalk {on}`, `intercomMute {on}`, `intercomSwitchCamera`, `intercomOpen`, `intercomSetDnd {on}`, `intercomSetKey {key}` or `{regenerate: true}`, `intercomAction {id}` and `intercomDismiss`. `intercomAnswer`, `intercomDecline`, `intercomVideoCall {id}` and `intercomCamera {on}` are refused over the remote API: only the kiosk screen answers or turns the camera on. The WebSocket feed carries an `intercom` event with the whole status on every change.

### Resuming a call

A caller that is not a kiosk, such as a phone app that leaves the Wi-Fi and comes back through a relay, can keep its call through the change of network. A kiosk that reports `resume: true` in its identity supports this. Calls between two kiosks never use it, and announcements cannot be resumed.

**Say so when the call starts.** Send `"reconnects": true` in `from` on `/api/intercom/call`, or in the answer to a call the kiosk places. The kiosk then pings the call's sockets every 5 seconds and closes one whose ping stays unanswered for 5 seconds, so a link that died without a word is noticed within 10 seconds. If the audio socket closes without an `end` frame, the kiosk holds the call for 30 seconds. The microphone, the call timer and the time limit keep running, the call screen shows **Reconnecting…** and the call's `reconnecting` is true in `intercomStatus`. Without `reconnects` a lost socket ends the call at once.

**Send `resume` from the new network.** `POST /api/intercom/call/<id>` with a bearer token like the other signals, signed with the id the call started with in its `from` claim:

```json
{"action": "resume", "from": {"port": 2331, "tls": false}}
```

| Answer | Meaning |
| --- | --- |
| 200 `{"status": "resumed", "state": "in_call"}` | The call moved. `state` is `calling`, `ringing` or `in_call`. |
| 404 `{"status": "gone"}` | The call is over on the kiosk. End it on the other side too. |
| 409 `{"status": "tls"}` | `from.tls` differs from the call's. A call keeps its encryption. |
| 403 | The token is not from the other side of this call, or the call is an announcement. |

From then on the kiosk sends its signals to the address the request came from and the port in `from.port`. On a call the kiosk placed, it opens the audio socket there when the call is answered and retries the video socket there.

**Open the sockets again.** Open a new audio socket for the same call id, and a new video socket if the call had one, each with a fresh token. A new socket replaces the old one, whether the kiosk has noticed the old one is dead or not. If no audio socket arrives within 30 seconds the call ends with **The connection was lost**.

Open the audio socket again after any close without an `end` frame, not only after a network change. A ping answered late closes the socket too.

## Notes

- If the other side is an app that said it reconnects, a call that loses its connection shows **Reconnecting…** for up to 30 seconds while the app comes back, then ends with **The connection was lost**.
- One call at a time per kiosk. A second caller gets Busy. A broadcast reaching a kiosk in a call skips that kiosk.
- Without the microphone permission a kiosk still takes calls and hears the other side. The screen says it is listening only.
- A dashboard that holds the microphone itself, such as Voice Satellite streaming to Home Assistant for its wake word, is asked to let go for the call and gets it back when the call ends. Voice Satellite 2026.9.7 and later do that. An older one keeps it and the call is listen only, which the screen says. A page that takes the microphone during a call ends the call.
- Voice is not compressed in this version. That keeps every Android the app runs on, Android 7 included, on the same footing.

## Encryption

Turn on **Encrypt communications** under **Settings > Intercom > TLS** on each participating kiosk. This uses a separate HTTPS and WSS listener without changing Remote Administration. Kiosks discover its port automatically. Changing this setting ends active calls. See [TLS encryption](tls.md) for connection behavior, network requirements and certificate management.

Kiosks with different intercom encryption settings show **Encryption mismatch** and cannot call each other. Enable **Encrypt communications** on all participating kiosks for encrypted calls. **Announce to all** skips kiosks with incompatible encryption settings. The app never sends intercom credentials or audio over plaintext when encryption is enabled. Home Assistant announcements that play only on this kiosk keep their existing behavior.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| The agent says it cannot call another kiosk or has no intercom tool | The agent only gets scripts that are exposed to Assist, and importing the blueprint does not create one. Check that a script made from the blueprint exists under **Settings, Automations & scenes, Scripts** in Home Assistant and that it is exposed under **Settings, Voice assistants, Expose**. |
