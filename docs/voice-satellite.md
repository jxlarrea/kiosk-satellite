# Voice Satellite

Kiosk Satellite is a Home Assistant Assist satellite on its own, through its ESPHome server. It hears the wake word, streams your command to Home Assistant, plays the answer and draws the overlay itself. Nothing needs to be installed in Home Assistant and no dashboard has to be loaded for voice to work.

## Set up

1. On **Settings > ESPHome**, turn on the ESPHome server.
2. On **Settings > Voice Satellite**, turn on **Enable Voice Satellite**.
3. In Home Assistant, open **Settings > Devices & services**. The kiosk shows up as discovered. Add it.
4. Pick the **Assistant** and the **Wake word** on the Voice Satellite pages. Both are Home Assistant's own selects on the kiosk's device.

Onboarding does all of this for a new kiosk: it turns on Voice Satellite and ESPHome and asks for the Assistant, wake word engine and wake word. They are set on the kiosk's selects as soon as Home Assistant adds it.

The **Status** row under the switch says where the satellite stands:

| Status | Meaning | Fix |
| --- | --- | --- |
| Listening | Waiting for the wake word. | |
| Busy | A voice turn or an announcement is running. | |
| Muted | **Mute microphone** is on. | Turn it off, here or with the VS Mute switch in Home Assistant. |
| Not listening | The wake word engine is not running. | Check the microphone permission and the app log. |
| Not added | Home Assistant has not added the kiosk yet or ESPHome is off. | Follow the row's hint. |

The microphone permission is required. **Keep listening in the background** also needs a permanent notification and **Display over other apps**. The **Required system permissions** group on the page asks for each.

> [!NOTE]
> Tool use lines and result panels (weather, stock, images, videos) come from Home Assistant's conversation log, which only an administrator's token can read. With a regular user's token, voice works and those parts do not show.

## Settings

