# Kiosk Satellite JavaScript API

Kiosk Satellite seamlessly injects the `window.kioskSatellite` object into every page at document start. This API is entirely **promise based** (meaning all methods return promises, even if they resolve immediately) and relies on **DOM `CustomEvent`s** for signals. This eliminates the need for string evaluation callback registration (like Fully Kiosk's `fully.bind()`).

The primary consumer of this API is Voice Satellite's kiosk abstraction (`src/kiosk/index.js`), which utilizes it as a third platform adapter alongside `'fullykiosk'` and `'kiosker'`.

## Detection

```javascript
if (window.kioskSatellite) { /* running inside Kiosk Satellite */ }
```

Because the object exists synchronously right from document start, a simple synchronous presence check is sufficient. `platform` and `version` are plain properties, meaning you don't need an asynchronous round trip to confirm presence (unlike Kiosker).

## Properties

| Property | Type | Description |
|---|---|---|
| `platform` | `'kiosksatellite'` | A constant discriminator identifying the platform. |
| `version` | `string` | The current app version (e.g., `'1.0.0'`). |
| `os` | `'android' \| 'ios'` | Identifies the host operating system. |

## Methods

Every method returns a `Promise`. To match the defensive coding style of Voice Satellite's wrapper, methods will resolve to `null` (for queries) or `false` (for commands) upon failure. They will never reject due to a platform error.

### Device / Screen

| Method | Returns | Description |
|---|---|---|
| `getDeviceInfo()` | `{uuid, name, model, os, osVersion, appVersion, battery, charging}` | Returns device identity and current status. |
| `getBrightness()` | `number` (0 to 1) | Returns the brightness level controlled by the Screen light entity: the panel itself, or the Maximum brightness setting if [adaptive brightness](screen.md#adaptive-brightness) is enabled. |
| `setBrightness(level)` | `boolean` | Sets the brightness using a `level` from 0 to 1. This adjusts Default brightness, or Maximum brightness if adaptive brightness is enabled. |
| `screenOn()` / `screenOff()` | `boolean` | Controls real display power. Turning the screen on wakes a sleeping panel. Turning it off requires the device admin permission (refer to remote API docs). |
| `isScreenOn()` | `boolean` | Returns the current screen power state. |

### Theme and Kiosk State

| Method | Returns | Description |
|---|---|---|
| `getTheme()` | `{app, homeAssistant}` | The app's and Home Assistant's light or dark state. `app` is `{mode, dark}`, where `mode` is the **App theme** setting (`light`, `dark` or `system`) and `dark` is what it resolves to now, Android's dark mode included for `system`. `homeAssistant` is `{mode, dark, scheduled, followsApp}`, where `mode` is the Home Assistant **Theme** setting (`auto`, `light` or `dark`), `dark` is the light or dark the kiosk sets on Home Assistant's frontend now (`null` while Home Assistant picks its own), `scheduled` is **Match theme to time of day** and `followsApp` is **Sync Home Assistant themes with Kiosk Satellite**. `kiosksatellite:theme` carries the same object whenever either moves. |
| `getKioskState()` | Object | The kiosk's modes and overlays, see below. `kiosksatellite:kiosk-state` carries the same object whenever anything in it moves. |

`getKioskState()` answers:

| Field | Type | Description |
|---|---|---|
| `kioskMode` | `boolean` | **Enable kiosk mode** is on. |
| `lockdownMode` | `boolean` | **Lockdown Mode** is on. |
| `haKioskMode` | `{enabled, hideHeader, hideSidebar}` | Home Assistant kiosk mode and what it hides. It only acts on Home Assistant's own dashboards. |
| `screensaver` | `{active, view}` | Whether the screensaver is up and what it shows (`clock`, `media`, `dashboard` and so on). `view` is `null` when none. |
| `screenOn` | `boolean` | The screen power state. |
| `holdMode` | `boolean` | Hold mode pins the current view. |
| `rotation` | `boolean` | Dashboard view rotation is on. |
| `cameraView` | `string \| null` | The id of the camera view on screen, `null` when none. |
| `mediaPlayer` | `{state, title, artist, source, nowPlayingShown}` | The followed media player: `state` is `playing`, `paused` or `idle`, `source` names the player and `nowPlayingShown` is whether the full-screen Now Playing view is up. |

### Interactions

| Method | Returns | Description |
|---|---|---|
| `setInteractionActive(active, reason?)` | `boolean` | Brackets a page interaction: pass `true` when starting, and `false` when ending. While an interaction is active, all ambient app features (like the screensaver, dashboard view rotation, and return to home timers) pause. The optional `reason` parameter accepts strings like `voice`, `announcement`, `ask_question`, `start_conversation`, `timer`, or `media`. A `media` interaction specifically holds off only the screensaver, allowing dashboard rotation and the home timer to continue running during playback. Prefer using this over `pauseScreensaver` for interaction bracketing. |

### Screensaver

| Method | Returns | Description |
|---|---|---|
| `stopScreensaver()` | `boolean` | Performs a one shot dismiss of the screensaver (using Fully Kiosk semantics). |
| `pauseScreensaver(paused)` | `boolean` | Suppresses (`true`) or releases (`false`) the screensaver while the page is busy (using Kiosker semantics; the app supports both styles). Legacy note: this also feeds the generic interaction signal (acting exactly like `setInteractionActive` without a specific reason) so older Voice Satellite versions continue to successfully pause rotation. |
| `getScreensaverSuppressed()` | `boolean` | Always returns true. Because the app fully owns the screen, the web page must stand down its own internal screensaver. |

### Motion

| Method | Returns | Description |
|---|---|---|
| `getMotionEnabled()` | `boolean` | Returns whether camera motion detection is currently on. |
| `getFaceEnabled()` | `boolean` | Returns whether camera face detection is on. This reads false if "Dismiss on motion" takes precedence. |
| `getProximityEnabled()` | `boolean` | Returns whether proximity sensor detection is on. This always returns false on devices lacking the physical sensor. |

### Face Recognition

| Method | Returns | Description |
|---|---|---|
| `getFaceRecognition()` | Object or `null` | Who [Face Recognition](vision-match.md#face-recognition) sees at the kiosk. Only pages on Home Assistant and [custom pages](custom-pages.md) get it. Any other site, and any frame inside a page, gets `null`. |

`getFaceRecognition()` answers:

| Field | Type | Description |
|---|---|---|
| `enabled` | `boolean` | Face Recognition is on. Everything else is empty or `null` while it is off. |
| `name` | `string` | The person at the kiosk, as named in Ground Control. Empty when nobody known is in view. The same name as the **Face** sensor. |
| `person` | `string` | Their Home Assistant person, such as `person.ana`, or empty. |
| `color` | `string \| null` | Their color in Ground Control as `#RRGGBB`. |
| `people` | `[{name, person, color}]` | Everyone recognized in view, the person at the kiosk first. The same people as the **People in view** sensor. |
| `present` | `boolean \| null` | Someone is in front of the kiosk, looking at it or not. `null` while **Presence sensors** is off. |
| `looking` | `boolean \| null` | A face looks at the screen. `null` while **Presence sensors** is off. |

`kiosksatellite:face-recognition` carries the same object whenever it changes. `kiosksatellite:face-arrival` fires when someone recognized arrives at the kiosk and when they leave, on the same rule as the [face event](events.md#face) in Home Assistant. Both reach only the pages that `getFaceRecognition()` answers. A photo of an enrolled person can be recognized as them, so don't use these to unlock anything. See [Face Recognition Is Not Security](vision-match.md#face-recognition-is-not-security).

```javascript
window.addEventListener('kiosksatellite:face-arrival', (e) => {
  if (e.detail.event === 'arrived') greet(e.detail.name);
});
```

### Vision Match and Voice Match

`getVisionMatch()` and `getVoiceMatch()` answer who [Vision Match](vision-match.md#face-recognition) sees at the kiosk and who [Voice Match](voice-match.md) heard in the last voice command. Each person comes with their Ground Control id, their Home Assistant person and user and the match score. Only pages on Home Assistant and [custom pages](custom-pages.md) get them. Any other site and any frame inside a page gets `null`.

Both describe a person the same way:

| Field | Type | Description |
|---|---|---|
| `id` | `string \| null` | Their id in Ground Control. It stays the same when the person is renamed. `null` for a voice nobody enrolled. |
| `name` | `string` | Their name in Ground Control. Empty for a voice nobody enrolled. |
| `color` | `string \| null` | Their color in Ground Control as `#RRGGBB`. |
| `person` | `string` | Their Home Assistant person, such as `person.ana`, set on Ground Control's People page. Empty when none is set. |
| `personName` | `string` | That person's name in Home Assistant. Empty when none is set or Home Assistant can't be reached. |
| `user` | `string \| null` | The id of the Home Assistant user that person belongs to. `null` when the person has no user. |
| `score` | `number \| null` | How close the face or voice was to theirs when it was recognized, from 0 to 1. |

`getVisionMatch()` answers:

| Field | Type | Description |
|---|---|---|
| `enabled` | `boolean` | Face Recognition is on. Everything else is empty or `null` while it is off. |
| `atKiosk` | person or `null` | The person at the kiosk. `null` when nobody known is in view. The same person as the **Face** sensor. |
| `people` | `[person]` | Everyone recognized in view, the person at the kiosk first. |
| `present` | `boolean \| null` | Someone is in front of the kiosk, looking at it or not. `null` while **Presence sensors** is off. |
| `looking` | `boolean \| null` | A face looks at the screen. `null` while **Presence sensors** is off. |

`getVoiceMatch()` answers:

| Field | Type | Description |
|---|---|---|
| `enabled` | `boolean` | Voice Match is on and Ground Control is connected. |
| `show` | `boolean` | **Show who is talking** is on. |
| `state` | `string` | `none` before the first voice command and after one where nobody was recognized, `matching` while a command waits for its voice to be recognized, `recognized` for an enrolled voice and `unknown` for a voice nobody enrolled. |
| `speaker` | person or `null` | Who is talking, with `by` added: `voice`, `wake_word`, `only_person` or `face`, how the voice was recognized. `null` while `state` is `none` or `matching`. A voice nobody enrolled has only a `score`. |

The speaker stays after the command ends until the next one starts, like the **Speaker** sensor. `kiosksatellite:vision-match` and `kiosksatellite:voice-match` carry the same objects whenever they change. `kiosksatellite:vision-arrival` fires with `{event, who}` when someone recognized arrives at the kiosk (`arrived`) and when they leave (`left`), on the same rule as the [face event](events.md#face). All three reach only the pages that `getVisionMatch()` answers. A photo or a recording of an enrolled person can be recognized as them, so don't use these to unlock anything. See [Face Recognition Is Not Security](vision-match.md#face-recognition-is-not-security).

```javascript
window.addEventListener('kiosksatellite:voice-match', (e) => {
  const speaker = e.detail.speaker;
  if (e.detail.state === 'recognized') showBadge(speaker.name, speaker.color);
});
```

### Face Position

`kiosksatellite:face-position` says where the largest face in view is, so a page can follow the person in front of the kiosk. It fires each time the camera looks for faces and finds one, and once with `{present: false}` when the face is gone. Looks happen about twice a second at most and slower on devices where a look takes longer, such as about once a second on an Echo Show 8. The camera looks for faces while **Dismiss on face** watches the screensaver, while **Postpone screensaver on face** runs, and while Face Recognition or Presence sensors is on. With [Vision Match](vision-match.md), Ground Control does the looking. Only pages on Home Assistant and [custom pages](custom-pages.md) get the event.

| Field | Type | Description |
|---|---|---|
| `present` | `boolean` | `true` while a face is in view. `false` when it is gone, and no other field is sent then. |
| `x`, `y` | `number` | The center of the face, from 0 to 1 across the camera frame. `x` is mirrored like a selfie view, so it grows as the person moves to their right. `y` grows downward. |
| `width`, `height` | `number` | The size of the face as a fraction of the frame's width and height. A closer face is larger. |
| `frontal` | `boolean` | The face looks at the screen. |
| `score` | `number` | How sure the detector is that this is a face, from 0 to 1. |

```javascript
window.addEventListener('kiosksatellite:face-position', (e) => {
  if (!e.detail.present) return sleepEyes();
  lookAt(e.detail.x, e.detail.y);
  if (e.detail.frontal) showClock();
});
```

Motion events report via the `kiosksatellite:motion` event (detailed below). Faces report via `kiosksatellite:face`, and the proximity sensor reports via `kiosksatellite:proximity`. Enabling or configuring these detection methods is handled strictly in the app or remote admin settings, not by the web page.

### Wake Word

Wake word configuration is strictly **inherited from Voice Satellite**. It is never chosen directly in Kiosk Satellite. Voice Satellite supports three engines (microWakeWord, openWakeWord, and vsWakeWord). Each engine uses its own model catalog served by the VS integration as static paths under `<ha>/voice_satellite/models/` (providing a model file and JSON manifest). Voice Satellite pushes the active engine and models to the app, and the app automatically downloads what it needs from those URLs.

| Method | Returns | Description |
|---|---|---|
| `setWakeWordConfig({engine, models, stopModel, energyGate, nativePipeline})` | `{available, stopWordAvailable}` | Pushes the satellite's wake configuration. The `engine` string must be `'microWakeWord'`, `'openWakeWord'`, or `'vsWakeWord'`. `models` is an array mapping `[{id, wakeWord, manifestUrl}]` (handling up to two words, as VS routes them to separate pipeline slots). Setting `nativePipeline: true` tells the app the card understands the delegated pipeline transport, allowing the app's settings to indicate whether voice turns run natively. A card predating this feature sends nothing. The method resolves to `{available: false}` if the app cannot listen for the pushed config (due to lacking a native runner, denied microphone permissions, or failed model downloads). **Voice Satellite must then fall back to using its own browser engine**. Pushing the config again acts as a retry: it clears previous failures and takes the microphone back after a release. |
| `setWakeWordActive(active)` | `boolean` | Resumes (`true`) or suspends (`false`) native listening. The microphone remains open to ensure an instant resume between turns. **The page must call `setWakeWordActive(true)` when its voice session returns to an idle state** (see the handoff protocol). |
| `releaseWakeWord({reason})` | `boolean` | Executes a hard microphone off: it stops detecting **and completely closes the microphone** (unlike `setWakeWordActive(false)`). This is used when a satellite is muted, or when the browser forcibly takes detection back. The `reason` string (`'muted'` or `'browser'`) is shown to the user. Because both situations look identical from the app's side, **only Voice Satellite can specify which occurred**. If no reason is provided, the app simply reports "the microphone was released". Calling `setWakeWordConfig` takes the microphone back. |
| `getWakeWordState()` | Object | Returns the current state of the engine. See the object structure below. |

`getWakeWordState()` resolves the complete state object. This is the exact same shape used by the app's own settings screen and remote admin interface, ensuring they can never disagree about the device's status:

```javascript
{
  available: false,          // Indicates if the app is currently listening for the pushed config
  stopWordAvailable: false,  // Indicates if the stop classifier is running natively
  enabled: true,             // The app's own master switch status
  active: true,              // True if not suspended for a voice turn
  listening: false,
  engine: 'openWakeWord',
  engineLabel: 'openWakeWord',
  status: 'muted',           // Machine-readable status; see details below
  statusLabel: 'Muted in Voice Satellite. The microphone is closed until ...',
  canRetry: false,           // Indicates if retryWakeWord() would be effective
  needsAppSettings: false,   // True if the microphone is blocked and requires OS settings to fix
  released: true,
  releaseReason: 'muted',
  muted: true,               // The satellite is muted (releaseReason is 'muted')
  stopWord: 'Stop',
  nativePipeline: false,     // True if voice turns will run their transport natively (the card announced it via `nativePipeline: true` and the app accepted it)
  models: [{ id, wakeWord, manifestUrl, confidenceScale, cutoff }],
}
```

The `status` property will strictly be one of the following distinct states: `disabled`, `waiting`, `muted`, `browser`, `released`, `micBlocked`, `micDeclined`, `micLost`, `modelsUnavailable`, `failed`, `unavailable`, `listening`, or `suspended`. There is deliberately no catch all status. The `statusLabel` provides the human readable sentence to display. Never derive logic from `status` that the label already explicitly states.

### Sound

This handles the output half of the audio handoff. The web page passes a URL over, and the app plays it natively on the user's selected speaker (Settings > Screen & Audio > Speaker). This bypasses the strict WebView autoplay gate. Because the app fetches the URL through its own HTTP stack, a self signed Home Assistant certificate accepted by the user works perfectly here. Voice Satellite utilizes this for chimes when running in Kiosk Satellite; browser audio acts as the automatic fallback.

| Method | Returns | Description |
|---|---|---|
| `playSound(url, {volume, cache, stream})` | `{id}` or `false` | Plays the `url` natively. Sounds handed over by the page always play at the app's Assistant volume setting. The `volume` option is accepted for API compatibility but completely ignored, preventing the page from stacking extra attenuation on top of the app's fader. Setting `cache: true` saves the download so subsequent replays start instantly, which is ideal for fixed assets like chimes. Setting `stream: true` plays the audio through a loopback relay while it is still downloading. This is necessary for server generated sources like TTS; waiting for the whole file to download would artificially delay speech by the synthesis tail duration. Resolving `false` means the app refused the request (fetch failed, playback error, etc.), prompting Voice Satellite to fall back to browser audio. |
| `getVoiceChimeDurations()` | `object` or `false` | Returns the durations in seconds of the five locally selected Voice Satellite sounds, keyed by `wake.mp3`, `done.mp3`, `error.mp3`, `alert.mp3` and `announce.mp3`. Missing or unreadable selections use bundled defaults. |
| `prefetchSound(url)` | `boolean` | Warms the cache so the very first `playSound` call for that `url` starts with zero fetch delay. |
| `stopSound(id)` | `boolean` | Stops a playing sound early. A `sound-ended` event will still fire. |
| `setSoundVolume(id, volume)` | `boolean` | Accepted for compatibility, but the `volume` value is strictly ignored. The app's Assistant volume fader dictates loudness and applies live to playing sounds automatically. |

### Pipeline Delegation

The app is capable of running the transport for a Voice Satellite assist pipeline turn natively. It subscribes to `voice_satellite/run_pipeline` on its own authenticated Home Assistant websocket and uploads raw microphone PCM as binary frames. This means that during a voice turn, no audio data crosses the JavaScript bridge in either direction. The web page retains control over everything else: the session policy, the visual overlay UI, and every single pipeline event (which the app forwards verbatim). The native audio methods perfectly mirror the page's own send, buffer, and mute choreography, ensuring the chime mute window, cross device deduplication, and seamless one shot buffering operate exactly as they normally would.

This delegation negotiates completely transparently, just like the wake word handoff. A page that knows these methods will use them; an older page will stick to the browser path, requiring zero configuration. If the app cannot take the turn (e.g., it is not configured for Home Assistant, the wake word engine is down, or the remote diagnostic kill switch `vs.native_pipeline` is flipped off), all methods will fail (resolving to `false`). Voice Satellite will then gracefully fall back to running the pipeline over the dashboard's own connection.

| Method | Returns | Description |
|---|---|---|
| `pipelineRun(params)` | `{runId}` or `false` | Subscribes a new run. The `params` object is the standard `voice_satellite/run_pipeline` payload (`entity_id`, `start_stage`, `end_stage`, `sample_rate`, plus optional parameters like `conversation_id`, `extra_system_prompt`, `wake_word_phrase`, `wake_word_slot`, `intent_input`, and `pipeline_id`). Subscription events surface as `kiosksatellite:pipeline` events. The synthetic `init` event's binary handler ID remains strictly in the app, as the app owns the upload transport. Only one run can happen at a time; launching a new run instantly displaces a stale one. |
| `pipelineStop(runId)` | `boolean` | Unsubscribes the run and immediately halts its audio upload. |
| `pipelineOpenMic()` | `{sampleRate}` or `false` | Opens the delegated capture. Microphone chunks flow into the app side buffer (handling pre-roll first, trimmed to the wake word's exact end). The app dispatches per-chunk speech levels back to the page for the reactive visual bar. Fails if the wake word engine is not actively running. |
| `pipelineCloseMic()` | `boolean` | Closes the delegated capture and drops all buffered audio. |
| `pipelineSetMuted(muted)` | `boolean` | While `true`, the app drops all microphone chunks on arrival without ever buffering them. The web page brackets its wake chime with this command so the chime cannot accidentally leak into STT. |
| `pipelineStartBuffering({reset})` | `boolean` | Starts capturing chunks into the buffer before actual sending starts (creating the seamless one shot window). Passing `reset` clears the buffer completely first. |
| `pipelineStopBuffering({clear})` | `boolean` | Stops capturing chunks. Passing `clear` aggressively drops whatever was already buffered. |
| `pipelineClearBuffer()` | `boolean` | Drops buffered audio directly. Useful for clearing out stale chime window audio just before a stream resumes. |
| `pipelineStartSending(runId)` | `boolean` | Begins the upload process, transmitting buffered chunks first, followed by live audio. The app handles waiting out the `init` event internally. |
| `pipelineStopSending()` | `boolean` | Pauses the active upload. The chime window utilizes this function. |

### Home Assistant Connection

`kioskSatellite.ha` gives a [custom page](custom-pages.md) its own Home Assistant websocket without a token in the page. The kiosk opens the connection to its Home Assistant URL, signs in with its long-lived access token and then passes messages through unchanged in both directions. The page owns the message ids, so the standard Home Assistant websocket API works as documented.

It only works on a custom page, in Home Assistant's `/local/` or on another server, and only while **Share Home Assistant connection** is on in Settings > Home Assistant > Custom Pages. A socket belongs to the page that opened it: when the kiosk navigates away, the connection closes and Home Assistant drops its subscriptions. The page acts as the Home Assistant user that owns the kiosk's token.

Credential and user management commands never reach Home Assistant through this connection: `auth/long_lived_access_token`, the other `auth/` commands except `auth/current_user` and `auth/sign_path`, and the `config/auth` user and password commands. The page gets Home Assistant's usual error result with the code `not_allowed` instead, so the kiosk's token cannot be copied into a token of the page's own.

Unlike the rest of this API, these methods reject on failure. A rejection carries `{code, message}`: Home Assistant's own error for a command it refused, or one of these codes from the kiosk.

| Code | Meaning |
|---|---|
| `not_allowed` | Share Home Assistant connection is off, or the page is not a custom page. |
| `not_configured` | The kiosk has no Home Assistant URL or token. |
| `auth_invalid` | Home Assistant refused the kiosk's token. |
| `unreachable` | Home Assistant did not answer. |
| `too_many` | The page already has 4 sockets open. |
| `connection_lost` | The connection closed while the command waited. |

| Method | Returns | Description |
|---|---|---|
| `ha.call(message)` | the result | Sends one command, such as `{type: 'get_states'}`, and resolves with its `result`. |
| `ha.subscribe(message, callback)` | an unsubscribe function | Sends a subscription, such as `{type: 'subscribe_trigger', ...}`, and calls `callback` with each `event`. The subscription is sent again after a reconnect. |
| `ha.createSocket()` | a socket | Only for pages built on [home-assistant-js-websocket](https://github.com/home-assistant/home-assistant-js-websocket), which `call` and `subscribe` do not need. Pass it as `createConnection({createSocket: kioskSatellite.ha.createSocket})` and the library runs unchanged, including its reconnects. A `not_allowed`, `not_configured` or `auth_invalid` answer stops them with the library's `ERR_INVALID_AUTH`. |

```javascript
const states = await kioskSatellite.ha.call({ type: 'get_states' });
const stop = await kioskSatellite.ha.subscribe(
  { type: 'subscribe_trigger', trigger: { platform: 'state', entity_id: 'binary_sensor.door' } },
  (event) => console.log(event.variables.trigger.to_state.state),
);
```

With home-assistant-js-websocket:

```javascript
import { createConnection, subscribeEntities } from 'https://cdn.jsdelivr.net/npm/home-assistant-js-websocket@9.4.0/+esm';

const conn = await createConnection({ createSocket: kioskSatellite.ha.createSocket });
subscribeEntities(conn, (entities) => render(entities));
```

## Events

The API dispatches `CustomEvent`s directly on the `window` object:

| Event | `detail` Payload | When it fires |
|---|---|---|
| `kiosksatellite:wakeword` | `{model, phrase}` | The native engine detected the wake word. Native microphone capture is **already fully stopped** when this fires, meaning the page may open `getUserMedia` immediately if it needs to. |
| `kiosksatellite:motion` | `{}` | Camera motion was detected (rate-limited to 1 per second). |
| `kiosksatellite:face` | `{}` | Someone is looking directly at the kiosk. Triggers when a camera facing face reaches the configured Face sensitivity threshold while Dismiss on face is actively watching (rate-limited to 1 per second). |
| `kiosksatellite:face-position` | `{present, x, y, width, height, frontal, score}` | The largest face in view moved, or left (`present` is `false`). Home Assistant and custom pages only. See [Face Position](#face-position). |
| `kiosksatellite:face-recognition` | the `getFaceRecognition()` shape | Who Face Recognition sees at the kiosk changed. Home Assistant and custom pages only. See [Face Recognition](#face-recognition). |
| `kiosksatellite:face-arrival` | `{event, name, person}` | Someone recognized arrived at the kiosk (`event` is `arrived`) or left it (`left`). Home Assistant and custom pages only. See [Face Recognition](#face-recognition). |
| `kiosksatellite:vision-match` | the `getVisionMatch()` shape | Who Vision Match sees at the kiosk changed. Home Assistant and custom pages only. See [Vision Match and Voice Match](#vision-match-and-voice-match). |
| `kiosksatellite:vision-arrival` | `{event, who}` | Someone recognized arrived at the kiosk (`event` is `arrived`) or left it (`left`). `who` is the person. Home Assistant and custom pages only. See [Vision Match and Voice Match](#vision-match-and-voice-match). |
| `kiosksatellite:voice-match` | the `getVoiceMatch()` shape | A voice command started or its voice was recognized. Home Assistant and custom pages only. See [Vision Match and Voice Match](#vision-match-and-voice-match). |
| `kiosksatellite:proximity` | `{held}` | An object came close to the proximity sensor while Dismiss on proximity had it watching. Repeats every 5 seconds while the object remains close. `held` is `true` on repeat events and `false` on the initial approach. |
| `kiosksatellite:person` | `{held}` | Someone is visible to the device's own person sensor (currently supported on Meta Portals) while Enable person sensor or Dismiss on person is on. Repeats every 2 seconds while they remain in view. `held` is `true` on repeat events and `false` upon arrival. |
| `kiosksatellite:screenon` / `:screenoff` | `{}` | The screen power state changed. |
| `kiosksatellite:screensaverstart` / `:screensaverstop` | `{}` | The screensaver state changed. |
| `kiosksatellite:theme` | the `getTheme()` shape | The app's or Home Assistant's light or dark state changed. |
| `kiosksatellite:kiosk-state` | the `getKioskState()` shape | Anything `getKioskState()` reports changed. |
| `kiosksatellite:sound-started` | `{id}` | A `playSound` request actually began playing (audio is physically leaving the speaker). You should time stop word arming and UI state changes off this event, not off the `playSound` resolution. |
| `kiosksatellite:sound-level` | `{id, level}` | Provides the playback level of a playing sound (the mean absolute amplitude from 0 to 1, updating at most ~20 times per second, with near duplicate samples skipped). This allows a page visualizer to animate to audio it never actually touches. Note: This is best-effort and will be absent on devices lacking a functional hardware `Visualizer`. |
| `kiosksatellite:voice-chimes-changed` | `{filename: seconds}` | Selected local chime durations changed. Use these values for local microphone timing. Remote speakers continue to use Home Assistant sounds. |
| `kiosksatellite:sound-ended` | `{id, error?}` | A `playSound` request naturally finished, failed (with the `error` string detailing why), or was manually stopped. This fires exactly once per sound. |
| `kiosksatellite:voice-timers` | `{timers}` | Native Voice Satellite's timers changed. See [Native timers on a dashboard](#native-timers-on-a-dashboard). |
| `kiosksatellite:timers` | the `getTimers()` shape | A timer the kiosk shows changed, its own or one another kiosk shares. See [All timers on a dashboard](#all-timers-on-a-dashboard). |
| `kiosksatellite:intercom` | the `intercomStatus` shape | The intercom changed: a call placed, ringing, answered or ended, a broadcast coming in, the kiosks on the network. |
| `kiosksatellite:intercom-mic` | `{hold}` | With `hold` true the intercom wants the microphone the page holds through `getUserMedia`, for a call or a broadcast, and waits two seconds for the page to stop its tracks before the call goes on listen only. With `hold` false the call is over and the page may open its capture again. Voice Satellite lets go of its own capture on this event and brings it back after. |
| `kiosksatellite:ha-closed` | `{reason}` | The connection behind `ha.call` and `ha.subscribe` closed. Waiting commands reject with `connection_lost`. With subscriptions open, it reconnects and subscribes them again. |
| `kiosksatellite:ha-ready` | `{}` | That connection came back after a drop and its subscriptions were sent again. |
| `kiosksatellite:pipeline` | `{runId, message}` | Delivers one raw event verbatim from a delegated run's subscription. This includes the synthetic `init`, `run-start`, STT partials, `intent-progress` deltas, `tts-end`, and any errors. |
| `kiosksatellite:pipeline-closed` | `{runId, reason}` | The delegated run's transport died mid-run (meaning the app's websocket abruptly closed). Because subscriptions cannot be resumed, the page must restart the turn entirely, just as the page's own reconnect recovery logic would. |
| `kiosksatellite:pipeline-level` | `{level, levels?}` | Provides speech weighted microphone levels during a delegated turn, intended for the reactive visual bar. These are batched (~4 times a second). The `levels` array contains `[{o, v}]` where `o` is the millisecond offset from the batch's first entry. The page replays this locally so the bar animates smoothly at chunk cadence, sitting exactly one batch window behind live audio. A single `{level}` payload is processed immediately (used for the absolute zero a mute forces). The app uses the exact same band-split math the page applies to raw chunks, ensuring the visual bar renders identically. |

Example listener implementation:

```javascript
window.addEventListener('kiosksatellite:wakeword', (e) => {
  console.log('wake word', e.detail.phrase);
});
```

## Wake Word Handoff Protocol (Voice Satellite)

This protocol relies on two strict preconditions: 
1. Voice Satellite has successfully pushed its config via `setWakeWordConfig` and received `{available: true}` in response. 
2. The Voice Satellite `wake_word_detection` selector is set to `Disabled` (or a dedicated "Kiosk App" mode), ensuring Voice Satellite never opens the microphone for passive browser listening.

The handoff flow:
1. Kiosk Satellite natively owns the microphone. Native inference runs exclusively on the models it downloaded from the VS integration's model URLs.
2. Upon detection, the app **stops native capture first**, then dispatches the `kiosksatellite:wakeword` event.
3. The VS adapter catches this and routes it into `triggerWake(session)`. Voice Satellite then opens the browser WebView microphone for STT processing and runs the Assist pipeline starting from `start_stage: 'stt'`.
4. When the VS session finishes and returns to idle, Voice Satellite calls `kioskSatellite.setWakeWordActive(true)`. The app immediately re-opens the native microphone and resumes inference.

Microphone ownership is strictly sequential. The ordering of step 2 (stop before dispatch) and the explicit resume in step 4 form the core contract. If the page fails to resume (due to a crash or navigation event), the app handles self healing: a page unload or a configurable timeout (defaulting to 60 seconds without an active WebView microphone stream) will forcefully re-arm native listening.

## Transport (Internal)

Method calls travel over the `flutter_inappwebview` `callHandler` bridge using the format `window.flutter_inappwebview.callHandler('ksApi', {method, params})`. This native bridge returns promises with precise per-call correlation, eliminating the need for messy FIFO reply matching. The injected user script seamlessly wraps this bridge inside the `window.kioskSatellite` facade, ensuring pages never interact directly with the transport layer. The app dispatches events by evaluating `window.dispatchEvent(new CustomEvent(...))`.

## Voice Satellite Adapter Sketch

Here is a sketch of how the third platform adapter integrates into VS (`src/kiosk/index.js`):

```javascript
function ksPresent() {
  return typeof window !== 'undefined' && !!window.kioskSatellite
    && window.kioskSatellite.platform === 'kiosksatellite';
}

// platform() → 'kiosksatellite', name() → 'Kiosk Satellite'
// supportsMotion() → true (works across both OSes, unlike Kiosker)
// confirmAvailable() → !!(await window.kioskSatellite.getDeviceInfo())
// getBrightness()    → window.kioskSatellite.getBrightness()      // automatically returns 0..1
// setBrightness(n)   → window.kioskSatellite.setBrightness(n)
// stopScreensaver(reason)  → window.kioskSatellite.setInteractionActive(true, reason)
//                            (On older app builds: window.kioskSatellite.pauseScreensaver(true))
// releaseScreensaver(reason) → window.kioskSatellite.setInteractionActive(false, reason)
//                            (On older app builds: window.kioskSatellite.pauseScreensaver(false))
// bindMotion(handlerName) →
//   window.addEventListener('kiosksatellite:motion', () => window[handlerName]())
```

It requires an additional VS-side hook (sitting outside the current surface of the kiosk wrapper): it must listen for `kiosksatellite:wakeword` to trigger `triggerWake(session)`, and it must explicitly call `setWakeWordActive(true)` upon returning to `State.IDLE`.
## Voice Satellite timers

`setVoiceTimers({entityId, timers})` hands countdown pills to Kiosk. Each timer contains `id`, `name`, `totalSeconds`, `startedAt` and `isActive`. `startedAt` is epoch milliseconds. For paused timers, `totalSeconds` is the remaining time and the start timestamp is ignored. An empty array clears the countdown pills. The integration hides its browser pills only after this method resolves `true`.

`setVoiceTimerAlert({entityId, timers, muted})` shows finished timers and plays the bundled Voice Satellite alert locally every three seconds unless muted. It uses the same timer shape. An empty array dismisses the alert and stops its sound. Alerts and countdowns are separate snapshots so finishing one timer does not remove the others. The integration keeps its interaction hold and stop word handling until dismissal.

`kiosksatellite:timer-action` carries `{entityId, id, action}`. Actions are `pause`, `resume`, `cancel` and `dismiss`. The integration applies running timer actions to Home Assistant and sends the resulting snapshot. `dismiss` clears the finished alert. `voiceTimerActionFailed(entityId)` shows a local error if an action fails.

### Native timers on a dashboard

A dashboard running on the kiosk can show and control native Voice Satellite's timers without a round trip through Home Assistant. These are the same timers the [`vs_list_timers` action](voice-satellite.md#home-assistant-entities-and-actions) lists. They do not include the timers other kiosks share. For those, see [All timers on a dashboard](#all-timers-on-a-dashboard).

| Method | Returns | Description |
|---|---|---|
| `getVoiceTimers()` | `{timers}` | The timers on the kiosk: running and paused ones, then ringing ones. Each has `timer_id`, `name`, `total_seconds`, `seconds_left`, `is_active`, `ends_at` and `finished`, the same fields `vs_list_timers` returns. |
| `controlVoiceTimer(id, action, {hours, minutes, seconds})` | `boolean` | Changes the timer with that `timer_id`. `action` is `pause`, `resume`, `cancel`, `add` or `remove`, and `add` and `remove` take the duration. An empty `id` picks the kiosk's only timer. Resolves `false` when the change fails, with the same limits as the [timer actions](voice-satellite.md#home-assistant-entities-and-actions). |

`kiosksatellite:voice-timers` carries `{timers}` in the same shape after every change: a timer starting, changing, being cancelled, finishing or its alert being dismissed. Call `getVoiceTimers()` when the page loads, then follow the event. `ends_at` lets the page count down on its own, since the event does not repeat while a timer runs.

```javascript
const ks = window.kioskSatellite;
let timers = [];
const draw = (detail) => { timers = detail.timers; /* render the list */ };
window.addEventListener('kiosksatellite:voice-timers', (e) => draw(e.detail));
ks.getVoiceTimers().then((r) => r && draw(r));

// A "+1 min" button on the first timer.
const addMinute = () =>
  ks.controlVoiceTimer(timers[0].timer_id, 'add', { minutes: 1 });
```

Document replacement clears native timer presentation and stops alert audio. The new document restores countdowns from the satellite state. Timer positions remain stored per device.

### All timers on a dashboard

These methods cover every timer the kiosk shows, as the [Timers view](timers.md) lists them: its own and the ones other kiosks share with it through [Shared timers](timers.md#shared-timers). They can also start a timer.

| Method | Returns | Description |
|---|---|---|
| `getTimers()` | `{canStart, now, timers}` | Every timer the kiosk shows, the ringing ones first. Each has `id`, `name`, `remaining`, `duration`, `active`, `finished`, `origin`, `canEdit` and `endsAt`. `remaining` and `duration` are seconds. `origin` is the name of the kiosk that shares the timer and is empty for the kiosk's own. `endsAt` is epoch milliseconds and is `null` while a timer is paused or ringing. `now` is the kiosk's clock when the list was made. `canStart` is `true` when `startTimer()` can start a timer. |
| `controlTimer(id, action, {hours, minutes, seconds})` | `boolean` | Changes the timer with that `id`. `action` is `pause`, `resume`, `cancel`, `dismiss` or `set`. `dismiss` stops a ringing timer. `set` changes the time left to the duration given on a timer with `canEdit`. A longer time is cut to 23:59:59. A shared timer is changed on the kiosk that owns it. Resolves `false` for an unknown timer or action, or a `set` the timer does not allow. |
| `startTimer({hours, minutes, seconds, name})` | `boolean` | Starts a timer on this kiosk through Home Assistant. A longer duration is cut to 23:59:59 and a duration of 0 resolves `false`. `name` is optional and cannot be changed later, since Home Assistant cannot rename a timer. Needs native Voice Satellite on the kiosk. Resolves `true` once Home Assistant has started the timer and `false` when it fails. |

`kiosksatellite:timers` carries the `getTimers()` shape after every change: a timer starting, changing, being cancelled, finishing, its alert being dismissed or another kiosk sharing or removing one. Call `getTimers()` when the page loads, then follow the event. The event does not repeat while a timer runs, so count down from `endsAt`.

`controlTimer()` resolves as soon as the change is sent, so the new state comes with the next `kiosksatellite:timers` event. A timer started with `startTimer()` is shared with the kiosks under **Share with** like any other.

If the dashboard draws the timers itself, set **Show timers as** to **Audio only** under **Settings > Timers**, so the Timers view and the pills stay off the screen. See [Timers on your own dashboard](timers.md#timers-on-your-own-dashboard).

```javascript
const ks = window.kioskSatellite;
let state = { timers: [] };
const draw = (detail) => { state = detail; /* render state.timers */ };
window.addEventListener('kiosksatellite:timers', (e) => draw(e.detail));
ks.getTimers().then((r) => r && draw(r));

// A "Tea" button that starts a 4 minute timer.
const tea = () => ks.startTimer({ minutes: 4, name: 'Tea' });

// Pause or resume a timer from any kiosk.
const toggle = (t) => ks.controlTimer(t.id, t.active ? 'pause' : 'resume');
```

### Local Voice Satellite chimes

The five canonical `/voice_satellite/sounds/` MP3 URLs passed to `playSound`
and `prefetchSound` resolve to the selections under Voice Satellite > Chimes
and the timer sound under Timers.
Kiosk uses its bundled defaults when no custom file is selected. Other URLs,
including custom preannouncement media, keep their normal playback behavior.
Use `getVoiceChimeDurations()` before starting voice interactions and listen
for `kiosksatellite:voice-chimes-changed` to keep local microphone timing current.
Native timer alerts use the same timer sound and wait for its completion before
repeating. Preview commands play on the kiosk at its assistant volume.
