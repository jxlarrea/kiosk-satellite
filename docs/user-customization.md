# User Customization

Kiosk Satellite lets a shared wall panel or a fleet of room displays adapt to whoever is using it. By combining [Users & Roles](users.md) with [Compass navigation](navigation.md), [Kiosk Mode](kiosk.md) and [Ground Control](ground-control.md), one kiosk can give each person in the home their own dashboard, Music Assistant library, private calendar and to-do list, allowed Compass views and voice assistant context while keeping visitors and kids inside clear boundaries.

This guide walks through how those building blocks fit together and gives step-by-step recipes for common household setups.

## How the Pieces Fit Together

Five parts work together to customize a kiosk per person:

- **Users (`Settings > Users & Roles > Users`):** Each profile holds a person's display name, role, color, optional Personal PIN, personal dashboard, Home Assistant `person` entity and optional personal access token, personal calendar and to-do list, Music Assistant account and playlist and Ground Control link. A built-in **Guest** profile at the bottom of the list covers visitors and locked idle kiosks, with its own optional dashboard and Home Assistant or Music Assistant token overrides.
- **Roles and permissions (`Settings > Users & Roles > Roles`):** Roles control what someone can open or change on the everyday kiosk interface outside **Settings**. Anyone who can open **Settings** on the device is treated as an administrator, so **Admin** grants everything and has no permission switches. Non-admin roles (**Household**, **Restricted**, **Guest** and any custom roles you add) decide which views, Quick Controls tiles, speaker pickers, calendar and to-do edit actions, alarms, cameras, Intercom controls, launcher apps, gestures and At a Glance tap actions are available.
- **Per-kiosk profile rules (`Profile Switching on This Kiosk`):** Each kiosk picks its own **Default user on this kiosk**, **Allowed users on this kiosk**, **Allow manual profile switching** and **Switch back to default user** timeout. An office display can rest on an admin profile all day while a hallway panel rests on **Guest** and a bedroom display only offers one child's profile.
- **Face recognition ([Vision Match](vision-match.md)):** Identifies who is looking at the screen through Ground Control. Depending on your settings, a recognized face can switch the active profile automatically, offer a one-tap switch prompt on the recognition card, focus that person's calendar or to-do list, allow finger gestures and At a Glance tap actions, skip the Kiosk Mode PIN for an admin or lift Lockdown Mode for allowed users.
- **Speaker detection ([Voice Match](voice-match.md)):** Identifies who said the wake word through Ground Control. Personal `"my"` commands (calendar, to-do list, playlist and location), voice music searches and [realtime conversation](voice-satellite.md#realtime-conversations) MCP tool calls run as the recognized speaker even when someone else's profile is active on screen. An optional toggle can switch the screen profile to the speaker as well.

> [!TIP]
> Fresh installs and upgrades start with a single **Admin** user set as **Default user on this kiosk**, so every feature works right away with no profile switcher clutter on screen. Profile switching UI appears automatically as soon as you customize **Admin** or add household users.

## Different Music Library Content Per User

When several people share Music Assistant, each person usually wants their own favorites, playlists, playback history and Discover recommendations in the [Music Library](music-library.md), while visitors or an idle wall panel should browse a neutral set of household playlists instead of an administrator's personal account.

Avoid putting a non-admin guest token in **Settings > Media Player > Music Assistant > Auth token**. Kiosk Satellite uses that main server token to list Music Assistant users, create per-user tokens automatically and keep Sendspin player discovery unrestricted (see [Music Assistant token roles](sendspin.md#music-assistant)). Keep the main server token on an **Admin** account and assign personal accounts per user, including **Guest**:

1. In Music Assistant under **Settings > Users**, make sure each household member has their own user account. Create one additional account with the **User** role (for example `Household` or `Guest`) for shared visitor browsing and limit its music providers or library items if needed. Avoid Music Assistant's built-in read-only Guest role if visitors should be able to start playback or add songs to the queue.
2. In Kiosk Satellite, open **Settings > Media Player > Music Assistant** and enter your server address and an **Admin** long-lived token.
3. Open **Settings > Users & Roles**, tap each household member and pick their account under **Music Assistant > Music Assistant user**. Kiosk Satellite mints and stores a personal token for that account automatically. Then pick their **Personal playlist** for `"play my playlist"` voice commands.
4. At the bottom of **Users**, tap **Guest** and set **Music Assistant > Music Assistant user** to the shared non-admin Music Assistant account you created in step 1 (or turn on **Use manual access token** to paste a token yourself).
5. Open **Guest** (and any other non-admin roles) under **Roles** and expand **Media & Music**:
   - Keep **Media & Music** and **Music Library** on so visitors can browse and play music.
   - Turn off **Music Assistant** if you do not want visitors opening the full Music Assistant web interface from Quick Controls.

With this setup, switching between household profiles reloads the Music Library (and the Music Assistant web overlay if open) in place with each person's playlists, favorites and Discover rows. Asking `"play my playlist"` plays the active speaker's personal playlist with Voice Match or the active user's playlist without it. When the kiosk returns to **Guest**, the library switches back to the shared household catalog.

## Different Dashboards Per User

Kiosk Satellite supports three ways to tailor dashboards per person. You can use one approach on its own or combine them.

### Separate Personal Dashboards

Give each person their own Home Assistant view or [native dashboard](native-dashboards.md) as the home view in Compass navigation:

1. Open **Settings > Users & Roles** and tap a user (or **Guest**).
2. Under **Dashboards > Personal dashboard**, pick a native dashboard (such as `ks://dashboard/ana`) or a Home Assistant dashboard view (such as `lovelace-ana/home`). Users with no personal dashboard fall back to the kiosk's default dashboard.
3. To keep a user on their own dashboard alone, open their role under **Roles**, expand **Dashboards** and turn off **Access other dashboards**.

When the active profile changes while the home dashboard is on screen, Kiosk Satellite swaps to the new user's personal dashboard in place behind the profile switcher transition curtain, updates home-return timers and exempts that dashboard path from the URL Filter if enabled.

### One Shared Native Dashboard With Per-User Cards and Views

If most room controls are shared and only a few cards or views should change per person, build a single [native dashboard](native-dashboards.md) instead of maintaining separate copies:

1. Open the native dashboard editor on the kiosk or in the remote admin.
2. On any card, section or view, open **Visibility** and add an **Active user** condition (for example showing a personal calendar card, commute time or office desk controls only when `Ana` is active) or an **Active role** condition (for example showing server, network or lock cards only when `Admin` is active).
3. Add a **Profile switcher** card under **Controls** in **Compact** mode (active user avatar and name) or **User chips** mode (one-tap chips for every user allowed on that kiosk).
4. Use **Preview as** in the editor toolbar to test how the dashboard looks for each user and for **Guest** without switching the live kiosk.

### Per-User Home Assistant Tokens and HA Kiosk Mode

By default, Home Assistant WebView dashboards use the kiosk's main long-lived token from **Settings > Home Assistant**. Keep that main token on a Home Assistant administrator account so voice blueprints, conversation log results and setup discovery keep full access, then override WebView sessions only where needed:

- **Per-user Home Assistant sessions:** Open a user under **Settings > Users & Roles**, turn on **Home Assistant > Use personal access token** and paste a long-lived token created from that person's Home Assistant profile. When they become active, the WebView swaps to their Home Assistant login so Home Assistant's own `user` visibility conditions, sidebar panels and action permissions match them. [Realtime conversations](voice-satellite.md#realtime-conversations) also run Home Assistant MCP tool calls with that user's token when they speak.
- **Restricted Guest WebView token:** Open **Users > Guest**, turn on **Use personal access token** and paste a long-lived token from a non-admin Home Assistant user. Visitors browsing a Home Assistant WebView dashboard then run with non-admin Home Assistant permissions while Kiosk Satellite's background connection stays on the main admin token.
- **Per-role Home Assistant Kiosk Mode:** Under **Roles > Dashboards > Home Assistant Kiosk Mode**, set **Household**, **Restricted** or **Guest** to **Enabled** so Home Assistant's top header and sidebar stay hidden for them, while **Admin** users keep full sidebar and header access (or set a role to **Disabled** while the kiosk default is on).
- **Custom web pages:** Pages hosted on Home Assistant and [custom pages](custom-pages.md) can also adapt their own UI using `window.kioskSatellite.getActiveUser()` and the `kiosksatellite:active-user` event (see [Active User](js-api.md#active-user)).

## Different Compass Views Per User

In [Compass navigation](navigation.md), you only need to design the cross layout once under **Settings > Navigation**. Each user's role automatically filters which side views are reachable and collapses disallowed views inward so nobody ever swipes across blank slots.

For example, suppose you place these views around your center dashboard:

- **Left:** Quick Controls, then App Launcher
- **Right:** Music Library, then Camera View
- **Up:** Calendar, then To-do
- **Down:** Timers, then Intercom

With that single layout, each role gets a tailored set of views automatically:

| Role | Permissions enabled | What swiping reaches |
| --- | --- | --- |
| **Admin** | All permissions | Every view on all four sides, including full Quick Controls and **Settings**. |
| **Household** | Dashboards, Quick controls, Media & Music, Music Library, Calendar & To-do, Alarms & Timers, Camera Streams, Intercom and App Launcher | Every household view, with Quick Controls hiding **Settings**, **Clear web cache**, **Restart Device** and **Exit Application**. |
| **Kids** (custom) | Dashboards, Media & Music, Music Library, Calendar & To-do, Alarms & Timers and whitelisted App Launcher apps (Camera Streams, Intercom and Quick controls off) | Left goes straight to App Launcher (with only approved kids' apps), Right stops at Music Library (Camera View collapses out), Up reaches Calendar and To-do and Down stops at Timers (Intercom collapses out). |
| **Guest** (locked wall panel) | Dashboards, Media & Music and Alarms & Timers (with **Allow Quick Controls while locked** on) | Left opens a restricted Quick Controls view (with a locked **Settings** card for admin PIN unlock), Right has no views unless **Music Library** is enabled on **Guest**, Up collapses out and Down stops at Timers. |

Whenever the active user or light and dark theme changes, Kiosk Satellite clears cached Compass swipe snapshots automatically so animations never flash a previous user's view. If someone switches profiles while viewing a screen that the new user's role permits (such as Music Library or Calendar), the kiosk stays on that view and updates its content in place. If the new user's role does not permit that view, the kiosk returns smoothly to the home dashboard.

## Kiosk Mode Wall Panels and Guest Permissions

On a hallway, entryway or living room wall panel, you often want the device locked into Kiosk Satellite at all times so passersby and visitors only see safe controls, while household members can sign in when needed and administrators can unlock **Settings** at the screen.

1. Under **Settings > Users & Roles > Profile Switching on This Kiosk**:
   - Set **Default user on this kiosk** to **Guest**.
   - Set **Switch back to default user** to `1 minute` or `2 minutes` so the panel always returns to **Guest** after someone walks away.
2. Under **Settings > Users & Roles > Users**:
   - Open your **Admin** user, set a **Personal PIN** and leave **Require PIN when switching manually** on.
   - Give other household members their own profiles (with optional PINs if you want to prevent visitors from tapping into their profiles).
3. Under **Settings > Kiosk Mode**:
   - Turn on **Enable kiosk mode**, choose a **Kiosk exit gesture** and set a **Kiosk mode PIN** (both the kiosk PIN and any **Admin** user's **Personal PIN** can unlock Settings).
   - Turn on **Disable status bar**, **Disable home button** (or set Kiosk Satellite as the [Home Launcher](home-launcher.md)) and any hardware button blocks you want.
   - Turn on **Allow Quick Controls while locked** if you want a filtered Quick Controls view reachable on the left of Compass while locked.
   - Tap **Guest permissions** right below it to choose what **Guest** can do at the idle panel. For a strict entryway display, turn off **Camera Streams**, **Intercom**, **App Launcher**, **At a Glance actions** and **Music Assistant**, leaving only **Dashboards** (or a dedicated **Guest** personal dashboard). If visitors should be able to pick their own household profile from the screen, keep **Switch profiles** on for **Guest**. Turn **Switch profiles** off on **Guest** if profiles should only switch via face recognition, Home Assistant automations or admin unlock.

### Skipping the PIN or Lifting Lockdown Mode by Face

If [Vision Match](vision-match.md) Face Recognition is running on Ground Control, you can remove friction for trusted family members without weakening **Guest** restrictions:

- **Fast admin access:** Turn on **Settings > Kiosk Mode > Skip PIN when an admin is recognized**. Performing the exit gesture while an allowed **Admin** user is looking at the camera opens **Settings** immediately without typing the PIN. Everyone else still gets the PIN keypad.
- **Auto-unlocking Lockdown Mode:** If you turn on [Lockdown Mode](kiosk.md#lockdown-mode) to freeze the touch screen when toddlers or guests are around, enable **Disable Lockdown Mode** on **Household** under **Roles**, then turn on **Disable Lockdown Mode for allowed users** and **Turn Lockdown Mode back on** on the **Lockdown Mode** settings page. The touch shield drops automatically when an allowed parent or admin steps up to the panel and relocks 10 seconds after they walk away.

> [!IMPORTANT]
> Face and voice recognition are conveniences, not security barriers. A photo, video or recording can fool them. Keep **Switch to PIN-protected profiles** and **Unlock PIN profiles by voice** off if a determined person in your home should not be able to bypass a PIN. See [Face Recognition Is Not Security](vision-match.md#face-recognition-is-not-security).

## Hands-Free Recognition With Vision Match and Voice Match

Connecting [Ground Control](ground-control.md) lets the kiosk react to who walks up and who speaks. Link each user's enrolled Ground Control profile under **Settings > Users & Roles > Users > Ground Control person** (importing users from Home Assistant links matching names automatically).

### Choosing How Vision Match Switches Profiles

Under **Settings > Users & Roles > Automatic Switching**:

- **Switch automatically:** Best for kitchen, office and family hubs. When an enrolled user allowed on the kiosk looks at the screen, Kiosk Satellite switches to their profile right away and reverts to **Default user on this kiosk** once they leave and the idle timeout or screensaver kicks in. While someone is actively touching the screen, another person walking behind them will not hijack the active profile. If you manually switch to **Guest** or another user while standing in front of the camera, automatic switching holds off for your face until you leave view or the idle timeout expires.
- **Ask on recognition card:** Best when two or more people frequently stand near the panel together or when switching dashboards automatically feels distracting. Recognizing a face slides out a small card with a tap prompt to switch instead of changing the active profile unprompted.
- **PIN-protected profiles:** Leave **Switch to PIN-protected profiles** off if your **Admin** profile has a Personal PIN and **Household** profiles do not. Household members then switch hands-free on approach, while an admin gets a one-tap prompt on the recognition card that opens their PIN keypad.
- **Face recognition without switching profiles:** Even with **Switch profile with Vision Match** set to **Disabled**, Vision Match still powers **Focus on who is at the kiosk** in [Calendar](calendar.md#ground-control-vision-match) and [To-do](todo.md#people), runs finger [gestures](gestures.md) and [At a Glance](at-a-glance.md) tap actions when a permitted user is in view and restricts screensaver wakeups when **Settings > Screensaver > Face Detection > Detect faces** is set to **Allowed users on this kiosk**.

### Keeping Voice Match Personal Without Hijacking the Screen

Voice Match separates **who is speaking** from **whose profile is on screen**:

- Leave **Switch profile with Voice Match** set to **Disabled** on shared room panels where one person may be using the touch screen while someone else speaks from across the room. If Maya is browsing the Calendar on the kitchen tablet and Xavier asks `"what's on my calendar tomorrow"`, `"add espresso beans to my list"` or `"play my playlist"`, Kiosk Satellite routes that voice turn using Xavier's personal calendar, to-do list, playlist, Music Assistant token and Home Assistant MCP token without pulling Maya's profile off the display.
- Set **Switch profile with Voice Match** to **Switch automatically** on a desk or kitchen kiosk where speaking a command should also bring the speaker's dashboard and lists up on screen. Keep **Unlock PIN profiles by voice** off if PIN-protected profiles should require touch entry.
- To stop background TV dialogue and visitors from triggering Assist at all, open **Settings > Ground Control > Voice Match** and set **Answer** to **Allowed users on this kiosk**.
- On kiosks without Ground Control, `"my"` voice commands automatically use whichever non-Guest user is currently active on screen.

## Private Personal Calendars and To-Do Lists Alongside Shared Family Ones

Households often mix shared calendars (`Family`, `School`, `Holidays`) and shared lists (`Shopping`, `Costco`, `House projects`) with personal work calendars or private task lists that should not stay up on a wall display for visitors or other family members to read.

1. Add all shared and personal calendars under **Settings > Calendar** and verify your lists under **Settings > To-do**.
2. Open each user under **Settings > Users & Roles**:
   - Pick their **Home Assistant person** so their profile photo appears automatically on their calendar chips, Day view lane and to-do list avatar.
   - Pick their **Personal calendar** and **Personal to-do list**.
   - Turn on **Keep personal calendar and to-do list private** for anyone whose personal calendar and list should only appear while their profile is active.
3. Leave shared family calendars and lists unassigned to any single user. Unassigned calendars and lists remain visible to every profile (including **Guest** when **Guest** has **Calendar & To-do** enabled).
4. Fine-tune editing per role under **Settings > Users & Roles > Roles**:
   - Keep **Allow adding and editing** on and **Allow deleting** off globally under **Settings > Calendar** and **Settings > To-do** or override them per role with the 3-state **Add and edit** and **Delete** options under **Calendar & To-do** on each role.
   - For example, set **Household** to **Allow** for both adding and deleting, give a **Kids** role **Allow** on **Add and edit to-do items** and **Not allowed** on **Delete to-do items** (so kids can check off chores and add requests without deleting lists) and set **Guest** to **Not allowed** for both so visitors get a read-only family schedule.

## Kids' Room or Guest Bedroom Tablet

A tablet or Echo Show in a child's bedroom benefits from two boundaries: keeping other household profiles off its switcher and locking media playback to that room's own speaker so nobody accidentally blasts music elsewhere in the house.

1. Under **Settings > Users & Roles > Users**, create a profile for your child (for example `Leo`) with their own **Personal dashboard**, **Music Assistant user**, **Personal calendar** and **Personal to-do list**.
2. Under **Settings > Users & Roles > Roles**, tap **Add role** and create a **Kids** role (then assign `Leo` to **Kids**):
   - **General & Security:** Turn off **Switch profiles** so the switcher stays out of menus and turn off **Quick controls** if brightness, Hold Mode and screensaver controls should stay managed automatically.
   - **Dashboards:** Keep **Dashboards** on, set **Home Assistant Kiosk Mode** to **Enabled** and turn off **Access other dashboards** so the display stays on Leo's room dashboard.
   - **Media & Music:** Turn on **Media & Music** and **Music Library**, turn off **Music Assistant** (hiding the full Music Assistant web UI) and set **Change music source**, **Change speaker in Music Library** and **Change speaker and group on Now Playing** all to **Not allowed**. Once you point the bedroom kiosk's player at its own Sendspin speaker or room speaker under **Settings > Media Player**, Leo can browse and play music freely in his room without seeing or controlling speakers in other rooms. Use **Show lists and folders** on the **Kids** role to hide **Podcasts**, **Audiobooks** or specific provider folders if desired.
   - **Alarms & Timers:** Keep **Alarms & Timers** on so Leo can check timers and stop his morning alarm when it rings while turning off **Create, edit and delete alarms** so bedtime and school alarms cannot be turned off or edited.
   - **Cameras, Intercom & Apps:** Turn off **Camera Streams**. Leave **Intercom** on if Leo calls the kitchen or living room kiosks. If Android apps such as an audiobook or learning app are installed, turn on **App Launcher**, turn off **Allow all launcher apps** and check only the apps approved for him.
3. On the bedroom kiosk itself, open **Settings > Users & Roles > Profile Switching on This Kiosk**:
   - Set **Default user on this kiosk** to `Leo`.
   - Open **Allowed users on this kiosk** and check only `Leo`. Other non-admin profiles stay hidden on this device, while **Admin** profiles remain accessible whenever a parent needs to unlock **Settings** with their PIN.

You can use the exact same pattern for a guest bedroom tablet by assigning **Default user on this kiosk** and **Allowed users on this kiosk** to **Guest** (or a dedicated `Visitor` profile on the **Guest** role) with its player locked to the guest room speaker.

## Multi-Room Fleets and Home Assistant Automations

### Syncing Users Across Rooms With Fleet Management

In a multi-kiosk home, configure your users, roles, PINs, personal Home Assistant and Music Assistant tokens and **Guest** overrides once on the fleet leader and include **Users & Roles** in your [Fleet Management](fleet.md) profile.

Every follower receives the complete user and role directory automatically, while **Default user on this kiosk** and **Allowed users on this kiosk** never get overwritten by fleet sync. That lets a single fleet share the same accounts and PINs while resting on different defaults per room:

- **Hallway and kitchen wall panels:** **Default user on this kiosk** set to **Guest**, **Switch back to default user** set to `2 minutes` and **Allowed users on this kiosk** set to **All users**.
- **Home office desk display:** **Default user on this kiosk** set to the office owner's profile with **Switch back to default user** set to `30 minutes` or **Never**.
- **Kids' bedroom display:** **Default user on this kiosk** set to the child's profile with **Allowed users on this kiosk** limited to that child.

### Switching Profiles From Home Assistant Automations

Once users are configured, each kiosk exposes an **Active user** `select` entity and an **Active role** `text_sensor` entity to Home Assistant through [ESPHome](esphome.md). Selecting a user on **Active user** switches the kiosk to that profile immediately, PIN-protected profiles included.

Use it to tie profile switching into room presence or house modes, such as switching every shared wall panel back to **Guest** when a `Guest Mode` toggle turns on in Home Assistant:

```yaml
triggers:
  - trigger: state
    entity_id: input_boolean.guest_mode
    to: "on"
actions:
  - action: select.select_option
    target:
      entity_id:
        - select.kitchen_tablet_active_user
        - select.living_room_tablet_active_user
    data:
      option: Guest
```
