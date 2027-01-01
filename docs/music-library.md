# Music Library

The Music Library browses music on the kiosk and plays it on a speaker. It lists music from Music Assistant, from a Home Assistant speaker's media or from a Sonos household, and it plays on the player the [Now Playing](sendspin.md#full-screen-now-playing) view follows. Pick a speaker in the library and Now Playing, the floating player and every play from the library move to it.

Open it from **Music Library** in [Quick Controls](drawer-menu.md) or [Compass navigation](navigation.md) or from the library button next to the close button on the Now Playing view. Both show once a source is set up. A dashboard button can open it with `ks://music-library` (see [Dashboard Links](dashboard-links.md)), a gesture with the **Open Music Library** action (see [Gestures](gestures.md)) and Home Assistant with the ESPHome **Show Music Library** button (see [ESPHome](esphome.md)). Take the Quick Controls tile out under [Quick Controls items](drawer-menu.md), turn the Now Playing button off under **Settings > Music Library** and control access or per-role UI overrides (**Change music source**, **Change speaker in Music Library** and **Show lists and folders**) on each role under [Users & Roles](users.md).

## Sources

The source picker sits at the top of the sidebar on a tablet, at the top of the rail on a short screen such as the Echo Show 5 and next to the speaker picker on a phone. It lists the sources set up on the device.

