# Gestures

Kiosk Satellite supports touch, clap, and hand gestures that trigger specific actions. This keeps your kiosk screen clean, as guests see no extra buttons on the dashboard. Meanwhile, the person who configured the device can use a deliberate, hidden gesture to jump to an admin view, run a script, or trigger an automation.

These custom gestures build upon the standard kiosk exit gesture. While the exit gesture is fixed (rapid taps anywhere, followed by a PIN, then the menu), these custom gestures allow you to fully configure both the input and the action. The standard exit gesture remains active and works alongside your custom ones.

Two of the available gestures do not require touching the screen at all. **Claps** allow you to trigger an action from across the room using the microphone, much like a classic Clapper switch. This works independently of Voice Satellite (see the [Claps](#claps) section below). The **Show fingers** gesture uses the camera to count the number of fingers you hold up. This is perfect for when your hands are wet, covered in flour, or otherwise unable to touch a screen (see the [Show fingers](#show-fingers) section below).

## Setup

Navigate to **Settings**, then **Gestures**. Here you will find the list of active gestures and the specific actions they trigger. This same page is also available in the remote admin interface. Any gesture configured here will function whenever the app is running, regardless of whether Kiosk Mode is enabled.

If you are using Kiosk Mode, you can use the **Disable Gestures** switch. When Kiosk Mode is active and this switch is turned on, all custom gestures become dormant. They will automatically rearm the moment lockdown ends.

Each entry on this page binds one specific gesture to one specific action. When adding a new entry, the app will first ask for the gesture's shape, and then the action. Each action type only requests the information it specifically requires (like a URL, a dashboard view, or a Home Assistant service call). The Home Assistant configuration dialogs include a **Validate** button, which actively checks the domain, service, and entity against your connected instance before saving anything.

## The Gestures

| Gesture | Notes |
| --- | --- |
| Taps in a corner | 2 to 4 quick taps located entirely inside one corner of the screen. |
| Hold a corner | Press and hold a specific corner for 0.5 to 3 seconds. |
| Multi-finger tap | 2 or 3 fingers, executing a single or double tap anywhere on the screen. |
| Multi-finger hold | 2 or 3 fingers held down simultaneously, anywhere on the screen. |
| Corner sequence | An ordered sequence of corner taps, functioning like a knock code. |
| Claps | 2 to 4 distinct claps, detected through the device microphone. |
| Show fingers | An open hand, or a hand showing 1 to 4 fingers, presented to the device camera. |
| Plugin trigger | Fired by a plugin when it notices something, such as a hardware button press. See [Plugin triggers](#plugin-triggers). |
| Button | A press, a double press or a hold of the Action button on a device without a screen, such as an [Echo Dot](echo-dot.md#the-buttons). Only offered there. |

The corner hitboxes are approximately 1.5 centimeters square. You can map two different gestures to the exact same corner using different tap counts; the system will automatically wait a beat after the shorter sequence to ensure you aren't simply entering the longer one.

Crucially, touch gestures are only *observed*, never intercepted. Every touch still passes through to the dashboard underneath. This is exactly why the gesture shapes rely on corners, extra fingers, and long holds. None of these motions will accidentally trigger a standard dashboard card, which expects a simple tap or swipe. The corner sequence is the most discreet option available, making it perfect for protecting sensitive actions.

## The Actions

The action chooser groups options into three categories: Kiosk Satellite, Android, and Home Assistant.

| Action | Notes |
| --- | --- |
| Go to a dashboard view | Pick a view of a [native dashboard](native-dashboards.md) or of a Home Assistant dashboard. If the kiosk shows no Home Assistant page, as with a native default dashboard, the view opens in an overlay with a close button. |
| Open a web page | Opens an external URL in an overlay (the same type used for dashboard links), complete with a close button. |
| Refresh the dashboard | Reloads the active dashboard web page without clearing its cache. |
| Show a camera view | Displays any configured camera view. This action toggles: performing the exact same gesture again will close the view it just opened. A separate, dedicated close action exists if you simply want to close whatever view is currently visible. |
| Show the floating player | Displays the floating media player card. You can hide it by simply flinging the card away. |
| Show Now Playing | Opens the full-screen Now Playing view for the selected media player, including a paused track. Requires Now Playing to be enabled and a track to be loaded. |
| Open Music Assistant | Opens Music Assistant's web interface for the kiosk's player. Uses **Open directly to Now Playing** under Media Player > Music Assistant and works even when the menu shortcut is hidden. Requires a Music Assistant server address. |
| Play or pause media | Pauses the media player when it is playing and plays it when it is paused. It controls the player picked under **Media Player > Player**: the Sendspin Player, another app on the device through the Local Media Session, or a followed Home Assistant, Music Assistant or Sonos player. Pairs well with claps or Show fingers when your hands are busy. |
| Open the app launcher | Opens the app launcher overlay displaying the apps configured under App Launcher (filtered to the active role's allowed apps under [Users & Roles](users.md) when restricted). You can close it via its close button or by tapping outside the overlay. This requires the App Launcher to be enabled with at least one app selected. It works even when the Apps entry is unchecked in [Quick Controls items](drawer-menu.md). |
| Call a kiosk | Rings the kiosk picked when the gesture was set up, over the [intercom](intercom.md). A kiosk that is off, on Do not disturb or on another key ends the call with the reason on the card. |
| Open Call a kiosk | Opens the [intercom's](intercom.md) Call a kiosk sheet, Announce to all first. Requires the intercom to be enabled with the remote admin on. Works even when the Intercom entry is unchecked in [Quick Controls items](drawer-menu.md). |
| End the intercom call | Ends the [intercom](intercom.md) call the way the hang up button does: a call being placed, a live call or either end of an announcement. A ringing call is left alone. Pairs well with claps or Show fingers to hang up from across the room. Does nothing outside a call. |
| Accept intercom call | Answers the [intercom](intercom.md) call ringing on this kiosk, the same as its Answer button. With a plugin trigger, a hardware button can pick up a call on a device without a usable screen. Does nothing unless a call is ringing. |
| Decline intercom call | Declines the [intercom](intercom.md) call ringing on this kiosk, the same as its Decline button. Does nothing unless a call is ringing. |
| Stop the alarm | Stops the ringing [alarm](alarms.md) the way the Stop button does. It also ends a snooze or a sunrise, and a stopped sunrise skips its ring. Pairs well with claps or Show fingers to silence an alarm from bed. Does nothing when no alarm is going. |
| Snooze the alarm | Snoozes the ringing [alarm](alarms.md) for the snooze length, the same as the Snooze button. Does nothing unless an alarm is ringing. |
| Open the alarm list | Opens the full screen [alarm](alarms.md) list. Like the other actions, it works even with Alarms unchecked in [Quick Controls items](drawer-menu.md). |
| Open the next alarm | Opens the alarm that rings next, snoozed alarms included, on its details page. Opens the alarm list when no alarm is set. |
| Open the timers | Opens the full screen [timers](timers.md) view. |
| Open the calendar | Opens the full screen [calendar](calendar.md) on its default view. Like the other actions, it works even with Calendar unchecked in [Quick Controls items](drawer-menu.md). |
| Open the to-do lists | Opens the full screen [To-do](todo.md) view. Like the other actions, it works even with To-do unchecked in [Quick Controls items](drawer-menu.md). |
| Switch user | Opens the full-screen [profile switcher](users.md#switching-profiles) or switches directly to a chosen user profile (prompting for their PIN when required). |
| Open Music Library | Opens the [Music Library](music-library.md). It works even with Music Library unchecked in [Quick Controls items](drawer-menu.md), once a source is set up. |
| Start a voice command | Starts listening for a command, as if the wake word had been heard. Requires the native [Voice Satellite](voice-satellite.md). |
| Stop the voice assistant | Dismisses a ringing timer, or ends the voice turn or the answer, the same as the stop word. |
| Mute or unmute Voice Satellite | Mutes wake word detection, or unmutes it when muted, the same as the **VS Mute** switch in Home Assistant. |
| Start the screensaver | Immediately launches whatever screensaver mode is currently configured. |
| Stop the screensaver | While redundant for touch gestures (since any screen tap dismisses a screensaver), this is highly useful for clap gestures, allowing you to wake the screen from across the room. |
| Toggle hold mode | Pins the current view, pausing the screensaver, dashboard rotation, and the return to home timer. Performing the same gesture again releases the hold. This pairs exceptionally well with a clap gesture when cooking from a recipe. |
| Toggle HA kiosk mode | Toggles the Home Assistant header and sidebar visibility. This controls the exact same setting as "HA kiosk mode" in the Home Assistant configuration and the "HA Kiosk Mode" menu option. It remains fully functional even when Kiosk Mode hides the menu item, allowing a hidden gesture to temporarily expose navigation controls without requiring a PIN. |
| Open another app | Opens a specific app by its package name, keeping the kiosk running safely in the background. |
| Open a deep link | Launches any custom URI claimed by another app (e.g., `myapp://path`). |
| Open Android Settings | Opens the core Android Settings app, keeping the kiosk running in the background. |
| Call a service | Executes a Home Assistant domain and service, with optional entity and data payload. |
| Run a script | Triggers a `script.*` entity using `script.turn_on`. |
| Trigger an automation | Triggers an `automation.*` entity using `automation.trigger`. |
| Fire an event | Fires a specific event type (with optional data) for Home Assistant automations to listen for. |

The four Home Assistant actions do not inherently change anything on the screen. Therefore, when they complete, Kiosk Satellite displays a toast notification titled by the action type (Home Assistant Service, Script, Automation, or Event). It will detail exactly what ran (e.g., "Called light.turn_on", "Ran script.morning"). If it fails, the toast will appear in red and explain why (e.g., Home Assistant not configured, connection down, call rejected). All other actions provide their own visual confirmation simply by executing.

### Which kiosk ran it

The Home Assistant actions tell Home Assistant which kiosk ran them with two variables:

- `ks_device_id` is the kiosk's Home Assistant device ID, the same variable the scripts run by [realtime conversations](voice-satellite.md) get.
- `ks_device_name` is the kiosk's **Device name**, which realtime conversations pass to scripts too.

One gesture, synced to every kiosk through Fleet, can then act on the room of whichever kiosk ran it. Set each kiosk's area on its device in Home Assistant.

| Action | Where the variables go |
| --- | --- |
| Run a script | Script variables. The script does not need fields for them. |
| Trigger an automation | Automation variables, next to `trigger`. |
| Fire an event | The event data, next to the data you set. Read them as `trigger.event.data.ks_device_id` and `trigger.event.data.ks_device_name`. |
| Call a service | Only where the data says `{ks_device_id}` or `{ks_device_name}`, since many services refuse keys they do not know. |

To toggle the lights in the kiosk's room with two claps, map the claps to **Fire an event** with the event `ks_clap` and use this automation:

```yaml
triggers:
  - trigger: event
    event_type: ks_clap
actions:
  - action: light.toggle
    target:
      area_id: "{{ area_id(trigger.event.data.ks_device_id) }}"
```

The kiosk finds its device ID through its ESPHome server, so turn on [ESPHome](esphome.md) and add the kiosk to Home Assistant first. Without it the actions leave out `ks_device_id`, and a **Call a service** action with `{ks_device_id}` in its data fails with a red toast. The same goes for `ks_device_name` while the **Device name** is empty.

## Claps

The app detects claps purely acoustically: it listens for a sharp, broadband burst of sound that significantly exceeds the room's ambient noise level and decays within a fraction of a second. This detection relies on simple arithmetic applied to the audio stream; it uses absolutely no machine learning models and relies on no cloud services. It is so lightweight that it runs comfortably on the weakest supported devices without ever competing with wake word detection resources.

For a sequence, claps must land roughly a half second apart or faster. A pause of roughly three quarters of a second definitively ends the sequence. You can map different actions to different clap counts; if you clap twice but have a three clap action configured, the system will wait out that brief pause to ensure a third clap isn't coming before firing the two clap action.

Microphone behavior for claps:
* If Voice Satellite wake word detection is running, clap detection simply piggybacks on the already open microphone capture, costing absolutely zero extra resources. If Voice Satellite is off, the app will open the microphone itself as long as at least one clap mapping exists. This means the clap feature works perfectly on a device that has never even installed Voice Satellite. When you create your first clap mapping, the app will prompt for the Microphone permission if it hasn't been granted yet.
* The app actively ignores claps while a voice interaction is taking place, ensuring that speaking to the satellite does not accidentally fire an action.
* If you mute the satellite via Voice Satellite, it closes the microphone entirely, which also disables clap detection. A muted device listens to nothing, full stop.
* Lockdown Mode and Kiosk Mode's Disable Gestures toggle will silence clap detection exactly as they silence touch gestures.
* The detection thresholds automatically adapt to the room's environment. Constant ambient noise (like background music or a running TV) will raise the acoustic bar a clap must clear to trigger, preventing false positives. While it works reliably over music, extremely percussive tracks played at high volumes can sometimes register as claps. For any critical action that must never misfire, configure it to require 3 or 4 claps.
* A clap must appear deliberate to the system: it must emerge from a relatively calm moment, land on an even beat, and maintain consistent loudness. While random room clatter might share a clap's acoustic shape, it rarely exhibits all three of these traits. If you still experience false triggers (children playing with toys can occasionally mimic clapping sounds), go to the Gestures page and set **Clap detection** to Strict. This forces the algorithm to tighten those checks and demand significantly louder claps. In these environments, prefer 3 or 4 claps over 2.
* In a large room with hard surfaces, a clap rings for a while before it dies away, and Standard and Strict throw it out as sustained sound. If claps never register and the app logs show `clap sequence discarded: sustained sound`, set **Clap detection** to Large room. It gives a clap that is still fading up to 0.8 seconds. A slow drum in loud music rings the same way, so prefer 3 or 4 claps there.
* On Android 12 and later, the standard system microphone indicator will remain visible while clap detection is active, just as it does for wake word detection.

## Show Fingers

You can trigger up to five distinct actions using a single hand by displaying one to four fingers, or a fully open hand. The device camera watches the scene, locates a hand, tracks it frame by frame, and analyzes its 21 physical joints locally to count the raised fingers. 

A finger is considered "up" when its tip is further from the wrist than its middle knuckle. The thumb only counts once all four fingers are up, and only when it is spread out from the palm rather than tucked across it. An open hand therefore reads as five, and four fingers with the thumb folded across the palm read as four. A thumb resting to the side of one, two or three raised fingers will not alter the count.

The Hand Gesture Tester at the bottom of Settings > Gestures on the device shows what the camera reads as you hold your hand up: each finger lights up as the tracker sees it raised, with the count and the gesture that count would trigger. The tester also shows the configured hold duration and confirmation progress. Gestures do not fire while the tester is open, so you can try every count without toggling anything. The tester runs the camera on its own, so it works before you have mapped a hand gesture.

This detection runs on the exact same frames that the motion analyzer already samples, and it only activates when something in the frame moves or a hand is actively in view. Crucially, this is detection, not recognition: the system identifies nothing specific about the person, stores absolutely no data, compares nothing against a database, and ensures no frame ever leaves the device.

Camera behavior for Show Fingers:
* This gesture requires the camera to be enabled in the Camera settings. Creating your first hand mapping will prompt for the Camera permission if it is missing. As long as one hand mapping exists, the camera will run whenever the screen is on (whether displaying a screensaver or not). The resource cost is identical to running [Postpone screensaver on motion](camera.md#motion-detection). When the panel turns off, it releases the camera.
* This feature is physically unavailable on x86 devices (such as ChromeOS, FydeOS, and BlissOS containers) because the hand landmarker library only ships for ARM processors. The trigger will simply not be offered on those platforms.
* Just like claps, any hand shown during an active voice interaction will be ignored. The camera's analysis idles from the moment the wake word triggers until Voice Satellite returns to listening mode. If your hand was up when the voice turn started, you must lower it and raise it again afterward to trigger an action.
* The effective range is a few steps away from the device, and your hand must be visible within the frame. A front facing camera mounted at chest height will easily see a hand held at shoulder height, but it will miss a hand held at the waist. The detector focuses on a localized square of the frame wherever movement occurred (where the hand came up). This allows it to accurately read a hand that only occupies a fifteenth of a wide angle shot. It will not work from across the room; use claps for across the room gestures.
* The system can read a hand in any orientation. It uses a landmark model to confirm the shape, ensuring it rejects a wall, a lamp, or a hand shaped shadow. The action fires based strictly on the finger count, meaning a hand resting flat on a keyboard shows zero fingers and triggers nothing. A raised fist is also detected, as the system finds palms in any pose, but holding the pose is what confirms the gesture is deliberate.
* **Hold duration** under Settings > Gestures > Hand Gestures controls how long the same finger gesture must stay detected before its action runs. Choose Instant or 0.5 to 3 seconds in half-second steps. The default is 1 second to reduce triggers from passing hands. Choose Instant to trigger an action on the first matching reading. The same setting is available in Remote Admin. Changing the finger count or removing the hand cancels the hold. Brief tracking gaps are tolerated, but an action can only fire on a fresh matching reading.
* **Only while looking at the kiosk** in a Show fingers gesture's editor counts its hold time only while someone is looking at the screen or looked at it within the last two seconds. Leave it off for gestures you want to run without facing the camera, such as stopping an alarm, and turn it on for gestures in shared rooms where people talk with their hands. It works both on-device and with [Vision Match](vision-match.md) on Ground Control.
* Once an action fires, the finger count must physically change (or the hand must drop out of frame) before that specific mapping can fire again. Simply holding the hand up will not repeat the action. However, smoothly switching from two fingers to an open hand will fire both associated actions in sequence. A second hand resting in view will not block detection.
* When [Users & Roles](users.md) is set up, each role's **Gestures** permission controls whether touch, clap and camera finger gestures run. With [Face Recognition](vision-match.md#face-recognition) on Ground Control, a Show fingers gesture also runs when a recognized user allowed on this kiosk whose role permits gestures is in view, falling back to **Guest** for visitors. Like the other settings that act on faces, it can be fooled by a photo. See [Face Recognition Is Not Security](vision-match.md#face-recognition-is-not-security).
* Lockdown Mode and Kiosk Mode's Disable Gestures toggle will silence the hand gesture exactly as they do touch gestures. When silenced, the camera is not even bound for hand detection.
* As long as a hand mapping exists, the camera's exposure is dynamically steered by the video frames themselves. Because a front camera typically meters for the whole room (which often leaves a person standing in front of it in silhouette), the app will ask the camera to step up the exposure for dark frames and step it down for bright ones, adjusting every couple of seconds. The motion analyzer and any snapshots taken simultaneously will use these same adjusted frames. Hands still require some ambient light to be read, though less than faces. A palm held up near a dim night light will be detected, though it may take a beat longer than in daylight. The gesture will not function in complete darkness.

## Plugin Triggers

A [plugin](plugins.md) can declare triggers and fire them when it notices something the app does not watch by itself, such as a hardware button press on a smart display or a proprietary sensor. Pick **Plugin trigger** as the gesture, then pick the trigger from the list. The list shows the triggers of running plugins.

* The plugin decides when its trigger fires. Kiosk Satellite runs the mapped action each time it does, for up to four fires per second per plugin.
* Lockdown Mode and Kiosk Mode's Disable Gestures silence plugin triggers just like the other gestures. A voice interaction does not.
* A mapping keeps its trigger when the plugin is disabled, but nothing fires until the plugin runs again.
* Plugins are installed per device, so Fleet Management never syncs a gesture that uses a plugin trigger or a plugin action.

Plugin authors can find the manifest format and `host.fireTrigger` in the [plugin SDK documentation](https://github.com/jxlarrea/kiosk-satellite-plugins/blob/main/docs/creating-plugins.md#gesture-triggers).

### Actions in plugin settings

A plugin can also ask for an action in its own settings, such as what a button on a navigation bar plugin opens. The setting opens the same action chooser as a gesture, with every action listed above. The plugin runs the action when you use its control.

* Only you choose the action. The plugin cannot change it, so it decides when the action runs and never what it does.
* Lockdown Mode stops these actions. Kiosk Mode's Disable Gestures does not, since they come from the plugin's own controls.

Plugin authors can find the `action` setting type and `host.runAction` in the [plugin SDK documentation](https://github.com/jxlarrea/kiosk-satellite-plugins/blob/main/docs/creating-plugins.md#action-settings).

## Timing

Tap gestures chain together as long as they land within roughly half a second of each other. If you pause too long, or tap outside the designated corner, the sequence restarts. A hold gesture fires while your finger is actively pressed down, triggering exactly at the configured duration. Corner sequences are more forgiving, allowing a slower rhythm of about a second and a half between taps.

## Notes

* Gestures automatically pause dashboard rotation and reset the screensaver's idle timer, functioning exactly like a standard screen touch.
* If you tap an active screensaver, that first tap dismisses the screensaver but still counts toward your gesture. For example, performing a corner double tap on a sleeping screen will both wake the device and fire the mapped action.
* Long holds executed inside the dashboard area can still select text or open context menus, unless you have specifically enabled **Disable context menus** under Kiosk Mode settings.
* The primary exit gesture's fast tap counter remains completely position blind and unchanged. Tapping five or seven times rapidly anywhere on the screen will still open the menu, regardless of any custom gestures configured here. The hold variants of the exit gesture (where the final tap is held down for a second) will not conflict with custom gestures. A custom corner hold strictly requires the corner hitbox, and a custom finger hold requires two or three fingers, whereas the exit hold is a single finger anywhere on the screen following a chain of fast taps.
