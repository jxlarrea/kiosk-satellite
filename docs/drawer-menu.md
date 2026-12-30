# Quick Controls

The **Quick Controls** view in [Compass navigation](navigation.md) holds the shortcuts used at the wall: switches and one-tap actions as pills at the top, **Settings** and the pages Quick Controls opens as square cards below them and **Restart Device**, **Exit Application**, the app version and the theme switcher at the bottom. When local users exist under [Users & Roles](users.md) and **Allow manual profile switching** is on, the active user pill sits at the top right and opens the full-screen profile switcher.

While [Kiosk Mode](kiosk.md) is locked without an active admin user, the exit gesture and PIN unlock full Quick Controls. Turning on **Allow Quick Controls while locked** under **Settings > Kiosk Mode** keeps a restricted Quick Controls view in the Compass layout showing only the items allowed by the active user's role (or the **Guest** role when nobody is signed in), with **Settings** locked behind the PIN.

## Using a Remote or a Keyboard

On a device with a remote, such as a Fire TV or an Android TV box, press Back at the center view to open Quick Controls. Press the arrows to move between the controls and Select or Enter to activate the one with the ring around it. If no ring shows yet, the first press shows it. Press Back again to close Quick Controls.

## Choosing the Entries

Navigate to **Settings > Navigation > Quick Controls items** or **Settings > Device > Quick Controls items** in the **User Interface** group. The same row is available in the remote admin. It opens a picker with every entry Quick Controls can show:

- Settings, HA Kiosk Mode, Camera View, Intercom, Alarms, Timers, Calendar, To-do, Music Library, Music Assistant, Floating Player, Now Playing, Start Screensaver, Lockdown Mode, Hold Mode, Battery Saver Mode, Apps, Reload page, Clear web cache, Restart Device and Exit Application.
- Plugin actions set to **Show in Quick Controls** on the [Plugins](plugins.md) page.
- The theme switcher.

Check the entries you want and uncheck the rest. Drag the checked entries or use the arrows next to them to change the order. The arrows show when the picker is wide enough, such as on a tablet or in the remote admin. Quick Controls updates as soon as you tap **Done**.

By default every entry is on except Floating Player, Now Playing, Lockdown Mode, Hold Mode and Battery Saver Mode. Plugin actions added later go at the top of the list until you move them. A stopped plugin keeps its place in the list and shows dimmed in the picker. Removing a plugin takes its entries out of the list so a reinstall puts them back at the top.

## What Still Decides an Entry

A checked entry only shows when it has something to do on the device:

| Entry | Also needs |
| --- | --- |
| Camera View | Cameras in the default [camera view](cameras.md). |
| Intercom | The [intercom](intercom.md) on and the remote admin serving. |
| Timers | **Enable timers** on under **Settings > Timers**. |
| Music Library | A [Music Library](music-library.md) source set up. |
| Music Assistant | The Music Assistant server address under **Media Player > Music Assistant**. |
| Floating Player and Now Playing | The Sendspin player on with something playing or queued. |
| Apps | The App Launcher on with apps picked (and at least one app allowed for the active role). |
| Reload page and Clear web cache | A Home Assistant dashboard view in the Compass layout. |
| Restart Device | Device owner or a [Shizuku](shizuku.md) connection. |
| Exit Application | Kiosk Satellite not set as the [Home Launcher](home-launcher.md), since the system would start it again right away. |

**Settings** can be unchecked only while remote admin is on. With remote admin off and no admin lock active, Quick Controls always keeps **Settings** so there is a way back in. The theme switcher stays at the bottom left of Quick Controls wherever it sits in the list.

When a non-admin role (such as **Guest**, **Household** or **Restricted**) is active, Quick Controls filters entries through that role's permissions under [Users & Roles](users.md). **Clear web cache**, **Restart Device** and **Exit Application** only appear for administrative roles or after unlocking with the exit gesture and PIN.

Each feature's settings page also has a **Show in Quick Controls** row that opens this same picker.

[Fleet Management](fleet.md) syncs the list under the Device category.
