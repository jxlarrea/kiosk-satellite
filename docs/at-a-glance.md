# At a Glance

A quick row of essential Home Assistant entity states displayed right on your screensaver. It’s perfect for the things you check in passing: Is the garage open? Is the front door locked? You get the answers instantly without having to wake the device or navigate a dashboard.

## Setup

Navigate to **Settings**, then **Screensaver**, and select **At a Glance**:

| Setting | Notes |
| --- | --- |
| At a glance | Turns the status row on. |
| Entities | Select up to four entities to display, in the order they appear. |
| Show on Now Playing | Adds the status row to the full-screen Now Playing view. |
| Haptic feedback | On by default. Vibrates when you tap an entity that has a [tap action](#tap-actions). Needs a vibration motor. |
| Play tap sounds | On by default. Plays a short knock when you tap an entity that has a tap action, for devices without a vibration motor or as well as the vibration. |
| Tap sound volume | How loud the knock plays, as a share of the media volume. 50% by default. |

Under the **Appearance** section:

| Setting | Notes |
| --- | --- |
| Row scaling | Scales the entire row, similar to Global widget scaling. |
| Font family | The typeface the row is drawn in, with the same choices as the Clock screensaver and the widgets. |
| Font weight | How heavy the row's text is drawn. Default keeps regular names and semibold values. |
| Hide names | Displays only the icon and the value (with the value drawn larger). |
| Monochromatic icons | Keeps all icons a neutral grey instead of their state-based color. |
| Floating text style | Uses floating text instead of chips (the row's original style). |

When you select **Entities**, a picker opens where you can search your Home Assistant setup by name, device or entity ID, so there is no need to type from memory. Your chosen entities will sit at the top and can be easily reordered. This exact same picker is also available in the remote admin's Screensaver tab. Tap a chosen entity to give it a custom name, pick the value it displays or choose a tap action.

> Note: The row requires an active Home Assistant connection (Settings → Home Assistant Configuration).

## Where It Appears

The At a Glance row is available on every screensaver mode *except* Calendar, which fills the screen, and the Camera Streams grid (since a status row would obscure a live video feed):

* **Black:** The row is centered and takes up the entire display.
* **Clock:** The row sits just under the date; the clock itself shrinks slightly to accommodate it.
* **Photo and Web Modes** (Home Assistant Media, Local Media, Photo Gallery, Image URL, Immich, Website): The row is pinned near the bottom of the screen, layered over whatever the mode is displaying.

On the Immich screensaver, if the [metadata overlay](screensavers.md#immich-media) occupies a bottom corner, the status row intelligently narrows into two columns and wraps, staying clear of the corners rather than overlapping them. With the photo's [description](immich.md#description) on, the row sits above the caption.

On a landscape screen, entities display in a single row. In portrait orientation, it displays two entities side-by-side and wraps the rest onto a second row (to prevent names from being cut off in narrow spaces). The columns maintain equal width in both layouts, and the text shrinks slightly before any names are truncated.

## What It Shows

Each entity displays its icon, name, and current state. The icon is inherited directly from Home Assistant. If no specific icon is set, the default Home Assistant icon for that entity type is used (e.g., a lock icon for a lock, an open door for an open garage).

By default, each entity is presented as a "chip"—a rounded, translucent dark pill sized to its content. The icon sits in its own circle on the left, with the name displayed above the state on the right. Because the pill provides its own contrast, it remains highly readable even when overlaid on bright or complex photos.

The icon's background circle reflects the entity's state, matching how Home Assistant highlights active tiles. For example:
* A turned-on light glows amber.
* An unlocked lock warns in red.
* An open cover shows purple.
* Idle entities (and all basic sensors) remain grey.

A colored circle always indicates activity. The text itself never changes color; you read the state from the words, while the color simply acts as a visual cue. If you prefer a cleaner look, enabling **Monochromatic icons** keeps all circles in a neutral grey.

Enabling **Hide names** removes the name text from every entity and enlarges the value text to fill the space. This is ideal for smaller screens read from across a room, where the icon alone provides enough context. (Your custom names are saved and will return if you toggle this setting off later).

Enabling **Floating text style** reverts the row to its original, minimalist look: floating text in a single muted tone, without the chip background or state colors. On the Clock screensaver, this text matches the clock's digit color (Clock color for Digital and Hand; digit colors for Flip and Roller) to ensure readability against any background. However, over photos, this text-only style can be harder to read depending on the image behind it—which is exactly why the chip style is now the default.

States are displayed exactly as they appear in Home Assistant, capitalized (e.g., `Open`, `Locked`, `Closed`), with the appropriate unit appended for numeric sensors.

An entity whose value is blank drops out of the row until it has a value again. A text sensor that clears when an alert ends takes its chip with it. Unknown and Unavailable still display.

## Tap Actions

An entity can run an action when you tap it on the screensaver. Tap the entity under **Entities** and choose an action under **Tap action**. The list is the one [gestures](gestures.md#the-actions) use: go to a dashboard view, show a camera view, open the timers, call a Home Assistant service, run a script and more. Use the X next to the field to remove the action.

For an entity that can be switched, **Toggle** leads the list. It acts on the entity itself and goes by the state the entity shows when you tap it:

| Entity | What Toggle does |
| --- | --- |
| Light, switch, fan, input boolean, cover, valve, humidifier, siren | Calls the domain's own `toggle` service. |
| Lock | Unlocks a locked lock and locks it from any other state. |
| Media player | Plays or pauses. |

Toggle does nothing while the entity is unavailable or its state is not known yet. The entity shakes instead.

> Note: With Toggle on a lock, anyone who walks up to an unlocked kiosk can unlock the door with one tap. Turn off **At a Glance actions** on the **Guest** role under [Users & Roles](users.md) (with [Kiosk Mode](kiosk.md) or multi-user enabled) so only permitted users or faces recognized by [Vision Match](#users--roles-and-ground-control-vision-match) can run tap actions.

A tap on an entity with a tap action runs the action. A tap on an entity without one does nothing. Either way the screensaver stays up and keeps its dimming, so **Brighten for touch interactions** does not light the screen. A tap anywhere off the entities still dismisses the screensaver.

Home Assistant actions, Toggle and plugin actions run without an on-screen message, since the entity's outline already confirms the tap. Turn on **Show confirmation** in the entity's editor to also show the short message gestures show. A failed action always shows a message that says why.

The entity sinks slightly under your finger and a ripple spreads from where you touched it. Its outline lights up once the action has run. If the action is not allowed or fails, the entity shakes and its outline turns red. In the Clock screensaver's Night mode the outline stays in the night color. Turn on **Haptic feedback** to also feel a vibration on the tap, at the **Vibration strength** set under **Settings > Home Assistant > User Interface**.

Tap actions do not run while Lockdown Mode is on unless **Allow At a Glance tap actions** is on in [Lockdown Mode](kiosk.md). While [Kiosk Mode](kiosk.md) is locked or [Users & Roles](users.md) is configured, the active role's **At a Glance actions** permission (defaulting to off on the **Guest** role) decides whether tap actions run. With [Only allowed users dismiss it](screensavers.md#only-allowed-users-dismiss-it), the screensaver takes no touches at all, so the entities take none either.

### Users & Roles and Ground Control Vision Match

When [Users & Roles](users.md) is configured or [Kiosk Mode](kiosk.md) is locked, each role's **At a Glance actions** permission controls who can run tap actions on the screensaver. With [Face Recognition](vision-match.md#face-recognition) on Ground Control, a tap also runs when a recognized user allowed on this kiosk whose role permits At a Glance actions is in view, even while **Guest** is active. A tap from anyone else shakes the entity and runs nothing while leaving the screensaver up.

When Face Recognition unlocks a tap action for a recognized user, the [recognition card](vision-match.md#recognition-cards) shows **Tap action allowed** with that user's picture. Turn off **Show face actions** on the Vision Match page to hide it.

## How It Stays Current

When the screensaver is active, Kiosk Satellite subscribes *only* to these specific At a Glance entities via its own Home Assistant connection. When the screensaver closes, it kills that connection. Because Home Assistant's subscription allows for an entity list, this connection handles just these few entities and costs essentially nothing when the kiosk is in normal use.

Crucially, it does *not* read these states from the currently displayed dashboard. The **Filter dashboard updates** feature (Settings → Home Assistant → Optimizations) exists to prevent lower-end devices from processing entity updates they aren't actively displaying. If the At a Glance row relied on the dashboard connection, it would defeat the purpose of that filter—a rapidly updating entity (like a power meter) would force the dashboard to constantly process new data in the background. Therefore, the status row operates entirely independently of the dashboard filter.

This separate connection also means the At a Glance row continues to work perfectly even if the kiosk is currently pointed at a non-Home Assistant webpage, or if the main dashboard page is in the middle of reloading.
## Voice timers

Voice Satellite timers appear in separate floating pills with the same rounded style. They stay visible over the dashboard, screensaver, Now Playing and camera views without taking a slot from At a Glance.

- Tap a running timer to pause it. Tap a paused timer to resume it.
- Double tap a timer to cancel it.
- Drag a pill or the small handle above the group to move all timers. Kiosk saves the position on this device and keeps the pills within the screen after rotation.
- When many timers fill the screen, scroll through the pills and use the handle to move the group.
- Finished timers show an alert pill and repeat the bundled timer alert sound locally every three seconds. Kiosk uses its selected speaker and assistant volume. Tap a finished timer or use the configured stop word to dismiss the alert. The **VS Mute timers** switch in Home Assistant silences the sound. See [Timers](timers.md) for full details.
