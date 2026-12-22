# Kiosk Mode and Lockdown Mode

Kiosk Satellite offers two distinct layers of protection for a wall mounted device. **Kiosk Mode** is your persistent, everyday setup: it locks the device into the Kiosk Satellite app using a customizable set of protections that survive reboots and remain active until you explicitly disable them. **Lockdown Mode** is a temporary, momentary switch applied on top: a single toggle that completely disables screen interactions. This is ideal for cleaning the screen, protecting it from kids or guests, or securing it while the house is empty. Once Lockdown Mode is lifted, the device returns to its exact previous state.

Everything described here operates within the boundaries of what Android allows a standard app to do. The setting descriptions clearly indicate where the operating system has the final say. For instance, the physical power button cannot be intercepted (the app simply re wakes the screen instead) and the home button is only blocked using standard OS screen pinning unless you configure the [Home Launcher](home-launcher.md) to make the kiosk the default home destination. If you require a device that is completely escape proof against a determined adult left unattended, see the [Going further](#going-further-device-ownership) section at the bottom of this page.

## Kiosk Mode

Navigate to **Settings**, then **Kiosk Mode**. This same configuration page is available in the remote admin. Turning on the master switch locks **Settings** and administrative controls behind the secure exit gesture (and PIN when set), forces the back button to stay inside the kiosk, enforces the active user's role permissions (using the built-in **Guest** role when nobody is signed in) and arms whichever hardware and system protections you enable below it.

| Setting | What it does |
| --- | --- |
| Enable kiosk mode | The master switch that activates Kiosk Mode. |
| Start on boot | Automatically launches Kiosk Satellite when the device powers on. On Android 10 and newer, this requires the "display over other apps" permission. |
| Kiosk exit gesture | Configures the exit sequence: 5 or 7 fast taps anywhere on screen, either as plain taps or holding the final tap down. You can also disable it entirely, meaning the settings can only be reached via the remote admin. |
| Kiosk mode PIN | Requires a PIN (either this kiosk PIN or an admin user's personal PIN under [Users & Roles](users.md)) immediately after a successful exit gesture before administrative controls or **Settings** open. |
| Disable status bar | Blocks the Android status bar pull down by placing a thin, invisible shield over the top edge of the display. If the System UI guard is also enabled, any notification shade that manages to slip through is immediately forced closed. |
| Disable volume buttons | Intercepts and swallows inputs from the hardware volume keys. |
| Disable power button | Because Android strictly prevents apps from blocking the physical power button, this setting forces the screen to turn right back on immediately if it is pressed. Note that turning the screen off remotely via Home Assistant will still work normally. |
| Disable home button | Pins the app using Android's native screen pinning feature, which effectively blocks both the home and recent apps buttons. |
| Disable context menus | Suppresses standard long press menus and text selection features inside the active web view. |
| Allow Quick Controls while locked | Keeps a restricted [Quick Controls](drawer-menu.md) view reachable in [Compass navigation](navigation.md) while Kiosk Mode is locked, showing only the actions allowed for the active role (or the **Guest** role) with **Settings** locked behind the PIN. |
| Guest permissions | Shortcut row right under **Allow Quick Controls while locked** that opens **Users & Roles > Guest** so you can choose which views, controls, gestures, At a Glance tap actions and launcher apps unauthenticated users can use while Kiosk Mode is locked. |

### Guest and Role Permissions While Locked

While Kiosk Mode is enabled, **Settings**, **Clear web cache**, **Restart Device** and **Exit Application** are always locked behind the exit gesture and PIN. Which views, Quick Controls tiles, gestures, At a Glance tap actions and launcher apps are available on the locked kiosk follows the active user's role under [Users & Roles](users.md):

- Fresh installs and upgrades start with **Default user on this kiosk** set to **Admin**, so every everyday kiosk feature (Camera Streams, Intercom, Calendar, To-do, Alarms, Music, App Launcher, Gestures and At a Glance) remains available while Android escape paths and Settings stay locked.
- To restrict which views, controls, gestures, At a Glance actions or apps visitors can use at a locked wall panel, set **Default user on this kiosk** under **Settings > Users & Roles** to **Guest** (or a **Restricted** or **Household** profile) and edit **Guest permissions** right on the Kiosk Mode page.
- Under **App Launcher** on any non-admin role (including **Guest**), turn off **Allow all launcher apps** to pick the specific apps from **Settings > App Launcher** that role may open from Quick Controls, Compass, gestures, Home Assistant or plugins. The full app list stays available once unlocked with the exit gesture and PIN or when an **Admin** user is active. To change the order of app tiles, drag them under **Settings > App Launcher > Apps**.

### Ground Control Vision Match

With [Face Recognition](vision-match.md#face-recognition) on Ground Control, the **Ground Control Vision Match** group on the Kiosk Mode page lets recognized administrators open **Settings** and full Quick Controls without typing the PIN. It only does something when a **Kiosk mode PIN** or admin personal PIN is set.

| Setting | What it does |
| --- | --- |
| Skip PIN when an admin is recognized | Off by default. When on, Quick Controls and Settings unlock after the exit gesture without the PIN while an allowed user with an **Admin** role under [Users & Roles](users.md) is recognized at the kiosk. Everyone else still gets the PIN. |

The exit gesture is still needed. Whoever does it is usually looking at the screen, and a face counts for 3 seconds after it was last seen. A photo of an administrator would probably skip the PIN too, so don't rely on it to keep anyone out. See [Face Recognition Is Not Security](vision-match.md#face-recognition-is-not-security). Ground Control's vision session shows each time the PIN was skipped and for whom.

When the PIN is skipped, a small **PIN skipped** card with the person's picture shows so they know their face was used. Turn it off with **Show face actions** under [Recognition Cards](vision-match.md#recognition-cards).

### Staying in Front

The **Disable home button** feature relies on Android screen pinning. On a device that is not fully managed by an MDM, Android will present an "App is pinned" consent dialog the very first time it activates. Simply answer **Got it** once, and all future pins will occur silently. On certain devices, this dialog aggressively returns on every single boot. Configuring the [Home Launcher](home-launcher.md) permanently solves this annoyance, because when the kiosk acts as the true home screen, the pin is bypassed entirely and the home button naturally lands on the kiosk. 

However, Kiosk Mode no longer strictly depends on that consent answer. If screen pinning is declined by the user or somehow lost, the app will forcibly pull itself back to the foreground about a second after losing it. Furthermore, attempting to close the app from the recent apps screen will trigger an immediate relaunch. 

The app deliberately ignores two specific situations: apps opened legitimately through the App Launcher (because their auto return feature handles the way back), and the native Android permission screens that the app's own settings pages open.

The App Launcher's **Return automatically** feature operates as an idle clock, not a hard countdown timer. **Return after** tracks how long the launched app goes untouched. Every touch inside the other app resets the clock, ensuring someone actively using it is never rudely pulled back to the kiosk. The app detects these touches by placing a one pixel, invisible, and untouchable window over the other app while the clock runs. This clever technique requires the **display over other apps** permission, which the return feature itself also needs. 

You will see a **Required system permissions** group appear directly under the switch (both on the device and in the remote admin) tracking that specific grant, along with **Unrestricted battery** (since Android pauses clocks for apps lacking battery exemption). If a highly secure app (like some banking apps) actively blocks overlay windows, it keeps its touch events hidden. In that specific scenario, the idle clock runs blindly and will pull the kiosk back after the configured time regardless of user activity.

Video, music and calls count as activity too. With **Wait during media and calls** on (the default), the kiosk stays away while any other app plays video or music, such as SmartTube, Plex or Spotify, or holds a call, such as Zoom. Once playback stops or the call ends, the full **Return after** time starts over. The app learns what is playing from Android's media sessions, which requires the **Notification access** permission. That row joins the **Required system permissions** group while the switch is on. Without the grant, only touches and calls hold the clock. Calls need no permission. The app sees them from the audio mode that calling apps set for the length of a call.

On a device with no Home key and no gesture navigation, turn on **Show return button** to go back by hand. A round button with the Kiosk Satellite logo shows over the app the kiosk opened. Tap it to bring the kiosk back. Drag it if it covers something in the app, and it stays in that spot for the next app too. It fades after a few seconds and returns to full strength when touched. It shows for the same apps as **Return automatically**: those opened from the launcher, a gesture, a dashboard link, the ESPHome action or the remote API. The two work on their own or together. The button also needs the **display over other apps** permission, and an app that blocks overlay windows hides it.

If a voice request or a camera view brings the kiosk forward and it then goes back behind the app, the button shows again and the **Return after** time starts over.

On a device with a second display, such as a tablet on HDMI or a remote with a keypad panel, **Settings > App Launcher > Open apps in this display** picks where apps open. The list has the built-in screen and each connected display. A display shows under the name it reports, such as the model of a monitor or a TV, and under Android's name for it, such as **HDMI Screen**, when it reports none or the device runs an Android older than 12. Every app opened from the launcher, a gesture, the [ESPHome action](esphome.md#launch-an-app) or the [remote API](remote-api.md) opens on that display, and the kiosk stays on its own screen. A display in a desktop mode, such as Samsung DeX, shows apps in windows, so the app opens in a window the size of the display. The **Display per app** group under it lists the apps picked for the launcher, each with a display of its own. **Default** follows **Open apps in this display**, so one app can stay on the kiosk screen while the rest open on the other display, or the other way around. Both show only while more than one display is connected, and the page checks each time it opens. If a saved display is unplugged, apps open on the kiosk display until it is connected again. **Return automatically** and **Show return button** have nothing to do for an app on another display, because the kiosk never leaves its own.

Both of these aggressive relaunches, as well as recovering from a crash, are handled by the [Kiosk Satellite Service](permissions.md#the-kiosk-satellite-service), the persistent foreground service the app maintains. These recovery paths require the **display over other apps** permission. The [permissions group](#required-system-permissions) at the bottom of the settings page clearly indicates if it is missing.

## Lockdown Mode

Lockdown Mode renders the screen completely untouchable while keeping the active dashboard visible and live. The device remains fully glanceable, but any tap lands harmlessly on a protective shield and briefly displays a "Screen is locked" notice instead of interacting with the page. 

While Lockdown Mode is active, all Kiosk Mode protections are temporarily armed at runtime (without altering your permanently stored kiosk settings), wake word detection is muted unless **Allow Voice Satellite** is on, and the screensaver is suppressed unless explicitly allowed. Turning Lockdown Mode off instantly reverts the device to the exact protection state configured beforehand.

Configure this feature on the **Lockdown Mode** page in Settings or Remote Admin. Add **Lockdown Mode** under [Quick Controls items](drawer-menu.md) to get a Quick Controls shortcut that locks the screen with one tap, useful before cleaning it. The entry is off by default. For non-admin roles or a locked **Guest** session, also turn on **Quick controls** on that role under [Users & Roles](users.md) (and **Disable Lockdown Mode** on roles whose personal PIN should unlock Lockdown Mode). Unlock with the configured exit gesture and kiosk or personal PIN if one is set, Remote Admin or the **Lockdown mode** switch in Home Assistant [over ESPHome](esphome.md). If the exit gesture is disabled, unlock remotely.

| Setting | What it does |
| --- | --- |
| Enable Lockdown Mode | Completely disables screen interactions until turned off, either remotely from Home Assistant or physically via the exit gesture. |
| Show in Quick Controls | Opens [Quick Controls items](drawer-menu.md), where the Lockdown Mode entry is turned on. Off by default. |
| Unlock automatically after | Turns Lockdown Mode off after 1 to 10 minutes when it is started from Quick Controls, so the dashboard comes back on its own after you clean the screen. The exit gesture still ends it early. Locks started from Home Assistant or Remote Admin hold until they are turned off. Set to 0, the default, to stay locked. |
| Blackout | Paints the locked screen solid black and completely pauses the dashboard rendering underneath it. This significantly reduces power consumption on a locked device. The panel itself remains lit, and the device stays fully reachable. |
| Allow screensaver | Permits the screensaver to run while the device is locked, accommodating users who prefer to see a clock rather than a live dashboard. The "Dismiss on motion" feature is deactivated while the lock holds, preventing someone walking past from accidentally unlocking the view. Normal motion behavior resumes the moment the lock lifts. |
| Allow At a Glance tap actions | Off by default. Shows under **Allow screensaver**. Lets the At a Glance entities run their [tap actions](at-a-glance.md#tap-actions) on the screensaver while the device is locked. Only a touch on an entity with a tap action gets through. The rest of the screen stays locked and a touch anywhere else shows "Screen is locked". It has no effect with **Blackout screen** on. |
| Allow Voice Satellite | Off by default. Keeps listening for the wake word while the screen is locked, so voice commands still work. The answer shows under the shield, which still blocks every touch. With **Blackout screen** on, the answer is only heard. |
| Lockdown exit gesture | Offers the exact same options as the standard kiosk exit gesture, but as an independent setting so the two can differ. Entering the fast taps anywhere on screen will turn the mode off (after entering the kiosk PIN, if one is configured). |

The protective shield is a true screen level overlay, not merely a UI page contained inside the app. It covers the entire display at the core system level, meaning it remains active even if another app somehow comes forward. It requires the **display over other apps** permission to function this way (if the permission is missing, it will still cover the app's own window, but nothing else).

Because only one exit gesture can be armed at any given time (the lockdown gesture seamlessly replaces the kiosk gesture while the mode holds), you can safely configure both settings to use the exact same tap count without any collisions.

### Ground Control Vision Match on the Lockdown Mode page

With [Face Recognition](vision-match.md#face-recognition) on Ground Control, the Lockdown Mode page has its own **Ground Control Vision Match** group. It shows with Lockdown Mode off too.

| Setting | What it does |
| --- | --- |
| Disable Lockdown Mode for allowed users | Off by default. When on, Lockdown Mode is turned off when an allowed user whose role has **Disable Lockdown Mode** (or **Admin**) under [Users & Roles](users.md) is recognized at the kiosk. |
| Turn Lockdown Mode back on | Shown when **Disable Lockdown Mode for allowed users** is on. Off by default. Turns Lockdown Mode back on 10 seconds after no allowed user who can disable Lockdown Mode is in view. |

With both on, the screen stays locked for everyone else, including visitors and restricted profiles. Like the PIN, it can be fooled by a photo. See [Face Recognition Is Not Security](vision-match.md#face-recognition-is-not-security). Leave **Disable Lockdown Mode for allowed users** off if you lock the screen to clean it, since your own face could unlock it while you clean. A lock from Home Assistant or the remote admin holds while an allowed user stays in front of the kiosk. It only lifts the next time one of them arrives. While that lock holds, the exit gesture skips the kiosk PIN for them. If someone unlocks with the exit gesture while no qualifying user is in view, Lockdown Mode comes back on 10 seconds later when **Turn Lockdown Mode back on** is on.

When a face turns Lockdown Mode off, a small **Lockdown Mode off** card with the person's picture shows, as it does for a skipped PIN. Ground Control's vision session shows each time Lockdown Mode was turned off or on this way.

## Required System Permissions

Both the Kiosk Mode and Lockdown Mode settings pages conclude with a **Required system permissions** section. This displays the two specific grants these protections rely heavily upon, providing a button to initiate the grant process directly on the device (this button works even when clicked from the remote admin).

These specific permission groups only highlight what the currently configured features demand. However, **Settings > Device > Permissions Manager** provides a master list of every single grant the app utilizes in one place, accessible both on the device and in the remote admin. This ensures you can easily find and configure permissions even for features you haven't enabled yet. 

Each row in the master list explains its purpose and reads as Granted, Missing (meaning an active feature requires it but does not have it), or Not granted (meaning nothing currently needs it, but you can grant it proactively). Keep in mind that the actual granting process always occurs on the physical device. Clicking the buttons in the remote admin simply opens the corresponding Android dialog or settings screen on the tablet itself, because Android strictly forbids accepting permissions remotely on a user's behalf. 

Furthermore, some manufacturers overlay their own aggressive battery or autostart managers on top of standard Android, which no app can read or interact with. If Kiosk Satellite is continuously killed despite every permission row showing as granted, those manufacturer specific menus are the next place to investigate. If you are provisioning a panel from a computer, the [Permissions](permissions.md) page provides the exact ADB commands to grant every requirement instantly.

The **Display over other apps** permission is the standard Android system overlay grant. It is the engine behind the screen level lockdown shield, the status bar shield, foreground app reclaim, crash and task removal relaunching, and the Start on boot feature.

The **System UI guard** is an optional Android accessibility service. When Lockdown Mode holds, or while matching Kiosk Mode protections are active, this service violently forces the notification shade closed the instant it attempts to open, and bounces the Android recents screen right back. On a Meta Portal it also hosts the Lockdown shield, which lifts it above Meta's Control Center. During normal operation, it sits completely idle. It strictly watches window change events and possesses zero capability to read screen content (the service explicitly declares `canRetrieveWindowContent` as false). For security reasons, Android only allows the person physically at the device to enable this: it must be done once inside Android's Accessibility settings, where the service is listed as Kiosk Satellite.

## Going Further: Device Ownership

Without device ownership, Android forcibly reserves a few UI surfaces that no app can legally claim. For instance, the transient navigation bar may flash briefly before hiding, a highly determined swipe can expose the notification shade for a split second before the System UI guard collapses it, and screen pinning will always ask for user consent at least once. 

For a dedicated, commercial grade device that cannot tolerate these minor gaps, Android's native device owner provisioning completely seals them. Under device ownership, **Disable home button** upgrades from standard screen pinning to a true lock task mode with absolutely zero consent dialogs. While the lock holds, the operating system itself permanently kills the notification shade and navigation buttons, rather than forcing the app to race against the user to close them.

Making Kiosk Satellite the device owner requires executing a single, one time `adb` command on a device **that has absolutely no Google, Samsung, Meta, etc. accounts signed in** (you must remove them first, or perform a factory reset; accounts can usually be safely added back afterward depending on the ROM). The device must also **not already have an owner assigned**. This second strict rule permanently excludes Amazon Fire tablets, which hardwire Parental Controls as a profile owner on the very first boot. See the [Amazon Fire tablets](fire.md) documentation for details.

To assign ownership, run:

```
adb shell dpm set-device-owner me.jxl.kiosk_satellite/.KioskAdminReceiver
```

Ownership also unlocks **Restart Device** in Quick Controls, the matching remote admin tile and the ESPHome button of the same name: Android only lets a device owner reboot without root. A [Shizuku](shizuku.md) connection is the alternative on a device that cannot be provisioned.

Lock task also hides Android's prompt to restart for a system update. Set **Install Android updates** in **Settings > Device > Updates** so Android installs them by itself, right away or in a nightly window. See [Android System Updates](updates.md#android-system-updates).

The absolute only way to undo this command is a complete factory reset of the device (which is exactly the security point of this tier). Treat device ownership as a commitment reserved for permanently installed wall panels, never a daily driver tablet. Securing ownership also grants the app the ability to install its own updates completely silently across every Android version, as detailed in the [Updates](updates.md) documentation.

## Notes

* Both the **Kiosk mode** and **Lockdown mode** switches are fully exposed to Home Assistant [over ESPHome](esphome.md). This allows you to easily script an automation that locks the house panel tight at bedtime and lifts the lockdown automatically in the morning.
* Lockdown Mode only arms the kiosk protections dynamically; it never permanently overwrites them. Toggling Lockdown on and off leaves your actual Kiosk Mode settings completely untouched.
* The remote admin interface remains functional no matter what protections are active on the glass. If you lose your PIN or accidentally disable the exit gesture, you can always recover the device directly from your browser.
