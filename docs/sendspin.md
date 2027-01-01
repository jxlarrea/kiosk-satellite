# Kiosk Satellite Media Player

Kiosk Satellite displays and controls music on screen through a floating now-playing card overlaid on the dashboard and an optional full screen "Now Playing" view that replaces the screensaver during active playback. The interface displays artwork, transport controls, lyrics, and queues. It can manage playback originating locally from the device itself or remotely from a secondary media player.

The device's native local player is [Sendspin](https://www.sendspin-audio.com/), a synchronized multi room audio protocol native to [Music Assistant](https://www.music-assistant.io/). Enabling Sendspin registers the kiosk automatically as a player in Music Assistant named after the device, allowing sample-accurate synchronized playback across all Sendspin speakers in the household. Through the Music Assistant integration, the kiosk also exposes a `media_player` entity to Home Assistant with complete metadata, artwork, and volume controls.

The interface can also follow another app playing on the device itself, such as a Spotify Connect receiver, through its Android media session.

The device can also be an AirPlay speaker instead. An iPhone, iPad or Mac plays to it from its AirPlay menu, and the floating player and Now Playing view show what it plays.

Alternatively, the on screen interface can mirror a player located elsewhere: any Music Assistant player, any Home Assistant media player, or a Sonos speaker directly. This accommodates wall mounted displays intended to monitor and steer external speakers without generating local audio output.

Browse music and build the queue from the kiosk in the [Music Library](music-library.md), which plays on the player this page follows. Voice control operates through Voice Satellite.

## Setup

Navigate to **Settings > Media Player** on the device or the matching tab in the remote admin. The page features settings across several categories: Player selection, Sendspin Player, AirPlay, Music Assistant, Sonos, Floating Player, and Now Playing.

A core rule applies to all media sources: both the floating player card and the full screen "Now Playing" view appear only when the selected player has an active track playing or a queue loaded. When nothing is playing or queued, neither interface element is displayed.

### Player

