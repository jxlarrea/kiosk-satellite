# Users & Roles

Navigate to **Settings > Users & Roles** on the device or **Users & Roles** in the remote admin.

Kiosk Satellite works out of the box with a seeded **Admin** profile set as **Default user on this kiosk**, so every feature works right away with no user setup required and no profile-switcher clutter until you edit **Admin** or add household members. Once you add or import users under **Settings > Users & Roles**, each household member gets their own profile, role permissions, optional PIN, personal dashboard, Home Assistant `person` and optional personal access token, personal calendar and to-do list, Music Assistant account and playlist and Ground Control recognition link.

A built-in **Guest** profile is always present at the bottom of **Users** for visitors and locked-down idle kiosks. Opening **Guest** lets you jump to its **Guest** role permissions and configure an optional guest **Personal dashboard**, a restricted **Home Assistant** personal access token for WebView dashboards and a dedicated non-admin **Music Assistant** user or manual token for guest browsing while keeping the main Home Assistant and Music Assistant server tokens on administrative accounts.

For step-by-step household setups covering per-user Music Assistant libraries, per-user dashboards, adaptive Compass layouts, locked Guest wall panels, kids' rooms and Vision Match and Voice Match workflows, see [User Customization](user-customization.md).

## Adding and Importing Users

During first-time setup, the optional **Users** step can import people from Home Assistant right after connecting and set **Default user on this kiosk**. Skip that step to start with the single default **Admin** profile.

Any time after setup, you can rename and customize the initial **Admin** user, create users one by one with **Add user** or bring everyone over at once with **Import from Home Assistant**:

1. Tap **Import from Home Assistant** to read every `person.*` entity on your Home Assistant server.
2. Pick the people to import and review each selected person's **Admin** or **Household** role right in the dialog. Each imported user keeps their Home Assistant `person` entity, user ID and profile photo.
3. If Music Assistant or [Ground Control](ground-control.md) is set up, matching accounts are linked automatically by display name. For each matched Music Assistant user, Kiosk Satellite also creates a personal Music Assistant token automatically when the main Music Assistant token has admin access.
4. When the initial **Admin** profile has not been edited yet, importing from Home Assistant replaces that placeholder automatically, pre-selecting **Admin** from the owner of Kiosk Satellite's Home Assistant access token or Home Assistant administrator accounts (or asking you to choose at least one **Admin** user before importing when no account match is found) and setting **Default user on this kiosk** to that administrator.

Opening a user opens a live auto-saving settings page grouped by feature:

