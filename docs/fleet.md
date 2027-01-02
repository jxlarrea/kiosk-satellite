# Fleet Management

In a fleet setup, one kiosk acts as the leader while the others follow. The leader pushes configuration categories to its followers. If devices are running different software versions, the leader pauses the sync until it can bring the entire fleet onto the same release. A kiosk's core identity, including its name, Home Assistant, Music Assistant, ESPHome profiles, and hardware preferences, never syncs; it always stays local.

You can access these controls via **Settings, Fleet Management** on the kiosk, or the **Fleet Management** tab in the remote admin interface. Both devices must have **Remote management** and **Find other kiosks** enabled (located under Settings, Device, Remote Administration). Kiosks use the remote admin to discover and communicate with each other.

Once a kiosk joins, its membership survives missing mDNS advertisements. The leader keeps follower addresses and shares the member directory with followers so they can list the leader and each other in the remote admin switcher and intercom. The directory survives app restarts and updates separately from settings, including when versions differ. Discovery refreshes addresses when available. Saved addresses still need to be reachable from the device opening them. Fleet membership does not provide a network relay.

## Roles

| Role | How to Assign | Limitations |
| --- | --- | --- |
| Leader | Select **Lead this fleet** on the Fleet Management page. | Cannot follow another kiosk. |
| Follower | Accept a leader's invitation on the kiosk screen or in its remote admin. | Limited to one leader; cannot lead. |
| Standalone | The default state. | None. |

It is perfectly fine to have multiple fleets on a single network. A kiosk that needs to share a different set of settings can simply lead its own distinct fleet.

## Adding a Kiosk

1. On the leader device, tap **Add a kiosk** to view discovered devices. If the kiosk is not discovered, choose **Add by IP**, enter its IP address and remote admin port (2324 by default) then tap **Find kiosk**. This option is also available in remote administration and works without mDNS advertisements. The leader verifies the kiosk before you continue. Kiosks already following another leader must leave that fleet first. A kiosk on a different version can join but settings sync waits until its version matches.
2. Select a kiosk, assign it a profile, and tap **Send invitation**.
3. The invitation will overlay on the target kiosk's screen, staying under its Settings, Fleet Management until answered. Tap **Accept** on that device, or in its remote admin under Overview, Needs attention or on its Fleet Management page. No passwords are required.
4. The leader's dashboard will display **Waiting for its OK** until accepted, after which it syncs immediately.

Accepting an invitation grants the leader a token valid only for fleet endpoints, which is honored as long as the kiosk remains in the fleet. Tapping **Leave the fleet** forgets the leader and revokes the token.

To keep each follower's settings, choose the **Updates only** profile before sending its invitation. Entering an IP address does not skip the follower's acceptance step or make an unreachable address accessible. Both kiosks must be able to reach each other's remote admin ports. IPv4 and IPv6 addresses are supported.

## Profiles

Profiles determine exactly what a follower receives. Two ship with the app. The **Default** profile can be customized. The **Updates only** profile syncs nothing: a kiosk on it keeps every setting of its own and only gets updates pushed by the leader, which is the profile for a fleet you only want to keep on one version. It cannot be changed or deleted, but it can be duplicated as a starting point. The leader can create and assign new ones under **Profiles**. You can assign a profile when adding a kiosk or later from the device row's overflow menu. If a device uses a custom profile, its name appears as a tag on the row. 

Each profile has its own settings page where you can manage categories, plugins, credentials, dashboard inclusion, native dashboards and excluded settings. Deleting a custom profile simply reverts its assigned kiosks back to the Default profile. Profile names must be unique to the leader.

A profile consists of:

| Component | Description |
| --- | --- |
| Categories | Checkboxes for each sidebar category, indicating which internal settings are excluded. |
| Plugins | The leader's plugins its kiosks install, with their settings. See [Plugins](#plugins). |
| Credentials | Toggles that allow a kiosk to keep its local Home Assistant user while still sharing the Music Assistant and Immich accounts and the [intercom key](intercom.md). |
| Dashboard | Toggles whether the start page and default dashboard are synced. |
| Native dashboards | Toggles whether the kiosks share every native dashboard. See [Native Dashboards](#native-dashboards). |
| Excluded settings | Specific settings omitted from the sync, with options to re-add them or pick new ones to exclude. |

| Switch | Default | Off Behavior | On Behavior |
| --- | --- | --- | --- |
| Home Assistant token | Off | Kiosk keeps its own (stays as its local user). | Token syncs across fleet. |
| mTLS client certificate | Off | Kiosk keeps its own client certificate. | Leader's client certificate syncs across fleet. |
| Music Assistant token | On | Kiosk keeps its own. | Token syncs across fleet. |
| Immich API key | On | Kiosk keeps its own. | Token syncs across fleet. |
| OpenAI API key | Off | Kiosk keeps its own. | Key syncs across fleet, and each follower validates it on its own. |
| xAI API key | Off | Kiosk keeps its own. | Key syncs across fleet, and each follower validates it on its own. |
| Gemini API key | Off | Kiosk keeps its own. | Key syncs across fleet, and each follower validates it on its own. |
| Vercel AI Gateway API key | Off | Kiosk keeps its own. | Key syncs across fleet, and each follower validates it on its own. |
| MCP server token | Off | Kiosk keeps its own. | Token syncs across fleet. |
| Plugin secrets | Off | Kiosk keeps its own secret plugin settings. | Secret plugin settings sync with their plugins. |
| Include the dashboard | Off | Kiosk keeps its local start page and Compass layout. | Start page and Compass layout sync. |
| Include native dashboards | On | Kiosk keeps its own native dashboards. | Every native dashboard is shared, kept by the leader. |

The realtime keys are off by default because each provider bills per use. A profile saved before they became credentials keeps them on where it syncs Voice Satellite, as they were before. When a follower receives a realtime key or endpoint, it runs the same connection test as **Save & Validate**. The provider becomes a choice for its wake words once that passes, and the provider's row shows the error if it fails.

### Excluded by Default

Settings that scale the UI, control screen brightness, or manage volume often depend on the specific physical panel or room environment. Therefore, every new profile excludes these hardware-specific settings by default. You can manually bring any of these back into a profile if needed.

| Setting | Page |
| --- | --- |
| `browser.render_scale` Render scale | Web Browsing |
| `browser.zoom` Zoom level | Web Browsing |
| `screensaver.website_zoom` Zoom level | Screensaver, Website mode |
| `screensaver.clock_scale` Clock size | Clock screensaver |
| `screensaver.widget_scale` Global widget scaling | Widgets |
| `screensaver.immich_metadata_scale` Text scaling | Immich Media screensaver, Metadata |
| `screensaver.glance_scale` Row scaling | At a Glance |
| `face.preview_scale` Preview scaling | Face Detection |
| `sendspin.player_size` Player size | Floating Player |
| `dashboards.ui_scale` UI scale, `dashboards.text_scale` Text scale | Native Dashboards, User Interface |
| `screen.default_brightness` Default brightness | Screen & Audio |
| `screen.adaptive_min_brightness`, `screen.adaptive_max_brightness`, `screen.adaptive_dark_lux`, `screen.adaptive_bright_lux` (the curve's two middle points travel whenever Minimum brightness does) | Adaptive brightness |
| `screen.adaptive_use_entity` Use Home Assistant entity, `screen.adaptive_light_entity` Light sensor entity | Adaptive brightness |
| `motion.use_entity` Use Home Assistant entity, `motion.entity` Motion sensor entity | Screensaver, Motion Detection |
| `screensaver.brightness_level`, `screensaver.dim_level` | Screensaver |
| `audio.media_volume` Media volume, `audio.assistant_volume` Assistant volume | Screen & Audio |
| `audio.adaptive_volume_assistant` Assistant, `audio.adaptive_volume_media` Media, `audio.adaptive_volume_intercom` Intercom, `audio.adaptive_volume_curve` Volume curve | Adaptive volume |
| `notifications.volume` Notification volume | Notifications |
| `ha.tap_sound_volume` Tap sound volume | Home Assistant, User Interface |
| `voice_chimes.wake_volume`, `voice_chimes.done_volume`, `voice_chimes.error_volume`, `voice_chimes.alert_volume`, `voice_chimes.announce_volume` Chime volumes | Voice Satellite, Chimes and Timers |
| `screensaver.gallery_items` Photo Gallery selection | Photo Gallery screensaver |
| `screensaver.local_folder` Local media folder | Local Media screensaver |
| `screensaver.clock_background` Clock background photo | Clock screensaver |
| `notifications.chime_file` Notification sound | Notifications |
| `launcher.apps` Apps | App Launcher |
| `launcher.display` Open apps in this display, which carries `launcher.app_displays` Display per app | App Launcher |
| `motion.sensitivity`, `motion.fps` | Camera |
| `face.sensitivity` | Face Detection |
| `camera.snapshot_resolution` | Camera |
| `browser.cutout_mode` Display cutout | Screen & Audio |
| `screen.orientation` Screen orientation | Screen & Audio |
| `intercom.volume` Intercom volume | Screen & Audio |
| `intercom.ring_volume` Ring volume | Intercom |
| `intercom.answer_mode` Answer mode, which carries Do not disturb | Intercom |
| `intercom.auto_answer_for` Answer automatically for, `intercom.always_ring_for` Always ring for | Intercom |
| `intercom.hangup_voice` Hang up call by saying | Intercom |
| `voice.mute` Mute, `voice.tts_output` Play sounds on, `voice.tts_output_volume` Announcement volume | Voice Satellite |

## How the Sync Runs

| Detail | How it Works |
| --- | --- |
| When | Syncs trigger when a leader's settings change, a profile changes, a follower reconnects, a follower modifies a synced setting locally, or manually via **Sync now**. |
| What | The full set of synced settings is checked. Followers only apply differing values, preventing unnecessary restarts. |
| Versions | Syncing only occurs between kiosks with matching version names (build numbers are ignored). The leader flags required updates and resumes automatically once matched. |
| Drift | If a synced setting is changed locally on a follower, the leader overwrites it during the next sync (a banner warns of this on the category page). |
| Cadence | Devices are polled every 30 seconds if the Fleet Management menu is open, and every 5 minutes otherwise (or instantly on any change). |
| Offline | Followers whose admin endpoints do not answer are marked **Offline** and retried on later polls. |

Every poll tries known followers at their saved addresses even if mDNS has not heard them. Removing a member updates the directory on reachable followers at the next poll. A follower clears its saved directory when it leaves. Older releases keep their discovery behavior until upgraded.

## Plugins

A profile's **Plugins** row picks which of the leader's plugins its kiosks get. Each follower on the profile installs the package the leader runs, then takes its settings, whether it is enabled and where its actions show in [Quick Controls](drawer-menu.md) and in Home Assistant. The leader sends the package itself over the local network, so followers get exactly the bytes the leader installed and never download it again. When the leader updates, reinstalls or removes a plugin, its followers do the same at the next sync.

Secret plugin settings, such as a token, travel only when the profile includes **Plugin secrets** under Credentials. Otherwise each follower keeps its own.

To keep an individual setting local on each kiosk, such as a layout scale or room entity, add it under **Excluded settings** on the profile. Followers keep their own value for excluded plugin settings across syncs and plugin updates or use the plugin's default until changed locally.

| Detail | How it Works |
| --- | --- |
| Enable Plugins | Stays per kiosk. A follower with it off installs and configures the plugins but runs them only once it is switched on. |
| Removal | When a plugin leaves the profile or the leader, a follower removes it only if the fleet installed it. A plugin the kiosk had before stays with its last settings. |
| Local changes | A change to a synced plugin on a follower is replaced at the next sync, and a banner on its Plugin Manager page says so. Its update check is off there, since the leader keeps it up to date. |
| Failures | A package a follower cannot install, for example one that needs a newer Android version or a screen the follower does not have, shows on its row on the leader with the reason. The leader tries again when the plugin changes or with **Sync now**. |
| Earlier installs | The leader keeps a copy of each package it installs. A repository plugin installed on an earlier version is fetched again from its GitHub release and checked against the SHA-256 it was installed with. A plugin installed from a ZIP on an earlier version has to be installed again on the leader before it can sync. |

A plugin that uses Shizuku asks for its permission on each kiosk. Runtime chart data, history and plugin entity declarations and readings are never synchronized. Plugin entity exclusions, a plugin screensaver picked as the screensaver mode and gestures assigned to plugin actions stay local. A fleet token cannot call plugin management commands.

## Native Dashboards

With **Include native dashboards** on, which is the default, the kiosks of a profile share every native dashboard. The leader holds the master copy and pushes the whole set to each follower on the profile. A dashboard can be created, edited, renamed, duplicated or deleted on any kiosk of the fleet or in its remote admin, and the change reaches every member at once. The skin, background and touch feedback under **Settings > Native Dashboards** travel with the **Native Dashboards** settings category.

| Detail | How it Works |
| --- | --- |
| Changes on a follower | Go to the leader first. The follower keeps a change once the leader has stored it, and the leader sends it to every member. |
| Leader not reachable | Fleet dashboards cannot be changed. Edit mode does not open, and an edit already open keeps its changes until **Done** can save them. Nothing is queued. |
| Changed elsewhere | Each change names the version of the dashboard it was made on. One made on an older version, because the dashboard changed on another kiosk meanwhile, is refused and not saved. |
| Joining | The dashboards a kiosk already had join the fleet and appear on every member. One on a path the fleet already uses moves to a free path. |
| Leaving | A kiosk that leaves the fleet, or whose profile turns **Include native dashboards** off, keeps every dashboard as its own and edits it locally. |
| Different per kiosk | Every kiosk shows the same cards. To show another entity on each kiosk, turn on [Per kiosk](native-dashboards.md#per-kiosk-entities) beside a card's **Entity**. For a card that should differ in more than its entity, add a copy for each kiosk and set each copy's **Visibility** to the **Kiosk** it belongs to. |
| Camera cards | A Camera card that plays one of the kiosk's own cameras finds the same camera on every kiosk by its Home Assistant entity, Go2RTC stream or WHEP URL, even where the camera has another name. A kiosk without that camera shows the card with no picture. |
| Discard in the remote editor | **Discard** puts back the dashboard as it was when the editor opened. If someone changed the dashboard elsewhere during that session, **Discard** is not available, since it would undo their change too. |
| Editing size | The remote editor opens a dashboard at the screen size of the kiosk it was made on, **Created on** in its Viewport menu. |

## Updates

Using **Update the fleet** prioritizes installations on followers first, updating the leader last so it stays online to manage the process. If a kiosk has a pinned screen, it will prompt for the update directly on its display. **Keep followers on this version** automatically handles updates if a follower falls behind the leader's current release. If the follower has not found that release yet, the leader tells it to check right away, whatever its [check schedule](updates.md#check-schedule) is. A check that does not find the release and an install that fails are tried again after 15 minutes, then after a longer wait each time, up to 12 hours. If an install waits for confirmation on the follower's screen or is cancelled there, the leader does not ask again for that release until it restarts or the setting is turned off and on. The leader's log says why a follower is still behind.

## Restoring the Leader

A configuration export from the leader carries the fleet: **Lead this fleet**, the profiles, the followers and the id the followers know the leader by. To move the leader to a new device or bring it back after a factory reset, import the export and pick **Replace "device name"**. The restored leader takes over the old one's id and its followers keep syncing without new invitations. Turn off or reset the old leader first, since two kiosks with the same id confuse the followers. **Set up as new device** leaves the fleet out, so a kiosk cloned from the leader's export does not take over its followers.

Exports from older versions do not carry the leader's id. If the followers stop syncing after restoring one on a new or reset device, invite them again.

## Fleet Management with Ground Control

If you run [Ground Control](ground-control.md), navigate to **Settings > Ground Control > Fleet Management** to turn on **Enable Fleet Management**. Two independent features are available on that page:

| Setting | Default | What it does |
| --- | --- | --- |
| Enable Fleet Management | off | Enables Ground Control Fleet Management on this kiosk. Needs Ground Control. |
| **Settings Sync** | | |
| Enable Settings Sync | on | Routes fleet syncing, profiles, plugins, custom wake word models and Native Dashboards through Ground Control so followers keep syncing and editing Native Dashboards even when the leader kiosk is offline. |
| **Automatic Backups** | | |
| Enable Automatic Backups | on | Allows Ground Control to back up this kiosk's full configuration (including credentials and Native Dashboards) on the schedule configured in Ground Control under **Settings > Backups**. Works for leaders, followers and standalone kiosks. |

With **Enable Settings Sync** on across a fleet, one kiosk still has **Lead this fleet** turned on under **Settings > Fleet Management** and pushes changes to its followers. You can run multiple independent fleets through the same Ground Control server, for example one fleet for wall tablets and another fleet with different settings for headless speakers. Ground Control keeps the latest vault copy for each fleet on your server so followers continue syncing and saving Native Dashboard changes while their leader kiosk is powered off or unreachable. If a leader kiosk is replaced or no longer available, open **Settings > Fleet** in the Ground Control app and choose **Change leader** in the fleet's menu to pick another connected kiosk. Ground Control transfers that fleet's saved state to the new leader without re-inviting followers and automatically steps the previous leader down if it reconnects later.

With **Enable Fleet Management** on, **Settings > Fleet Management** also shows a **Ground Control Fleet Sync** section right below **Lead this fleet** displaying live **Settings Sync** and **Automatic Backups** status (including the most recent backup time) and linking directly to **Settings > Ground Control > Fleet Management**.

Kiosks that do not use Ground Control continue using standard peer-to-peer Fleet Management without any changes.

## Never Synced

Certain settings remain unique to each kiosk regardless of the profile configuration. Followers will automatically drop these settings even if a leader attempts to send them.

| Group | Keys |
| --- | --- |
| Identity | `device.name`, `device.hostname`, `esphome.node_name`, `esphome.mac_override`, `esphome.real_mac`, `btproxy.key`, `sendspin.client_id`, `sendspin.identity_state`, `sendspin.require_pairing`, `sendspin.local_player_name`, `airplay.name` |
| iBeacon | `ibeacon.uuid`, `ibeacon.major`, `ibeacon.minor`, `ibeacon.measured_power` |
| Shizuku | `shizuku.install_updates` |
| Interface language | `ui.language` |
| Remote admin & fleet | `remote.enabled`, `remote.port`, `remote.tls`, `remote.password`, `remote.fleet_discovery`, `remote.admin_url`, `remote.prefer_vpn`, `fleet.*` |
| Battery Saver Mode | `battery_saver.enabled`, `battery_saver.disable_when_plugged`, `battery_saver.plugged_min_level`, `battery_saver.multicast_lock`, `battery_saver.wifi_lock`, `battery_saver.cpu_lock`, `battery_saver.audio_lock`, `battery_saver.bluetooth_scan`, `battery_saver.bluetooth_beacon`, `battery_saver.location`, `battery_saver.webview`, `battery_saver.camera`, `battery_saver.esphome` |
| Intercom encryption, hang up button, call buttons and camera on auto answer | `intercom.tls`, `intercom.hangup_key`, `intercom.hangup_key_ringing`, `intercom.call_buttons`, `intercom.auto_answer_camera` |
| Alarms | `alarms.list`, `alarms.runtime` |
| Shared timers | `voice.timers_share_with` |
| Calendar | `calendar.hidden`, `calendar.todo_open`, `calendar.week_panel_open` |
| To-do | `todo.hidden`, `todo.sort`, `todo.show_completed`, `todo.last_list` |
| Users & Roles | `users.default_profile`, `users.allowed_profiles` |
| Hold mode and Lockdown Mode | `ha.hold_mode`, `lockdown.enabled` |
| Flashlight | `camera.flashlight` |
| Face light | `screensaver.face_light`, `screensaver.face_light_source`, `screensaver.face_light_brightness`, `screensaver.face_light_fade` |
| Hardware picks | `camera.device`, `camera.rotation`, `camera.scan_screen_light`, `camera.rtsp.tls`, `camera.rtsp.resolution`, `camera.rtsp.analysis`, `motion.camera`, `audio.mic_device`, `audio.speaker_device`, `audio.mic_channel`, `audio.mic_capture_mode`, `audio.software_echo_cancellation`, `audio.echo_cancellation_method`, `audio.mic_noise_suppression`, `audio.mic_gain_db`, `audio.mic_capture_format`, `audio.equalizer_enabled`, `audio.equalizer_bass`, `audio.equalizer_low_mid`, `audio.equalizer_mid`, `audio.equalizer_high_mid`, `audio.equalizer_treble`, `audio.equalizer_preamp`, `render.disable_impeller`, `render.legacy_webview`, `render.hybrid_plugin_overlays`, `ui.scale`, `screen.ambient_display` |
| Followed player | `sendspin.player`, `sendspin.player_source`, `sendspin.player_name`, `sendspin.handoff`, `sendspin.speaker_pill_players`, `sendspin.kept_for` |
| Weather preview | `screensaver.weather_preview`, `screensaver.weather_preview_condition`, `screensaver.weather_preview_period` |
| Celestial view and last GPS position | `screensaver.celestial_view`, `screensaver.celestial_last_gps` |
| Voice Satellite chimes | `voice_chimes.wake`, `voice_chimes.done`, `voice_chimes.error`, `voice_chimes.alert`, `voice_chimes.announce` |
| Diagnostics | `wake_word.diagnostics` |
| Wake word arbitration offset | `voice.wake_arbitration_offset_db` |
| Wake word fine-tune | `voice.wake_word_fine_tune` |
| Stop word fine-tune | `voice.stop_word_fine_tune` |
| Realtime talk over sensitivity | `voice.realtime_talk_over_sensitivity` |
| Wake words this kiosk listens for | `voice.wake_words`, `voice.pending_selects` |
| Companion screens | `voice.companion_mode`, `voice.companion_of`, `voice.companion_invite`, `voice.companion_screens` |
| Local state | `voice.timer_position`, `voice.dock_position`, `voice.realtime_openai_validated`, `voice.realtime_xai_validated`, `voice.realtime_gemini_validated`, `voice.realtime_vercel_validated`, `screensaver.saved_brightness`, `screensaver.immich_validated`, `sendspin.player_active`, `sendspin.player_pos`, `sendspin.sonos_hosts`, `ground_control.last_backup_at` |

Plugins sync only through a profile's **Plugins** row (see [Plugins](#plugins)). Plugin entity exclusions stay local even when ordinary ESPHome exclusions are synced, and the **Enable Plugins** master switch stays on each kiosk.

Gestures assigned to plugin actions also stay local, even when the profile includes Gestures. The leader omits them from its payload and the follower ignores any received plugin actions while preserving its own. A local plugin gesture takes precedence if an incoming ordinary gesture has the same ID. Adding, editing or removing a local plugin gesture does not mark the follower out of sync. Other gesture mappings still follow the profile.

The Voice Satellite selects Home Assistant keeps for each kiosk travel with the Voice Satellite category: Assistant 1 and 2, Wake word 1 and 2 and Finished speaking detection. A follower sets its own selects in Home Assistant to the leader's picks, so Home Assistant configures it the same way it would for a pick made by hand. A follower keeps its own pick when Home Assistant does not offer the leader's, for example a model the follower lacks. The `voice.wake_words` setting in the table above is the kiosk's copy of what Home Assistant set, so it never travels on its own.

The Alarms category carries the alarm defaults (the volume, the tone, the stop word action and the snooze, Silence after and sunrise lengths). The [alarms](alarms.md) themselves and a ring or snooze in progress stay on each kiosk.

The Calendar category carries the [calendars](calendar.md) with their names and colors along with the Display, To-do, Editing and Kiosk settings. User calendar links sync under Users & Roles. The calendars hidden with their chips and whether the to-do lists are open beside the calendar stay on each kiosk.

The To-do category carries the [to-do lists](todo.md) with their order, names, colors, icons and switches along with the Display, Editing and Kiosk settings. User list links sync under Users & Roles. The lists hidden with **Hide on this kiosk**, the sort order, **Show completed** and the list that was open last stay on each kiosk.

The Users & Roles category carries the [users and roles](users.md) directory, custom and edited roles, Guest overrides, personal PINs, personal Home Assistant and Music Assistant tokens, **Allow manual profile switching**, **Switch back to default user** and the Vision Match and Voice Match profile switching settings. **Default user on this kiosk** and **Allowed users on this kiosk** stay on each kiosk.

The Timers category carries the [timer settings](timers.md#timer-settings): Enable timers, Show timers as, the pill settings, what a finished timer does, Share timers and Show shared timers. The kiosks picked in Share with and the timer sound stay on each kiosk. These settings used to sync with Voice Satellite, so add Timers to a profile that should keep pushing them.

The Ground Control category carries **Enable Ground Control** and the address. The [Voice Match](voice-match.md) settings travel with Voice Satellite, so sync both when Voice Match is on. Each follower still signs in to [Ground Control](ground-control.md) on its own, so approve it on the Kiosks page of the Ground Control app.

The Navigation category carries the [Compass](navigation.md) layout and its options. A camera view in the layout only shows on a follower that has it, so sync Camera Streams too if the layout holds one.

Custom wake word models are the exception: a leader passes its models to every follower whose profile syncs Voice Satellite, and those followers mirror the leader's set. See [Custom Wake Word Models](custom-wake-words.md).

Files referenced by settings (like notification chimes, alarm tones, gallery photos or local media folders) do not sync. Only their file paths travel. If a follower lacks the corresponding file, it defaults back just as it would for a missing local file. The Voice Satellite selection lives on the page itself and also stays strictly local to the kiosk.

## Remote API

| Endpoint | Method | Token | Description |
| --- | --- | --- | --- |
| `/api/fleet/identity` | GET | none | `{id, name, version, leader, follows}`: Identifies the kiosk to other devices. |
| `/api/fleet/invite` | POST | none | `{invite, leader: {id, name, version, port}}`. Verifies the source kiosk, then displays the invite on-screen. Rate limited. |
| `/api/fleet/invite/<nonce>` | GET | none | `{status}`: Returns `pending`, `accepted` (includes `token` once), `declined`, or `unknown`. |
| `/api/fleet/status` | GET | fleet | Returns the version, applied revision, local changes to synced settings and plugins, the installed plugin packages by SHA-256, the synced plugins that failed, and update status. |
| `/api/fleet/plugins?sha256=` | PUT | fleet | The raw plugin ZIP. Held until the next `/api/fleet/apply` installs it, and refused when its SHA-256 differs. |
| `/api/fleet/apply` | POST | fleet | `{revision, version, settings, plugins, dashboards, dashboardToken}`. Held in queue if versions differ. Without `dashboards` the profile does not share native dashboards. |
| `/api/fleet/leave` | POST | fleet | Notifies the kiosk that the leader removed it from the fleet. |
| `/api/fleet/roster` | POST | fleet | `{devices: [{id, name, version, address, port}]}`: Replaces the saved member directory independently of settings sync. Contains no fleet tokens. |
| `/api/fleet/dashboards` | GET | member | Answers when the leader takes this follower's native dashboard changes. |
| `/api/fleet/dashboards` | POST | member | `{doc, base}`: A follower's change to a native dashboard, made on revision `base` of the leader's copy (null for a new one). Answers `{doc}` as stored, or `fleet_changed` when `base` is not the leader's revision. |
| `/api/fleet/dashboards/delete` | POST | member | `{id, base}`: A follower's delete of a native dashboard. |
| `/api/fleet/export` | GET | admin | Backs up the whole fleet in one file: `{kind, version, exportedAt, devices: [{id, name, self, config}]}`. Each `config` is that kiosk's `/api/config/export`, secrets included. A follower that does not answer carries `error` in place of `config`. Restore a kiosk by posting its `config` to that kiosk's `/api/config/import`. |

The status response includes `rosterRevision` on releases that support the directory. The leader sends a roster only when that revision differs from its current member list.

For manual invitations, call `fleetLookup` with `{address, port}` to verify the target. It returns the kiosk identity and normalized endpoint without saving a member. Pass its `id`, `address` and `port` to `fleetInvite` with the chosen `profile`. The leader verifies the identity again before sending the invitation. Omitting `address` keeps the discovered or saved address path.

A member token is the one a leader sends with each push that carries native dashboards. It opens only the leader's `/api/fleet/dashboards` endpoints, for the follower it names, while that follower is in the fleet on a profile that shares native dashboards.

A fleet token also grants access to `getUpdateStatus`, `checkUpdateNow`, `installUpdate` and `installUploadedApk` under `/api/commands/`, to `POST /api/update/upload` and to `GET /api/config/export` for the fleet export, but nothing else. Both pages utilize commands like: `fleetStatus`, `fleetCandidates`, `fleetInvite`, `fleetSetProfile`, `fleetDeleteProfile`, `fleetAssignProfile`, `fleetSyncable`, `fleetRemove`, `fleetSyncNow`, `fleetUpdate`, `fleetInstallUploaded`, `fleetExport`, `fleetAccept`, `fleetDecline` and `fleetLeave`. A fleet token cannot run `fleetAccept` or `fleetDecline`, only an admin session can. The WebSocket broadcast includes a `fleetsync` event upon any change.

## Encrypted kiosk connections

Enable **Use HTTPS** under **Device > Remote Administration** on each kiosk you want to encrypt. Existing HTTP kiosks can stay in the same fleet. Discovery and saved fleet directories carry the protocol for each member.

Fleet and intercom connections accept the device's self-signed certificate automatically. There is no certificate pairing or trust list to maintain. These connections encrypt traffic without verifying the peer certificate. Existing fleet tokens and intercom keys still control access. Home Assistant connections and external downloads keep their existing certificate checks.

Renewing, replacing or importing a server certificate does not require updating other kiosks. Server TLS preferences and server private keys stay on each device. Outbound mTLS client certificates stay local unless a profile turns on **mTLS client certificate** under Credentials.

See [TLS and mTLS](tls.md) for independent admin, camera, intercom and outbound mTLS settings.