| Setting | Default | Notes |
| --- | --- | --- |
| Player source | This device | Selects what the floating player and Now Playing view display and control: a player on this device, or an external player from Home Assistant, Music Assistant, or a Sonos household. Selecting an external source takes the local Sendspin player offline, unless the source is a Music Assistant group with this device in it. |
| Player | Sendspin Player | With "This device" as the source: **Sendspin Player**, the native Sendspin player, **AirPlay**, an iPhone, iPad or Mac playing to the device (see [AirPlay](#airplay)), **Local Media Session**, whichever other app plays on the device (see [Local Media Session](#local-media-session)), or a player a plugin offers (see [Plugin players](#plugin-players)). For external sources, this dropdown populates with players available from that specific provider. |
| Duck volume during voice interactions | 10% | Lowers the selected player to this percentage of its current volume during voice interactions and intercom calls, then restores its previous volume. Applies to every source with volume control. Capped at 10% so the microphone still hears you over the music. |
| Adjust the group volume | On | While the followed Music Assistant player plays in a group, the Now Playing volume slider and mute button control the whole group, the way Music Assistant's own group slider does. So do the volume buttons with **Volume buttons control the player** on. Each speaker keeps its balance with the others, and the slider shows the group's level, which is the loudest speaker's. It applies whether the followed speaker leads the group or was joined to another speaker. Off, they control only the followed speaker. Each speaker keeps its own slider in the chip's group menu. Shown only with Music Assistant as the source. |
| Volume buttons control the player | Off | Routes the device's hardware volume buttons to the followed player, either only while the Now Playing view is on screen or whenever the player is playing. With "This device" as the source and the Sendspin player picked, the buttons control the Music Assistant group while this device plays in one and **Adjust the group volume** is on, so each room keeps its balance. Playing alone, the buttons keep changing the device's own volume. For a followed Music Assistant player in a group, the buttons control the group while its own **Adjust the group volume** is on. Not shown for the Local Media Session or the AirPlay receiver. The mute button mutes the player or the group. While the Now Playing view is up, a press shows its volume slider for a moment. Lockdown and "Disable volume buttons" under Kiosk still leave the buttons dead. |
| Volume button step | 5% | How far one press of a volume button moves the followed player, from 1% to 10%. Shown only while the buttons are routed to the player. A sensitive amplifier or a bedroom at night wants a smaller step. |
| Show TV and line-in | Off | Shows the floating player and Now Playing while the followed speaker plays its TV (HDMI ARC or optical), line-in or phono input, named as such with the volume control. Off, the speaker reads as idle while one plays, so a soundbar under a television leaves the screensaver in place. It applies to a Sonos followed directly, to a Music Assistant player such as a Sonos soundbar or a WiiM streamer and to a Sonos followed through Home Assistant. Music Assistant's own streams to the same speaker always show. Shown only with an external source. |
| Show Bluetooth | On | Shows the floating player and Now Playing while the followed speaker plays its Bluetooth input. Off, the speaker reads as idle while it does. Turn it off if the kiosk is paired over Bluetooth with the speaker it follows. Every sound the kiosk plays, a tap sound included, otherwise starts the speaker's Bluetooth input and brings up the player. Shown only with an external source. |
| Album art cache | Automatic | Shows the disk space used by queue thumbnails and offers a Clear button. Covers are resized to at most 256 pixels and stored across app restarts, with a 100 MB limit. Older entries are evicted automatically. Clearing also removes thumbnails from memory. |
| Expose ESPHome entities | Off | Adds **Media play**, **Media pause**, **Media next** and **Media previous** buttons and **Media state**, **Media title**, **Media artist** and **Media source** sensors to the kiosk's [ESPHome](esphome.md#controls) device. They act on whichever player the page follows: the Sendspin player, an external player or the Local Media Session. Turning it on or off re-registers the device. |

### Sendspin Player

Configures the kiosk as a synchronized Music Assistant audio player. These settings are hidden when the kiosk is configured to follow an external player.

| Setting | Default | Notes |
| --- | --- | --- |
| Enable Sendspin player | off | The master toggle for local audio playback. |
| Server | empty | The `host:port` address of the Sendspin server (Music Assistant listens on port 8927). Leave empty for automatic mDNS discovery. Specify the address manually if the kiosk and server reside on different subnets, as mDNS does not cross subnet boundaries. |
| Preferred audio codec | FLAC | Selects between FLAC (lossless), Opus (efficient), or PCM (uncompressed). The server selects the final format based on device capabilities. |
| Audio sync offset | 0 ms | Adjusts audio timing in milliseconds. Use negative values if local output lags behind other speakers in a group (e.g., when outputting to Bluetooth). Applies live. |
| Adjust the group volume | on | While this device plays in a Music Assistant group, the Now Playing volume slider and mute button control the whole group, the way Music Assistant's own group slider does. So do the volume buttons with **Volume buttons control the player** on. Each room keeps its balance with the others. Off, they control only this device. Needs the Music Assistant page's server address and token. |
| Control the device volume | off | Music Assistant sets the device's own volume, the one the hardware volume buttons change, instead of the media volume. The two then stay in step, and a button press shows up in Music Assistant. The media volume stays where you set it, so set it to 100% for the full range. The device volume also sets how loud the assistant, alarms and the intercom play, so turning music down in Music Assistant turns them down too. The Now Playing slider and mute button change the device volume as well. Mute from Music Assistant still mutes only the music. |
| Pairing token | auto-generated | Read-only `SP:` token for pairing this player with a Sendspin server. Tap the box to copy it and paste it into **Reconfigure Player** in Music Assistant. |
| Require pairing | off | Admits playback only from paired Sendspin servers. Pair the player in Music Assistant before turning this on. Stays per device in Fleet Management and applies live. |

Music Assistant includes native Sendspin support enabled by default, and players register automatically upon connection without requiring server side setup. Full configuration backups include the player's cryptographic identity and pairing records, so importing a backup with **Adopt device identity** enabled restores the same player and pairing in Music Assistant. Importing as a clone leaves them out so the second device generates its own player identity.

### Audio synchronization

The player uses Android's estimated presentation timestamps after checking that they advance at the audio sample rate. When a device cannot provide reliable timestamps, it uses a smoothed playback head with latency compensation. If timestamps stop working during playback, the fallback retains the last measured latency for that stream. These checks establish clock consistency, not acoustic alignment. A timestamp can advance consistently while the speakers still have a fixed relative delay.

For manual adjustment, a negative **Audio sync offset** in Kiosk Satellite makes this device play earlier. Music Assistant's **Static playback delay** uses the opposite sign: increasing it compensates for additional output delay by playing earlier. Adjust one control at a time so the two corrections do not overlap.

The `sendspinStatus` remote command includes timing diagnostics under `stats`. `sinkLatencyMs` estimates the delay from the smoothed playback head to Android's presentation reference. It is not an acoustic measurement. `timing.clockSource` reports `timestamp`, `playback_head` or `warming_up`. `timing.fallbackReason` explains why timestamps were rejected. `audioTrackUnderruns` counts buffer underruns for the current AudioTrack, including its previous streams when the track is reused. A connected or time-synced player alone does not confirm that its sound reaches the speaker at the correct time.

### AirPlay

Shown while **AirPlay** is the picked player. See [AirPlay](#airplay).

| Setting | Default | Notes |
| --- | --- | --- |
| Enable AirPlay receiver | off | The device shows up as an AirPlay speaker in the AirPlay menu of an iPhone, iPad or Mac. |
| Speaker name | empty | The name in the AirPlay menu. Empty uses the device name. |
| Follow the sender's volume | on | The volume control on the sender changes how loud the device plays, on top of the device's own media volume. Off, the sender's volume control does nothing here. |
| Audio sync offset | 0 ms | Moves playback against the sender's clock. Negative plays the device earlier, to line the sound up with video playing on the sender or to make up for a Bluetooth speaker's delay. Applies live. |
| Let another sender take over | on | A second iPhone, iPad or Mac can take the speaker while one plays. Off, it is turned away until the first one disconnects. |

### Music Assistant

Audio and basic track, artist and album metadata arrive over Sendspin. The Music Library, synchronized lyrics, queue management, speaker groups, audio quality details and the Quick Controls shortcut use Music Assistant's WebSocket API.

| Setting | Default | Notes |
| --- | --- | --- |
| Server address | empty | The web interface address of the Music Assistant server (typically HTTPS on port 8095). Self-signed SSL certificates are accepted. |
| Auth token | empty | A long-lived access token generated in Music Assistant under **Settings > Users**. Use a token from an **Admin** user. |
| Validate connection | button | Authenticates against the server API to verify credentials and port settings. |
| Show in Quick Controls | on | Opens [Quick Controls items](drawer-menu.md), where the Music Assistant entry is turned on or off. |
| Open directly to Now Playing | off | Opens Music Assistant's full-screen player from the Quick Controls shortcut or the Open Music Assistant gesture. | |
| Close after inactivity | 0s | Inactivity timer (in seconds) before the opened Music Assistant web overlay automatically closes and returns to the dashboard. Setting this to `0s` keeps the view open until closed manually. |
| Hide the close button | off | Removes the floating close button from the Music Assistant web overlay, avoiding visual overlap with the page's native controls. The physical back button and inactivity timer still close the view. |

Use a token from an **Admin** account in Music Assistant. Lower roles and restricted accounts come with tradeoffs:

- **Guest role:** Guest tokens are read-only. Lyrics and queue display still work, but starting playback from the Music Library, controlling remote Music Assistant players, editing or clearing the queue, grouping speakers, moving music between speakers and toggling favorites all fail.
- **Player filters on User or custom roles:** Player filters do not apply to Admin tokens. If you use a non-admin account with allowed players configured, any speaker left out of that filter disappears from the Music Library speaker picker, the Media Player picker, Speaker Groups and Move targets. If the kiosk's own Sendspin player (or the group it plays in) is left out of the filter, Music Library playback on this device fails with `no_speaker` and queue, lyrics and audio quality details from Music Assistant are unavailable on Now Playing. Replacing or merging a player in Music Assistant also creates a new player ID that stays blocked until you add it to the user's allowed players.
- **Personal music providers and Discover layout:** Non-admin accounts only include shared music providers and providers granted to that account. Personal providers and private playlists owned by another user stay hidden in the Music Library, Search and Browse. Discover also shows that account's row layout instead of your main account's.
- **Music Assistant web shortcut:** Opening **Music Assistant** from Quick Controls signs in with the active user's personal Music Assistant token (under [Users & Roles](users.md)) or this main token when none is set, so provider settings, player configuration and Sendspin pairings are unavailable with a non-admin token.

### Sonos

Configures direct integration with local Sonos hardware.

| Setting | Default | Notes |
| --- | --- | --- |
| Adjust the group volume | on | Controls whether the Now Playing volume slider adjusts the entire Sonos group volume or only the local room volume. |
| Speakers | list | Displays discovered Sonos rooms, each with its address and its id (the serial an automation can follow the room by), and a **Forget** option to clear household pairings. **Search** discovers speakers on the local subnet via SSDP. **Add by address** allows manually targeting a speaker IP on a different VLAN. |

### Floating Player

| Setting | Default | Notes |
| --- | --- | --- |
| Show the floating player | on | Toggles the small now-playing card overlay on the dashboard. |
| Player size | Compact | **Compact** provides a display-only card; **Large** adds touch-friendly previous, play/pause, and next transport controls. |
| Hide the paused player after | 3 min | Timeout duration before a paused card and Now Playing view automatically hide from the screen. |
| Keep playing when dismissed | off | When disabled, swiping the floating card away stops audio playback. When enabled, swiping hides the card while audio continues playing in the background. |
| Show in Quick Controls | off | Opens [Quick Controls items](drawer-menu.md), where the Floating Player entry shows or hides the floating card. The entry stays hidden if nothing is playing or queued. |

### Now Playing

**User Interface**

| Setting | Default | Notes |
| --- | --- | --- |
| Launch Now Playing when music starts playing | on | Instantly launches the full screen view when playback starts rather than waiting for the idle screensaver timeout. |
| Text scale | 100% | Scales the track title, artist, album, lyrics and queue text from 50% to 200%. Applies in every layout mode and alongside a screensaver. Artwork adjusts to leave room for the text. |
| Button scale | 100% | Scales playback buttons and the progress bar from 50% to 200%, independently of text. Controls adjust to the available space and move onto separate rows in narrow panels. |
| Layout mode | Vertical | Vertical stacks artwork, track details and controls. Horizontal splits standalone Now Playing into equal artwork and controls halves. Album art only fills the screen with artwork and shows track details and controls for a few seconds after a tap. Ignored while shown alongside a screensaver. |
| Show media controls | on | Displays transport buttons and a progress bar over the background artwork. When enabled, a top-right close button appears and paused tracks remain on screen until the paused timeout expires. |
| Show volume control | on | Shows the volume button and the volume sliders in the [speaker group](#speaker-groups) menu. Turn it off so nobody can change the volume from the Now Playing view, such as on a kiosk that children can reach. The device's volume buttons keep working. With **Volume buttons control the player** on, a press shows the level for a moment but there is nothing to drag. |
| Double tap to dismiss | off | Allows a double tap anywhere on the standalone Now Playing view to dismiss it, removing the close button. Taps on controls or queue rows do not trigger dismissal. Ignored while shown alongside a screensaver. |
| Always show close button | off | Keeps the close button while **Double tap to dismiss** is on, for anyone who does not know the gesture. |
| Dismiss "Now Playing" on motion | off | When disabled, motion events will not dismiss the standalone music display. Ignored while Now Playing is shown alongside a screensaver. Shared layouts follow the screensaver's detection settings. |
| After dismissing | Default | The dashboard view to show after Now Playing is dismissed. **Default** follows **Return to home dashboard view**. **Last view** goes back to the view the kiosk showed when the screensaver started. **Chosen view** opens the view picked in **Dashboard view**. |
| Dashboard view | none | Shown with **Chosen view**. The view to open after Now Playing is dismissed, picked from your Home Assistant dashboards. |
| Show in Quick Controls | off | Opens [Quick Controls items](drawer-menu.md), where the Now Playing entry opens the full screen view. It stays hidden if no media is playing or queued. |
| Show album art in the queue | on | A cover on every row of the queue panel, the server's or the speaker's own thumbnail, fetched as the rows come into view. Off, the rows tighten back up. |
| Show speaker selection pill | on | Floats in the top left corner without reserving space. Appears for 5 seconds after a touch or navigation key press, then fades out. Names the player and opens the speaker group menu. Off, the view shows neither. |
| Filter the speaker selection pill | all speakers | Shown with the pill on and a source that has a group menu. Pick the speakers the menu offers to join the group. Speakers already in the group always show so they can be taken out. Leave it empty to offer every speaker. See [Speaker groups](#speaker-groups). |
| Show audio quality | off | Pills along the bottom edge of the view show the current track's audio format, bit depth, sample rate, bitrate and source. Requires Music Assistant. See [Audio quality](#audio-quality). |

**Screensaver**

| Setting | Default | Notes |
| --- | --- | --- |
| Show Now Playing on the screensaver | off | Shows Now Playing on the screensaver while media plays, full screen or alongside it when Show alongside screensaver is on. Off, Now Playing still opens from the floating player, Quick Controls, Compass, gestures and the Show Now Playing command. |
| Show alongside screensaver | off | Keeps the screensaver on the left and Now Playing on the right. Portrait screens stack the two views. Small screens keep the full screen player. |
| Fill the screen | Always | Overrides photo filling while sharing the display with Now Playing. Default follows each screensaver's setting. Off, Smart and Always use the same rules as the photo screensavers. |
| Override screensaver brightness | off | Uses normal brightness while Now Playing is shown alongside a screensaver, overriding its brightness and any scheduled brightness. |
| Hide album art | off | Shows only the track details and controls while Now Playing is shown alongside a screensaver. The blurred backdrop stays. |
| Hide lyrics | off | Removes the lyrics button and the lyrics while Now Playing is shown alongside a screensaver. The full screen view keeps both. |

### Audio quality

With **Show audio quality** on, a row of pills along the bottom edge of the Now Playing view shows the audio Music Assistant streams for the current track, in every layout and alongside a screensaver:

* **Hi-Res** for lossless audio above 16 bits or 48 kHz, **CD quality** for lossless audio at 16 bits and 44.1 or 48 kHz, or **Lossy** for compressed audio such as AAC, Vorbis or MP3.
* The codec, such as FLAC, ALAC, AAC, Vorbis or MP3.
* The bit depth. For lossy audio this is the depth Music Assistant decodes the stream to.
* The sample rate and the bitrate, when Music Assistant knows them.
* The source, the name of the Music Assistant provider the track streams from, such as Qobuz, Tidal or Spotify.

The pills describe the source as Music Assistant reads it from the provider, before Music Assistant converts it for the player. They work for this device's own player and for any player the kiosk follows through Music Assistant, and need the server address and token on the Music Assistant page. A Sonos followed directly or a Home Assistant media player reports none of this, so the row stays empty for them. Music Assistant fills in the details once the stream starts, so the pills can arrive a moment after a new track.

### Lyrics

Synchronized lyrics for every player source, on a page of their own.

| Setting | Default | Notes |
| --- | --- | --- |
| Enable lyrics | on | The master switch. Off, the Now Playing view has no lyrics button and nothing is looked up. |
| Lyrics source | LRCLIB | Where the words come from. **LRCLIB** asks the public database directly, with the track's title, artist and duration. **Music Assistant** asks its providers, the user's own .lrc files among them, and needs the server address and token on the Music Assistant page. |
| Fallback to Music Assistant | on | Shown with LRCLIB as the source. If LRCLIB is unreachable, Music Assistant is asked instead, when a connection is configured. Useful for devices that have no internet access: the lyrics then come from Music Assistant on the local network. A track LRCLIB has no lyrics for is not retried there. |
| Hide lyrics on radio stations | on | No lyrics button, no lyrics and no lookup while a radio station plays. Turn it off to show lyrics with approximate timing. See [Lyrics](#lyrics-1). |
| Lyrics timing | +0.3s | Adjusts lyric line synchronization relative to audio. Positive values display lyric lines earlier. |

### Visualizer

A picture that moves with the music on the full screen Now Playing view. See [The visualizer](#the-visualizer).

| Setting | Default | Notes |
| --- | --- | --- |
| Enable visualizer | off | The master switch. Home Assistant has it as the **Visualizer** switch. |
| Visualizer | Halo | **Halo** or **Ridge**, picked from pictures. Visualizers from plugins follow under their own names. If the plugin stops, Now Playing shows Halo until it runs again. |
| Colors | Album art | **Album art** takes the colors from the cover. **Custom** uses the color you pick below. |
| Color | blue | Shown with **Custom**. The other shades follow from it. |
| Intensity | 100% | How much it moves with the music, from 50% to 200%. |
| Show album art | on | Keeps a small cover on screen with a visualizer that does not show one, such as Ridge. |
| Show visualizer button | off | Adds a button to Now Playing next to the library and close buttons. Tap it to turn the visualizer on or off. Hold it to pick another. |
| Listen with the microphone | off | Follows the music in the room when it plays on another speaker. See [Music on another speaker](#music-on-another-speaker). |

## Following Another Player

By default, the floating player card and Now Playing view control the kiosk's native Sendspin output. Setting **Player source** to an external source redirects the interface to track and control another player on the network. The **Player** dropdown populates based on the chosen source:

* **This device**: The native Sendspin player.
* **Music Assistant**: Selects from players listed directly by the Music Assistant server API. Offline players are flagged in the list.
* **Home Assistant**: Selects from any `media_player` entity exposed over the active Home Assistant WebSocket connection. Native Sendspin entities and Music Assistant entities are filtered out of this list to avoid duplicates.
* **Sonos**: Selects Sonos rooms directly over the local network via UPnP. Groups playing together appear as single consolidated entries.

When following an external player, track details, album art, progress, play/pause states, seeking, and lyrics reflect the target player's state. The full screen view displays a badge naming the targeted player.

Capabilities vary slightly by player source:

| Source | Track, Art, Transport | Lyrics | Queue Panel |
| --- | --- | --- | --- |
| This device | Supported | Supported | Supported |
| Music Assistant player | Supported | Supported | Supported |
| Home Assistant media player | Supported | Supported | Not supported |
| Sonos (Direct UPnP) | Supported | Supported | Supported |
| Local Media Session | Supported | Supported | Not supported |
| AirPlay | Supported | Supported | Supported, from the sender's Up Next |
| Plugin player | Supported, the buttons the plugin offers | Supported | Supported when the plugin keeps a queue |

Unsupported controls are hidden automatically. For example, if a Home Assistant player does not report position seeking, the progress bar thumb is removed.

Direct Sonos tracking polls the speaker over port 1400 once per second while active, maintaining precise lyric timing, queue jumping, and group volume controls. Regrouping speakers in the official Sonos app automatically updates the target tracking. Album artwork for Spotify or Deezer tracks on Sonos is resolved using public API image lookups to prevent loading failures on isolated VLANs. A Spotify Connect or AirPlay session played through the speaker keeps next and previous, which the speaker passes on to the app, while the queue toggle and the heart leave the view since the app holds that queue and My Sonos cannot keep a session. The queue toggle leaves the same way while the speaker plays a station or an input and comes back with the queue.

When configured to follow an external player, the kiosk acts purely as a remote control: its internal Sendspin player shuts down and reports as offline in Music Assistant. Selecting "This device" brings the local Sendspin player back online. The exception is a Music Assistant group with this device in it: the Sendspin player stays online so this device keeps playing with the group, while the floating player and Now Playing follow the group. The group is read when it is picked, when the app starts and when Music Assistant reports a change to its members. Swiping away the floating card will stop the external player's music unless "Keep playing when dismissed" is explicitly enabled.

## Local Media Session

With **Player source** on "This device", the **Player** dropdown also offers **Local Media Session**. The floating player and Now Playing then follow whichever other app plays on the device, such as a Spotify Connect receiver or a podcast app, through its Android media session. A new app that starts playing takes over, and a paused one stays on screen until another plays. The Sendspin player goes offline while this is picked, the same as with an external player.

The app offers the transport buttons its session allows, with a seek bar when it reports a track length. Volume is the device's media volume, since the app plays through the device. Shuffle, repeat, the heart and the queue are not offered: Android's media session API gives no way to read them back.

Android only lists other apps' sessions to an app with **Notification access**, so the page shows a **Required system permissions** group with that grant while Local Media Session is picked. Kiosk Satellite reads no notifications with it.

## AirPlay

With **Player source** on "This device", the **Player** dropdown also offers **AirPlay**. With it picked and **Enable AirPlay receiver** on, the device appears in the AirPlay menu of an iPhone, iPad or Mac under the device name, like any AirPlay speaker. Pick it there and the audio plays out of the device. It is audio only: AirPlay video and screen mirroring are not supported. The Sendspin player goes offline while AirPlay is picked, the same as with an external player, so the two never play at once.

While a sender plays, the floating player and Now Playing view show its track, artist, album, cover art and progress, and the chip names the sender. When the sender stops or picks another speaker, the view hides until the next one plays.

Play, pause, next and previous go back to the sender as remote commands, the way the buttons on an AirPlay speaker do. The buttons appear once the device has found the sender's remote control on the network, usually within a second or two. Dragging the progress bar asks the sender to jump there, which not every sender supports. Shuffle and repeat show while the sender allows them for what it plays, and follow it whichever side changes them. The queue panel lists the sender's Up Next, and tapping a song plays it there. A sender only shares the playing song's cover, so a queued song shows its cover once a song from the same album has played.

What the remote control takes depends on the sender. A Mac's Music app takes all of the above. An iPhone or iPad takes play, pause, next and previous only, so the progress bar cannot be dragged and there is no shuffle, repeat or queue while one plays. The volume slider sets the device's media volume, and the sender's own volume control scales the audio on top of it unless **Follow the sender's volume** is off. Music ducks during voice interactions like every other source.

The receiver speaks AirPlay 1, the original protocol, so it does not join AirPlay 2 multi-room groups.

## Plugin players

A [plugin](plugins.md) can offer players of its own, such as a receiver for another protocol or a player for an online catalog. With **Player source** on "This device", the **Player** dropdown lists them after Local Media Session, named after the plugin and the player, such as **Hello World: Internet Archive**. The Sendspin player and the AirPlay receiver go offline while one is picked, the same as with AirPlay.

A plugin player plays through the same audio output as the Sendspin player. The echo canceller removes it from the microphone, so the wake word works over the music. The volume slider and the volume buttons set the device's media volume, and the music ducks during voice interactions.

The floating player and Now Playing view show what it plays with the buttons the plugin offers, so a receiver that only shows what plays has none. A plugin that keeps a queue shows it in the queue panel, where songs can be reordered and removed. A plugin can also add a source to the [Music Library](music-library.md).

While the plugin is off, stopped or still starting, the pick stays and the player shows as unavailable. It plays again once the plugin runs.

## The Music Assistant Shortcut

When a server address is configured, a **Music Assistant** entry appears in [Quick Controls](drawer-menu.md). Tapping this opens Music Assistant's web interface directly over the dashboard inside an overlay. Users can browse libraries, search, manage queues and trigger playback without unloading the underlying dashboard or interrupting Voice Satellite background listening.

The web interface automatically pre-selects the active player assigned in app settings.

Enable **Open directly to Now Playing** under **Media Player > Music Assistant** to open Music Assistant's full-screen player immediately. The **Open Music Assistant** gesture uses the same preference and works even with Music Assistant unchecked in [Quick Controls items](drawer-menu.md). When no player is assigned, Music Assistant uses its last selected player.

* **Close after inactivity**: Automatically closes the web overlay after a set period of touch inactivity, returning the display to the dashboard. Scrolling and tapping reset the timer.
* **Hide the close button**: Removes the overlay's top-right close button to prevent visual interference with Music Assistant's native interface elements.
* **Automatic Authentication**: The active user's personal Music Assistant token (under [Users & Roles](users.md)) or the main token configured in settings is passed to the web interface as it loads, bypassing login screens.

For non-admin users and locked **Guest** sessions, access to this shortcut is controlled via the **Music Assistant** permission under **Media & Music** on each role in [Users & Roles](users.md).

## The Floating Player

The floating card displays album artwork, track title, artist name (with scrolling text for long titles), and a live progress line. A radio station shows no progress line or times: the stream only reports how long the station has been playing, not where the current song is. The card can be dragged anywhere on screen, and its position is saved across sessions.

The Large card format adds touch-friendly previous, play/pause, and next controls that operate across the entire playback group.

Card behavior:
* **Paused State**: Remains on screen with a play button until the configured pause timeout expires.
* **Dismissal**: On the standalone Now Playing view with media controls enabled, tap the close button or enable **Double tap to dismiss** and double tap the background. Turn on **Always show close button** to offer both. The physical back button also dismisses the view. When shown alongside a screensaver, use the screensaver panel instead. It takes the same tap or double tap that closes that screensaver without Now Playing.
* **Voice Interactions**: The card hides automatically during active voice interactions and reappears when the interaction ends.
* **Track Transitions**: Retains the previous track artwork briefly during stream buffering to eliminate visual flickering.

For non-admin users and locked **Guest** sessions, media controls follow the **Media & Music** permission on each role under [Users & Roles](users.md).

## Full Screen Now Playing

With **Show Now Playing on the screensaver** on, Now Playing shows on the screensaver while media plays, taking the full screen by default or sharing it when **Show alongside screensaver** is on. With it off, the regular screensaver runs and Now Playing opens only when you open it. The view features blurred, full screen album artwork in the background, sharp centered artwork and prominent title and artist typography. Track changes cross-fade smoothly.

**Show alongside screensaver**, under **Settings > Media Player > Now Playing > Screensaver**, lets you keep photos, clocks or other screensaver content visible while music plays. In landscape, the screensaver takes about two thirds of the display and Now Playing fills the right panel. In portrait, the screensaver fills the top half and the player fills the bottom half. Screens smaller than 700 logical pixels along the split direction keep the full screen player. The Home Assistant Dashboard and Dim screensavers keep the dashboard visible beside Now Playing and lay its cards out in the space the player leaves. Dim keeps its configured dim level.

**Layout mode** under **Now Playing > User Interface** picks how the standalone view is arranged. It defaults to **Vertical** and is ignored while Now Playing is shown alongside a screensaver.

- **Vertical** stacks the artwork, track details and controls from top to bottom.
- **Horizontal** puts the artwork in the left half and track details above the transport controls in the right half. The title, artist and album name appear on separate lines. With the queue and lyrics closed, the details and controls are centered together on the right. Opening either panel moves track details beneath the artwork and places the controls at the bottom right, leaving the space above them for the queue or lyrics.
- **Album art only** shows just the artwork, centered and as large as the screen allows. Tap the screen or press a key to dim the view and bring up the title, artist and album name, the transport controls and the close button. The controls dock to the bottom of the screen with the details right above them, and everything fades out again 5 seconds after the last touch, like the speaker pill. Opening the queue or lyrics switches to the Vertical layout until the panel closes.

Album covers are shown as squares in every layout. Artwork that is clearly wider or taller than square, such as a still from a TV episode or a movie poster from a player that follows Plex or an Apple TV, keeps its own shape so none of the picture is cropped. Artwork up to 1.3 times wider than tall, or the other way around, still gets the square crop.

A narrow player panel has little room to spare. **Hide album art** in the same group leaves the cover out so the track details and controls get the space. **Hide lyrics** removes the lyrics button and the lyrics from the panel. Both apply only while Now Playing shares the display.

**Fill the screen** in the same group defaults to **Always**, so photos fill the smaller panel. Choose **Default** to follow each photo screensaver's saved fill setting or select **Off** or **Smart** for a shared override. The override applies only while Now Playing shares the display and leaves each screensaver's saved setting unchanged.

Each [scheduled screensaver](screensavers.md#schedule) also has a **Show Now Playing next to the screensaver** override. **Default** follows the global layout setting, **On** requests the shared layout when Now Playing is shown and **Off** hides Now Playing during those hours. Use **Off** for a nighttime screensaver to keep its brightness and prevent automatic launches when music starts. Playback continues normally.

**Text scale** and **Button scale** under **Now Playing > User Interface** adjust text and controls independently in 5% steps, from 50% to 200%. Both default to 100% and update the view immediately in every layout mode and alongside a screensaver. Text scale affects the title, artist, album, lyrics and queue text. Button scale affects playback buttons, the progress bar and its time labels. Shared screensaver layouts start with full-size controls at 100% Button scale. When space is tight, artwork and spacing shrink and controls fit the available panel.

Artwork, track text and controls adapt to the player panel. Narrow panels put playback controls and secondary buttons on separate rows. Lyrics and the queue use the artwork space when the panel cannot fit both. Screensaver widgets stay inside the screensaver panel. When Now Playing closes after playback ends, the screensaver expands to fill the display.

When the views share the display, tap the screensaver panel to dismiss them. Slideshow edge taps still change photos when enabled. The player panel has no close button and ignores double-tap dismissal, regardless of that setting. The screensaver's configured motion, face, person and proximity dismissal rules also apply. Shared layouts respect screensaver brightness, including the active schedule's override. Enable **Override screensaver brightness** in **Now Playing > Screensaver** to use normal brightness instead. The toggle is off by default and applies immediately. Dismissing the shared view restores normal brightness.

**After dismissing** in **Now Playing > User Interface** decides which dashboard view you see after Now Playing goes away. With **Return to home dashboard view** on, the dashboard goes back to the home view once that timeout runs out behind the screensaver, so dismissing Now Playing after that shows the home view. **Last view** returns to the view the kiosk showed when the screensaver started, such as a music view where someone just started a playlist. **Chosen view** always opens one view, which helps when playback starts from another kiosk, the Music Assistant app or a voice command. Both apply whenever the session ends on Now Playing, even if it started as another screensaver. They also apply when Now Playing opened because music started and then closes because the music stopped. A session that ends on a regular screensaver keeps the usual return to the home view.

When **Launch Now Playing when music starts playing** is enabled, the view opens immediately upon track start rather than waiting for the idle timeout. Pausing playback returns the display to the standard screensaver once the pause timeout expires.

Opening Now Playing yourself works like opening any other view. This covers the floating player, Quick Controls, a [Compass](navigation.md) swipe, a gesture and the Show Now Playing command. The view opens while the dashboard plays media or holds off the screensaver and while Hold Mode is on. Hold Mode then keeps it on screen. A voice turn, a ringing timer or alarm and an intercom call still come first.

As the center view of a [Compass](navigation.md) layout, Now Playing has no close button and a tap, a double tap or a key press does not close it, since the center would only open it again. Motion, face, person and proximity detection do not close it either, so **Dismiss "Now Playing" on motion** has no effect there. Back opens Quick Controls.

### Media Controls

When **Show media controls** is enabled, transport buttons, a progress bar, and secondary toggles appear over the artwork. A toggle that is on is white and one that is off is dimmed.

* **Transport & Progress**: Displays previous, play/pause, and next buttons alongside elapsed and total track time. On supported players, dragging the progress bar thumb seeks within the track. A radio station shows the buttons alone, since a live stream has no track position.
* **Left Toggles**: Volume, favorite and shuffle. Toggling volume replaces the progress bar with a volume slider and a mute button. With **Volume buttons control the player** on, the device's hardware volume buttons move the same slider. On Sonos devices, adjusting volume updates the entire group volume when group volume adjustment is enabled. The same goes for this device's own player in a Music Assistant group: with **Adjust the group volume** on, the slider and the mute button control the whole group while it is grouped, and the slider shows the group's level, which is the loudest member's. Ungrouped, they control this device again. A followed Music Assistant player that plays in a group has its own **Adjust the group volume** switch on the Media Player page, with the same effect. The heart marks the playing track as a favorite, filled while it is one: in Music Assistant's library for this device's own player and a followed Music Assistant player, and in the household's My Sonos for a Sonos followed directly, where a station or a track is added the way the Sonos app's own heart adds it. A Home Assistant player shows no heart.
* **Right Toggles**: Repeat, synchronized lyrics and the queue panel. Repeat cycles off, all and one on every source that reports it, lit while on and wearing the numbered glyph on one. Side-by-side or stacked layouts adapt dynamically based on screen orientation. The queue panel displays past tracks, the current track, and upcoming items, each with its cover while **Show album art in the queue** is on, allowing direct track jumping by tapping any row.
* **Dismissal**: On the standalone Now Playing view with media controls enabled, tapping the background does not dismiss the view; users must tap the top-right close button, use a double tap gesture (if **Double tap to dismiss** is on), or press the physical back button.

### Speaker groups

The chip in the top left corner names the player the view shows. Where the source can group players, the chip carries a caret and a tap opens the group menu, the same from every member of a group: the player the music streams from is its title, then the players already in the group, then every player that could join, alphabetical within each, a checkbox on every row. Checking a row puts that player in the group, unchecking takes it out, and the row spins until the source reports the group back. When the shown player follows another, the title names that leader with **Leads the group** under it, and the shown player is a row of its own, tagged **This device** for this device's own player; unchecking it leaves the group.

For Music Assistant players, every player in the group also gets a volume slider: the leader under the title and each member under its row. Each slider sets that player's own volume, so one room can play louder than the rest. The sliders are gone while **Show volume control** is off. A Sonos followed directly shows no per-room sliders.

**Move music to** sits under the list while the view shows this device's own player or a followed Music Assistant player with something in the queue. It opens the players outside the group. Tap one and the queue continues there from the same point. The kiosk keeps following the player it followed, which has nothing left to play, so the view closes. The arrow at the top goes back to the group. A group changes who plays along, while a move sends the music somewhere else. See [Moving music](music-library.md#moving-music) for why the followed player stays and what a move does to groups.

| Source | Who can join |
| --- | --- |
| This device | Other players Music Assistant can sync with it, over the Music Assistant connection, so the Music Assistant page's server address and token are needed. |
| Music Assistant player | Whatever Music Assistant lets that player sync with. |
| Sonos, direct | Every other room of the household, over the speakers' own interface. |
| Home Assistant media player | No menu: grouping stays with the integration behind the entity. |

**Filter the speaker selection pill** limits which players the menu offers, both to join the group and to move the music to, for example to keep bedroom speakers out of a kitchen tablet's menu. The picker lists Music Assistant players and Sonos rooms together, under a heading for each, with **All**, **Music Assistant** and **Sonos** chips to show one source at a time. Without any Sonos speakers set up it is a plain list of Music Assistant players. Each pick counts only for its own source: Music Assistant picks filter the menu for this device and for a followed Music Assistant player, Sonos picks filter it for a Sonos room followed directly. A Sonos speaker that Music Assistant drives appears under both, so pick it under the source the kiosk follows it through. The filter is per kiosk and never synced by Fleet Management.

### Lyrics

Enabling the lyrics toggle splits the screen to display synchronized lyric lines alongside album artwork. The active line highlights and auto-scrolls in sync with audio playback. For the local Sendspin player, timing relies on Sendspin position timestamps. For external players, timing relies on progress data reported by Music Assistant or Home Assistant.

The words come from the **Lyrics source** on the Lyrics page: LRCLIB's public database by default, or Music Assistant's providers. With LRCLIB as the source and **Fallback to Music Assistant** on, a device that cannot reach LRCLIB asks Music Assistant instead.

The **Lyrics timing** setting applies a global offset (defaulting to +0.3 seconds early) to ensure lyrics display slightly ahead of vocal execution for better readability. Embedded `[offset:]` file tags are applied on top of this setting. Plain, un-timed text lyrics are suppressed.

Radio stations report how long you have been listening, not when the current song started, so lyrics are hidden on them by default. To show them, turn off **Hide lyrics on radio stations**. The lyrics then start from the first line each time the station sends a new title. They can run a few seconds early or late because stations rarely change the title at the exact start of a song. The first song after you tune in is usually off by more, since it is already playing. Use **Lyrics timing** if your station is always off by about the same amount.

Kiosk Satellite recognizes a station when the player reports one. Music Assistant, Home Assistant and Sonos players do. For music that plays on this device, Kiosk Satellite needs the [Music Assistant connection](#music-assistant) to tell a station from a track.

### The visualizer

Turn on **Enable visualizer** under **Settings > Media Player > Visualizer** to draw the music on Now Playing.

- **Halo** grows lines from the edge of the album art, with the low sounds at the bottom and the high ones at the top. The cover moves with the bass and each beat sends out a ring.
- **Ridge** is a landscape of lines that rolls toward you, with the newest sound in front. A small cover stays next to the title.

It works in every layout mode, with the lyrics or the queue open and alongside a screensaver. The title, lyrics and buttons keep their own space and the drawing stays clear of them. Alongside a screensaver with **Hide album art** on, Halo has no cover to grow from, so the panel stays the way it is without a visualizer. A panel too small for both the cover and the lyrics shows only the lyrics.

The levels adjust to the song, so quiet and loud tracks fill the same space and the volume makes no difference. When the music pauses, the drawing settles and stops. On slower devices it draws fewer frames a second to keep the rest of the view smooth.

[Plugins](https://github.com/jxlarrea/kiosk-satellite-plugins/blob/main/docs/visualizers.md) can add more visualizers. They show **Adds Music Visualizers** on their page.

#### Music on another speaker

The visualizer follows music that this kiosk plays: its Sendspin speaker, AirPlay and plugins that play through the kiosk. When Now Playing follows a player on another speaker, the kiosk has nothing to measure and shows the album art as usual.

Turn on **Listen with the microphone** to follow the music in the room instead. The kiosk uses the same microphone capture as the wake word, only while a visualizer is on screen and the music plays. Quiet music is boosted automatically. The sound is measured on the kiosk and never saved or sent anywhere. Muting the microphone, a web page using it or [Battery Saver](battery-saver.md) pausing background audio brings back the album art.

## Voice Assistant Interplay

The selected media player works with the voice assistant:

* **Audio Ducking**: Music drops to the configured percentage during voice turns, announcements, questions, timers and intercom calls. It returns to its previous volume after the last interaction ends. Local Sendspin and AirPlay playback use audio gain without changing the system volume. Music Assistant, Home Assistant and Sonos use temporary volume commands to the selected player. Changing players restores the previous player before closing its connection. A [companion screen](voice-satellite.md#companion-screens) leaves a speaker to the kiosk it shows when both follow it.
* **Stop Command**: Saying the wake word followed by "stop" silences active music. To silence a ringing timer or alarm, say the [stop word](timers.md#the-timers-view) on its own.
* **Screensaver Management**: Active audio playback suppresses standard screensavers. Dashboard view rotation and home return timers continue operating in the background unless Hold Mode is engaged.

## Technical Architecture

The native Sendspin player implements the `player@v1`, `metadata@v1`, and `controller@v1` protocols over a WebSocket connection carrying JSON control frames and binary audio chunks. Time synchronization uses an NTP-style burst exchange feeding a Kalman clock filter, with drift correction applied directly at the DAC level. Audio decoding is handled by Android's native `MediaCodec` framework.

External player tracking uses dedicated connections:
* **Music Assistant**: Monitored via a persistent WebSocket connection receiving active queue state and event pushes.
* **Home Assistant**: Monitored via a `subscribe_entities` WebSocket subscription, routing commands via `media_player` service calls.
* **Sonos**: Polled directly via local UPnP services on port 1400.
* **Local Media Session**: Read through Android's `MediaSessionManager`, which pushes every metadata and playback change. Commands go through the session's own transport controls.

The AirPlay receiver is written for Kiosk Satellite and adds no libraries. It implements AirPlay 1 (RAOP): an RTSP server, RSA and AES stream decryption, an Apple Lossless decoder, RTP with resend requests and a playout clock synced to the sender's. It announces itself over mDNS as `_raop._tcp` and sends transport commands to the sender over DACP. Audio goes through the same output path as the Sendspin player, including the software echo canceller's reference.

The Sendspin client implementation is adapted from [SendspinDroid](https://github.com/chrisuthe/SendspinDroid) (MIT License).

## Troubleshooting

* **Player does not appear in Music Assistant**: Inspect the app logs under **Settings > Logs** for `sendspin` entries. A message reading `connected as kiosksatellite_<id>` confirms a successful handshake. If auto-discovery fails across subnets or VLANs, enter the server IP address manually.
* **Audio is out of sync with other speakers**: Allow a few seconds after connection for the Kalman filter to converge. Static speaker delays can be adjusted using the **Audio sync offset** setting in app settings or Music Assistant.
* **Audio dropouts on Wi-Fi**: Switch the **Preferred audio codec** to Opus to reduce network bandwidth consumption.
* **Sonos speakers not discovered**: Automatic discovery uses local network multicast. If speakers reside on a separate VLAN, add them manually by IP address using **Add by address**.
* **Album art on a kiosk without internet access**: For a radio stream or a streaming service, Music Assistant often names a cover by its address on the service's own servers, which a kiosk on an isolated VLAN cannot reach. Music Assistant also sends each cover as an image over the Sendspin connection, sized to the kiosk's screen, and Now Playing shows that image. The cover's address is only loaded for a track the server sends no image for.
* **Local Media Session shows nothing**: Grant **Notification access** under **Required system permissions** on the Media Player page. On Android 13 and newer a sideloaded app first needs **Allow restricted settings** from its App info menu. Devices without the Notification access screen (Android TV, some Fire OS and LineageOS builds) can grant it over adb: `adb shell cmd notification allow_listener me.jxl.kiosk_satellite/.MediaSessionListener`. The app must publish a media session, which most players do once they start playing.
* **The device does not appear in the AirPlay menu**: The iPhone and the kiosk must be on the same network, or on networks joined by an mDNS reflector. Check the app logs for `AirPlay receiver on port`. Some Wi-Fi networks block multicast between clients. The receiver answers queries directly to the asking device to get around that, but a network that drops all multicast hides it.
* **AirPlay plays but the buttons are missing**: The sender's remote control was not found on the network. Pause and skip from the sender instead.
* **Home Assistant player shows no metadata**: The target `media_player` entity must publish a valid `media_title` attribute. Inputs lacking title metadata (such as line-in or TV sources) will display an empty card until media with metadata is played.