| Section | Field | What it does |
| --- | --- | --- |
| **Profile** | Name | Display name shown in the profile switcher, recognition cards and Home Assistant. |
| | Role | Role assigned to this user. At least one user must keep an administrative role. |
| | Color | Accent color used for avatar initials and indicators when no Home Assistant photo is set. |
| **Security** | Personal PIN | Optional 4 to 8 digit PIN used to switch to this profile and authorize Kiosk Mode or Lockdown Mode actions when the user's role allows them. Stored write-only. |
| | Require PIN when switching manually | Shown once a Personal PIN is set. Asks for this user's PIN before activating their profile by touch. Defaults to on for **Admin** and off for other roles. |
| **Dashboards** | Personal dashboard | Optional Home Assistant view or [native dashboard](native-dashboards.md) shown while this user is active, overriding the kiosk's default dashboard in Compass navigation. |
| **Home Assistant** | Home Assistant person | Links a `person.*` entity for the user's profile picture, `"my"` location commands and avatars on their personal calendar and to-do list. Picking a Home Assistant `person` also links an unlinked Ground Control profile with a matching name automatically. |
| | Use personal access token | Reveals **Home Assistant access token**, an optional long-lived Home Assistant token used for the dashboard WebView session and [realtime conversation](voice-satellite.md#realtime-conversations) MCP tool calls while this user is active or speaking. Stored write-only. When off, the kiosk's main Home Assistant token is used. |
| **Calendar & To-do** | Personal calendar | Calendar used by `"my"` voice commands, focused when opening the [Calendar](calendar.md) view and paired automatically with this user's Home Assistant `person` avatar. |
| | Personal to-do list | To-do list used by `"my"` voice commands, focused when opening the [To-do](todo.md) view and paired automatically with this user's Home Assistant `person` avatar. |
| | Keep personal calendar and to-do list private | Shown once a personal calendar or to-do list is picked. Shows this user's personal calendar and to-do list only while their profile is active. Unassigned calendars and lists stay visible to everyone. |
| **Music Assistant** | Music Assistant user | Shown when Music Assistant is configured. Links a Music Assistant user account and creates a personal token automatically when possible so playback history, favorites and recommendations stay separate. |
| | Personal playlist | Playlist played by `"play my playlist"` voice commands, picked from this user's Music Assistant library. |
| | Use manual access token | Reveals **Music Assistant access token** when you need to paste a personal Music Assistant token manually instead of using automatic token creation. Stored write-only. |
| **Ground Control** | Ground Control person | Shown when [Ground Control](ground-control.md) is enabled. Enrolled Ground Control profile used by [Vision Match](vision-match.md) and [Voice Match](voice-match.md) to recognize this user or **Not linked**. |

## Roles and Permissions

Every user holds one role. Kiosk Satellite ships with four roles and lets you create custom ones:

- **Admin** (built-in, cannot be removed): grants every permission.
- **Household** (editable and removable): grants everyday household features and profile switching without administrative settings access.
- **Restricted** (editable and removable): limits access to dashboards, media, alarms, timers, calendar and to-do, with profile switching off by default.
- **Guest** (built-in, permissions editable except administrative access): used for visitors, when the kiosk returns to idle and whenever [Kiosk Mode](kiosk.md) is locked (including single-user kiosks with no local user profiles, reachable directly from **Settings > Kiosk Mode > Guest permissions**).

Opening a non-admin role leads to a live auto-saving settings page grouped by feature (**Admin** always grants every permission and needs no toggles). Permissions that correspond to an existing feature setting also offer a 3-state override (**Use kiosk setting**, **Allow** or **Not allowed**) so the feature page stays the baseline unless a role overrides it:

| Section | Permission | What it allows |
| --- | --- | --- |
| **General & Security** | **Administrative access** | Open **Settings**, clear the web cache, restart or exit the app and unlock Kiosk Mode settings with this user's PIN (or the kiosk PIN). |
| | **Switch profiles** | Open the profile switcher from menus, Quick Controls, view headers, dashboard cards, gestures or `ks://users` links. |
| | **Disable Lockdown Mode** | Turn off [Lockdown Mode](kiosk.md#lockdown-mode) from menus or with this user's PIN. |
| | **Quick controls** | Use screen, screensaver, Hold Mode, Battery Saver and theme controls in menus and Quick Controls. |
| | **Gestures** | Trigger touch, clap and camera finger [gestures](gestures.md). With [Vision Match](vision-match.md) Face Recognition on, camera finger gestures also run for any recognized user allowed on this kiosk whose role permits gestures. |
| | **At a Glance actions** | Run tap actions on entities in the screensaver's [At a Glance](at-a-glance.md) row. With Face Recognition on, taps also run for any recognized user allowed on this kiosk whose role permits At a Glance actions. |
| **Dashboards** | **Dashboards** | Navigate dashboards and toggle HA Kiosk Mode. |
| | **Home Assistant Kiosk Mode** | 3-state override (**Use kiosk setting**, **Enabled** or **Disabled**) for **Home Assistant > Enable Home Assistant Kiosk Mode**. |
| | **Access other dashboards** | Navigate to dashboards other than this user's personal dashboard, including from a link or a popup link on a native dashboard's card. |
| **Media & Music** | **Media & Music** | Open [Now Playing](sendspin.md) and control media playback. |
| | **Music Library** | Open the [Music Library](music-library.md) view. |
| | **Change music source** | 3-state override for **Music Library > Show source selection**. |
| | **Change speaker in Music Library** | 3-state override for **Music Library > Show speaker selection pill**. |
| | **Show lists and folders** | Overrides **Music Library > Show lists and folders** for this role or uses the kiosk setting. |
| | **Music Assistant** | Open the Music Assistant web interface. |
| | **Change speaker and group on Now Playing** | 3-state override for **Media Player > Show speaker selection pill**. |
| **Calendar & To-do** | **Calendar & To-do** | Open the [Calendar](calendar.md) and [To-do](todo.md) views. |
| | **Add and edit calendar events** | 3-state override for **Calendar > Allow adding and editing events**. |
| | **Delete calendar events** | 3-state override for **Calendar > Allow deleting events**. |
| | **Add and edit to-do items** | 3-state override for **To-do > Allow adding and editing items**. |
| | **Delete to-do items** | 3-state override for **To-do > Allow deleting items**. |
| **Alarms & Timers** | **Alarms & Timers** | Open [Alarms](alarms.md) and [Timers](timers.md) and stop ringing alerts. |
| | **Create, edit and delete alarms** | Create, edit, toggle and delete alarms rather than only viewing and stopping them. |
| **Cameras, Intercom & Apps** | **Camera Streams** | Open [camera views](cameras.md). |
| | **Intercom** | Place and answer [Intercom](intercom.md) calls and broadcasts. |
| | **App Launcher** | Open other Android apps through the [App Launcher](kiosk.md#staying-in-front) or `app://` links, with **Allow all launcher apps** or per-app toggles to restrict which configured launcher apps this role may open. |

Permissions are enforced across Quick Controls, [Compass navigation](navigation.md) (side views that the active role cannot open collapse automatically without leaving blank slots), Kiosk Mode, Lockdown Mode, gestures, At a Glance and [dashboard links](dashboard-links.md).

## Switching Profiles

Tapping the active user opens a full-screen profile switcher showing circular Home Assistant `person` photos (or colored initials), an inline PIN keypad for PIN-protected profiles and a transition curtain that hides WebView and data reloads while switching.

You can open the profile switcher from:

- The Quick Controls header pill and the top-left view header (the Kiosk Satellite mark and view name with a down chevron) on the Music Library, Calendar, To-do, Alarms, Timers, App Launcher and Intercom screens while **Allow manual profile switching** is on.
- A **Profile switcher** card on a [native dashboard](native-dashboards.md#profile-switcher) in **Compact** or **User chips** layout.
- The **Switch user** [gesture action](gestures.md).
- A `ks://users` or `ks://users/<user id or name>` [dashboard link](dashboard-links.md).
- Home Assistant through the **Active user** select entity in [ESPHome](esphome.md).
- **Switch user** at the top of **Overview** and **Users & Roles** in the remote admin.

## What Changes With the Active Profile

Switching profiles stays on the view currently on screen and updates its permissions, visibility and personal data in place. The kiosk only returns to the home dashboard if the new user's role does not allow the open view.

- **Dashboards:** Compass navigation uses the active user's **Personal dashboard** as the home dashboard when one is set, including home-return timers and URL Filter exemptions, swapping the home dashboard in place when it is on screen.
- **Home Assistant WebView session:** When the active user has a **Personal access token**, the Home Assistant WebView swaps cleanly to that user's token so Home Assistant's own sidebar, user-scoped views and `user` conditions match them. Users without a personal token stay on the kiosk's main Home Assistant token.
- **Music Assistant:** The [Music Library](music-library.md) and the Music Assistant web overlay reload in place with the active user's personal Music Assistant token so favorites, playlists and recently played items belong to them.
- **Calendar and To-do:** The [Calendar](calendar.md) and [To-do](todo.md) views focus the active user's personal calendar or list when no live face focus overrides it and immediately hide or reveal any personal calendar or list that has **Keep personal calendar and to-do list private** turned on.
- **Native Dashboards:** Cards, sections and views can show or hide based on **Active user** (`active_user`) and **Active role** (`active_role`) [visibility conditions](native-dashboards.md#visibility), with a **Preview as** selector in the editor.
- **Voice commands:** When [Voice Match](voice-match.md) is off, `"my"` calendar, to-do list, playlist and location commands, voice music requests and [realtime conversation](voice-satellite.md#realtime-conversations) speaker context and MCP tool calls use the active non-Guest user's associations and personal tokens.

## Automatic Switching With Ground Control

With [Ground Control](ground-control.md) connected, the kiosk can switch profiles automatically when someone walks up or speaks:

| Setting | Default | What it does |
| --- | --- | --- |
| **Switch profile with Vision Match** | Disabled | Needs [Vision Match](vision-match.md) Face Recognition. **Switch automatically** activates a recognized user's profile when they arrive at the kiosk and returns to the default user when they leave and the screensaver starts or the idle timeout expires. **Ask on recognition card** shows a tap prompt on the recognition card instead. While someone is actively touching the screen, another face walking past behind them does not take over their session. |
| **Switch to PIN-protected profiles** | off | Allows **Switch automatically** in Vision Match to activate profiles that require a PIN when switching manually. When off, PIN-protected users get the tap prompt instead so they can enter their PIN. |
| **Switch profile with Voice Match** | Disabled | Needs [Voice Match](voice-match.md). **Switch automatically** activates the recognized speaker's profile when they speak a voice command, including on a paired [companion screen](voice-satellite.md#companion-screens) using that screen's own allowed users, PIN rules and idle timeout. Even when this is **Disabled**, a recognized speaker's own voice turn still uses their personal calendar, to-do list, playlist, Music Assistant token and Home Assistant MCP token without changing the profile on screen. |
| **Unlock PIN profiles by voice** | off | Allows Voice Match to switch the screen profile to a PIN-protected user. Keep this off if you do not want a recording or a similar voice to unlock a PIN-protected profile. |

See [Face Recognition Is Not Security](vision-match.md#face-recognition-is-not-security) before allowing face or voice recognition to unlock PIN-protected profiles.

Vision Match and Voice Match permissions across the rest of the app also follow **Users & Roles** rather than separate per-feature people lists:

- **Kiosk Mode > Skip PIN when an admin is recognized:** skips the exit gesture PIN while an allowed user with an **Admin** role is recognized at the kiosk.
- **Lockdown Mode > Disable Lockdown Mode for allowed users:** turns Lockdown Mode off (and skips the Lockdown exit PIN) when an allowed user whose role has **Disable Lockdown Mode** (or **Admin**) is recognized at the kiosk, with **Turn Lockdown Mode back on** relocking 10 seconds after they leave.
- **Screensaver > Face Detection > Detect faces:** chooses between **Anyone** and **Allowed users on this kiosk**, with **Only allowed users dismiss it** locking the screensaver to recognized users allowed on this kiosk.
- **Ground Control > Voice Match > Answer:** chooses between **Anyone** and **Allowed users on this kiosk**.
- **Gestures** and **Screensaver > At a Glance:** evaluated through each role's **Gestures** and **At a Glance actions** toggles, falling back to **Guest** when nobody or an unknown visitor is in view.

## Per-Kiosk Settings

Under **Settings > Users & Roles > Profile Switching on This Kiosk**, each kiosk controls how profiles switch on its own screen:

| Setting | Default | What it does |
| --- | --- | --- |
| **Default user on this kiosk** | Admin | Profile active when the app starts and after **Switch back to default user** elapses. Fresh installs and upgrades start on **Admin** so every feature works right away. Switch a shared hallway, living room or kids' kiosk to **Guest** (or another non-admin user) when you want idle wall use restricted by role permissions. |
| **Allowed users on this kiosk** | All users | Restricts which users appear in the profile switcher and automatic switching on this kiosk. Administrative users and the kiosk's default profile always remain selectable so a kiosk cannot lock out its administrators. |
| **Allow manual profile switching** | on | Shows the active user pill in Quick Controls and the view header switcher across views once users have been customized or added. |
| **Switch back to default user** | 2 minutes | Returns to **Default user on this kiosk** after no touch for the chosen time (1, 2, 5, 10 or 30 minutes or **Never**). |

On a device without a screen, such as an Echo Dot, the remote admin shows **Default user on this kiosk** and **Allowed users on this kiosk**, plus the Voice Match switching options while [Voice Match](voice-match.md) is on. Pick the users there when **Answer** under Voice Match is set to **Allowed users on this kiosk**.

## Home Assistant, Pages, Plugins and Fleets

- **ESPHome:** Once at least one user is configured, [ESPHome](esphome.md) exposes an **Active user** `select` entity (which both reports and switches the active profile) and an **Active role** `text_sensor` entity.
- **JavaScript API:** Pages on Home Assistant and [custom pages](custom-pages.md) can call `window.kioskSatellite.getActiveUser()` and listen for `kiosksatellite:active-user`. See [Active User](js-api.md#active-user).
- **Plugins:** Plugins with `host.read` can call `getActiveUser` and subscribe to `user.state`.
- **Fleet Management:** [Fleet Management](fleet.md) syncs users, roles, PINs, personal tokens, **Allow manual profile switching**, **Switch back to default user** and the Vision Match and Voice Match switching options under the **Users & Roles** category. **Default user on this kiosk** and **Allowed users on this kiosk** stay unique to each kiosk.