| Page | Setting | What it does |
| --- | --- | --- |
| Voice Satellite | Mute microphone | Stops listening for the wake word. |
| | Keep listening in the background | Hears the wake word while another app is in front and comes back on a detection. **Return to the previous app** goes back when the turn ends. |
| Assistant | Assistant 1 and 2, Finished speaking detection | Home Assistant's selects: the pipeline that answers each wake word and how long a pause ends a command. Every validated realtime provider is one more choice. See [Realtime conversations](#realtime-conversations). |
| | Talk right after the wake word | Skips the wake sound and keeps what you say right after the wake word. Only for Assist pipelines, not realtime conversations. The end of the wake word can reach the assistant with the command. Ground Control's [Trimming](voice-match.md#trimming) leaves it out. |
| | Follow-up delay, Chime before a follow-up | A pause and a chime before listening for the answer to a question. |
| | Play sounds on, Play as, Announcement volume | Where answers and chimes play and how loud. See [below](#play-sounds-on-a-media-player). |
| Realtime | Providers | A row per provider with its status. **Configure** opens its API key, model, voice and endpoint, plus **Reasoning effort** for OpenAI, Gemini and Vercel AI Gateway, OpenAI's **Semantic turn detection** switch, xAI's **Web Search** and **X Search** switches and Gemini's **Google Search** and **Ignore talk not meant for it** switches. **Save & Validate** stores them once the provider connects. **Clear** removes them. |
| | Instructions, End after silence, Speech speed, Session duration, Talk over answers, Talk over sensitivity | How the conversation behaves, sounds, ends and carries over, for every provider. |
| | Tools | What the model can control. See [Realtime conversations](#realtime-conversations). |
| | Camera snapshots | Lets the model take a single snapshot from this kiosk's camera or your configured cameras when asked. Off by default. See [Camera snapshots](#camera-snapshots). |
| Wake Word | Wake word engine | KS-Wake (default), vsWakeWord, microWakeWord or openWakeWord. All models ship with the app. KS-Wake includes **Okay Nabu**, **Hey Jarvis**, **Alexa**, **Hey Luna**, **Ok Nova** and **Stop word interruption**. On the Echo (2nd gen), Echo Dot (2nd, 3rd and 5th gen), Echo Show 5 (1st and 2nd gen) and Echo Show 8 (1st and 2nd gen) images, Amazon's engine also shows up when its files are installed. See [Wake Word](echo-dot.md#wake-word) in the Echo Dot docs. |
| | Wake word 1 and 2 | Home Assistant's selects. Wake word 2 is answered by Assistant 2. |
| | Stop word | The word that cuts off an answer, a timer alert or an announcement and closes a result panel. The engine sets it: **Ok Stop** with KS-Wake and vsWakeWord and **Stop** with microWakeWord, openWakeWord and Amazon's engine. Say it on its own, without the wake word. It needs **Stop word interruption** on. |
| | Wake word sensitivity, Fine-tune sensitivity, Wake word noise gate | How easily the wake word triggers. **Fine-tune sensitivity** adjusts it in smaller steps on each kiosk, from -10 to +10, and 0 keeps the sensitivity as picked. Raise it if you often have to repeat the wake word and lower it if the kiosk wakes by mistake. The stop word has its own fine-tune below. While the kiosk plays music or another sound of its own with echo cancellation on, the wake word takes half a sensitivity step less, and the app log notes each change. The noise gate skips inference while the room is quiet to save CPU. |
| | Stop word interruption | Listens for the stop word whenever there is something to interrupt. A stop word in the first second and a half of an answer or an announcement is ignored, because the kiosk can take the start of its own voice for it. A timer alert stops at once. |
| | Fine-tune stop word sensitivity | Shown while **Stop word interruption** is on. Adjusts the stop word sensitivity in smaller steps on each kiosk, from -10 to +10, and 0 keeps the sensitivity as picked. Raise it if you often have to repeat the stop word and lower it if answers stop by mistake. |
| | Wake Word Arbitration | When several kiosks hear the wake word, only the closest one answers. See [Wake word arbitration](#wake-word-arbitration). |
| | Custom Models | Your own wake word models. See [Custom wake word models](custom-wake-words.md). |
| Appearance | Assistant 1 skin | Kiosk Satellite, Aurora, Default, Google Home, Home Assistant, Alexa, Siri, Retro Terminal, Waveform, Lens Flares, Ink Blobs, Jarvis, KITT, HAL 9000 or Voice Only. Jarvis draws a holographic HUD reactor that turns and pulses with your voice and the answer, and docked it floats above the conversation's text. KITT shows the voice box from Knight Rider's dash, three columns of red blocks that light outward from their middle with your voice and the answer, placed the same way. HAL 9000 shows HAL's eye from 2001: A Space Odyssey, a fisheye lens in a chrome ring whose red light flares with your voice and the answer, also placed the same way. Aurora is a soft glow of colors along the bottom edge with a pale arc that rises with your voice and the answer. Docked, the glow fills the bottom of the bubble. It follows the light and dark theme. Voice Only shows no text, only the Kiosk Satellite logo with its bars moving to your voice and the answer, for screens too small to read. Installed plugins that offer a [voice skin](https://github.com/jxlarrea/kiosk-satellite-plugins/blob/main/docs/voice-skins.md) follow under their own names. With one picked, the plugin draws the turn and KS shows only results such as images and weather. If the plugin stops, the overlay falls back to the Kiosk Satellite skin. **Preview** shows it for five seconds. |
| | Assistant 2 skin | The skin for turns Assistant 2 answers: those wake word 2 starts and a `vs_show` on pipeline 2. Every other turn uses **Assistant 1 skin**, including announcements and conversations Home Assistant starts, because Home Assistant runs those on Assistant 1. Pick a different skin for each to see at a glance which assistant heard you. |
| | Theme, Background, Text size, Reactive activity bar | Light or dark, how much of the dashboard shows through, the text size and the bar that follows your voice and the answer. |
| | Show speaker name, Show speaker profile picture | With [Voice Match](voice-match.md#name-and-picture) on, the name and the picture of the person talking before their command. |
| Conversation | Show what you said, Show the answer, Show tool use, Hide sentiment tags | What the overlay shows. |
| | Keep the answer on screen, Keep results on screen, Announcement time | How long each stays. Results at 0 stay until dismissed. |
| Chimes | Play chimes, per-event sounds and volumes | The wake, done, error and announcement sounds, built in or from the sounds folder, each with its own volume under the assistant volume. The timer sound is under **Settings > Timers**. |
| Companion screens | Enable companion screen mode, Companion screens | Show the voice sessions of another kiosk on this screen, or pick the screens that show this kiosk's. See [Companion screens](#companion-screens). |

The timer settings have their own page, **Settings > Timers**. See [Timer settings](timers.md#timer-settings).

The **Wake Word Tester** and **Wake word diagnostics** are covered in [Microphone settings](microphone.md).

## Wake word arbitration

Kiosks in the same room or in open spaces often hear the same wake word. Without arbitration, Home Assistant answers whichever kiosk reaches it first, which is the fastest one and not always the one you spoke to. Turn on **Enable wake word arbitration** on every kiosk that should take part, under **Wake Word > Wake Word Arbitration**.

Home Assistant only settles duplicates for Assist pipelines. A wake word that starts a [realtime conversation](#realtime-conversations) goes straight to the provider, so without arbitration every kiosk that heard it opens its own conversation.

When a kiosk hears the wake word, it broadcasts how loud the wake word reached it over its own background noise and waits for the **Arbitration window**. If another kiosk heard the same wake word louder, it goes back to listening without a chime or anything on screen. The loudest one answers. Each kiosk compares against its own noise floor, so a hot microphone does not win just for being loud. The level is measured before **Noise suppression**, so turning it on does not make a kiosk win either. Hardware that processes its microphone itself, such as a Portal Go's microphone array, can still hear a wake word much louder than a plain microphone at the same distance. **Arbitration offset** evens that out.

| Setting | What it does |
| --- | --- |
| Enable wake word arbitration | Takes part in arbitration with the other kiosks on the network. |
| Arbitration window | How long a kiosk waits to hear from the others, 100 to 500 ms (400 by default). It has to cover how much later a slow device detects the wake word plus the trip over Wi-Fi, where access points can hold broadcast traffic for a few hundred milliseconds. Raise it if a closer kiosk sometimes loses or both answer. Every wake waits this long, and nothing you say during the wait is lost. |
| Arbitration offset | Added to how loud this kiosk heard the wake word, -30 to 30 dB (0 by default). Raise it on a kiosk that loses when you speak right next to it, or lower it on one that answers from across the room. The log shows each kiosk's level on every wake, under the `wake_word` tag, which tells you how far apart two kiosks are. It is not synced through Fleet Management, since it describes the kiosk's own hardware. |

The kiosks talk over UDP on port 2330 and need nothing else turned on: no fleet, intercom or remote admin. Each claim is broadcast, and also sent directly to every kiosk heard from before, since Wi-Fi delivers a direct packet more reliably and to a sleeping device sooner. Kiosks say hello when arbitration starts and every five minutes, so they know each other before the first wake word. They have to be on the same network segment, and an access point that blocks broadcast traffic between wireless clients stops arbitration. When a claim does not arrive, each kiosk answers as it would without arbitration. A louder claim that arrives just after a kiosk's window closed, from a kiosk that detected the wake word later, still ends the first kiosk's turn, so only one of them answers. A muted kiosk does not take part.

## Companion screens

A companion screen shows the voice sessions of another kiosk. Use it to pair a kiosk without a screen, such as an [Echo Dot](echo-dot.md), with a wall panel or a tablet that shows the answers, or to show the sessions of a kitchen tablet on a second screen across the room.

The kiosk you talk to keeps running Voice Satellite as it always does, and keeps showing its sessions if it has a screen. Each companion screen shows the same thing at the same time: the listening bar, what you said, the tool use, the answer, results such as weather and images, announcements and realtime conversations. The sessions use its own **Appearance** and **Conversation** settings, so each screen can use its own skin, theme, text size and overlay mode. How long an answer, a result or an announcement stays is up to the kiosk you talk to. A double tap on the companion screen ends the session on that kiosk, and a result opened there stays up on both.

A companion screen runs no voice assistant of its own. Its wake word stays off and it is not an Assist satellite in Home Assistant. Its microphone stays off too, unless [Adaptive volume](adaptive-volume.md) or a [clap gesture](gestures.md#claps) is on, which use the microphone on any kiosk. Without those, a companion screen works with the microphone permission removed and the Permissions Manager shows it as not needed. Shared timers still show and ring there. See [Shared timers](timers.md#shared-timers).

During a session it shows, a companion screen lowers the music on the player it follows, the same as the kiosk you talk to. If both follow the same Music Assistant player, Home Assistant player or Sonos room, only the kiosk you talk to lowers it. See [Voice Assistant Interplay](sendspin.md#voice-assistant-interplay).

With [Voice Match](voice-match.md) on, **Switch profile with Voice Match** under **Settings > Users & Roles > Profile Switching on This Kiosk** also works on a companion screen. When Voice Match on the kiosk you talk to recognizes a linked user, the companion screen switches to that user's profile using its own allowed users, PIN rules and idle timeout. See [Automatic Switching With Ground Control](users.md#automatic-switching-with-ground-control).

To set it up:

1. On the screen that should show the sessions, open **Voice Satellite > Companion screens** and turn on **Enable companion screen mode**.
2. On the kiosk you talk to, open **Voice Satellite > Companion screens**, tap **Add a companion screen** and pick the screen. The list shows the kiosks on the network, and only those in companion screen mode can be picked.
3. Accept the invitation on the companion screen, or under **Voice Satellite > Companion screens** in its remote admin.

A kiosk can have any number of companion screens, and a companion screen shows one kiosk. A device without a screen, such as an Echo Dot, can invite companion screens but cannot be one. The **Status** row on the companion screen's Voice Satellite page says which kiosk it shows and whether it is connected. On the Overview of its remote admin, the Voice Satellite status says **Companion screen** while it is connected. On the kiosk you talk to, **Companion screens** lists each screen with its state. **Remove** there, or **Stop** on the companion screen, ends the pairing. Turn off **Enable companion screen mode** to make the screen a voice satellite again. The pairing is kept for when it is turned back on.

Companion screen settings stay with each kiosk, the switch included. [Fleet Management](fleet.md) never syncs them, and a backup imported onto another kiosk as a second device leaves them out, so the copy starts as a voice satellite with no pairing.

Both kiosks need the remote admin on with a password and **Find other kiosks** on, the same as for [Fleet Management](fleet.md), but they do not need to be in a fleet. The companion screen connects to the remote admin port of the kiosk it shows and connects again when that kiosk restarts or drops off the network. Nothing leaves your network. Neither kiosk needs a key: the invitation carries a random code the companion screen uses from then on, and only the kiosk you talk to can send one.

## Realtime conversations

A wake word answered by a realtime provider starts a conversation with a speech to speech model instead of a Home Assistant pipeline. The model listens while it talks, so you can interrupt it, and the answers start as soon as you stop speaking. OpenAI, xAI Grok, Google Gemini and Vercel AI Gateway are supported.

1. Under **Realtime**, tap **Configure** on the provider you use and paste its **API key**. You can set up more than one.
2. Tap **Save & Validate**. The kiosk connects once with those settings and saves them only if the provider accepts the connection. Otherwise the dialog stays open and shows the error. The provider's row then reads **Connection validated**, or shows what went wrong with the connection or the Home Assistant tools.
3. Under **Assistant**, pick the provider (for example **OpenAI Realtime**) for **Assistant 1** or **Assistant 2**. Each wake word can use a different provider or keep its pipeline.

**Model** and **Voice** list what each provider offers. With your key, the kiosk asks the provider for them (OpenAI's, Gemini's and Vercel AI Gateway's realtime models, xAI's voices). Through a relay it shows the ones built in. A provider whose key or endpoint changed outside its dialog, for example through a settings import, reads **Not validated** until you save it again. Until then its wake word answers with its Home Assistant pipeline. To stop using a provider, open its dialog and tap **Clear**. Its key and settings are removed, its row reads **Not configured** and a wake word it answered goes back to its Home Assistant pipeline.

**Getting a Gemini API key.** Sign in to [Google AI Studio](https://aistudio.google.com/apikey) with a Google account, click **Create API key**, pick or create a Google Cloud project and copy the key into the Gemini provider's **API key**. The free tier covers the Live models with lower rate limits, so you can try realtime conversations without a billing account. Google may use what is sent on the free tier to improve its products. Turn on billing for the project to lift the limits and keep your conversations out of that. **Model** defaults to `gemini-3.8-live`.

**Vercel AI Gateway.** One Vercel key reaches the realtime models of OpenAI, xAI, Google and ElevenLabs, billed to your Vercel credits. Create the key under **AI Gateway > API Keys** in the [Vercel dashboard](https://vercel.com/dashboard) and paste it into the Vercel AI Gateway provider's **API key**. **Model** lists the gateway's realtime models by provider, such as `openai/gpt-realtime-mini` or `google/gemini-3.8-live`, and defaults to `openai/gpt-realtime-2`. **Voice** lists the voices of the model's provider. The OpenAI and Grok models work as they do with those providers directly. The Gemini models work like Gemini (see below) but without **Google Search**, a thinking level or **Ignore talk not meant for it**. With ElevenLabs the provider decides when you finished talking, as it does with Grok. The gateway's GPT-Live models are not listed.

**Controlling your home.** With **Tools** on **Home Assistant**, the model uses Home Assistant's **Model Context Protocol Server** integration. Add it under **Settings > Devices & services** in Home Assistant. The model can use the entities exposed to Assist, and the scripts exposed to Assist become tools too. Static JPEG, PNG and WebP images returned by an MCP tool are resized on the kiosk and forwarded to direct OpenAI and Gemini 3+ conversations so the model can inspect them. Timers work as they do with Assist on Home Assistant 2026.10 or later. Older versions leave the timer tools out of realtime conversations. **Custom MCP server** points at another server that speaks Streamable HTTP. **None** leaves the tools to a relay that adds its own.

**Which room.** Each conversation starts with the kiosk's name and its area in Home Assistant, so "turn on the lights" means the lights in the kiosk's area unless you name another one. Set the area on the kiosk's device in Home Assistant. The Assist satellite entity stays idle during a conversation, so automations that need to know which kiosk is talking should check the kiosk's [Voice Satellite](#home-assistant-entities-and-actions) sensor.

**Which kiosk ran a script.** Every script the model runs gets the kiosk's Home Assistant device ID in a `ks_device_id` variable and its **Device name** in `ks_device_name`. The script does not need fields for them, so one script can act on whichever kiosk asked:

```yaml
sequence:
  - action: notify.mobile_app_phone
    data:
      message: "Asked from {{ device_attr(ks_device_id, 'name') }} in {{ area_name(ks_device_id) }}"
```

If a script declares a `ks_device_id` or `ks_device_name` field, the kiosk hides it from the model and fills it in. [Gestures](gestures.md#which-kiosk-ran-it) pass the same two variables. This works only with **Tools** on **Home Assistant**.

**Picking up where you left off.** **Session duration** keeps what was said for 30 minutes up to 12 hours and gives it to the next conversation, so you can refer back to something after a conversation ended. Older exchanges are dropped, and nothing is kept across an app restart.

**Started from Home Assistant.** With a provider on **Assistant 1**, `assist_satellite.start_conversation` opens a realtime conversation instead of an Assist turn. The model says the `start_message` in its own voice, word for word, and then listens for the reply. Home Assistant's own speech of the message is not played. `extra_system_prompt` does not reach the model, because Home Assistant does not send it to the kiosk. An automation that plays `start_media_id` with no message still gets an Assist turn.

**Kiosks without internet access.** Set a provider's **Endpoint** to a relay on your network that speaks its realtime protocol. The kiosk only talks to the relay, and the API key can live there instead of on the kiosk.

**OpenAI on Azure.** The bubble shows what you said through a separate transcription model, `gpt-4o-mini-transcribe`. On Azure it needs its own deployment, named exactly that, in the same resource as the realtime model. Without it the model still hears you and answers, but your words never show and the kiosk logs `transcription failed: DeploymentNotFound`.

**On screen.** A conversation docks at the bottom of the screen in a bubble with the current exchange and the skin's bar along its bottom edge, or the glow with the Aurora skin. It stays up until the conversation ends, and the dashboard stays visible and usable underneath. The bar drains in the last seconds before **End after silence** ends the conversation. Saying goodbye ends it too, and so does the close button. The stop word cuts off an answer and keeps the conversation going.

**Reasoning effort** (OpenAI, Gemini and Vercel AI Gateway) sets how much the model reasons before it answers. More effort gets harder questions right more often. **Model default** leaves it to the model. With OpenAI it goes from Minimal to Extra high, only the gpt-realtime-2 models support it and Save & Validate fails with "Unsupported option for this model" on the others. With Gemini it goes from Minimal to High: `gemini-3.8-live-extended-thinking` takes Low to High, `gemini-3.1-flash-live-preview` takes all four, and `gemini-3.8-live` refuses it. Save & Validate shows Google's error for a level the model does not take. Through Vercel AI Gateway it reaches only the `openai/gpt-realtime-2` models.

**Speech speed** sets how fast the model talks, from 0.5x to 1.5x. OpenAI does not go faster than 1.5x. Gemini has no such setting and always talks at its own pace. Through Vercel AI Gateway it reaches the OpenAI and Grok models.

**Google Search** (Gemini only) lets the model look things up on the web, next to the Home Assistant tools. It needs billing turned on for the key's Google Cloud project: on the free tier, Save & Validate fails with "You exceeded your current quota".

**Web Search** and **X Search** (xAI only) let the model look things up on the web and in posts on X, next to the Home Assistant tools. xAI runs the searches itself and bills them as part of the conversation, with no extra setup on the key.

**Semantic turn detection** (OpenAI only) switches OpenAI's speech detection from fixed 500 ms silence (`server_vad`) to `semantic_vad`, so turns stay open longer when a sentence sounds unfinished instead of cutting off mid-thought. It is not used while Ground Control [Trimming](voice-match.md#trimming) is on, because Ground Control ends each turn itself.

**Ignore talk not meant for it** (Gemini only) turns on Gemini's proactive audio: the model stays quiet when what it hears is not addressed to it, such as a TV or people talking to each other. Google offers it only on its experimental API, which the kiosk connects to while the switch is on, so it may change or go away.

**Gemini** picks the language from what you say, decides on its own when you finished talking and stops an answer when it hears you over it. The stop word cuts off the answer on the kiosk, but Gemini cannot be told how much of it you heard.

**Talk over answers** keeps the microphone open while the model speaks, so you can interrupt it. It relies on the kiosk's echo canceller. If the model keeps interrupting itself, turn it off: the microphone then closes while the model speaks and the stop word interrupts it when **Stop word interruption** is on.

**Talk over sensitivity** sets how loud you have to be to interrupt an answer, from 0 to 100. If the model keeps talking when you interrupt it on a device with a quiet microphone, raise it a step at a time. Higher values can make the model interrupt itself with its own voice, and lowering it below the default of 50 helps a device that keeps doing that. Each device keeps its own value, since the right one depends on its microphone. The log says why each interruption was taken or ignored, with the level it was measured against.

> [!NOTE]
> The model's voice always plays on the kiosk, even with **Play sounds on** set to a media player. Only the chimes follow that setting. Providers bill realtime models by the minute of audio, and a conversation ends after nine minutes at most.

### Camera snapshots

Turn on **Camera snapshots** under **Settings > Voice Satellite > Realtime** to let the model look through this kiosk's camera or your configured cameras when you ask. It is off by default. Only a single still image is captured per request and resized on the kiosk before it is sent. No continuous video stream is opened.

Cameras do not need to be exposed to Assist in Home Assistant and this feature works even when **Tools** is set to **None**. Direct OpenAI and Gemini 3+ realtime sessions support camera snapshots and MCP image results. On xAI Grok and Vercel AI Gateway, a camera tool call returns an error telling the model that no image was delivered so it does not guess.

#### This kiosk's camera

1. Turn on **Enable camera** under **Settings > Camera** and grant the camera permission if prompted. **Camera** (Front, Back or External) and **Camera rotation** on that page apply to these snapshots as well. See [Device Camera](camera.md).
2. Turn on **Camera snapshots** under **Settings > Voice Satellite > Realtime**.
3. Wake the assistant and ask about what is in front of the screen without naming another camera, such as *"What do you see?"*, *"What am I holding?"* or *"How does this look?"* When no other camera is named, this kiosk's own camera is used by default.

#### Other camera streams

Any camera added under **Settings > Camera Streams** is available to the assistant as long as it has a snapshot source:

- **Home Assistant cameras** imported or added under **Camera Streams** use their picture directly over the kiosk's Home Assistant connection. They do not need to be exposed to Assist.
- **Go2RTC streams** use Go2RTC's `frame.jpeg` endpoint.
- **WHEP or custom snapshot cameras** work when **Snapshot while connecting** on that camera is set to **From a Home Assistant camera** or **From a URL** (JPEG, PNG or WebP). Cameras with **Snapshot while connecting** set to **Off** are left out. See [Snapshot While Connecting](cameras.md#snapshot-while-connecting).

A camera only needs to exist in **Camera Streams**. It does not need to be placed in any camera view.

To ask about one, mention the camera by the name it has in **Camera Streams**, such as *"Check the doorbell package camera"*, *"Is the garage door open on the garage camera?"* or *"Check the print on the 3D printer camera."* You can also ask the assistant to check and compare more than one camera in the same conversation.

## Play sounds on a media player

**Play sounds on** picks where the answers, chimes, announcements and timer alerts play: this kiosk or any Home Assistant media player. **Play as** picks how:

| Play as | Behavior |
| --- | --- |
| Announcement | The speaker pauses its music for the sound and resumes it after. |
| Normal playback | Plays the sound as media, then starts the music again. For speakers that ignore announcements. |

**Announcement volume** sets the volume the speaker plays the sounds at when **Play as** is Announcement. The speaker returns to its own volume after each sound. It works on Sonos speakers in Home Assistant's Sonos integration and on Music Assistant players. Other speakers play at their own volume. `0`, the default, leaves the volume to the speaker.

To follow a volume you already keep in Home Assistant, such as a lower one at night, set the kiosk's **VS Announcement volume** number from an automation:

```yaml
triggers:
  - trigger: state
    entity_id: input_number.bedroom_announcement_volume
actions:
  - action: number.set_value
    target:
      entity_id: number.bedroom_tablet_vs_announcement_volume
    data:
      value: "{{ trigger.to_state.state | int }}"
```

The speaker fetches the answer from Home Assistant and the chimes from the kiosk, over HTTP on port **2329**.

A slow text-to-speech engine can take several seconds to make an answer. The done chime and the follow-up wait until the answer has had time to play. If the kiosk still has no complete audio 30 seconds after it sent the answer to the speaker, it ends the answer. A long answer gets more time.

> [!WARNING]
> A speaker that cannot reach the kiosk on port 2329 plays the answers but stays silent for the chimes. Speakers on a separate VLAN need a firewall rule from the speaker to the kiosk on that port.

## Timers, announcements and conversations

These come from Home Assistant through the kiosk's satellite entity, as they do on any Assist satellite.

| Feature | How |
| --- | --- |
| Timers | Ask for one by voice. The full screen Timers view opens when it starts, nears its end and finishes. See [Timers](timers.md). |
| Announcements | `assist_satellite.announce` on the kiosk's satellite. |
| Start a conversation | `assist_satellite.start_conversation`: the kiosk speaks, then listens for the reply. With a realtime provider on Assistant 1, the provider takes the conversation. See [Realtime conversations](#realtime-conversations). |
| Ask a question | `assist_satellite.ask_question`: the kiosk speaks, listens and hands the reply to Home Assistant, as a Voice PE does. |

Double tap the overlay to end a turn or close what lingers. With **Stop word interruption** on, the stop word does the same while an answer, alert, announcement or result panel is up.


## Timers

Timers have their own guide: [Timers](timers.md). It covers the full screen Timers view, setting timers by voice and by hand, shared timers and the timer settings.

## Home Assistant entities and actions

Home Assistant adds these to the kiosk's device on its own:

| Entity | Type |
| --- | --- |
| Assist satellite | assist_satellite |
| Assistant, Assistant 2 | select |
| Wake word, Wake word 2 | select |
| Finished speaking detection | select |

With **Expose kiosk entities** on under **Settings > ESPHome**, the kiosk adds its own:

| Entity | Type | Setting |
| --- | --- | --- |
| VS Mute | switch | Mute microphone |
| VS Chimes | switch | Play chimes |
| VS Stop word | switch | Stop word interruption |
| VS Noise gate | switch | Wake word noise gate |
| VS Mute timers | switch | Mute timer alerts |
| VS Wake word engine | select | Wake word engine |
| VS Wake word sensitivity | select | Wake word sensitivity |
| VS Wake word fine-tune | number | Fine-tune sensitivity |
| VS Stop word fine-tune | number | Fine-tune stop word sensitivity |
| VS Answer linger | number | Keep the answer on screen |
| VS Announcement linger | number | Announcement time |
| VS Announcement volume | number | Announcement volume |

The kiosk also adds a **Voice Satellite** text sensor. It reads `idle`, `listening`, `processing` or `responding`, the same states as the Assist satellite entity, and it follows realtime conversations too. A realtime conversation runs no Home Assistant pipeline, so the Assist satellite entity stays idle through it. Check the sensor instead when an automation or script needs to know which kiosk is talking.

With [Voice Match](voice-match.md) on, the kiosk also adds a **Speaker** text sensor with the name of the person talking.

Two more sensors follow the kiosk's timers. **VS Timers** counts the timers that are running or paused. **VS Next timer** is a timestamp of when the soonest running timer ends, so a tile or entity card counts down to it on its own. It reads unknown while no timer runs. With **Enable timers** off, these two sensors, **VS Mute timers** and the timer actions are not listed. See [Turning timers off](timers.md#turning-timers-off).

And these actions, named after the kiosk's [node name](esphome.md#node-name):

```yaml
# Listen as if the wake word fired. Slot 2 runs Assistant 2.
action: esphome.kitchen_tablet_vs_wake
data:
  slot: 1
```

```yaml
# End the turn on screen, as a double tap does.
action: esphome.kitchen_tablet_vs_cancel
```

`vs_cancel` stops listening or speaking, takes down a lingering answer and silences a ringing timer.

```yaml
# Ask the assistant and show the answer and results on the kiosk.
action: esphome.kitchen_tablet_vs_show
data:
  prompt: What is the weather this week?
  speak: false
  pipeline: 1
  duration: 0
```

`speak: true` also says the answer. `pipeline` picks Assistant 1 or 2. `duration` is how long the answer stays in seconds, 0 until dismissed.

```yaml
# Start a timer on the kiosk, kept in Home Assistant like a spoken one.
action: esphome.kitchen_tablet_vs_start_timer
data:
  name: Pasta
  hours: 0
  minutes: 10
  seconds: 0
```

```yaml
# List the kiosk's timers.
action: esphome.kitchen_tablet_vs_list_timers
response_variable: result
```

The response holds a `timers` list with one entry per timer: running and paused ones first, then any that are ringing.

```yaml
timers:
  - timer_id: 01K6...
    name: pasta
    total_seconds: 600
    seconds_left: 412
    is_active: true
    ends_at: "2026-10-08T22:42:10.000Z"
    finished: false
```

`seconds_left` is the time left when the action ran. `ends_at` is when a running timer ends, in UTC, and is null while it is paused or ringing. `finished` is true while a timer rings and until its alert is dismissed.

ESPHome entities cannot carry attributes, so the list comes from the action. To keep it on an entity for a dashboard card, refresh a template sensor from the [timer event](#timer-events):

```yaml
template:
  - triggers:
      - trigger: homeassistant
        event: start
      - trigger: event
        event_type: esphome.kiosk_satellite_timer
    actions:
      - action: esphome.kitchen_tablet_vs_list_timers
        response_variable: result
    sensor:
      - name: Kitchen timers
        state: "{{ result.timers | length }}"
        attributes:
          timers: "{{ result.timers }}"
```

The event fires for every kiosk, so a sensor for one kiosk can add `event_data` with that kiosk's `device_id` to skip the others.

```yaml
# Pause, resume or cancel a timer by its ID.
action: esphome.kitchen_tablet_vs_pause_timer
data:
  timer_id: 01K6...
```

```yaml
# Add time to a timer. vs_remove_time takes the same fields.
action: esphome.kitchen_tablet_vs_add_time
data:
  timer_id: 01K6...
  hours: 0
  minutes: 5
  seconds: 0
```

`vs_pause_timer`, `vs_resume_timer`, `vs_cancel_timer`, `vs_add_time` and `vs_remove_time` take the `timer_id` from `vs_list_timers` or from the [timer event](#timer-events). ESPHome actions need every field, so pass `timer_id: ""` to pick the kiosk's only timer. An empty `timer_id` fails when the kiosk has several. `vs_cancel_timer` also silences a ringing timer. Pausing a paused timer or resuming a running one does nothing.

On Home Assistant 2026.12 and later, the kiosk changes the timer by its ID through the kiosk's **Timers** entity in Home Assistant. Older versions only have the timer intents, which cannot find a timer by its ID. There the kiosk asks for the timer by name or by the duration it started with when it has no name. Those versions cannot tell apart two timers on the same kiosk with the same name or two unnamed timers that started with the same duration. The action then fails with an error that says so. Give timers names to keep them apart.

The entities and actions appear while Voice Satellite is on.

## Timer events

Voice turns fire their own `esphome.kiosk_satellite_voice` event as they start, change and end. See [Home Assistant Events](events.md#voice-satellite).

Every timer on the kiosk fires an `esphome.kiosk_satellite_timer` event on the Home Assistant bus when it starts, changes, is cancelled, finishes or its alert is dismissed. That covers spoken timers, timers from a realtime conversation and timers from `vs_start_timer`. Use it to flash a light or announce a kitchen timer in another room. Home Assistant only fires device events under `esphome.`, hence the prefix.

```yaml
event_type: esphome.kiosk_satellite_timer
data:
  device_id: 5f1c...
  event_type: finished
  timer_id: 01K6...
  name: pasta
  total_seconds: 600
  seconds_left: 0
  is_active: false
```

| Field | Type | Description |
| --- | --- | --- |
| `device_id` | string | The kiosk's ESPHome device, added by Home Assistant. |
| `event_type` | string | `started`, `updated`, `cancelled`, `finished` or `dismissed`. |
| `timer_id` | string | Home Assistant's timer ID, the same across a timer's events. |
| `name` | string | The timer's name, empty when it has none. |
| `total_seconds` | integer | The duration it was started with. Added time does not change it. |
| `seconds_left` | integer | Seconds left when the event fired. |
| `is_active` | boolean | False while paused. `updated` covers added time, pause and resume, so this tells them apart. |

`dismissed` fires when the ringing alert is silenced on the kiosk, by a tap, the stop word or `vs_cancel`.

```yaml
# Flash the living room lamps when any kiosk's timer ends.
triggers:
  - trigger: event
    event_type: esphome.kiosk_satellite_timer
    event_data:
      event_type: finished
actions:
  - action: light.turn_on
    target:
      entity_id: light.living_room
    data:
      flash: long
  - action: tts.speak
    target:
      entity_id: tts.home_assistant_cloud
    data:
      media_player_entity_id: media_player.living_room_sonos
      message: >
        The {{ trigger.event.data.name or 'timer' }} on the
        {{ device_attr(trigger.event.data.device_id, 'name') }} is done.
```

Events need the kiosk connected to Home Assistant through ESPHome.

## Android broadcasts

Apps on the device can start and end a turn with a broadcast, without going through Home Assistant. This suits a remote's button mapper, Tasker, Automate or ADB:

```sh
# Listen as if the wake word fired. Slot 2 runs Assistant 2.
adb shell am broadcast -a me.jxl.kiosk_satellite.action.VOICE_WAKE --ei slot 1

# End the turn on screen, as a double tap does.
adb shell am broadcast -a me.jxl.kiosk_satellite.action.VOICE_CANCEL
```

`slot` is optional and defaults to 1. The broadcasts work while Kiosk Satellite is running, even with another app in front, and do nothing while Voice Satellite is off.

Kiosk Satellite also sends broadcasts of its own as a turn starts, changes and ends, so another app can come back the moment it is over. See [Android Broadcasts](android-broadcasts.md).

## Fleets

A fleet leader passes its Voice Satellite settings to followers whose profile syncs **Voice Satellite**, along with its custom wake word models and its Assistant, Wake word and Finished speaking detection picks. Each follower sets those picks on its own device in Home Assistant. A profile can exclude each pick like any other setting. Mute and Play sounds on stay per kiosk by default. See [Fleet Management](fleet.md).

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| Status says Not added | Turn on ESPHome, then add the kiosk under **Settings > Devices & services** in Home Assistant. |
| The wake word never triggers | Check the level on the [Wake Word Tester](microphone.md) and the permissions group. Try another sensitivity. |
| No tool lines or result panels | The Home Assistant token is a regular user's. Use an administrator's. |
| Assistant and Wake word say Reload needed | Home Assistant added the satellite but not its selects, and the kiosk's token is not an administrator's, so it cannot reload the ESPHome entry itself. Reload the kiosk's entry under **Settings > Devices & services > ESPHome** or restart Home Assistant. |
| Chimes silent on a media player | The speaker cannot reach the kiosk on port 2329. |
| The overlay shows a notice | It names what failed: the microphone, the wake word, the connection, text to speech or the pipeline. Each turn's steps are in the app log. |
