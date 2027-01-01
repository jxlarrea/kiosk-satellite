# Native Dashboards

Native dashboards are drawn directly by Kiosk Satellite, with no WebView in between. They open fast and scroll smoothly, even on slower devices such as the Echo Show 5. They also use less memory than a Home Assistant dashboard. They read your Home Assistant entities over the same connection as the rest of the app and follow Home Assistant's sections layout: views made of sections, with cards inside each section.

Manage them under **Settings > Native Dashboards** on the kiosk or on the **Native Dashboards** page of the remote admin.

## Creating a dashboard

**New dashboard** asks for a name and makes an empty dashboard with one view.

**Start from template** builds a whole dashboard from your Home Assistant entities in two steps:

1. **Choose a template.** Built-in templates are listed first, then those that [plugins](#plugins) bring, each with the name of its plugin.
2. **Name the dashboard.** In the remote admin, check **Edit dashboard** to open the new dashboard straight in the editor.

| Template | Made for |
| --- | --- |
| Tablet (1920x1080) | An overview with a camera, lights by room and climate. |
| Small screen (1280x800) | Fewer, larger cards for an 8 inch screen such as the Echo Show 8. |
| Extra small screen (960x480) | The essentials in a few large cards for a 5 inch screen such as the Echo Show 5. |

Each template has an Overview, a Lights view and a Climate view, filled with entities from your home: a weather entity, your thermostats, the scenes you used last, lights room by room and a camera at a door. Entities Home Assistant hides and those out of reach for more than a few minutes are left out. A card or section with nothing to show goes with them. The dashboard is laid out for the template's screen, whichever kiosk makes it. Change anything afterwards in the editor.

A template made for a plugin's skin offers to switch **Skin** to it once the dashboard is made. The skin applies to every native dashboard that has no [skin of its own](#dashboard-settings).

**Import from file** makes a dashboard from a file exported with **Export as file**. See [Sharing a dashboard](#sharing-a-dashboard).

## Opening a dashboard

- Tap a dashboard in the list on the kiosk to open it. In the remote admin, a click opens it on the kiosk and a message confirms it, in case you are away from the screen.
- **Copy link** in a dashboard's menu copies its link, such as `ks://dashboard/home`. Point any dashboard button or Home Assistant link at it to open the dashboard. `ks://dashboard/home/lights` opens its `lights` view. See [Dashboard Links](dashboard-links.md).
- Native dashboards are listed under **Native dashboards** in the dashboard picker and in **Settings > Navigation**, so you can place them in the center or on any side of the [Compass](navigation.md) layout.

A dashboard opened over a Home Assistant page has a close button in its top right corner, and back closes it too. To leave the button out, see [Dashboard settings](#dashboard-settings).

## The dashboard menu

The pencil beside a dashboard opens the editor where you are: on the kiosk's screen or over the page in the remote admin. The menu beside it has the rest.

| Item | What it does |
| --- | --- |
| Edit on the kiosk | Remote admin only. Opens the editor on the kiosk's own screen. |
| Copy link | Copies the dashboard's `ks://dashboard/` link. |
| Export as file | Saves the dashboard as a file. See [Sharing a dashboard](#sharing-a-dashboard). |
| Duplicate | Makes a copy with its own name. |
| Rename | Changes its name. |
| Delete | Asks first. Links that open it stop working. With [Compass](navigation.md#compass-layout) navigation it is removed from the layout. If it was the center, the center goes back to the dashboard the kiosk starts on. |

## Editing

The editor shows the dashboard as it looks on the kiosk, with a slot to add a card to each section and a slot to add a section to each view. Every change is saved on the kiosk as you make it.

The editor's bar has **Dashboard settings**, the view you are editing and its **View settings**, then:

| Control | What it does |
| --- | --- |
| Viewport | Remote admin only. Draws the dashboard at the size of this kiosk, of a common device such as the Echo Show 5, the Portal Go or the Galaxy Tab A8, of a phone or a custom size. The button shows the name of the size and its list shows each size in logical pixels. |
| Theme | Remote admin only. Previews it in light or dark. The icon shows which is picked. |
| Undo and Redo | Step back and forward through this edit session. |
| Add | Adds a card, a section or a dock. A new view is added from the list of views. |
| Discard | Puts back the dashboard as it was when the editor opened. |
| Done | Closes the editor. |

Undo and Discard are not available after the dashboard also changes elsewhere during the session, such as on another kiosk of the fleet.

Tap a card to select it and open its settings beside the picture. Drag a selected card to another place or move it with its arrows. Its size is under **Size** in its settings. **Remove** takes it away. Undo brings it back until you tap **Done**.

**Text scale** under **Size** gives a card a text size of its own, in place of its view's. Use it to make a reading such as the day's energy cost easy to see from across the room while the cards around it keep their size. It starts at **Default**, which follows the view. Pick **Custom** and set **Scale** from 50% to 200%. It starts at the view's scale, so nothing changes until you set it.

- Only the text changes, not the card's size. Give the card more **Rows** or more width when larger text no longer fits.
- A stack, a Swipe card or a Tabs card passes its Text scale to the cards it holds. A card inside with a Text scale of its own keeps it.
- In a dashboard's file it is `text_scale` on the card, in percent.

**Icon scale** under **Size** gives a card's icon a size of its own. Use it for a large button that shows only its icon. Button, Tile, Template, Glance, Entities and Badges cards have it. It starts at **Default**, the usual size. Pick **Custom** and set **Scale** from 50% to 400%.

- A Button, a Glance, an Entities or a Badges card with **Fit content** on grows with its icons.
- A Tile, a Template card and any card with a set number of **Rows** keep their height. The icon is drawn as large as fits, so give the card more rows for a larger one.
- An icon beside a name takes at most half the card's width.
- A person's picture shown in place of an icon follows the scale too.
- A stack, a Swipe card or a Tabs card passes its Icon scale to the cards it holds. A card inside with an Icon scale of its own keeps it.
- In a dashboard's file it is `icon_scale` on the card, in percent.

A setting with a number has a minus and a plus button around it. Tap the number to type it instead. It is set when you tap **Done** on the keyboard, press Enter or tap anywhere else. A number the setting does not take becomes the closest one it does, so 500 typed where the most is 60 gives 60.

### Per kiosk entities

A dashboard shared by several kiosks can show a different entity on each of them, such as the temperature of the room the kiosk is in or the kiosk's own battery. Turn on **Per kiosk** beside **Entity** in a card's settings. It shows once the home has more than one kiosk.

- Each kiosk gets a row under **Entity**. Tap a row and pick what that kiosk shows.
- **Other kiosks** is what every kiosk without a pick shows, including one added later. It starts with the entity the card had, so nothing changes until you pick.
- For an entity that belongs to a kiosk, such as its battery or volume, every kiosk gets its own right away.
- With nothing under **Other kiosks**, the card is hidden on the kiosks that are not set.
- Turning **Per kiosk** off goes back to one entity, the one of **Other kiosks**.

For a card with a list, such as Glance or Entities, tap an entity in the list and turn on **Per kiosk** there. Its name, icon, color and place in the list stay the same on every kiosk. With nothing under **Other kiosks**, the entity is left out on the kiosks that are not set. The card is hidden when that leaves its list empty.

Entity IDs typed in a template are the same on every kiosk. Use **Preview as** in the kiosk's own editor to see the dashboard as another kiosk shows it.

In a dashboard's file the picks are in `kiosk_entities` on the card or on the entity of its list, by setting and then by the kiosk's ID. `others: false` means the kiosks without a pick show nothing:

```yaml
type: tile
entity: sensor.kitchen_temperature
kiosk_entities:
  entity:
    3f2a9c41: sensor.bedroom_temperature
```

A kiosk on an app version without this feature shows `entity`.

### Cards

| Group | Cards |
| --- | --- |
| Controls | Tile, Pill, Light, Thermostat, Cover, Fan, Vacuum, Button, Mini media player, Timers and Time Alarm |
| Information | Sensor, Statistic, Gauge, Entities, Mini graph, Clock and weather, Digital clock, Calendar, To-do, Energy flow, Camera, Glance, Badges, Map and Template |
| Layout | Heading, Separator, Navigation, Picture, Markdown, Stack, Grid, Swipe, Tabs and Popup |

Cards from plugins join the group their plugin picks. Each card's settings follow Home Assistant's card of the same name where there is one. A Tile card has the same features as Home Assistant's, such as brightness or cover buttons. It also has the same **Vertical** layout and a [**Square**](#square-cards) one.

**Features** in a Tile card's settings lists what its entity can show under its name. Up to three show, each in a row of its own. With **Features position** set to **Inline**, the first one sits beside the name.

| Entity | Features |
| --- | --- |
| Light | **Light brightness**, **Light color temperature** and **Toggle** |
| Cover | **Cover open and close** and **Cover position** |
| Fan | **Fan speed**, **Preset modes**, **Oscillation**, **Direction** and **Toggle** |
| Thermostat | **HVAC modes** and **Target temperature** |
| Lock | **Lock commands** |
| Vacuum | **Vacuum commands** |
| Alarm | **Alarm modes** |
| Number and input number | **Numeric input** |
| Text and input text | **Text input** |
| Media player | **Media player volume slider** |
| Select and input select | **Select options** |
| Switch, input boolean, humidifier, siren and automation | **Toggle** |

- **Light color temperature** is a bar from the light's warmest white to its coolest. It is listed only for a light that takes a color temperature.
- **Cover position** is a bar from closed to open. It is listed only for a cover that takes a position.
- **Cover open and close** shows an open, a stop and a close button. **Ask before opening** and **Ask before closing** under it make that button ask first, as described under [Tap and hold](#tap-and-hold).
- **Toggle** shows an off button and an on button.
- **Fan speed** shows a button for each speed or a bar, as described below. **Preset modes** shows the fan's modes, such as Auto and Sleep, as a dropdown or as buttons, and **Modes** picks which ones.
- **Oscillation** and **Direction** each show two buttons, one for each way the fan can run. They are listed only for a fan that supports them, and so is **Preset modes**.
- **HVAC modes** shows the thermostat's modes as a dropdown or as buttons, and **Modes** picks which ones. **Target temperature** shows the target between a step down and a step up. A thermostat that holds a range, as in heat and cool, shows its low and its high target side by side.
- **Lock commands** shows a lock button and an unlock button.
- **Vacuum commands** shows a button for each command the vacuum supports: start or pause, stop, clean spot, clean rooms, locate and return to dock. **Buttons** under it picks which ones. The [Vacuum card](#vacuum-card) describes how each button behaves.
- **Alarm modes** shows a button for each mode the alarm arms in and one to disarm it. **Modes** picks which ones.
- **Numeric input** shows the value between a step down and a step up. Set **Style** to **Slider** for a bar across the number's range.
- **Text input** shows the text in a field. A tap on it opens a dialog to type another. **Show edit icon** under it adds a pencil at the end of the field. The text does not show again under the name.
- **Media player volume slider** is a bar from 0% to 100%. **Min** and **Max** under it set the part of the volume the bar covers, in percent, such as up to 50% for a loud speaker. A volume set past either end elsewhere shows at that end and stays as it is until the bar is moved.
- A run of taps on a step button sends one change to Home Assistant, a moment after the last tap.

If an alarm or a lock needs a code, a tap on its button opens a keypad to type it. A code that is not made of digits is typed on the keyboard. **Cancel**, a tap outside the dialog and back leave it and change nothing. A lock with a default code saved in Home Assistant asks for none.

A Cover card's **Position slider** fills as the cover opens. Turn on **Invert slider** under it to fill it as the cover closes, so the fill shows how much of the window is covered, as for a roller shutter. The position sent to Home Assistant and read by a screen reader stays the same. In a dashboard's code the key is `invert_position`.

A Light card has a power button and a brightness slider. Turn off **Slider** under **Controls** to leave only the row with the name and the buttons, which is as tall as a Tile card. The color temperature and color buttons change what the slider sets, so they are hidden with it. A tap on the card still opens the light's more info with all of its controls. In a dashboard's code the key is `show_slider`.

**Extra button** under **Controls** in a Light card's settings adds a round button beside the power button. With a switch, a light, a fan, an automation or an input boolean it turns that entity on and off. With a select or an input select it opens the list of its options, such as the presets of a WLED light. The option picked shows under the light's name and the card stays as tall as it is. At a large **Text scale** where both lines do not fit, only the name shows. Pick another icon with **Extra button icon** and a color with **Icon color**. In a dashboard's code the keys are `toggle_entity`, `toggle_icon` and `toggle_color`.

**Scenes** in a Light card's settings adds a row of chips under the slider. A scene or a script is a chip that runs it. A select or an input select is a chip with a drop arrow. It shows the option picked and a tap opens the list of the others, so the presets of a WLED light can go on the card of that light. With no option picked the chip shows the name of the select. Tap an entity under **Scenes** to give its chip another name, an icon and a color. In a dashboard's code the key is `scenes`.

A light changed from a native dashboard fades to its new state over 2 seconds. That covers turning it on or off and setting its brightness, its color or its color temperature, from any card and from more info. A light that cannot fade changes at once. **Transition** under **Controls** in a Light card's settings sets another number of seconds for that card, for its buttons, its slider and the more info it opens. A Tile or a Button card with a light has **Transition** under **Actions**. With **Off** no transition is sent and the light changes as it does on its own. In a dashboard's code the key is `transition`, in seconds, and any card takes it. A card that holds other cards, such as a Vertical stack, passes its transition to the ones that have none. An action that calls a light with a `transition` in its own data keeps it.

A Thermostat card shows the target temperature on a ring, with a step down and a step up beside it. A thermostat that holds a range, as in heat and cool, shows its low and its high target on the ring instead, each with a knob of its own. Drag a knob to move that target, or tap the low or the high target in the middle of the ring to pick the one the step buttons move. The low target stops at the high one. The **Compact** layout and the thermostat's more info show both targets the same way.

A fan's Tile card can show **Fan speed** under its name. A fan with four speeds or fewer gets a button for off and one for each speed, with the speed it runs at filled in. A fan with more speeds gets a bar to drag, which stops at the nearest speed. Each speed is sent as the percentage Home Assistant reports for it, rounded down, such as 16% for the first of six speeds. A fan with no speed control has an off and an on button. The [Fan card](#fan-card) has every control of a fan on one card.

A lock shows its state's color whether it is locked or not: green while locked, red while unlocked or jammed and orange while it locks or unlocks. A battery sensor is green from 70%, orange from 30% and red under that, and its icon follows the charge. Both apply in every theme and on Tile, Pill, Entities, Glance and Badges cards. [Colors and icons by state](#colors-and-icons-by-state) replaces these colors with others.

The Mini media player card shows and controls the player the kiosk follows, the same one as the floating player and Now Playing. That is the kiosk's own player or an [external player](sendspin.md#following-another-player), such as a Music Assistant player, a Home Assistant media player or a Sonos speaker. It follows one player at a time. A stopped Sonos speaker that still holds a track or a station shows it on the card with the play button and the volume, also right after the app starts, and the floating player and Now Playing do not come up until the music plays.

**Player** in the card's settings picks what the card shows. **This kiosk's player**, the default, is the player Now Playing shows on this kiosk. Pick a Home Assistant media player from the same list to show that player instead, such as a TV or a speaker in another room. The card then shows its track and its controls, and a tap on the artwork or the title opens its more info. A player that plays with no title, such as an LG TV or an Android TV app reported over ADB, shows the name of the app instead. With no app name it shows its source, or its own name when it has no source either. An idle player that still reports its track, such as a Music Assistant player a while after a pause, stays on the card with its track, so the play button starts its queue again. A player that is idle with no track, such as a Sonos a while after a radio station stops, shows **Nothing playing** and keeps its play button and its volume, so the play button starts what it played last. The **Music Library** button is not available, because the library plays on the player the kiosk follows. Pick **This kiosk's player** at the top of the list to go back.

A Home Assistant media player that can be turned on or off, such as a TV or a receiver, gets a power button in the top right corner of the card. A tap turns the player on while it is off or in standby and off the rest of the time. The button is filled in while the player is on. **Power button** under **Appearance** in the card's settings hides it. A player that Home Assistant cannot turn on or off has no power button.

A Home Assistant media player that can only turn its volume up and down, such as an LG TV that plays through a soundbar over HDMI ARC, gets a volume down and a volume up button at the right end of the controls in place of the slider. Hold a button to keep changing the volume. The speaker between them mutes a player that can be muted. The buttons show while the player is on, even when it reports no title or volume level. They are hidden on a card too narrow to keep them clear of the next track button. **Show volume** under **Appearance** hides them, as it does the slider.

When the kiosk's player plays in a Music Assistant group, the card shows how many other speakers play with it, such as **Kitchen + 1**, and its volume slider moves the whole group. The mute icon is then a speaker group button. Tap it to open **Speakers**, where **Group** has the mute button and the volume of the whole group and each speaker below it has a volume of its own. The button shows a crossed out speaker while the group is muted. It is there while **Adjust the group volume** under **Media Player** is on. With that switch off, the slider and the mute icon control only the player the kiosk follows. The **Cover** and **Poster** layouts have no volume, so they have no button. A card set to a Home Assistant media player has none either.

**Source button** under **Appearance** adds a button that switches the source of a Home Assistant media player, such as a TV or a receiver between HDMI 1 and HDMI 2. A tap lists the sources Home Assistant reports with a check beside the active one, and a tap on a source switches to it. The button is at the end of the controls, or in the top right corner when the card has no controls. On a narrow card the volume is hidden to make room for it. It is off by default. A player with no sources, or one that Home Assistant cannot switch, has no source button.

**Layout** under **Appearance** sets how the Mini media player card looks:

- **Standard** shows the artwork beside the track with the controls under them. Turn **Show controls** off to hide the buttons and the volume, which leaves only the artwork and the track and makes the card shorter. **Show artwork as background**, the source button and the power button still work.
- **Cover** fills the card with the artwork and puts the title and the artist over it. On a wide card the artwork is on the right and fades into a background color picked from it. On a narrow or tall card it covers the whole card with the words at the bottom. The card is three rows tall until you set another height, and it works from one row up.
- **Poster** centers the artwork large over a blurred copy of it, with the title and the artist below. It is about five rows tall. A card too short for the artwork looks like **Cover** instead.

**Cover** and **Poster** have no controls. A thin line along the bottom shows the progress and a pause icon shows while the player is paused. A tap anywhere on the card opens Now Playing, or more info for a Home Assistant media player. For a Home Assistant media player that can be turned on or off, **Power button** adds one in the top right corner. It is off by default in these two layouts. **Source button** works in them too.

A tap on the artwork or the title opens Now Playing, or more info for a Home Assistant media player. **Tap** and **Hold** under **Actions** in the card's settings run something else instead, such as opening another view or running an automation. To open the [Music Library](music-library.md), set **Tap** to **Navigate**, pick **Link** and enter `ks://music-library`. An action you set runs anywhere on the card except its buttons and its volume, and it also runs when nothing is playing. See [Tap and hold](#tap-and-hold).

The Clock and weather card lists the days of the weather entity's daily forecast. For an integration with no daily forecast, the days come from its twice daily forecast or else from its hourly one, as in the screensaver's [Weather forecast](screensavers.md#weather-forecast) widget.

**Weather scene** in the Clock and weather card's settings puts the time over a drawn sky across the top of the card, with the weather now under it in words. Each weather condition has its own sky at dawn, by day, at dusk and at night. The time of day comes from Home Assistant's `sun.sun` or from the kiosk's clock without it. The skies are dimmer in the dark theme.

The sky moves: clouds drift, rain, snow and hail fall, stars twinkle and lightning strikes now and then. Turn off **Animate scene** under **Weather scene** to keep it still. The scene is drawn 10 to 20 times a second depending on the weather, and less often on a kiosk with a slow GPU. It stops while the card is off screen, under a screensaver that covers the dashboard or when Android's animations are off. In a dashboard's code `weather_scene_animation: false` keeps it still.

The Digital clock card centers its title, its time and its date. **Alignment** in its settings puts all three on the **Left** or the **Right** edge of the card, such as a large clock on the left of a view with the weather on its right.

**Time format** in the Digital clock card's settings writes the time in 24 hours, in 12 hours or in 12 hours without AM/PM. The card follows the kiosk's own format until you pick one. With **Show date** on, **Date format** has these choices:

| Date format | English (US) | English (UK) |
| --- | --- | --- |
| Full, the default | Wednesday, December 23 | Wednesday 23 December |
| Short | Wed, Dec 23 | Wed 23 Dec |
| Numeric | 12/23 | 23/12 |
| Numeric with the year | 12/23/2026 | 23/12/2026 |

The list shows each one as today's date in the language and region of the kiosk.

Pick **Custom** in either list to type your own format with these letters:

| Letters | Writes |
| --- | --- |
| `EEE`, `EEEE` | Wed, Wednesday |
| `d`, `dd` | The day, such as 5 or 05 |
| `M`, `MM`, `MMM`, `MMMM` | 12, 12, Dec, December |
| `yy`, `yyyy` | 26, 2026 |
| `H`, `HH` | The hour from 0 to 23, such as 9 or 09 |
| `h`, `hh` | The hour from 1 to 12, such as 4 or 04 |
| `mm`, `ss` | Minutes and seconds |
| `a` | AM or PM |

Uppercase and lowercase letters are different: `MM` is the month and `mm` is the minutes. `EEE d MMM` writes Wed 23 Dec and `H:mm` writes 9:05. Put words in single quotes, such as `EEEE 'the' d`. Names of days and months are in the kiosk's language. A custom time shows seconds only if it has `ss`, so **Show seconds** is hidden.

The Digital clock card draws in the skin's font with a light time. **Font Family** in its settings picks one of the [Clock screensaver's fonts](screensavers.md#clock) for the title, the time and the date. **Font weight** sets how heavy the time is, from **Light** to **Black**. **Bold** and **Black** make the date heavier too, which helps a clock over a busy background picture stay readable from across the room. **Default** in either row keeps the card as it is, except that Nunito is bold until a weight is set. A font with a single weight, such as LCD or Casual, only gets heavier at **Bold** and **Black**.

An entity with a picture, such as a person with a photo, shows the picture in place of its icon in Entities and Glance cards, as in Home Assistant. A Tile card shows it with **Show entity picture**. An icon set on the card or the entity in the card's list replaces the picture.

A Button card shows its entity's icon and name. **Show name**, **Show icon** and **Show state** under **Appearance** pick what it shows, such as the icon alone on a small button or the name alone on a wide one.

A Tile or Button card shows the brightness of a light that is on, such as 20%. **Light state** under **Appearance** picks what it shows:

| Light state | Shows | `state_content` |
| --- | --- | --- |
| Brightness, the default | 20% | `brightness` |
| On/Off | On | `state` |
| Color temperature | 2700 K, or the brightness while the light shows a color | `color_temp_kelvin` |

- A light that is off shows Off with all three.
- **Color temperature** is only listed for lights that support it. A light that does not dim always shows On or Off, so its card has no **Light state**.
- On a Tile card, set **Secondary info** to **State**. On a Button card, turn on **Show state**.
- The last column is the value of `state_content` in a dashboard's code. A Tile card pasted from Home Assistant keeps the one it has.

A Tile card and a Light card have **Show name** under **Appearance** too. With it off, a Tile card shows its icon and its state, and a Light card keeps its buttons and its slider. In an Entities card, tap an entity under **Entities** and turn **Show name** off to hide the name of that row alone. A name typed under **Name** is kept while it is hidden. A card pasted from Home Assistant with `name: ""`, which Home Assistant writes when its Name field is emptied, shows no name here either.

A Picture card shows the image at **Image URL**, or the picture of the entity under **Image entity**, such as a person's photo. Pick an **Entity** to show its name and state across the foot of the picture, as Home Assistant's Picture entity card does. A photo of a car can show the state of its charger that way. **Show name** and **Show state** turn each one off, and the one left shows in the middle. **Show last updated** adds the date and time Home Assistant last updated the entity and is off by default. A tap or a hold on a picture with an entity opens the entity's more info, unless **Tap** or **Hold** pick another action. Set **Tap** or **Hold** to **Full screen** to open the picture over the whole screen. Pinch or double tap to zoom, drag to pan and tap the close button or go back to leave. The picture of an **Image entity** keeps following the entity while it is open, so a vacuum's map updates as the vacuum moves.

For the time a snapshot was taken, pick an `image` entity under **Entity**, turn **Show last updated** on and turn **Show state** off. The card then shows the time of the entity's picture. On a `camera` entity the time does not tell when the picture was taken, since Home Assistant updates every camera at least every five minutes to renew its access token. If your camera has a sensor that changes with each snapshot, pick that sensor under **Entity** instead.

An input select or a select picks its option from a list, as in Home Assistant. In an Entities card its row shows the option with a drop arrow. A Tile card can show it under the name with the **Select options** feature. Its more info lists every option with the one picked checked. A tap on any of them picks it. A select with no option picked shows as Unknown and still opens its list, as a WLED preset does while the light is not on a saved preset.

### Text and number helpers

A tap edits the value of an `input_text`, `text`, `input_number` or `number` entity. It works on a Tile, Button or Pill card and on the value in a row of an Entities card. The icon and name of the row open more info, which shows the whole text and edits it the same way. Set the card's **Tap** to **More info** to open that first.

- A text opens in a field with the keyboard. **Confirm** stays off until the text has the length and the pattern set in Home Assistant, and a line under the field says what is missing.
- A number opens between a step down and a step up, and can be typed too. The line under it shows the entity's lowest and highest number and its step. The step also sets the decimals, so a step of 0.5 takes 19.5 and a step of 1 takes whole numbers only.
- A text with its mode set to password shows as dots on every card. Its dialog starts empty, so nobody at the kiosk can read the stored one.
- Nothing changes in Home Assistant until you tap **Confirm**. The dialog closes on its own if nobody touches it for a minute.

**Show edit icon** in an Entities card's settings puts a pencil beside the values a tap edits. It is off by default.

### Square cards

**Layout** in a Tile or Button card's settings has **Square**: the icon at the top left and the name over the state at the bottom left. Give the cards a width of 4 or 6 of 12 columns to put two or three in a row. The card is two rows tall and grows for a Tile card's **Features**.

**Corner** puts something in the top right corner of a square Tile card:

| Corner | What it shows |
| --- | --- |
| Icon | An icon, an arrow until you pick one under **Corner icon**. A tap on it is a tap on the card. |
| Entity | The icon of another entity in the color of its state, such as the speaker of a room. A tap opens its more info. |
| Button | A button that turns an entity on or off, or locks and unlocks a lock. |
| Switch | A switch for an entity. |

**Corner entity** picks the entity. Left empty, it is the card's own. **Corner action** gives the entity's icon or the button another action. The corner is left out of a card too narrow for it.

Any Tile card can show other entities under its name, such as the temperature and the humidity of a room. Set **Secondary info** to **Entities** and add them. They show in one line, such as `27.4 °C · 46 %`. Tap one to give it a name, which goes before its state. **Color dot** picks an entity whose color shows as a dot in front of them. For a temperature it goes from blue when cold to red when hot, and for any other entity it is the color of its state.

A Heading card can show the same at its right end. Set **At the right end** to **States** for the states of its entities or to **How many are on** for a count, such as `3 of 5 on`.

### Icons

Icons are [Material Design Icons](https://pictogrammers.com/library/mdi/), the set Home Assistant uses. The whole set is in the app, so an `mdi:` icon shows with no network.

Icons from [Custom brand icons](https://github.com/elax46/custom-brand-icons) show too. If an entity has a `phu:` icon in Home Assistant, the same icon shows on the kiosk: on cards, in the pickers, in At a Glance and in notifications. Once Home Assistant has the pack, the icon picker lists its icons under a **phu** chip next to **mdi**.

- The pack must be version 2026.11.1 or newer, installed as a dashboard resource the way HACS installs it.
- The kiosk reads an icon from Home Assistant the first time it shows and keeps it. After that it shows at once, also while Home Assistant cannot be reached.
- Icons from other icon packs are not read and show a default icon in their place.

### Colors

Most cards have a **Background color** and many have an **Icon color**. Tap the color circle to pick one. To type a color, tap the values at the top of the color picker and enter it as hex, such as `#FFB347`, or as RGB, such as `255, 179, 71`. An opacity can follow, as in `#FFB34780`, `rgba(255, 179, 71, 0.5)` or `255, 179, 71, 50%`. **Opacity** in the color picker makes the color see-through, so the dashboard's background shows through the card. A see-through color under **Recent** shows over a checkerboard, and a tap on it sets its opacity too. A see-through color is saved as `#rrggbbaa`, the hex color with its opacity last, as CSS writes it. Cards written by hand can also use `rgba(30, 136, 229, 0.5)`.

On **Glass**, the opacity sets how strongly the color tints the glass. At 100% the tint is as strong as before, and lower values let more of the glass show through. On **Notebook** it sets how strongly the marker covers the paper. On **Wood** the color stains the wood, the grain shows through it and the opacity sets how deep the stain is.

Turn **Show card background** off under **Appearance** to draw a card with nothing behind it, as part of the page. A Mini graph under a heading is a good example. Its buttons and sliders take a color that stands out on the page. The setting works in every skin and is on by default. A Heading, a Separator, a Picture, a Map and the cards that hold other cards do not have it, and a Badges card has its own as described under [Badges](#badges). In a dashboard's code it is `show_background: false`. **Background color** is kept on the card and shows again when the background is back on.

In an Entities, Glance or Badges card, each entity can have an **Icon color** of its own. It shows while the entity is on. Turn on **Icon colors when off** to keep each entity's own color while it is off too. An entity that is neither on nor off, such as a sensor, always shows its color. A badge can have a **Background color** of its own as well.

A dashboard written by hand can give a color by name, such as `red`, `amber` or `black`. Four names stand for a color of the skin, so they change with the skin and with light and dark mode:

- `text` is the color of the text on a card.
- `primary` and `accent` are the skin's accent color.
- `disabled` is the color of an icon whose entity is off.

Use them as the `color` and `background_color` of a card, of an entity in an Entities, Glance or Badges card and of an entry of `color_rules`. To keep an icon dark on a light skin and light on a dark one, use `text`. `black` stays black on both.

### Colors and icons by state

**Colors and icons by state** in a card's settings changes the card's icon and colors with the state of its entity. A window's card can be green while the window is closed, amber while it is open and red while Home Assistant cannot reach it. A washer's card can show one icon while it runs and another once it is done. On a card that has no entity icon to change the group is **Colors by state**.

Tap **Add color or icon**, pick an **Icon**, an **Icon color**, a **Background color** or any of them together and set the conditions they show under. A new entry starts with an **Entity state** condition on the state the entity is in now. The conditions are the ones [Visibility](#visibility) has, so a color or an icon can also follow a number, the time or who is at the kiosk.

- A condition with no entity picked reads the card's own entity. Pick an entity to read another one, such as an alarm that turns a card red.
- The entries are checked in order. The icon is the first **Icon** whose conditions are met, the icon's color is the first **Icon color** and the background is the first **Background color**. While none is met, the card keeps its own icon and colors.
- An icon color from this list shows whatever the state, also while the entity is off.
- An icon from this list shows in place of the card's own icon. Where the card shows entity pictures, it shows in place of a person's photo too.
- **Flash** makes the entry's color or icon pulse smoothly (`pulse`) or switch cleanly on and off (`blink`) while its conditions are met, with **Flash speed** set to `slow`, `normal` or `fast` (or a cycle duration in milliseconds between 400 and 10000 in code).
- Tile, Button, Cover, Fan, Vacuum and Pill cards take an icon and both colors. Light, Statistic and Mini graph cards take an icon and a background color. So does a Thermostat card with **Compact style** on, since its dial has no icon. Other cards that have a **Background color** take only that one.
- On an Entities, Glance or Badges card, the list applies to each entity by its own state, so one list covers every window on a Badges card. Entities and Glance cards change the icon and its color. A badge takes a background color too.
- A badge also has **Colors and icons by state** of its own in its settings, for one badge that follows other colors or icons than the rest. They are checked before the card's. A condition with no entity picked reads the badge's entity.

A dashboard written by hand keeps the list as `color_rules` on the card:

```json
{
  "type": "tile",
  "entity": "binary_sensor.kitchen_window",
  "color_rules": [
    { "conditions": [{ "condition": "state", "state": "off" }], "icon": "mdi:window-closed-variant", "background_color": "green" },
    { "conditions": [{ "condition": "state", "state": "on" }], "icon": "mdi:window-open-variant", "background_color": "amber" },
    { "conditions": [{ "condition": "state", "state": "unavailable" }], "color": "red", "background_color": "#7f1d1d" }
  ]
}
```

### Badges

A **Badges** card shows a row of small chips, each with an entity's icon and state, as the badges at the top of a Home Assistant view do. **Show name**, **Show icon**, **Show entity picture** and **Show state** apply to every badge. **Show entity picture** shows a person's photo in place of the icon. With **Show state** off, a badge shows its name in the state's place and **Show name** reads on. Turn **Show name** off as well to leave only the icon or the picture in a round badge. A tap opens the entity's more info and a hold does nothing, unless **Tap** and **Hold** under **Actions** pick another action for all the card's badges.

Turn off **Show background** to drop the chips and leave each badge as its icon and its text, as the badges of a Home Assistant heading look. The name and the state then share one line. A line of these badges is as tall as a Heading card, so a Heading card and a Badges card side by side in a **Horizontal stack** line up as a title with its badges. Background colors do not apply while it is off.

Tap a badge in the card's **Entities** list to open its own settings, with **Back** to return to the card:

- **General** sets its entity, name, icon, icon color and background color, and whether it shows its name, icon, entity picture and state. These start as the card's and follow it until the badge sets its own. A **Background color** makes one badge stand out from the rest, such as a red one for a warning, while the others keep the card's. Its name, state and icon stay readable on the color in every skin.
- **Actions** sets what a tap and a hold on the badge run, such as a script or a view. **Default** runs the card's action.
- **Colors and icons by state** changes the badge's icon, icon color and background color with its state, as described under [Colors and icons by state](#colors-and-icons-by-state).
- **Visibility** shows the badge only while its conditions are met, such as a garage door badge only while the door is open or a weather alert badge only while an alert is active. The badges around it close the gap. When none of the card's badges show, the card takes no room.

The editor shows every badge, its conditions met or not.

### Gauges

A **Gauge** shows a sensor's value between **Min** and **Max**, 0 to 100 unless you set them. Its **Style** picks how:

- **Classic** is Home Assistant's half circle, with the value inside it.
- **Ring** is a ring open at the bottom, like the Thermostat card's dial.
- **Bar** is a straight bar with the name and value above it.

**Colors by value** colors the gauge by the range the value is in. Each color applies from its value up to the next one. **Needle** shows every color range along the gauge and points a needle at the value. **Unit** replaces the entity's own unit.

A dashboard with Home Assistant's `gauge` card shows it as a Classic gauge, with its `segments` or its older `severity` colors. A segment's `label` shows in place of the value while the value is in that segment.

### Statistics

**Statistic** under **Information** shows one number from an entity's long term statistics, as Home Assistant's statistic card does. Pick the **Entity**, a sensor that Home Assistant keeps statistics for, then what to show and the time it covers.

| Setting | What it does |
| --- | --- |
| Statistic | **Average**, **Min** or **Max** of the entity's value over the period, or **Change**, how much it went up or down. Use **Change** for a meter that counts up, such as the energy used. |
| Period | **Today**, **Yesterday**, **This week**, **Last week**, **This month**, **Last month**, **This year** or **Last year**. |
| Unit | The unit after the number. Left empty, it is the entity's. |

- A new card starts on **Today**, with **Change** for a meter that counts up and **Average** for any other entity.
- The card reads the number when it shows and every 5 minutes after that.
- An entity that Home Assistant keeps no statistics for shows `-`.
- A tap opens the entity's more info.
- In a dashboard's file the card's type is `statistic`, with `stat_type` and `period` as Home Assistant's card writes them. A period of another kind, such as a rolling window, can be typed in the [code editor](#editing-as-code).

### Timers card

A **Timers** card, under **Controls** in **Add card**, shows the kiosk's timers on the dashboard, the ones set by voice, by hand and shared by other kiosks. Pair it with **Show timers as** set to **Audio only** under **Settings > Timers** to keep the timers on the dashboard and off the rest of the screen.

**Style** picks how each timer shows the time it has left:

| Style | What it shows |
| --- | --- |
| Bar | The time over a bar that empties as it runs, with a knob where it ends. A paused timer's bar is striped. |
| Fill | The timer's row or tile is filled with its color as far as the time left reaches, with a bright edge where it ends. |
| Ring | A dial of ticks around the timer, lit for the time left. In tiles the time sits inside the dial. |
| Flip Clock | The time on flip cards, minutes and seconds, with the hours for a timer of an hour or more. |

**Layout** puts each timer in a row (**Horizontal**) or in tiles side by side (**Vertical**), as many to a line as the card's width holds.

- A paused timer turns amber. A finished one turns red and glows, with **Time's up** and **Dismiss**. Finished timers come first, then the running ones by when they end, and the paused ones last.
- A running timer has a minute more (**+1**), **Pause** or **Resume** and **Cancel**.
- **Title** puts a title and a timer icon over the card. Leave it blank for a card without them.
- The plus sets a timer of any length on the card. It is in the header of a card with a title. Without one it is beside the quick timers, or a **Set a timer** button at the foot of the card. **Timer input** picks how: **Buttons** starts at 5 minutes with a minute less or more and buttons that add 5, 10 and 30 minutes, and **Keypad** takes the digits from the right, as on a microwave, so 1, 3, 0 is a minute and a half. **Start** starts it and the cross closes it.
- **Quick timers** picks the lengths offered as buttons under the timers, 1, 5, 10 and 15 minutes until set. One tap starts a timer of that length.
- On a narrow card, such as one at half width, each timer's buttons are on a line under it and the quick timers take as many lines as they need.
- While you edit the dashboard and no timer runs, the card shows two sample timers so you can see the style you pick. Their buttons do nothing.
- Starting timers needs native Voice Satellite on the kiosk, as in the Timers view. Without it the card still lists and controls the timers.
- The card is as tall as what it shows and grows and shrinks as timers come and go. Add a **Kiosk state** condition under **Visibility** and pick **Timer running**, **Timer paused** and **Timer ringing** to show it only while there is a timer. With **Timer running** alone, the card is hidden when the timer is paused or finished, and **Resume** and **Dismiss** with it.

### Time Alarm card

A **Time Alarm** card, under **Controls** in **Add card**, shows the kiosk's [alarms](alarms.md) on the dashboard. You can set an alarm, turn one on or off and skip the next one without leaving the page.

**Layout** picks how the alarms show:

| Layout | What it shows |
| --- | --- |
| List | A row for each alarm with its time, its name, the days it repeats on and a switch. The next one has the time until it rings. |
| Tiles | A tile for each alarm, two to a line where the card has the room, with the seven days under the time. |
| Next alarm | The next alarm in large text with the time until it rings, over a line for each alarm after it. |
| Ring | The next alarm inside a dial of ticks, lit for the time left. |
| Flip Clock | The next alarm's time on flip cards. |
| Week | The next seven days, each with the times that ring on it. A card half a section wide shows four days. |
| Compact | The next alarm on one row, the size of a Tile card. |

- **Title** puts a title and an alarm icon over the card. Leave it blank for a card without them.
- The plus sets an alarm on the card. It is in the header of a card with a title. Without one it is beside **Skip**, or a **Set an alarm** button at the foot of List, Tiles and a card half a section wide. **Alarm input** picks how: **Wheel** turns to the time and **Keypad** takes its digits. Pick the days it repeats on or none for a one time alarm, then tap **Set**. Tap **Edit** in the message that follows to give it a name, music or a sunrise.
- Tap an alarm to open its details in the Alarms view.
- **Skip** leaves out the next ring. The card then shows which ring is skipped with an **Undo** until its time is past. Turn it off with **Skip button** in the card's settings.
- A snoozed alarm turns amber and has a **Stop** button.
- **Accent color** colors the icon, the switches, the days, the dial, the time left and the **Set** button. The card uses the skin's accent until you pick one. A snoozed alarm stays amber.
- **Alarms to show** sets the most alarms listed in List, Tiles and Next alarm. The rest are counted in a line such as **+3 more**.
- **Show alarms that are off**, on until you change it, lists the alarms that are switched off in List and Tiles. The other layouts only show alarms that ring.
- In Compact, **Set an alarm** opens the Alarms view, since one row has no room for the wheel.
- A user whose role does not allow alarms sees them but cannot turn them on or off, set one or skip one. **Stop** still works.
- While you edit the dashboard and no alarm is set, the card shows sample alarms so you can see the layout you pick.
- Times follow **24-hour clock** under **Settings > Alarms**.
- The card is as tall as what it shows. Add a **Kiosk state** condition with **Alarm ringing** under **Visibility** to show a card only while one rings.

### Calendar card

A **Calendar** card, under **Information** in **Add card**, shows the coming events of the calendars set under [Settings > Calendar](calendar.md#adding-calendars). Each calendar keeps the name, the color and the person it has there. A tap on the card opens the [calendar](calendar.md).

**Layout** picks how the events show:

| Layout | What it shows |
| --- | --- |
| Agenda | Today and the days after it, each date beside its events. Every event has a bar in its calendar's color, its time and its location. Today's date is tinted. |
| Up next | The next event in large text, with the time until it starts and the people it is for. The events after it take one line each. While an event is on, the card shows **Now**, the time left and a bar that fills as the event passes. |
| Week strip | Today and the six days after it in a row, each with a dot for every calendar with an event that day, over what is left of today. |
| Compact | The next event on one row, the size of a Tile card. A card half a section wide leaves out the time until the event starts, and shows the time left in place of the times of an event that is on. |

- **Calendars** picks the calendars the card shows. With all of them picked, the calendars hidden with their chips in the calendar are left out, as in the Up next widget.
- **Days to show** sets how many days Agenda lists, from 1 to 7. It starts at 3. A day with no events is left out, except today. The other layouts look 7 days ahead.
- **Events to show** sets the most events listed. It starts at 6 in Agenda and at 3 in Up next and Week strip. The rest are counted in a line such as **+3 more**. Set it to 1 in Up next to show the large event alone.
- **Location** off leaves out where each event is.
- **Title** puts a title over the events.
- An event that is over is left out. An event on several calendars shows once, with each calendar's color in its bar. An event that runs over several days is listed on its first day, and on today once it started.
- Times follow **24-hour clock** under **Settings > Calendar**.
- Agenda, Up next and Week strip are as tall as what they show. Compact is always one row.
- With no events in its days the card shows **Nothing planned**. Add a condition under **Visibility** to hide it instead.

**Tap** under **Actions** starts at **Default (Open the calendar)**. **Calendar view** under it picks the view the calendar opens on: **Default view**, **Day**, **Week**, **Month** or **Schedule**. Any other [action](#tap-and-hold) takes its place.

In a dashboard's code the card is `type: calendar` with `layout` (`agenda`, `up-next`, `week` or `compact`), `calendars`, `days`, `events`, `show_location`, `title` and `calendar_view`.

### To-do card

A **To-do** card, under **Information** in **Add card**, shows the [to-do lists](todo.md) of Home Assistant as **Settings > To-do** names and colors them. A checkbox on the card checks an item off. A tap anywhere else opens the [To-do](todo.md) view on the card's list.

**Layout** picks what the card shows:

| Layout | What it shows |
| --- | --- |
| List | One list: its name with its count of open and overdue items, then the items with their checkboxes and due dates. |
| Chips | One list's items as small pills, a tap on one checks it off. It suits a shopping list. |
| Today | The overdue items and the ones due today from every list, each with a dot in its list's color. |
| Lists | One row for each list with what is next on it and its count. A tap on a row opens that list. |
| Compact | One list on one row, the size of a Tile card: what is next on it and its count. A card half a section wide shows the count alone. |
| Count | One list's number of open items in large text, with how many are overdue and a ring that fills as items are completed. It starts half a section wide and two rows tall. |

- **To-do list**, under **General**, picks the list for List, Chips, Compact and Count. **Lists**, under **Appearance**, picks the ones Today and Lists keep to, all of them at first.
- **More lists**, under **Appearance**, adds other lists to a List or Chips card. The card then has a chip for each list in place of the list's name, with its count of open items and a red dot when one is overdue. A tap on a chip shows that list. The card starts on its **To-do list**, and the plus and a tap on the card follow the list shown. In a dashboard's code the lists go under `more_lists`.
- **Items to show** sets the most items listed, from 1 to 30. It starts at 5, and at 8 in Chips. The rest are counted in a line such as **+3 more**.
- **Completed items** also lists up to five completed items under the open ones of a List card.
- **Due dates** off leaves the due dates out of a List card.
- **Add button** off takes away the plus, which asks for a name and adds it to the list. The plus also goes with **Allow adding and editing items** off under **Settings > To-do** and on a list that takes no new items.
- **Ask before checking off** asks before an item is checked off. Off, the item is checked at once and a toast offers **Undo** for a few seconds.
- **Title** replaces the list's name, or the heading of Today and Lists. On a card with more lists it goes over the chips.
- List, Chips, Today and Lists are as tall as what they show. Compact is always one row and Count two.
- A card whose list was never picked or is gone says **No list picked**. While Home Assistant is unreachable the card dims, says so and nothing can be checked.

**Tap** under **Actions** starts at **Default (Open the to-do lists)**. Any other [action](#tap-and-hold) takes its place.

In a dashboard's code the card is `type: todo` with `layout` (`list`, `chips`, `today`, `lists`, `compact` or `count`), `entity`, `lists`, `items`, `show_completed`, `show_due`, `add_button`, `confirm` and `title`.

### Energy flow card

An **Energy flow** card, under **Information** in **Add card**, shows live power between the grid, solar, a battery, your home and single devices. It reads power sensors in W or kW and needs at least one for the grid, solar or the battery. A part with no sensor is left out.

The card also shows energy in place of power, as Home Assistant's energy distribution card does. **Period** under **Appearance** picks which:

| Period | What the card shows |
| --- | --- |
| Now | What each sensor reads. With power sensors that is live power in W or kW. With energy sensors in Wh or kWh it is their reading in kWh, which suits meters that count one day on their own. |
| Today, Yesterday, This week, Last week, This month, Last month, This year, Last year | What energy meters counted over that period, in kWh, from Home Assistant's long term statistics. |

**Sensors** under **Appearance** picks where the card's meters come from:

- **Set on this card** uses the sensors picked in the card's settings. Over a period each part takes energy meters that count up without end: the energy from the grid under **Energy** and the energy returned to it under **Energy to the grid**, solar's production, and the battery's energy out under **Energy** with its energy in under **Energy while charging**.
- **Home Assistant's Energy settings** uses the grid, solar, battery, gas and water sources set under **Settings > Dashboards > Energy** in Home Assistant, so the card needs no sensor of its own. Several sources of one kind add up to one circle. The card then always has a period, which is **Today** until another is picked. Each part keeps its name, icon and colors in the card's settings. The card's own **Devices**, **Low-carbon** sensor, **Charge level** and **Outage sensor** still apply.

Over a period the card works as Home Assistant's energy distribution card does:

- It asks for the statistics in rows of an hour for up to three days, of a day for up to five weeks and of a month for whole months beyond that. It works out where the energy went in each row and adds the rows up. Solar that fed the grid at noon is then never counted as what charged the battery at night.
- The numbers follow Home Assistant's long term statistics, which it writes once an hour, and are read again every 5 minutes.
- The grid shows both directions when both counted something, and so does the battery. The battery's charge shows only for a period that has not ended.
- Energy is always written in kWh, with two decimals under 10 kWh, one under 100 kWh and none from there on. **Decimals** shifts all three.
- A dot moves faster the larger its line's share of all the energy on the card.

**Layout** picks how the card shows:

| Layout | What it shows |
| --- | --- |
| Flow | A diagram. Solar is on top, the grid on the left, home on the right and the battery under it. A dot moves along each line that carries power, faster as the power rises. Home's ring shows how much of its power comes from each source. |
| List | The same readings as rows, for a narrow card. |
| Compact | Home on one row, the size of a Tile card, with solar, the grid and the battery's charge beside it while they fit. |

Each part has a group of its own in the card's settings:

- **Grid** takes one **Power** sensor that reads above zero from the grid and below zero to it. A meter with a sensor for each direction takes the second under **Power to the grid**. **Flip direction** is for a sensor that reads the other way. An arrow in the circle points right while power comes from the grid and left while it goes to it. **Both directions** shows the two readings together.
- **Outage sensor** under **Grid** shows the grid as out while that sensor has the state under **State in an outage**, which is `off` until set. The grid's icon changes, its ring turns red and its line stops.
- **Solar** takes its **Power** sensor.
- **Battery** takes one **Power** sensor that reads above zero while the battery discharges and below zero while it charges, or a second sensor under **Power while charging**. **Charge level** shows the charge in the circle and the icon follows it. An arrow points down while the battery charges and up while it discharges.
- **Home** needs no sensor. It is the power that reaches it from the grid, solar and the battery. With a **Power** sensor of its own, home shows that reading.
- **Low-carbon** takes a fossil fuel percentage sensor, such as the one the Electricity Maps integration adds, and shows how much of the grid's power is low-carbon. Turn on **Low-carbon percentage** for a sensor with the low-carbon share. Over a period Home Assistant works out the fossil part of each hour's energy from the grid, as it does for its own card.
- **Gas** and **Water** each take a meter and stand by home, gas over it and water under it, with a line that runs into home. Water alone stands over home. They show their own unit, or kWh for a gas meter that counts energy. Devices move one column out to make room.
- **Devices** lists up to 8 power sensors, such as an air conditioner or a car charger. A tap on a device opens its name, icon, color, **Hide below** and **Detail sensor**. **Hide below** leaves the device off the card while its reading is under that value, such as the standby watts of a car charger. It starts at **Off**. Existing cards with `hide_at_zero: true` still hide at 0 W. The device using the most power comes first unless **Sort devices by power** is off.
- A device whose sensor measures neither power nor energy, such as a second water meter in L, shows its own number and unit. Over a period it shows what the meter counted.
- A device keeps what its own sensor measures: an energy meter on a card of power reads in kWh.

Every part takes a **Name** and an **Icon**. The grid, solar, the battery, low-carbon, gas, water and each device take colors of their own. Home's icon takes the color of the source that gives it the most. A **Color** of its own under **Home** sets the color of home's icon and number. Home's ring stays split by what feeds it. **Detail sensor** adds the state of a second sensor in small text in the circle, such as the energy made today.

In Flow the first two devices stand over and under home. Each two more take a column to the right while the card is wide enough, each with a line of its own from home, and the rest are listed as chips under the diagram. A card too narrow for the diagram draws the list.

**Display** has how the card draws:

- **Moving dots** off stops the dots. They are drawn 30 times a second while power moves, so turning them off saves that work on a slow panel.
- **Lines with no power** draws those lines **Dimmed**, **Shown** in their color or **Hidden**.
- **Line width** and **Circle width** set how thick the lines and the rings of the circles are, from 1 to 8 px. They start at 2 and 3. Lines that run side by side keep further apart as they get thicker.
- **Show kW from** sets the watts from which a reading is written in kW. It starts at 1000 W. **Decimals** sets the decimals of a reading in kW or kWh.
- **Fastest dots at** sets the power at which a dot moves its fastest. It starts at 2 kW, as in power-flow-card-plus. Raise it where the lines often carry more, so the dots still tell a little power from a lot. A card with a period does not have it.

Flow and List are as tall as what they show, and Compact is always one row. With solar, the battery and the grid, Flow is 6 rows of the grid tall. **Rows** under **Size** make the card taller and the circles spread to fill it. A sensor that is unavailable grays its circle and shows no number.

A tap on a circle or a row opens more info for its sensor. A **Tap** action of the card's own under **Actions** runs on a tap anywhere on the card in its place, such as a link to a view with more energy cards.

In a dashboard's code the card is `type: energy-flow` with `layout` (`flow`, `list` or `compact`), `title`, `period` (written as the Statistic card's, such as `calendar: {period: day}` for today, and left out for now), `source` (`energy` for Home Assistant's Energy settings, left out for the card's own sensors), the objects `grid`, `solar`, `battery`, `home`, `low_carbon`, `gas` and `water`, the list `devices`, and `dots`, `idle_lines`, `line_width`, `circle_width`, `sort_devices`, `kilo_from`, `kw_decimals` and `max_power`. Each part's sensor is its `entity`.

### Fan card

A Fan card shows a fan's icon, name and speed with the controls the fan supports. It can also show the light of a ceiling fan.

| Layout | What it shows |
| --- | --- |
| Horizontal | The icon beside the name with the power button at the end and the other controls in rows under them. |
| Vertical | The icon over the name with the controls in rows under them. |
| Compact | One row, with the speed, the light and the power button beside the name. A new compact card spans the section. On a narrow card the speed is left out first, then the light. |
| Ring | The speed as a ring around a large icon. Drag along the ring to set the speed. |

- **Controls** picks what shows: **Fan speed**, **Preset modes**, **Oscillation**, **Direction** and **Power button**. Only the ones the fan supports are listed. The Compact layout has the speed and the power button.
- **Fan speed** is a button for off and one for each speed on a fan with four speeds or fewer, and a bar to drag on a fan with more. The bar and the ring stop at the fan's own speeds. If the fan runs in a preset mode that reports no speed, such as Auto on an air purifier, no speed is picked.
- **Direction** is one button that is lit while the fan runs in reverse. **Oscillation** is one button that is lit while the fan turns from side to side.
- **Light** picks the light of a ceiling fan, which is an entity of its own in Home Assistant. It takes a light or a switch. Its button turns it on and off, and a hold on the button opens the light's more info. A light that dims has its brightness beside the button, except in the Compact layout.
- **Animate icon** turns the icon while the fan runs, faster at a higher speed and the other way in reverse. It is off unless you turn it on.
- **Secondary info** picks what shows under the name: the state, when it last changed or nothing. The state is the speed while the fan runs, followed by its preset mode.

A new card is as tall as its controls. If you set its **Rows**, the controls that do not fit are left out from the end. A tap on the card opens the fan's more info. In a dashboard's code the keys are `layout`, `controls` (a list of `speed`, `preset_modes`, `oscillate`, `direction` and `power`), `light_entity`, `icon_animation` and `secondary_info`.

A fan also works on the Tile, Button, Pill, Entities, Glance and Badges cards. A Pill card of the **Slider** type sets the fan's speed.

### Vacuum card

A Vacuum card shows a robot vacuum's icon, name and state with a button for each command the vacuum supports. Its settings follow Mushroom's vacuum card, with the battery and the fan speed of vacuum-card.

| Layout | What it shows |
| --- | --- |
| Horizontal | The icon beside the name, with the buttons in a row under them. |
| Vertical | The icon over the name, with the buttons under them. |
| Compact | One row, with the buttons beside the name. A new compact card spans the section. On a narrow card the buttons that do not fit are left out from the end. |
| Large | A large icon with the fan speed and the battery above it, the name and the state under it and the buttons along the bottom. |

- **Buttons** picks which commands show: **Start / Pause**, **Stop**, **Clean spot**, **Clean rooms**, **Locate** and **Return to dock**. Only the commands the vacuum supports are listed. Start turns into Pause while the vacuum cleans. Stop is dimmed while the vacuum is docked or idle. Return to dock is dimmed while the vacuum is docked or on its way back.
- **Clean rooms** opens the vacuum's rooms, as the button in Home Assistant's own dialog does. Tap the rooms to clean in the order to clean them, then **Start cleaning**. The rooms are the Home Assistant areas mapped to the vacuum's rooms in the vacuum's settings in Home Assistant. The button only shows for a vacuum that can clean by area.
- **Entities** lists up to four entities to show under the name, each as a reading over its name, such as the cleaning progress, the current room or whether the vacuum is charging. If one of them is a charging sensor that is on, the battery of the Large layout shows a charging icon. They do not show in the Compact layout.
- **Fan speed** shows the vacuum's fan speed. Tap it to pick another. It is not available in the Compact layout.
- **Battery sensor** picks the sensor that reports the vacuum's charge. In Home Assistant a vacuum's battery is a sensor of its own, so the card needs to know which one. The charge shows after the state, or at the top of the Large layout. If the vacuum still reports its own battery level, the card shows it with no sensor picked.
- **Animate icon** moves the icon while the vacuum cleans or returns to its dock. It is off unless you turn it on.
- **Secondary info** picks what shows under the name: the state, when it last changed or nothing.

The icon is tinted while the vacuum cleans or returns to its dock and red when the vacuum reports an error. A tap on the card opens the vacuum's more info. In a dashboard's code the keys are `layout`, `commands`, `entities`, `show_fan_speed`, `battery_entity`, `icon_animation` and `secondary_info`.

A vacuum also works on the Tile, Button, Pill, Entities, Glance and Badges cards. Each one shows the vacuum icon and the vacuum's state, lit while it cleans or returns to its dock.

### Mini graphs

A **Mini graph** draws the history of one or more sensors over **Hours to show**, all on one value scale. Two choices under **Show** add axes, both off by default:

- **Value labels** puts round values up the left edge of the graph, over faint lines across it, as many as have room. A graph too short for them shows its highest and lowest readings instead. The highest label stands over its line and the lowest hangs under its own. The unit shows beside the top value when every line shares it. The card grows by the labels' room so the lines keep their height. Lower **Height** if it no longer fits the layout.
- **Time labels** puts times in a row under the graph, over faint lines down it, such as every 6 hours on a 24 hour graph. They follow the kiosk's 12 or 24 hour clock. A graph of several days shows days instead.

A dashboard with mini-graph-card's `show: labels: true` shows the value labels.

**Min** and **Max** fix the ends of the value scale. Left at **Auto**, the scale follows the readings, so a battery that sat at 15% all day fills the whole graph. With Min at 0 and Max at 100, 15% fills 15% of the graph. A reading past a fixed end is cut off at the edge. Turn on **Stretch to fit readings** to widen the scale for those readings instead, so Min and Max set the least range the graph shows. In the code editor these are mini-graph-card's `lower_bound` and `upper_bound`, and `~` before a number, such as `lower_bound: ~0`, makes only that end stretch.

More options mark up the graph. All are off by default:

- **Dot on the latest reading** under **Show** puts a dot at the end of each line.
- **Value labels on the right** puts the value labels in a column beside the graph instead of over its left edge.
- **Names under values** shows each name under its value in place of the legend row. A card with several entities that all show their value always has them there, so the option does not show for it.
- **Value beside name** puts the value on the same line as the card's name, at the right, with the icon in front of the name. The card is one row shorter, or its graph is taller if the card has a set height. On a narrow card the icon is hidden and the value is smaller if they do not fit. The option shows only when the card has a single value, since several values each need their own name. A card with several lines has it too if only one of them shows its state.
- **Name size** sets the size of the card's name on its own, from 50 to 200 %. **State size** does the same for the value. The value and the time labels keep their size, unlike with the card's **Text scale**. In the code editor it is `name_size`.
- **Name alignment** lines up the name with the **Top** or the **Bottom** of the value when **Value beside name** is on. Bottom is the default. In the code editor it is `align_name: top`.
- **Compact header** leaves only a small gap around the name and the value, so more of the card is left for the graph. Use it for small cards, such as a row of temperature sensors. The name and the value keep their size and the icon is drawn as small as the name. A card sized to its content is shorter. The option does not show with **Value beside name** on, since the name and the value are on one line there. In the code editor it is `compact_header: true`.
- **Dashed lines** picks the entities drawn with a dashed line, such as the temperature outside beside the one inside. Nothing is filled under a dashed line.
- **Shade while on** picks an entity whose time on is shaded behind the lines, such as an air conditioner on a temperature graph.
- **Range from** and **Range to** shade a range of values across the graph, such as 22 to 25 for a comfortable room. **Range name** is written inside it.

#### Bar charts

Set **Graph type** to **Bars** to draw the history as bars instead of lines. It suits readings such as energy, rain or steps. Several sensors stand side by side in their own colors.

- **Time per bar** is how much time each bar covers, from 5 minutes to 1 day. Bars start on the clock, such as at whole hours, and the ones for a day start at midnight. The last bar covers the time up to now.
- **Stack bars** puts the bars of several sensors on top of each other instead of side by side, so a stack is as tall as their sum. Use it for parts of a whole in one unit, such as the power of each circuit. The first entity is at the bottom.
- **Each bar shows** picks the average, highest, lowest, first or last reading of that time. For a sensor that counts up through the day, such as today's energy, pick **Highest** with **1 day** to see each day's total.
- The scale starts at zero. When the readings are all far from zero, such as a room between 20 and 24 degrees, it starts just under the lowest one so the bars don't all look the same. Set **Min** to 0 to always start at zero.
- Readings under zero hang below the zero line, such as power sent to the grid.
- With **Colors by value**, each bar has the color of its own value.
- Value labels stand beside the bars, not over them.

The number of bars comes from **Hours to show** and **Time per bar**, so 24 hours at 1 h is 24 bars. A bar for each day goes back a week at most in the editor. **Line width**, **Smoothing**, **Fill**, **Dashed lines** and **Dot on the latest reading** are for lines only.

In the code editor this is mini-graph-card's `show: graph: bar`, with `points_per_hour` or `group_by` for the time per bar. `stacked: true` stacks the bars. For example, a bar for each day:

```yaml
type: mini-graph
entities: [sensor.energy_today]
hours_to_show: 168
group_by: date
aggregate_func: max
show:
  graph: bar
  time_labels: true
```

### Maps

**Map** under **Information** shows people, trackers and zones on a street map, as Home Assistant's map card does. Add the entities under **Entities**: any `person`, `device_tracker` or `zone` with a position. A zone draws as a circle with its icon in the middle. Tap a person or tracker for its more info.

The map fits everything in view when it opens. Drag it to pan, pinch or double tap to zoom, and tap the recenter button to fit everything again. **Follow entities** moves the map as they move, and **Fit zones** keeps the zones in view too. **Default zoom** sets how close it shows a single place.

| Setting | What it does |
| --- | --- |
| Map style | **Auto** is light or dark as the skin. **Light** is OpenStreetMap's map as it is. **Dark**, **Gray** and **Muted** recolor it. **Custom** takes the address of your own tile server under **Tile URL**, with `{z}`, `{x}` and `{y}` in it, and `{r}` for sharper tiles on sharp screens. |
| Markers | **Picture** shows the person's picture or their initials, as Home Assistant does. **Pin** shows a pin with the entity's icon. **Dot** shows a small dot. |
| Show name | Each marker's name under it. |
| GPS accuracy | A circle around a tracker for how far off its position may be. |
| Hours to show | A trail of where each tracker went over that many hours, older stretches fainter. Off by default. |
| Pan and zoom | Off keeps the card's map where it fits, as on a wall panel where a stray swipe should not move it. Full screen still pans and zooms. |
| Show full screen button | A button that opens the map over the whole screen. |

Tap an entity in the list to give its marker its own name, icon and color. A dashboard written by hand can also set a marker's `label`, the text in place of the initials, and `focus: false` to leave an entity out of the fit.

The map comes from Home Assistant, which serves OpenStreetMap's map to its own map card since 2026.9, so the kiosk needs no internet of its own. With an older Home Assistant, the card shows the zones and markers on a plain background, unless **Custom** points it at a tile server.

### Markdown and Template cards

A **Markdown** card shows text written in Markdown and a **Template** card shows an icon with two lines. Both take Home Assistant templates. Home Assistant renders them and sends each new result to the kiosk:

- A template that reads an entity changes as soon as the entity does.
- A template that reads the time, such as one with `now()`, changes once a minute.

**Refresh interval** renders the templates that read the time again every 1, 5, 10 or 30 seconds, for text such as the time left on a timer. **Auto** leaves it to Home Assistant.

```yaml
type: markdown
refresh_interval: 1
content: >-
  {% set end = state_attr('timer.laundry', 'finishes_at') %}
  {{ ((as_datetime(end) - now()).total_seconds() | int | timestamp_custom('%M:%S', false)) if end else 'Idle' }}
```

- Home Assistant renders the template again at each refresh, so set an interval only on the cards that need one.
- The templates are refreshed only while the card is on screen.
- A template that reads no time is not refreshed. It already changes as soon as its entities do.
- In a dashboard's file the key is `refresh_interval`, in whole seconds from 1 to 60.

### Separators

A **Separator** sets cards apart. Its **Style** is a **Line** or an empty **Space** of the **Height** you pick.

- A line runs across the section, or down the middle of the card with **Layout** set to **Vertical**, such as between two cards of a horizontal stack.
- A **Name** and an **Icon** put a title on the line. **Alignment** puts the title at the start, in the middle or at the end.
- **Line style** is **Solid**, **Dashed** or **Dotted**. **Thickness**, **Line color** and **Spacing**, the room above and under the line, set the rest.

### Pills

A **Pill** card is a rounded button: the icon in a circle at its start, the name and state beside it and its sub-buttons at its end. Its **Type** sets what it does:

- **Switch** turns its entity on and off, and fills with its color while on. A light fills with its own color.
- **Slider** sets a level by a drag anywhere across the card: a light's brightness, a cover's position, a media player's volume, a fan's speed, a thermostat's target or an input number's value. The card fills up to the level, and the entity gets one call when the finger lifts. A sensor shows its value as a fill between **Min** and **Max**. For a media player, **Min** and **Max** set the part of the volume the card covers, in percent. With **Max** at 50, a drag to the far end sets 50%. A volume set above 50% elsewhere shows as a full card and stays as it is until the card is dragged. A light's slider stops at 1% unless **Slide to turn off** is on.
- **State** only shows its entity. A tap opens its more info dialog, or a dialog to edit a text or a number.
- **Name** is a title with no entity, with any tap action, such as opening a popup.

**Show** picks the name, the icon, the state and when it last changed. **Sub-buttons** adds small buttons for other entities, each with its own name and icon. A tap toggles a sub-button's entity, edits it when it is a text or a number or opens its more info dialog, and a hold always opens more info. **Show name** and **Show state** under **Sub-buttons** apply to all of them. A card two rows or taller puts its sub-buttons in a row under the name.

### Swipe and Tabs

A **Swipe** card holds several cards in one place and shows one at a time. Swipe sideways to go to the next or the previous one or tap a dot. **Auto advance** goes to the next one on its own every so many seconds, back to the first after the last. **Loop pages** lets a swipe on the last card go on to the first and a swipe back on the first go to the last, so a set of cameras can be gone through in one direction without an end. It is off unless you turn it on.

**Page dots** on a Swipe card sets where its dots go:

- **Below the cards** puts them in a row of their own under the cards. This is the default.
- **In the heading** puts them at the right end of the closest Heading card above it in the same section or popup, after the states or the count it shows. The Swipe card is then shorter by the row of dots, so it lines up with the sections next to it. With more than 8 pages the heading shows a number such as `3 / 12`, which cannot be tapped.
- **Off** hides them.

A heading takes the dots of one Swipe card. If there is no heading above the card, if it is hidden or if it already has the dots of another Swipe card, the dots show below the cards. In a dashboard's file the setting is `dots_position: heading` on the Swipe card. `show_dots: false` hides the dots.

A **Tabs** card shows a row of tabs over its cards, one tab at a time. Each tab is one card. To put several cards on one tab, make that tab a stack or a grid. A tab takes its card's name, title or heading unless you set **Name** and **Icon** under **Tab** in that card's settings. **Default tab** is the tab it opens on. **Alignment** puts the row of tabs on the **Left**, in the **Center** or on the **Right** of the card. Tabs that do not fit in the row scroll sideways.

Both are as tall as their tallest card, so they keep their size from page to page and from tab to tab. Their **Cards** and **Tabs** lists add, order and remove their cards. Tap one to open its settings. A stack on a tab opens the same way, with its own cards one level further down, and **Back** goes up a level. A Swipe or Tabs card holds any card except a popup.

### Popups

A **Popup** holds cards that show in a sheet over the dashboard. It takes no room in its section: the editor shows it as a row with its link and how many cards it holds.

- Give it a **Name** and a **Link**, such as `#kitchen`. Any tap action set to **Navigate** opens it: pick the popup in **Go to**, or type its link. A Pill card of the **Name** type makes a good button for it.
- To open a popup from another dashboard, set **Go to** to **Link** and type the dashboard's link followed by the popup's, such as `ks://dashboard/weather#forecast`. The popup opens over the dashboard on screen with its own look, so one popup can serve all your dashboards. If the link names a dashboard or popup that does not exist, a message on the screen says so.
- Its **Cards** list adds, orders and removes its cards, which lay out on the same 12 column grid as a section. A popup holds any card except another popup, a stack of several included.
- An **Entity** and an **Icon** put that entity's state in the popup's header, and a tap on the icon toggles it.
- **Close after** closes the popup on its own after that many seconds with no touch.
- A Home Assistant automation opens it with the [`open_popup`](esphome.md#open-a-native-dashboard-popup) action, such as `home#kitchen` for the popup `#kitchen` on the dashboard `home`.
- **Position** sets where this popup opens. It starts at **Dashboard default**, which follows **Position** in [Dashboard settings](#dashboard-settings).

Until you change its settings, the popup is a sheet that slides up from the bottom. A swipe down on its header, a tap outside it or back closes it, and so does moving to another view.

**Position** takes nine places:

| Position | How the popup opens |
| --- | --- |
| **Bottom** | A sheet against the bottom edge that slides up. A swipe down on its header closes it. On a phone it is as wide as the screen. |
| **Top** | A sheet against the top edge that slides down. |
| **Center** | A dialog in the middle of the screen that fades in. |
| **Left** and **Right** | A panel 16 px from that side, halfway up the screen, that slides in from the side. |
| **Top left**, **Top right**, **Bottom left** and **Bottom right** | A box 16 px from that corner that fades in, such as a small menu. |

Every position except **Bottom** has a close button in place of the handle and the swipe.

**Open where tapped** opens the popup next to the card that was tapped to open it, as a menu opens next to its button. It opens above or below the card where there is room, centered on the tap. If the card is a rail down the side of the screen, it opens beside the rail. **Position** still applies when nothing was tapped, such as when a link from Home Assistant opens the popup.

**Header** sets the row at the top of the popup:

- Turn **Show header** off to remove it, so the cards start at the top of the popup. A sheet at the bottom keeps its handle.
- **Subtitle** is the line under the name, in place of the entity's state. It takes a template that Home Assistant renders, such as `{{ states('sensor.hall_lights_on') }} lights on`.
- **Sub-buttons** adds small buttons to the right of the name, as on a [Pill card](#pills). Each is an entity with its own name and icon. A tap toggles it and a hold opens its more info dialog. In the popup's code, a sub-button also takes a `tap_action` and a `hold_action` and needs no entity.
- **Show close button** sets whether the header has a close button. **Dashboard default** follows [Dashboard settings](#dashboard-settings).
- **Close on tap outside** sets whether a tap on the dashboard outside the popup closes it. If a popup has no handle and no close button, a tap outside always closes it.

**Size** sets how large the popup is:

- **Width** and **Maximum height** take pixels or a percent of the screen, such as `860` or `70%`. Until you set them, a popup is 760 px wide and grows to 88% of the screen's height. Its cards scroll once they are taller than that.
- **Height** is **Fit to content**, **Maximum height** or **Custom**. **Fit to content** makes the popup as tall as its cards. **Maximum height** keeps it at its maximum height whatever it holds, so it stays the same size when a list grows or a tab changes. **Custom** takes pixels or a percent of the screen.

**Margins** keeps room free between the popup and each edge of the screen, in pixels. Set **Top** to 56 to keep a full height sheet below a bar at the top of the screen, or **Bottom** to 96 to lift a popup above a dock. A side left empty keeps the margin its position gives it: 16 px, or none at the edge a sheet opens against.

**Appearance** sets how the popup and the dashboard behind it look:

- **Corner radius** sets how round the corners are, in pixels up to 64. A corner at an edge the popup opens against stays square. The Notebook skin keeps its own corners, since it draws the popup in a hand-drawn box.
- **Background** sets the color of the sheet. The popup's text turns dark or light so it stays readable, and its cards take a shade of the same color. A skin draws the color in its own way, as it does a card's own background: Glass tints the glass and keeps its light text, Wood stains the board and Notebook colors the paper.
- **Backdrop dim** sets how dark the dashboard behind the popup gets, from 0% to 100%.
- **Backdrop blur** blurs the dashboard behind the popup, in pixels up to 40. Blur is off on devices with about 1 GB of memory, such as the Echo Show 5.

The popup always stays on the screen. If a width, a height or the margins are too large for the screen, they shrink to fit, so one popup works on a phone, an 8 inch panel and a large tablet.

Every row except the ones under **Header** is also under **Popup** in [Dashboard settings](#dashboard-settings), where it applies to all the dashboard's popups. A Popup card's own value takes priority over the dashboard's. **Show close button** and **Close on tap outside** are there too.

In a dashboard's [code](#editing-as-code), a popup with a fixed size and a header looks like this:

```yaml
type: popup
name: Hall
hash: hall
entity: light.hall
width: 860
height: full
max_height: 92%
margins:
  top: 56
radius: 32
background_color: '#141415'
backdrop:
  dim: 0.6
  blur: 8
subtitle: "{{ states('sensor.hall_lights_on') }} lights on"
sub_button:
  - icon: mdi:power
    tap_action:
      action: perform-action
      perform_action: light.turn_off
      target:
        entity_id: light.hall
cards: []
```

A small menu that opens next to its button, or in the bottom right corner above a dock when a link opens it:

```yaml
type: popup
hash: more
anchor: tap
position: bottom-right
margins:
  right: 16
  bottom: 96
width: 320
show_header: false
backdrop:
  dim: 0.2
cards: []
```

`height` takes `content`, `full`, pixels or a percent. `auto_close` is in milliseconds. The dashboard's keys are the same with `popup_` in front, such as `popup_width`, `popup_margins` and `popup_backdrop`. [Native dashboard keys](native-dashboard-keys.md) lists them all.

### Stacks

A **Stack** keeps several cards together as one card, which moves, sizes and copies as one. Its **Layout** puts them one under the other (**Vertical**) or side by side in equal widths (**Horizontal**). **Show as one card** draws them inside a single card with no gaps between them, such as a graph and a list of entities in one panel.

The stack's **Cards** list adds, orders and removes its cards. Tap one to open its own settings, then **Back** to return to the stack. Each card keeps its own tap and hold actions and its visibility conditions. A stack cannot hold another stack.

A dashboard with Home Assistant's `vertical-stack` and `horizontal-stack` cards shows them as stacks.

A **Grid** keeps several cards together in rows, as Home Assistant's grid card does. **Columns** sets how many stand side by side, from 1 to 6, and it starts at 3. The cards fill the rows in order, each column is the same width and each row is as tall as its tallest card. **Square cells** makes every cell as tall as it is wide instead, as Home Assistant's grid is by default. It suits cards that fill their cell, such as a Button, a Gauge or a Picture card, and it is off unless you turn it on. Use it for a grid of cards on a tab of a Tabs card or on a page of a Swipe card. Its **Cards** list works as a stack's does. A grid holds plain cards only, so it cannot hold a stack or another grid, and a stack cannot hold a grid.

### Scrolling inside a card

A Stack, Grid, Swipe or Tabs card is as tall as its cards by default, so a long list makes the whole view scroll. To keep the rest of the view in place, give the card a set height and scroll its cards inside it:

1. Open the card's settings and turn off **Fit to content** under **Size**.
2. Set **Rows** to the height you want.
3. Turn on **Scroll**.

To scroll a single card, such as a long Calendar card, put it in a Stack first. A heading above the stack stays in place.

- With **Show as one card**, the frame of the stack stays still and the cards scroll inside it.
- On a Tabs card the row of tabs stays in place and each tab scrolls on its own.
- On a Swipe card each page scrolls up and down and a sideways swipe still turns the page. **Auto advance** starts its wait over when you scroll a page.
- A drag inside the card does not scroll the view or move Compass, even at the top or the bottom of its cards. If all the cards fit, there is nothing to scroll and the drag works as it does on any other card.
- Without **Scroll**, a Stack or a Grid cuts off the cards that do not fit.

In a dashboard's code the key is `scroll: true`, and it needs a number of `rows` under `grid_options`:

```yaml
type: vertical-stack
scroll: true
grid_options:
  columns: 12
  rows: 8
cards:
  - type: calendar
```

A popup scrolls on its own and has no **Scroll** setting.

### Profile switcher

A **Profile switcher** card under **Controls** shows who is active on the kiosk and switches between the profiles set up under [Users & Roles](users.md). Its **Layout** picks how:

- **Compact** shows the active user's picture (or colored initial) and name in one card, with a tap opening the full-screen profile switcher.
- **User chips** shows a row of chips for every user allowed on this kiosk so switching takes one tap (or opens the PIN keypad for a PIN-protected user).

### Tap and hold

Each card's **Tap** and **Hold** pick what it does:

| Action | What it does |
| --- | --- |
| Default | What the card does on its own, shown in brackets. A light toggles on a tap and opens more info on a hold. A vacuum opens more info, so a stray tap does not start it. A text or a number opens a [dialog to edit it](#text-and-number-helpers). A Clock and weather card opens its weather's more info. A Calendar card opens the calendar. A Camera card opens its camera full screen, so you can turn off **Show full screen button** on a small card. An Energy flow card opens more info for the sensor of the part tapped. A Mini media player card opens Now Playing, or more info when it shows a Home Assistant media player. |
| Toggle | Turns the entity on or off. A vacuum starts cleaning, and a vacuum that is cleaning returns to its dock. |
| More info | Opens the entity's details, with its controls. |
| History | Opens the entity's details on its [history](#history). |
| Full screen | Opens a Picture card's picture over the whole screen. Only a Picture card has it. |
| Perform action | Runs a Home Assistant action, with its target and data. |
| Navigate | Goes to another view of the dashboard. |
| Kiosk Satellite action | Runs one of the kiosk's own actions, such as opening the calendar or starting the screensaver. |
| Nothing | Does nothing. |

**Ask to confirm** under an action asks before the action runs, with **Cancel** and **Confirm**. Use it for an action that should not run from a stray tap, such as unlocking a door. **Question** sets what it asks, and it asks **Are you sure?** when the field is empty. The question shows over a popup or a more info dialog when the action runs from one. If nobody answers within a minute, the question closes and the action does not run. Default and Nothing have no **Ask to confirm**, so pick the action itself, such as Toggle, to have it ask. It is saved on the action as `confirmation`, the key Home Assistant's own dashboards use.

A cover's own buttons can ask too, such as for a garage door. **Ask before opening** and **Ask before closing** are in a Cover card's settings under **Buttons** and in a Tile card's settings under the **Cover open and close** feature. Each switch covers one button, and **Question** sets what both ask.

- Stop never asks, so a cover on its way stops at once.
- A position or tilt slider does not ask, and neither do the buttons in more info.
- **Ask to confirm** on the card's **Tap** action covers a tap on the card only, not its buttons.
- In a dashboard's file it is `confirmation` on the Cover card or on the feature, with `open`, `close` and `text`.

### More info

More info is an entity's dialog: its controls, its state and how long it has been in it. A hold on a card opens it, and so does **More info** under **Tap** or **Hold**.

A light's more info works as Home Assistant's does:

- The buttons under the slider pick what it sets. **Brightness** is the one it starts on. **Color** shows a color wheel with every hue around it and white in the middle. Touch or drag anywhere on it to pick a color. **Color temperature** shows a slider from warm at the top to cool at the bottom. A light shows the buttons for what it supports.
- The round swatches are the light's favorite colors, the ones saved for it in Home Assistant. A light with none saved shows Home Assistant's defaults. A tap sets the color. To add, change or remove a favorite, edit it in Home Assistant's own more info. The dialog reads them each time it opens.
- A light group lists its lights under its own controls. Each row has the light's name, its state and its brightness slider, or a switch when the light does not dim. A tap on a row's icon turns that light on or off. A tap on the row opens that light's own more info, with its color controls, and the arrow at the top goes back to the group. Lights hidden in Home Assistant are left out, as in Home Assistant's dialog.

A cover's more info shows how far open it is, with buttons to open, stop and close it:

- A cover with slats that tilt has two more buttons under the big control. The up and down arrow sets the position and the angle sets the tilt. With the tilt picked, the big control shows the slats with a slider to turn them, and the open, stop and close buttons turn the slats too. A cover that only moves or only tilts does not have these two buttons.
- A cover group lists its covers under its own controls. Each row has the cover's name, its state and a slider that sets its position, or its tilt while the tilt is picked. A cover that cannot be set to a tilt has no slider then. A tap on a row opens that cover's own more info, and the arrow at the top goes back to the group. Covers hidden in Home Assistant are left out.

A climate entity's more info has its target temperature, chips for its HVAC modes and dropdowns for its preset, fan, swing and horizontal swing modes when the entity supports them.

A fan's more info has a bar for its speed, which stops at the fan's own speeds, and a power button. Buttons for its oscillation and its direction stand beside the power button and a dropdown under them has its preset modes, when the fan supports them.

A vacuum's more info has a button for each command the vacuum supports and its fan speed, which opens the list of the others. For a vacuum that can clean by area, **Clean rooms** opens its rooms to pick which ones to clean.

A person or a device tracker with a position shows on a map in its more info, as in Home Assistant's dialog, with its state under the map. Drag the map to pan, pinch or double tap to zoom and tap the full screen button to open it over the whole screen. The map moves with the person while the dialog is open. A person or a tracker with no position, such as one that is home by a router alone, shows only its state. The map comes from Home Assistant, as the [Map card](#maps)'s does.

#### History

The chart button at the top of more info shows the entity's history in place of its controls. A second tap on it brings the controls back. To open the history from a card right away, pick **History** under the card's **Tap** or **Hold**.

What it shows goes by the entity, as in Home Assistant:

- **Numbers**, such as a temperature, are a line with the lowest, average and highest value under it. Over 7 and 30 days, the line is the average and the band around it goes from the lowest to the highest reading.
- **Meters**, such as an energy sensor, are a line of the meter's reading.
- **Thermostats, humidifiers and water heaters** are a line of the current value with the target as a dashed line. The shaded parts are when the device was heating, cooling, humidifying or drying, with the total time under the graph.
- **Buttons, events and scenes** have a mark for each time they ran and a list of the times.
- **Everything else**, such as a door, a light, a person or a washer, is a bar with a color for each state and a list of the changes with how long each one lasted.

Touch or drag across the graph to read a moment. It goes back to now five seconds after you let go. A gray or striped part is when the entity was unavailable.

It opens on the last 24 hours, with a button for 7 days. Sensors with long-term statistics in Home Assistant also have 30 days. Home Assistant deletes the history of everything else after 10 days by default. An entity left out of Home Assistant's recorder has no history to show.

### Visibility

A card or section can show only when every condition is met:

| Condition | Met when |
| --- | --- |
| Entity state | An entity is or is not in a state. |
| Numeric state | An entity's value is above or below a number. |
| Screen size | The screen matches a size, such as a phone. |
| Person at the kiosk | A person is recognized at the kiosk by [Vision Match](vision-match.md). |
| Active user | One of the picked [user profiles](users.md) is active on the kiosk. |
| Active role | The active user holds one of the picked [roles](users.md#roles-and-permissions). |
| Kiosk | The dashboard shows on one of the kiosks picked. |
| Kiosk state | A timer runs, is paused or rings, an alarm rings or Home Assistant cannot be reached. **Timer ringing** lasts until the finished timer is dismissed. With several picked, any one of them is enough. |
| All of, Any of | A group of conditions, all or any of them met. |

For **Entity state**, the states come from Home Assistant for the entity's kind, with the state the entity is in now. Pick **Other state** to type one the list does not name, such as a template sensor's own state. An entity whose states are free, such as a temperature, takes a typed state.

A view takes the same conditions in **View settings**. While they are not met, Navigation cards leave the view out and a dashboard opened without naming a view starts on the first view whose conditions are met. A link or button that names the view still opens it.

### Views

**View settings** has the view's name and icon, **Max number of sections wide**, the column widths, the margins around the view and a **Background** of its own, as described under [Dashboard settings](#dashboard-settings). **Layout** also has **Space between cards** and **Space between sections** for the view alone, described there too. Each view also has a **Header** and a **Footer**, full width rows of cards above and below its sections.

**Sizing** in **View settings** gives the view a **UI scale** and a **Text scale** of its own, in place of the two under [User Interface](#user-interface). Use it to fit more controls on one view or to make another readable from across the room. Both start at **Default**, which follows those settings. Pick **Custom** and set **Scale** from 50% to 200%. It starts at the value of the setting, so nothing changes until you set it.

- The view's scales apply while the view is on screen: to its cards, the docks and the popups and dialogs opened on it. The docks change size between two views with different UI scales.
- A card with a **Text scale** of its own, under **Size** in its settings, keeps it whatever the view's is.
- The scales are part of the dashboard, so they are shared with the dashboard in a fleet. Every kiosk shows the view at its scale, whatever the kiosk's own settings are.
- In a dashboard's file they are `ui_scale` and `text_scale` on the view, in percent.

### Dashboard settings

**Dashboard settings** has what belongs to the whole dashboard. In the kiosk's editor it is the gear at the start of the bar. On a narrow screen such as a phone it is in the view menu, under **Add view**.

**View order** lists the views of a dashboard with more than one. Drag a view to change the order of the views.

**Return to view** takes the dashboard back to a view after no one has used it for a while, such as from **Energy** back to **Kitchen** on a kitchen wall panel. Turn on **Return when idle**, pick the **View** and set **Return after**, from 10 seconds. It starts with **Default view** and 120 seconds.

- **Default view** returns each kiosk to the view that kiosk opened the dashboard on (such as the view picked for its Compass slot or personal dashboard, or the dashboard's first visible view when none was specified). In a fleet that shares one dashboard across several rooms, each kiosk returns to its own room's view.
- Each dashboard has its own setting. A dashboard opened over another one follows its own and stays open.
- The time starts again with every touch and every change of view. It waits during a voice turn, while a camera view is open, in **Hold mode** and while the dashboard is edited.
- More info and popups left open close when the dashboard goes back.
- The countdown keeps running while the screensaver is up and returns the dashboard to its chosen view behind the screensaver once the time runs out, so that view is shown on wake. Dismissing the screensaver before then leaves the dashboard where it was. With Now Playing's **After dismissing** set to **Last view**, a session that ends on Now Playing keeps the view that was up when the screensaver started.
- An explicit view is kept by its path, so it stays the same view when the views change places. Removing that view turns **Return when idle** off, and so does replacing the dashboard from a file that does not have it. **Default view** stays on when views are added, reordered or removed.
- A view whose [visibility](#visibility) conditions are not met still opens, as it does from a link that names it.

**Close button** has **Show close button**, which is on to begin with. Turn it off to leave out the X in the top right corner of the dashboard when it is opened over another page. Use it when the dashboard has a button of its own that goes back, such as one that sets the kiosk's **Dashboard view** select in Home Assistant.

- Back still closes the dashboard, and so does opening a Home Assistant view with the kiosk's **Dashboard view** select.
- Each dashboard has its own setting, and it is shared with the dashboard in a fleet.
- A dashboard that is the **Default dashboard** or a view in the Compass layout has no close button either way.

**Entity names** has **Short entity names**, which is off to begin with. A card with no **Name** typed in its settings shows Home Assistant's full name for its entity, which is the device's name followed by the entity's: the power sensor of a device called Freezer shows as **Freezer Power**. With the switch on, the cards of the dashboard show the entity's own name, **Power**, as Home Assistant's entity picker does. Use it when your devices have technical names and your entities have the names you want to read.

- An entity with no name of its own, such as the main light of a lamp, shows its device's name either way.
- A **Name** typed on a card always shows. Type one where the short name does not say enough, such as on two cards for sensors both called **Temperature**.
- The switch also sets the name in badges, rows, markers, more info and popups.
- The short name is the same on every Home Assistant version. On one from before 2026.6, an entity that carries its device's name in its own has it taken off, as Home Assistant itself does since then.

**Popup** sets how the dashboard's [popups](#popups) open: their **Position**, **Show close button** and **Close on tap outside**, then their size, margins and appearance in the three groups after it. Each row works as the row of the same name on a Popup card.

- **Position** starts at **Bottom**: a popup is a sheet that slides up from the bottom edge. **Center** opens it in the middle of the screen with all four corners round. Use it for a tablet on a wall, where a sheet at the bottom edge sits below eye level.
- A centered popup fades in. It has no handle and no swipe down to close. It has a close button in its top right corner, which the sheet does not have, and a tap outside it or back closes it too.
- It is as wide as the sheet. On a phone, where the sheet is as wide as the screen, it keeps a margin on each side.
- **Show close button** starts at **Auto**, which shows the button on every popup except a sheet at the bottom. **On** shows it there too and **Off** hides it everywhere.
- A Popup card with a value of its own for a row uses that value, whatever the dashboard's setting is.
- A popup that a plugin card brings has no Popup card, so it follows the dashboard's settings.
- Each dashboard has its own settings, and they are shared with the dashboard in a fleet.
- More info opens as before.

**Layout** has **Space between cards** and **Space between sections**, which set how far apart the cards and the sections of every view are. Both start at **Default**: cards are 8 px apart, a section is 12 px from the one under it and columns are 16 px apart. On a small screen they are 6, 10 and 12 px. Pick **Custom** and set **Spacing** from 0 to 64 px. It starts at 8 px between cards and 16 px between sections. On a small screen it starts at 6 and 12 px.

- **Space between cards** applies to the cards of a section, of a stack and of a popup. A card two rows tall is two rows and the space between them, so cards side by side still line up.
- **Space between sections** is one value for the space between columns and the space between a section and the one under it.
- Each view has the same two settings under **Layout** in **View settings**. They start at **Dashboard default**. A view with a space of its own uses it in place of the dashboard's.
- Each section has **Space between cards** under **Layout** in **Section settings**. It starts at **View default**. A section with a space of its own uses it for its cards and for the stacks in it, in place of the view's. The space between sections stays the view's.
- For the same space everywhere, set both to the same value and set the view's **Margins** to it too.
- The docks keep their own spacing, set in each dock's settings. See [Docks](#docks).
- The spacing is part of the dashboard, so it is shared with the dashboard in a fleet.
- In a dashboard's file it is `spacing` on the dashboard or on a view, with `cards` and `sections` in pixels. A section takes `spacing` with `cards` alone.

**Skin** gives the dashboard a skin of its own, in place of the one under [User Interface](#user-interface). It starts at **Same as Settings**, which follows that setting. Pick **Default**, **Glass**, **Notebook**, **Wood**, **Linen** or a plugin's skin and the dashboard keeps it when the setting changes. Use it to give one dashboard another look, such as a plain skin for the dashboard that is the [screensaver](screensavers.md) while the dashboard of controls stays on Glass.

- All views of the dashboard wear its skin, and so do its docks, its popups and more info. A view cannot have a skin of its own.
- **Skin** under **Background** shows the background of the dashboard's skin.
- The skin is part of the dashboard, so it is shared with the dashboard in a fleet. A kiosk without the plugin of a plugin's skin shows the dashboard in the Default skin.
- Two dashboards in two skins use more memory while both are open, such as the start dashboard under a Native Dashboard screensaver. A skin's images are released when the last dashboard in it closes.

**Background** gives the dashboard a background of its own, in place of the one under [User Interface](#user-interface). It starts at **Default**, which follows that setting. **Skin** shows the skin's own background, **Color** shows a color, **Gradient** shows a [gradient](#gradients) and **Image URL** shows an image from a full address or from a path on Home Assistant, such as `/local/wall.jpg`.

- Each view has the same setting under **Background** in **View settings**. It starts at **Dashboard default**. A view with a background of its own shows it in place of the dashboard's.
- The background is part of the dashboard, so it is shared with the dashboard in a fleet. An image from the kiosk's gallery stays a setting of the kiosk, under User Interface.
- **Refresh image** applies only to the image under User Interface.
- If the image cannot be loaded, the skin's own background shows.

In a dashboard's file the return setting is `idle_return`, with the time as `seconds` and an optional view path as `view` (omitted for **Default view**). The background is `background` on the dashboard or on a view, with `type` (`skin`, `color`, `gradient` or `image`) and its `color`, `gradient` or `image`. The dashboard's own skin is `skin`: `default`, `glass`, `notebook`, `wood`, `linen` or a plugin's skin as `plugin:` followed by the plugin's id, `/` and the skin's key.

### Docks

A dock holds cards on an edge of the screen, the same on every view, such as a navigation bar at the bottom or a rail on the left. **Add dock** adds one with a Navigation card for the dashboard's views. In its settings pick the **Edge**, its size and its style: **Floating** cards sit apart, **Flat** cards fill the dock edge to edge. **Alignment** sets where the dock's cards go when they do not fill it: **Left**, **Center** or **Right** along a top or bottom dock and **Top**, **Center** or **Bottom** down a left or right one. A Navigation card fills its dock until it is given a size of its own. Give it a width such as 6 of 12 columns to center it along a bar or turn on **Fit to content** under **Size** to size it to its buttons down a rail. A Navigation card's **Buttons** can each go to a view, open one of the dashboard's popups or follow a link. **Go to** lists the views and popups, and a button with no name takes the view's or popup's name. **Badge entities** puts a small number on the button that says how many of the entities you pick are on, such as the lights of the home. It hides when none is. A single entity with a number for a state, such as a count of tasks, shows that number.

A floating dock has two more groups in its settings. A flat dock has neither, since its cards fill it.

- **Margins** has **Top**, **Left**, **Bottom** and **Right**, the space between the dock's cards and each edge of the dock, from 0 to 64 px. Each side starts at the space it has: 12 px from an edge of the screen and 6 px toward the view or another dock. On a small screen they are 9 and 4.5 px.
- **Layout** has **Space between cards**, **Default** or **Custom** with **Spacing** from 0 to 64 px. **Default** is 12 px. On a small screen it is 9 px. The stacks in the dock use the same space between their cards.
- The dock keeps its **Width** or **Height**. Wider margins leave its cards less room and do not make the dock larger.
- For a dock that lines up with the view, set its margins to the view's **Margins** and its space between cards to the view's. See [Dashboard settings](#dashboard-settings).
- In a dashboard's file they are `margins` with `top`, `left`, `bottom` and `right` and `spacing` with `cards` on the dock, in pixels.

## Editing as code

In the remote admin, a dashboard, a view and a card can also be edited as YAML. Open **Dashboard settings**, **View settings** or a card's settings and click **Edit as code** at the top of the panel. The code editor takes the panel's place, with the picture of the dashboard beside it. It is not on the kiosk's own screen.

```yaml
type: tile
entity: light.desk
name: Desk
features:
  - type: light-brightness
```

Keys, text in quotes, numbers and comments each have their own color. The keys are the ones the settings panels write, and they follow Home Assistant's own where it has the same card. Opening a card you set up in the panels as code is the quickest way to see its keys. [Native dashboard keys](native-dashboard-keys.md) lists every key of every card. JSON pasted into the editor works too.

Unlike the settings panels, nothing is saved while you type:

1. **As you type**, the kiosk checks the code and lists what it finds under it, each with its line. Click one to go to that line.
2. **Preview** draws the code in the picture without saving it.
3. **Save** stores it. Before it does, the kiosk draws the code off screen. Code a card cannot be drawn from is refused and never reaches the kiosk's screen or the rest of the fleet.

A save is one step for **Undo**. While the code editor is open, the picture takes no clicks and the bar's editing buttons are off.

The check is strict. Code is saved only when what it says is what the dashboard will do, so a typo never ends up on a wall, here or on the other kiosks of a fleet.

These stop a save:

| Found | Example |
| --- | --- |
| A key the app does not know | `entitiy`. The message names the key it resembles when there is one. |
| A value of the wrong kind | Text where a number goes. |
| A key with no value | `column:` with nothing after it. Leave a key out to get its default. An empty list is `[]`. |
| A text the key does not take | `opens: sideways`, a card feature the card does not draw, a kind of condition or action there is none of. |
| A number outside what the key takes | `columns: 13` in `grid_options`, which takes 1 to 12. |
| Something missing | An entry of `entities` with no `entity`, a `navigate` action with no `navigation_path`, a `state` condition with no `entity`. |
| Text that is not what the key holds | An entity that is not written as `light.kitchen`, an action not written as `light.turn_on`, a time not written as `08:30`. |
| A button that goes nowhere | A `navigation_path` to a view or a `#popup` the dashboard does not have, or a **Return when idle** to such a view. |
| A change that breaks another part | A view's `path` or a popup's `hash` typed anew in its own code while buttons elsewhere still go to the old one. Change both in the dashboard's code. |
| The same `id` twice | Two cards, two sections or two docks with one `id`. |
| A card type the app does not have | Cards made for Home Assistant's custom cards are not supported. |
| A card inside a card that cannot hold it | A stack cannot hold another stack, a Swipe, a Tabs or a Popup card. |
| Code the kiosk cannot draw | Anything that fails when the kiosk draws it off screen before saving, at its own size and at the sizes of a small panel and a phone. |

These only warn, and the code can still be saved:

| Found | What happens |
| --- | --- |
| An entity Home Assistant does not have | The card shows it as unavailable. |
| An entity of a kind the card does not show | Such as a light on a Thermostat card. |
| A card that shows an entity and names none | The card is empty until it gets one. |
| A color or an icon the app does not know | The card uses its default. |
| A view removed or its `path` changed | Links to it from outside the dashboard stop working, such as a kiosk's start page or a button on another dashboard. |
| A key a later version stopped using | It is left out. |
| A plugin's card whose plugin is not on this kiosk | It may be on another kiosk of the fleet. |

What was already in the dashboard before you typed never stops a save, since nobody typed it and a newer version on another kiosk of the fleet may have written it. It is listed apart, in two lines that are closed to begin with: **Unused lines in this dashboard** for keys the app does not read and **Issues already in this dashboard** for anything else from the lists above. Delete or fix those lines to clear them.

A Markdown card and a Template card take any extra key, since their templates read the whole card as `config`. A plugin's card takes the keys of its own settings.

The code is never stored as you typed it. The dashboard is saved in the app's own format, and the editor writes the YAML again from what is stored each time it opens. So comments, the order of keys and quotes are not kept, and a key renamed in a later version shows under its new name the next time. A dashboard file from **Export as file** and a configuration backup are brought up to date the same way when they are loaded.

A few things YAML allows are refused: anchors and aliases (`&` and `*`), more than one document, keys that are not text and code over 512 KB. The dashboard's `id` and `path` are not shown and cannot be changed, since every link to the dashboard carries its path.

If the dashboard changes somewhere else while you type, the editor says so and saves nothing until you reload the code.

## Sharing a dashboard

**Export as file** asks whether to include entity IDs:

- **Include** keeps every entity as it is. The file brings the dashboard back unchanged, on your other kiosks or from a backup.
- **Leave out** is for sharing. Each card then only says what kind of entity it needs, such as a light, a temperature sensor or a camera. An entity used on two cards stays one. Cards on one of this kiosk's camera views, the **Kiosk** visibility condition and [entities picked per kiosk](#per-kiosk-entities) are left out, as they name things only this home has. Names and headings you typed stay in the file either way.

The file also names the skin the dashboard was made with and the plugins its cards and skin need.

**Import from file** reads such a file. When it has entity IDs, it asks whether to use them:

- **Use them** brings the dashboard back as it was, for a dashboard from this home.
- **Pick from this home** fills its cards with your own entities, as [Start from template](#creating-a-dashboard) does: a light card gets one of your lights, a temperature card one of your temperature sensors. Two cards that showed the same entity show the same one again. Two light cards get two different lights. Cards whose kind of entity this home does not have are left out. The result is a starting point to adjust in the editor.

A file without entity IDs is always filled from this home. Either way the import asks for a name. It then names any plugin the dashboard needs that is not installed. When the skin it was made with is installed and another is worn, it offers to switch. A dashboard with a skin of its own brings it along and wears it without asking.

### Replacing a dashboard from a file

**Replace from file** in a dashboard's menu, on the kiosk and in the remote admin, loads a file into a dashboard that already exists. Use it to keep a dashboard's file in Git or another folder, change it there and load it back. The file's views, cards and docks replace the dashboard's own. The dashboard keeps its name, its `ks://dashboard/` link and the size the editor opens at, so it stays the start dashboard and keeps its place in view rotation and Compass. It asks before replacing anything, and **Use them** and **Pick from this home** work as they do for **Import from file**.

The admin API's `dashboardImport` command does the same with the dashboard's `id`:

```json
{"file": {...}, "id": "kitchen", "entityIds": true}
```

In a fleet that shares native dashboards, the new dashboard is saved on the fleet leader like any other change.

### In a configuration backup

**Export configuration** under **Settings > Device** includes every native dashboard and the background image picked from the gallery. **Import configuration** restores the background image with the settings. It imports the dashboards only when **Import native dashboards** is checked. Each one then replaces the dashboard with the same ID. If the kiosk is in a fleet that shares native dashboards, they are saved on the fleet leader and replace its dashboards on every kiosk in the fleet. The fleet backup under **Fleet Management** leaves the dashboards out.

## When Home Assistant cannot be reached

- Cards keep the last states Home Assistant sent, also after the kiosk restarts. Forecasts, graph history and cameras need Home Assistant and stay empty until it is back.
- A pill at the bottom of the dashboard says **Home Assistant unreachable** after 5 seconds without it. It shows at once when a tap cannot reach it. On a dashboard opened over the kiosk it says **Network connection lost** while the device has no network. Turn both off with **Network status** under **Show system toast notifications** in the Device settings.
- Taps, sliders and steps that cannot reach Home Assistant are not saved for later. A thermostat shows Home Assistant's own target again.
- To show a card of your own instead, give it the **Kiosk state** condition with **Home Assistant unreachable** (see [Visibility](#visibility)).
- Dashboards reconnect at once when the network comes back. They reconnect within 10 seconds of Home Assistant answering again. A network that goes quiet, as when the access point stops, counts as gone after about 20 seconds.

## User Interface

**Settings > Native Dashboards > User Interface** applies to every native dashboard on the kiosk:

| Setting | What it does |
| --- | --- |
| Skin | The look of the cards: **Default**, **Glass**, **Notebook**, **Wood**, **Linen** or a skin from a plugin. A dashboard can have its own under **Skin** in [Dashboard settings](#dashboard-settings). |
| Background | The skin's own background, a color, a [gradient](#gradients), an image on the kiosk or an image URL. A dashboard or a view can have its own under **Background** in [Dashboard settings](#dashboard-settings) and **View settings**. |
| Refresh image | For an image URL, the minutes between fetches of the image, such as a new photo from a service like Picsum. 0 fetches it only when the address is saved. |
| UI scale | The size of the cards and everything in them. A view can have its own under **Sizing** in [View settings](#views). |
| Text scale | The size of the text. A view can have its own under **Sizing** in [View settings](#views) and a card under **Size** in its settings. |
| Enable dashboard carousel | Swipe on a dashboard to move between its views. See [Dashboard carousel](#dashboard-carousel). Off by default. |
| Swipe direction | **Horizontal** to swipe left and right or **Vertical** to swipe up and down. |
| Enable haptics | A short vibration on a tap, with its strength. |
| Play tap sounds | A sound on a tap, with its volume. |

The **Glass** skin draws its cards and the more info dialog as thick glass. A card frosts what lies behind it, bends it along its rim and catches light from the upper left. Its own background is graphite with ribbons of silk, lighter in the app's light theme and darker in its dark one. Pick a color, a [gradient](#gradients) or an image under **Background** and the glass frosts and bends that instead. It works the same on every device, with **Legacy renderer** on or off.

The **Wood** skin draws its cards as panels of wood on a wooden page: walnut on a slightly darker page in the app's dark theme and pale maple on oak in its light one. Each card has its own stretch of grain, a soft shadow under it and a lit upper left edge. Buttons, sliders and switches are cut into the wood and fill with color when on. The more info dialog, popups and option lists are panels of the same wood over the page. Pick a color, a [gradient](#gradients) or an image under **Background** to put the wooden cards over that instead.

The **Linen** skin has warm white and beige by day and charcoal at night, with bold lettering in the Montserrat font. All cards and the navigation bar are flat and have the same color. Buttons and sliders are raised and neutral, and the color of what they control is in the icons. Give a graph's lines a color by name, such as `blue` or `red`, to have them in the skin's own shades.

### Gradients

Pick **Gradient** under **Background** to put a gradient behind the cards. It works in every skin and gives the glass of the Glass skin something to frost and bend.

Eleven gradients are ready to use: **Aurora**, **Tide**, **Ember**, **Dusk**, **Orchid**, **Meadow**, **Midnight**, **Slate**, **Forest**, **Clay** and **Sand**. Each has a light look and a dark one and follows the app's theme. The Glass skin always uses the dark look, since its text is light in both themes.

Pick **Custom** to make your own. It starts from the ready-made gradient you had when that one has a single layer:

- **Shape** is **Linear** or **Radial**.
- **Angle** sets the direction of a linear gradient in degrees. At 90° it runs from left to right and at 180° from top to bottom.
- **Center** sets where a radial gradient starts, in one of nine places.
- **Colors** has two to six colors, spaced evenly. Drag a color by its handle to move it and tap its circle to change it.
- **CSS gradient** holds the gradient as CSS. Paste one from a theme or a gradient generator to use it.

A custom gradient is the same in the light and dark themes.

The CSS can be a `linear-gradient` or a `radial-gradient`, or several of them with commas between them, the one on top first. The last one can be a plain color:

```css
radial-gradient(circle at 20% 20%, #7c3aed66, transparent 55%),
radial-gradient(circle at 80% 75%, #0ea5e966, transparent 55%),
linear-gradient(160deg, #0f172a, #1e1b4b)
```

- Colors can be hex, `rgb()`, `hsl()`, a CSS color name or `transparent`. Sizes and positions can be percentages, `px`, `em` or `rem`.
- Conic and repeating gradients, `calc()`, `var()` and images in the CSS are not supported.
- The other controls are hidden for a gradient with several layers or with more to it than they can show, such as a color with its own position. Change it under **CSS gradient**.
- Where a gradient is see-through, the skin's own background shows under it.
- The background of a Home Assistant theme is not picked up on its own. Copy its CSS here.

In a dashboard's file it is `background` with `type: gradient` and the name in small letters or the CSS as `gradient`:

```yaml
background:
  type: gradient
  gradient: aurora
```

### Dashboard carousel

Turn on **Enable dashboard carousel** to move between a dashboard's views with a swipe. The view slides away with your finger and the next one slides in beside it. Let go past a third of the way or flick to land on it. A shorter swipe slides back. One swipe moves one view.

**Swipe direction** sets where the views are: **Horizontal** puts them side by side and **Vertical** puts one under the other. Swipe left or up for the next view and swipe right or down for the previous one.

- The views are in the order they have in the dashboard. A view hidden by its [visibility](#visibility) conditions is skipped.
- Docks stay where they are while the views slide. A Navigation card highlights the view on screen after a swipe and its buttons still go straight to a view.
- A swipe that starts on a slider, a media player's seek or volume bar, a dial, a map, a Swipe card or a row that scrolls inside a card stays with that control. With **Vertical**, so does one inside a card that [scrolls its cards](#scrolling-inside-a-card).
- With **Vertical**, a view taller than the screen scrolls first. Swipe up at its bottom for the next view and swipe down at its top for the previous one.
- Swipes wait in edit mode and while a popup, a more info dialog or a confirmation is open.

With [Compass](navigation.md), a swipe past the first or last view moves to the Compass view on that side with the Compass swipe animation. It can start anywhere on screen unless **Swipe trigger** is **Two-finger swipe only**. The swipe back lands on the view you left. A swipe across the carousel's direction moves between Compass views from any view of the dashboard. When you come back that way, the dashboard opens on its first view. A dashboard opened over the layout by a link moves between its own views only.

## Plugins

[Plugins](plugins.md) can bring skins, cards and dashboards to start from. A skin can also give built-in cards a look of its own, such as a Tile card that fills with a light's brightness. Install the plugin, then pick its skin under **Skin**, its cards under **Add card** and its dashboards under **Start from template**. Turning a plugin off brings back the Default skin and shows its cards as their type name until it is on again.

A plugin's card can be as tall as what it shows, such as a list that grows and shrinks. Such a card has **Fit to content** under **Size**, on from the start. Turn it off to give the card a fixed number of **Rows**.

A plugin's card can also keep a list of its own in its settings, such as the doors a door card watches. Add, order and remove its rows there, and tap a row to change it. Each card keeps its own rows.

Some plugin cards bring a popup of their own, such as the details behind a summary. A tap on the card opens it, with nothing to add to the dashboard. **Tap** under **Actions** shows it as **Default (Popup)**, and any other action there takes its place.

A plugin's card can ask for a text, a date or a time before it does something, such as the name of a new to-do item or its due date. The dialog shows over the dashboard in the skin's look, with **Cancel** and **Confirm**. If nobody types or picks for a minute, it closes and nothing runs.

## Fleet

With [fleet management](fleet.md#native-dashboards), the kiosks of a profile share every native dashboard. The fleet leader keeps them. A change made on any kiosk or in its remote admin reaches every member. The Native Dashboards page then shows a note that changes are saved on the leader first.