| Source | What it lists | Needs |
| --- | --- | --- |
| Music Assistant | Discover, Search, the library's artists, albums, tracks, genres, playlists, radio stations, podcasts and audiobooks plus Browse, which walks each music provider such as Spotify or a music folder. | The server address and an **Admin** token under **Media Player > Music Assistant** (see [Music Assistant](sendspin.md#music-assistant) for what non-admin tokens limit). |
| Home Assistant | The media the picked speaker's integration offers, such as a Sonos speaker's favorites, a Spotify account, Radio Browser and My media. Search shows when the speaker's integration or one of its media sources, such as Radio Browser or My media on Home Assistant 2026.8 and newer, supports it. | A Home Assistant speaker picked as the speaker. The list changes with the speaker. |
| Sonos | My Sonos favorites, Sonos playlists and the music library the speakers index from a shared folder. Lists with nothing in them stay hidden. | A Sonos speaker found or added under **Media Player > Sonos**. |
| A plugin's player | What the plugin offers: Discover, Search and Browse, each when the plugin has it. It plays only on that plugin's own player, so Speakers lists that one player. See [Plugin players](sendspin.md#plugin-players). | A running plugin that offers a library. |

Discover shows the rows Music Assistant's own Discover page shows, in the same order. To hide, show or reorder them, edit the Discover page in Music Assistant and the library follows. Music Assistant saves that layout for each of its users, so the library uses the layout of the user the token belongs to. When Music Assistant recommends nothing, Discover shows what was played recently, your playlists, recently added tracks and radio stations instead. A row that mixes kinds, such as Recently played, says under each entry whether it is a track, an album, an artist or a playlist.

**Browse by genre** comes last on Discover, as on Music Assistant's page, with the eight genres that have the most music in your library. Each genre gets an icon picked from its name. Tap one to open the rows Music Assistant shows for that genre, such as its artists and albums.

**Genres**, under **Tracks** in the library's lists, shows every genre that has music in your library. It sorts like the other lists and shows only when the library has genres with music in them.

Browse shows each music provider with its logo, as Music Assistant does.

Music Assistant can list the same album or track more than once, for example once from a music folder and once from Spotify, with the same name and cover. To tell them apart, turn on **Provider icons** under [Settings](#settings). Each album, artist, track and playlist then shows the logo of the provider it comes from, in the corner of its cover on a tile and at the end of a row. An entry of your library that several providers have shows up to three logos.

The library's lists and the search results of one kind show as tiles. To read them as rows with one entry per line, turn on **List view** under [Settings](#settings).

The sort button next to the title of a Music Assistant list orders it **A to Z**, **Z to A**, **Recently played**, **Recently added** or **Most played**. Each list keeps its own order. On **Artists** the same menu has **Album artists only**, which leaves out artists who only appear on a few tracks, such as the contributors to a compilation. Home Assistant and Sonos lists keep the order the source gives them.

Picture, camera and text-to-speech sources in Home Assistant's media are left out, since a speaker has nothing to play from them.

### Hiding lists and folders

**Show lists and folders** under **Settings > Media Player > Music Library** chooses what the library shows. It opens a list of every source set up on the device, with a box for each of its lists under **Library** and each folder at the top of **Browse**. Clear a box to hide that entry. For example, hide **My media** and **Radio Browser** on a Home Assistant speaker that only plays Spotify, or **Podcasts** and **Audiobooks** in Music Assistant. The row shows how many entries are hidden.

The folders a Home Assistant speaker offers depend on the speaker. The list shows the folders of the speaker the library plays on, or of the first Home Assistant speaker when another source's speaker is picked. A folder hidden for one speaker is hidden for every speaker that offers it.

Hidden entries stay out of the library only. The music picker for alarms and saved picks still lists them, and voice requests can still play from them.

## Speakers

The speaker pill at the top shows where the music plays. Tap it to open **Speakers**:

- **Playing on** names the speaker and its group, with a volume slider for the speaker. In a group, **Group** is the volume of all of it and each speaker has a slider of its own. **Group** is hidden while **Adjust the group volume** is off for a Music Assistant player.
- **Group** opens the list of speakers that can join it. Tick a speaker to add it and clear it to take it out.
- **Move** opens the list of speakers the music can move to. See [Moving music](#moving-music).
- **Other speakers** lists the source's other speakers. Tap one to play there instead. It becomes the player Now Playing follows, the same as picking it under **Media Player > Player**. Music that is already playing stays on the speaker it plays on.

Each source lists only its own speakers, so a speaker is never listed twice. Music Assistant also lists this device's own player while Sendspin is on. The Home Assistant list leaves out the speakers Music Assistant adds to Home Assistant, which are already in the Music Assistant list.

When a play needs a speaker of the source first, such as Home Assistant before any of its speakers is picked, Speakers opens and asks for one.

### Moving music

Picking a speaker under **Other speakers** changes the speaker the kiosk follows and leaves the music where it plays. **Move** does the opposite. It sends the music to another speaker and leaves the kiosk on the speaker it follows.

Tap **Move** on the **Playing on** card, then tap a speaker. The queue continues there from the same point. It keeps playing if it was playing and stays paused if it was paused. A message names the speaker the music moved to. On the Now Playing view, **Move music to** in the [speaker menu](sendspin.md#speaker-groups) opens the same list.

After a move the kiosk still follows the speaker it followed, which has nothing left to play. To see and control the music where it plays now, tap that speaker under **Other speakers**.

A move leaves the followed speaker alone on purpose. A kiosk that follows another speaker is offline in Music Assistant, so a kiosk that plays on its own Sendspin player would stop being a speaker there if a move made it follow the music. For the same reason the list never has this device's own player in it.

**Move** shows while the kiosk follows a Music Assistant player, or plays on its own Sendspin player, with something in the queue. The list leaves out the speakers that already play the music. From an automation, use the [`media_player_move`](esphome.md#media-player-actions) action.

The queue of the speaker the music moves to is replaced by the one that moved. The queue of the speaker it left ends up empty.

Music Assistant carries out the move, so its rules for groups apply:

| Move | What happens |
| --- | --- |
| From a group | The music stops on every speaker of the group. The speakers stay grouped. |
| From a speaker in a group that another speaker leads | The whole group's music moves, not only that speaker's. |
| To a speaker that leads a group | The whole group plays. |
| To a speaker in a group that another speaker leads | The speaker leaves its group and plays alone. To play on the whole group, pick the speaker that leads it. |
| To a group saved in Music Assistant | The group plays on its speakers that are available at that moment. A kiosk that follows another player is offline in Music Assistant, so it does not play along even when it belongs to the group. |

If a move fails, the list stays open and says why. A move is sent once. When the reason is that Music Assistant did not answer, the music may have moved anyway, so check the speakers before trying again.

## Playing music

- Tap an album, playlist, artist or folder to open it. Tap **Play** to replace the queue with it.
- Tap a track in an album or playlist to play the album or playlist from that track.

On Music Assistant, a playlist lists all of its tracks in the playlist's order. New tracks go to the end of a playlist, so the most recent ones are last. To have them first, set **Playlist track order** to **Newest first** under [Settings](#settings). The playlist then lists and plays from its last track to its first, and a tapped track plays on toward the first. The setting applies to every Music Assistant playlist. Shuffle is not affected.
- Tap a radio station, a podcast episode or a track in a list to play it.
- Tap the menu button on a row, or long press a card, for **Play now**, **Play next**, **Add to queue**, **Start radio**, **Go to artist** and **Add to favorites**. Start radio and favorites are Music Assistant only. Start radio keeps playing similar music after the track, album, artist or playlist ends.

On Music Assistant, an artist page lists the artist's albums from every music service the artist is on, such as Spotify. If the artist is in your library, the albums you saved come first and the rest of the discography follows them.

Play next and Add to queue show a message, and its **View** button opens the [queue](#the-queue). A play shows a spinner over the cover you tapped, and the player bar shows it with **Loading…** until the speaker starts it.

The player bar at the bottom works like Music Assistant's. The track and its favorite heart sit on the left. Shuffle, previous, play or pause, next and repeat sit over the seek bar in the middle. The [queue](#the-queue), the volume and the button that opens Now Playing sit on the right. Each control shows only where the player supports it, as on Now Playing. With nothing playing, the bar shows the track the queue would resume from: play starts the queue there, and previous and next move through it. Tap the track to open the Now Playing view over the library, and close Now Playing to come back to the library. On a short screen the seek bar becomes a line along the top of the bar, and the volume button opens Speakers. On a phone the bar keeps the track, play or pause, next and the queue.

## The queue

The queue button on the player bar opens the queue of the speaker the library plays on. On a tablet in landscape it docks to the right of the library. On a tablet in portrait, a short screen or a phone it takes the library's place until you close it. It also opens from **View** on the message after Play next or Add to queue.

- The playing track sits at the top under **Now playing**, and what comes next is listed under **Up next**.
- Drag a track by its handle to move it.
- Swipe a track to the left to remove it.
- Tap a track to play it now, or use its menu for **Play now**, **Play next** and **Remove from queue**.
- **Clear** empties the queue and stops the music, after asking first.

Music Assistant players, this device's own player and Sonos speakers have a queue to manage. A Home Assistant speaker has none, so the queue button does not show for it.

## Playing music by voice

Kiosk Satellite ships a blueprint for an LLM conversation agent (Qwen, Gemma, Gemini, Claude, OpenAI or any other agent that can control Home Assistant) that plays music on the speaker the kiosk you are talking to plays on. The agent understands the request in any language it speaks.

The built-in **Home Assistant** conversation agent does not work for this. It only matches sentences against Home Assistant's own intents and cannot fill in the script's title, artist or speaker. An LLM agent with **Prefer handling commands locally** turned on works fine.

If you set up Music Assistant's own voice support for an LLM agent, delete the script you created from its blueprint or stop exposing it to Assist first. With both exposed the agent has two tools for the same request and picks either one.

> [!NOTE]
> The long-lived token under **Settings, Home Assistant** must belong to a Home Assistant administrator. This applies to every request the script handles, including questions such as "What's playing?". Playing music from the Music Library on the kiosk works with any user's token. The kiosk listens for the script over its own Home Assistant connection. Home Assistant only lets administrators fire and follow the events the script runs on.

1. Import the blueprint:

    [![Open your Home Assistant instance and show the blueprint import dialog with a specific blueprint pre-filled.](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/redirect/blueprint_import/?blueprint_url=https%3A%2F%2Fgithub.com%2Fjxlarrea%2Fkiosk-satellite%2Fblob%2Fmain%2Fblueprints%2Fscript%2Fkiosk_satellite_music.yaml)

2. Create a script from it.
3. Expose the script to Assist under **Settings, Voice assistants, Expose**.

Then ask the kiosk:

| Ask | What happens |
| --- | --- |
| "Play Punisher by Phoebe Bridgers" | Plays on the speaker this kiosk's Now Playing follows, replacing the queue. |
| "Play some jazz" | Plays what the source's search finds first for it, tracks before the rest. |
| "Play Lucy Dacus in the kitchen" | Plays on the Kitchen speaker, which becomes the one Now Playing follows. |
| "Play this album next" or "Add Thumbs to the queue" | Plays after the current track, or at the end of the queue. |
| "Start a radio from Clairo" | Plays and keeps going with similar music. Music Assistant only. |
| "Show me albums by Phoebe Bridgers" or "Open my playlists" | The Music Library opens on the kiosk, on a search or on that list. |
| "What's playing?" | The agent says the track, the artist and the speaker. |
| "Pause", "Skip this song" or "Go back" | Steers the music on the speaker this kiosk follows. |
| "Turn the music up" or "Set the music volume to 30" | Steps the volume by 10, or sets it. |
| "What's next in the queue?" or "Clear the queue" | Reads the playing track and the next ones, or empties the queue. |
| "Which speakers can you play on?" | Lists the speakers of the library's source. |
| "Play my playlist" | Plays the **Personal playlist** set under [Users & Roles](users.md) for the recognized speaker (with [Voice Match](voice-match.md#personal-commands)) or for the active non-Guest profile. |

The kiosk searches the source of the speaker it plays on, so where the music comes from follows the speaker:

- **Music Assistant** searches every music provider it has, so any title, artist, album, playlist or station works.
- A **Home Assistant** speaker can be searched when its integration or one of its shown media sources, such as Radio Browser or My media on Home Assistant 2026.8 and newer, supports search.
- A **Sonos** speaker has no search, so the request has to name one of its favorites.

Music in your library or among your favorites comes before the same name found on a music service, so "play Sola" plays the Sola in your library rather than an artist of that name on Spotify. When a title is both an album and a song, the album, playlist or artist plays and the agent can mention the other. Say "the song" or "the album" to pick one. Music that takes a while to start, such as a whole artist from a service, gets its answer after a few seconds while it keeps starting.

[Realtime conversations](voice-satellite.md#realtime-conversations) play music the same way: with **Tools** on **Home Assistant**, the model sees the exposed script and calls it while the conversation runs.

A request typed into Home Assistant's own chat reaches no kiosk until it names one, as in "play jazz on the kitchen kiosk", which matches the kiosk's device name or ESPHome name.

## Screen sizes

| Screen | Layout |
| --- | --- |
| Tablet | A sidebar with the source, Discover, Search, Browse and the library's lists. Albums show their cover and tracks side by side. |
| Short, such as the Echo Show 5 | A rail with the source and one entry each for Discover, Search, Library and Browse. Library shows its lists as chips. Discover drops the quick tiles at the top. |
| Phone | The source and speaker pickers under the title, tabs along the bottom and the player bar above them. Albums stack the cover over the tracks. |

While the keyboard is up for Search, the player bar and the tabs make room for the results.

## Settings

Under **Settings > Media Player > Music Library**:

| Setting | What it does |
| --- | --- |
| Source | The source the library opens on. **Automatic** starts with the source of the speaker Now Playing follows, else the first one set up. Picking a source in the library changes it too. |
| Playlist track order | The order of the tracks in Music Assistant playlists, in the list and when played. **Playlist order** keeps the playlist's own order and is the default. **Newest first** turns it around, so the tracks added last come first. |
| Show on Now Playing | Adds the library button next to the close button on the Now Playing view. On by default. |
| Close when idle | Returns to the dashboard after no touch for this long when opened outside the Compass layout. Two minutes by default. The screensaver waits while the library is open. In the [Compass](navigation.md) layout, **Return to center** applies instead and the screensaver starts over the library. |
| Show in Quick Controls | Opens [Quick Controls items](drawer-menu.md), where the Music Library entry is turned on or off. On by default. |

The **User Interface** group below them sets how the library looks:

| Setting | What it does |
| --- | --- |
| Text scale | The size of the text in the library, from 50% to 200%. Rows get taller with it, and the menus grow with it but keep their normal size below 100%. The title at the top, the navigation, the pickers and the player bar's track and times grow at a slower rate and keep their normal size below 100%. 100% by default. |
| Square artwork | Shows artists in square tiles, like albums and playlists, instead of circles. Off by default. |
| Provider icons | Shows the logo of the provider each Music Assistant album, artist, track and playlist comes from, such as Spotify or a music folder. Off by default. |
| Grid density | The size of the tiles in the library's grids and rows. **Comfortable** makes them larger and **Compact** fits more in a row. **Standard** by default. |
| List view | Shows the library's lists, such as **Artists** and **Albums**, and the search results of one kind as rows instead of tiles. Discover and the albums on an artist's page keep their tiles. Off by default. |
| Show source selection | Shows the source picker in the library. Turn it off to keep the library on the **Source** set above, so nobody at the kiosk can switch it. The source can still be changed in Settings and in the remote admin. On by default. |
| Show speaker selection pill | Shows the speaker pill at the top of the library, which opens the speaker picker. A play with no speaker picked still asks for one, and on a screen without room for the volume slider the player bar's volume button still opens the picker. On by default. |
| Show volume control | Shows the volume in the player bar and the volume sliders in the speaker picker. Turn it off so nobody can change the volume from the library, such as on a kiosk that children can reach. The device's volume buttons keep working. On a screen without room for the volume slider, the player bar then has no volume button to open the picker, so keep the speaker pill on if people should still pick a speaker. Now Playing has [its own switch](sendspin.md). On by default. |
| Show hidden speakers | Lists the players hidden in Music Assistant under **Other speakers** and **Move** in the speaker picker. Turn it off to leave them out, such as the members of a speaker group you always play as a whole. The speaker you are playing on shows either way, and **Group** always leaves hidden players out. On by default. |

The **Voice Control** group opens the guide to [playing music by voice](#playing-music-by-voice).

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| The agent says it cannot play music or has no music tool | The agent only gets scripts that are exposed to Assist, and importing the blueprint does not create one. Check that a script made from the blueprint exists under **Settings, Automations & scenes, Scripts** in Home Assistant and that it is exposed under **Settings, Voice assistants, Expose**. |
