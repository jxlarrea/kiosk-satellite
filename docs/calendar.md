# Calendar

Kiosk Satellite shows your Home Assistant calendars as a family calendar on the kiosk. Each calendar gets a color. An event that is on more than one calendar is drawn once with its background split on a diagonal between their colors. Turn on [Editing](#adding-and-changing-events) to add, change and delete events on the touch screen. They can also be changed in Home Assistant, in the calendar apps it syncs with or [by voice](#managing-the-calendar-by-voice).

Open it from **Calendar** in [Quick Controls](drawer-menu.md) or [Compass navigation](navigation.md), from **Open calendar** under **Settings > Calendar**, from the **Up next** screensaver widget, from a [Calendar card](native-dashboards.md#calendar-card) on a native dashboard, from an **Open the calendar** [gesture](gestures.md), from a dashboard button pointed at `ks://calendar` (see [Dashboard Links](dashboard-links.md)), from Home Assistant with the ESPHome **Calendar view** select (see [ESPHome](esphome.md)) or [by voice](#managing-the-calendar-by-voice). Pick **Calendar** under **Screensaver mode** to make it the [screensaver](screensavers.md#calendar) too.

## Adding calendars

1. Open **Settings > Calendar** on the kiosk or the **Calendar** page of the remote admin.
2. Choose **Add a calendar** and pick a calendar entity. Any Home Assistant calendar works, such as Google Calendar, CalDAV, Local Calendar or a holiday calendar.
3. The calendar takes the next free color and opens its editor:

| Field | What it does |
| --- | --- |
| Name | The name on its chip and in the Day view. It starts as the entity's name. |
| Color | One of eight colors or Custom for any other. |
| Read only | Off by default. Turn it on to show the calendar's events without letting anyone add, change or delete them from this kiosk. See [Read-only calendars](#read-only-calendars). |

When a calendar is picked as a user's **Personal calendar** under [Users & Roles](users.md), that user's linked Home Assistant `person` photo replaces the initial on the calendar's chips and avatars automatically. Turning on **Keep personal calendar and to-do list private** on their user profile hides the calendar whenever another profile or **Guest** is active.

Tap a calendar in the list to change it. **Remove** takes it off the list. The switch next to each calendar turns it off without removing it. A lock next to the switch marks a calendar set to **Read only**.

## Views

The calendar opens on the view set under **Default view**. **Today** returns to the current day and the arrows move by a day, a week or a month.

| View | What it shows |
| --- | --- |
| Day | One lane per calendar with its avatar and name, an all-day row, then the hours with a line at the current time. Events that overlap in a lane sit side by side. |
| Week | Seven day columns over the hours. Each event is placed and sized by its start and end time, with all-day events in a row at the top and a line at the current time on today. Events that overlap sit side by side. Tap a day's header to open it in the Day view. See [Week view](#week-view). |
| Month | As many events per day as fit, then "+N more". A title too long for its line takes a second line when the day has room for it. Tap a day to open it. |
| Schedule | Today on the left with the date, the weather, the next event and the rest of today. The coming two weeks are on the right. |

Tap any event to see its details: who it is for, the date and time, how it repeats, the location and the description. With [Editing](#adding-and-changing-events) on, the details also have **Edit** and **Delete**.

The chips centered in the top bar show one calendar each. In the Week view the side panel has a switch for each calendar instead. Tap a chip to hide that calendar on this kiosk. Hidden calendars stay hidden until you tap the chip again, and the Up next widget leaves them out too. An event shared with a calendar that is still showing stays, without the hidden calendar's color.

On a short screen such as the Echo Show 5 and on a phone the chips show only each calendar's avatar. More calendars than fit scroll sideways. On a phone the Week view becomes a strip of the seven days over the chosen day's events, and the Month view a grid of dots over the chosen day's events.

### Week view

The current week opens around the current time. Other weeks open at 7:00, or earlier when an event starts before that. An event that runs past midnight shows on both days. The number after the month is the ISO week number.

The side panel to the left of the hours has:

- **Today** with the weather, the all-day events, the next event and the rest of the day. It stays on today while you look at another week.
- A small month with the shown week marked. Tap a day to go to its week. The arrows look at other months without leaving the week.
- A switch for each calendar. Touch and hold one to show only that calendar. **Show all** turns them all back on.

The button in the panel's corner hides it, which gives the week the full width and brings the chips back to the top bar. The button next to the day headers shows it again. Each kiosk remembers whether the panel is open.

The panel shows when the screen has room for it, such as a 1280x800 tablet in landscape. With the to-do lists open next to the calendar it needs a wider screen. When the columns are too narrow for the hours, such as on a tablet in portrait or on a short screen like the Echo Show 5, the Week view lists each day's events from top to bottom instead.

## Adding and changing events

The calendar is read only until you turn on **Allow adding and editing events** or **Allow deleting events** under **Settings, Calendar, Editing** or on the remote admin's **Calendar** page. Both are off by default. Turn on only the first to let people add events without deleting any.

With **Allow adding and editing events** on:

- **New event** is in the top bar on a tablet, at the bottom of the Week view's side panel on a tall screen and a + button in the top bar on a short screen such as the Echo Show 5. On a phone it is at the bottom right.
- In the Day view, tap an empty hour to place a new event slot in that calendar's lane, then tap the slot to start an event there at that hour. Lanes of calendars that take no new events have no slots.
- In the Week view, tap an empty hour under a day the same way.
- The event details have **Edit**.

The form has the title, the calendars it goes on, **All day**, the start and the end, **Repeat**, the location and notes. Pick two or more calendars to put the event on each of them. It shows once, split between their colors, like any [shared event](#shared-events). Changing the calendars of an event you edit adds it to the new ones and takes it off the ones you clear. On a tablet the form is a dialog. On the Echo Show 5 it fills the screen in two columns, with **Cancel** and **Save** at the top. On a phone it is a full page.

**Repeat** offers every day, every weekday and every week, month or year on the start's day. An event that repeats in a way these choices cannot say, such as every Monday and Thursday, keeps its own rule as the first choice.

With **Allow deleting events** on, the event details have **Delete**. It asks before the event goes, and an event on several calendars comes off all of them.

Saving a change to a repeating event asks whether it covers **This event** or **This and following events**. A new **Repeat** can only start from that day. Deleting one asks for **This event**, **This and following events** or **All events**.

Only calendars whose integration takes changes can be edited, such as Local Calendar, Google Calendar and CalDAV. New event leaves out the others, and their events have no **Edit** or **Delete**. The Calendar screensaver is always read only.

### Read-only calendars

To keep one main calendar for new events and only show the rest, turn on **Read only** for each of the others. Tap a calendar under **Settings > Calendar** or on the remote admin's **Calendar** page to find the switch. It is not shown for a calendar whose integration takes no changes, because that calendar is read only already.

A read-only calendar still shows its events in every view, in the Up next widget and in voice answers. On this kiosk:

- **New event** does not offer it. The form starts on the first calendar in the list that takes events, so with one calendar left that calendar is always picked.
- Its events have no **Edit** or **Delete**.
- Its lane in the Day view has no new event slots.
- Voice requests cannot add, change or cancel its events.

An event that is also on a calendar you can change keeps **Edit** and **Delete**. The form shows the read-only calendar's chip with a lock, and saving or deleting changes only the copies on the other calendars.

The switch applies to this kiosk only. The calendar can still be changed in Home Assistant, in its own app and on other kiosks.

## Shared events

An event that appears on more than one of your calendars, such as an invitation sent to two people, is drawn once. Its background is split on a diagonal, one band per calendar, in the order the calendars are listed in Settings. The details show every calendar it is on. Two copies count as the same event when Home Assistant gives them the same event ID, which Google Calendar, CalDAV and Local Calendar do for invitations. Otherwise they match when the title, start and end are the same.

## Ground Control Vision Match

With [Face Recognition](vision-match.md#face-recognition) on Ground Control, the calendar puts forward the people recognized at the kiosk. **Focus on who is at the kiosk** under **Settings > Calendar > Ground Control Vision Match** turns it on and off. It is on by default.

- **Chips:** the chip of each person recognized at the kiosk gets a ring in their calendar's color. On a tablet the chip also shows Vision Match's face icon.
- **Day:** their lanes come first, the person at the kiosk's first, then everyone else in the order of Settings.
- **Schedule:** Up next shows the next event of the person at the kiosk, as **Up next for** and their name. When they have nothing left today it shows the household's next event.
- **New event:** the form starts with the person at the kiosk's calendar picked. A tap on an empty hour in the Day view still picks that lane's calendar.
- **Action card:** a small **Calendar focused** card with the person's picture shows when the calendar first puts their calendar forward, once each time the calendar opens or someone else becomes the person at the kiosk. Turn it off with **Show face actions** under [Recognition Cards](vision-match.md#recognition-cards).

Each person's calendar is found the same way as "my calendar" by voice: their **Personal calendar** under [Users & Roles](users.md) or the calendar matching their name. When no live face focus overrides it, opening the Calendar view also focuses the active user's personal calendar. Someone without a calendar changes nothing.

- **Nothing is hidden or saved.** Week and Month only ring the chips. Every calendar stays on screen and the hidden chips stay as you set them.
- **Nothing moves under a finger.** A change waits until nobody has touched the calendar for 5 seconds.
- **It goes back on the arrival card's rule.** Someone counts until they have been out of view for a minute, so a face turned away for a moment does not move the lanes.

## Weather

Pick a weather entity under **Weather** to add the daily forecast to each day in the Week view, the Schedule view and the phone's day heading. For an integration with no daily forecast, such as the National Weather Service, the days come from its twice daily forecast. For one with only an hourly forecast, such as OpenWeatherMap's free forecast, each day shows the highest and the lowest temperature of its hours. The kiosk subscribes to the forecast only while the calendar is open.

## To-do lists

Turn on **Show to-do lists** under **Settings, Calendar, To-do** to have your [to-do lists](todo.md) in the calendar.

A **To-do** button shows in the calendar's header, at the bottom left on a phone. It counts what is overdue or due today while the lists are put away.

- **On a wide screen** the lists stand in a panel on the right of the calendar, in every view. The button puts them away and brings them back, and the kiosk remembers which, also after the calendar closes. A screen is wide from 1100 across, such as a tablet in landscape.
- **On a smaller screen**, such as an Echo Show 5, a tablet in portrait or a phone, the calendar keeps its width and the button opens the lists over it. Tap outside the lists or their close button to put them away.

The lists work as they do in the To-do view. The chips at the top pick **Today**, **Upcoming** or one list. A checkbox checks an item off and a toast offers **Undo**. A tap on an item opens its editor and the field at the bottom adds one. The arrow in the corner opens the [To-do](todo.md) view on the list shown.

**Lists** picks the lists the calendar shows, every list at first. The names, colors and order of the lists, along with whether items can be added, changed and deleted, come from **Settings > To-do** (with personal list links under [Users & Roles](users.md)). With **Focus on who is at the kiosk** on under **Settings > To-do**, the lists open on the list of the person recognized at the kiosk.

## Settings

| Setting | Default | Notes |
| --- | --- | --- |
| Default view | Week | The view the calendar opens on. |
| Week starts on | Language default | Sunday, Monday or Saturday, or the first day the app language uses in your region. |
| 24-hour clock | As Android | Shows times as 16:00 instead of 4:00 PM, in the calendar and in the Up next widget. The first start takes Android's clock setting, after that it is set here. |
| Weather | None | The weather entity for the daily forecast. |
| Show to-do lists | Off | Adds your to-do lists to the calendar. See [To-do lists](#to-do-lists). |
| Lists | All lists | The to-do lists the calendar shows. Shows only with **Show to-do lists** on. |
| Allow adding and editing events | Off | Adds **New event** and **Edit**. See [Adding and changing events](#adding-and-changing-events). |
| Allow deleting events | Off | Adds **Delete** to each event. |
| Focus on who is at the kiosk | On | Puts forward the calendars of the people recognized at the kiosk. Shows only with Face Recognition on Ground Control. See [Ground Control Vision Match](#ground-control-vision-match). |
| Close when idle | 2 minutes | Returns to the dashboard after no touch for this long when opened outside the Compass layout. Never keeps it open. In the [Compass](navigation.md) layout, **Return to center** applies instead and the calendar stays open under the screensaver. |
| Show in Quick Controls | On | Opens [Quick Controls items](drawer-menu.md), where the Calendar entry is turned on or off. Non-admin roles (including **Guest** while Kiosk Mode is locked) also need **Calendar & To-do** on their role under [Users & Roles](users.md). |

## How it reads Home Assistant

The kiosk reads the calendars only while something on screen needs them: the calendar while it is open, and the Up next widget while the screensaver shows it. It uses the Home Assistant token from **Settings, Home Assistant**. A token for a user who is not an administrator works for showing the calendar and for changing it on the screen. [Managing it by voice](#managing-the-calendar-by-voice) needs an administrator's token.

On Home Assistant 2026.5 and later each calendar is a live subscription, so a change in Home Assistant shows on the kiosk within seconds. Older versions are asked for the events every five minutes and when the view moves. Recurring events come from Home Assistant already expanded.

If Home Assistant is not reachable, the calendar keeps the events it has and says when they were last updated.

## Managing the calendar by voice

Home Assistant can only list events by voice, for today or the coming week, and has no way to add, move or cancel them. Kiosk Satellite ships a blueprint for an LLM conversation agent (Qwen, Gemma, Gemini, Claude, OpenAI or any other agent that can control Home Assistant) that does all of it on the calendars added to the kiosk. The agent understands the request in any language it speaks.

The built-in **Home Assistant** conversation agent does not work for this. It only matches sentences against Home Assistant's own intents and cannot fill in the script's title, times or people. An LLM agent with **Prefer handling commands locally** turned on works fine.

> [!NOTE]
> The long-lived token under **Settings, Home Assistant** must belong to a Home Assistant administrator. This applies to every request the script handles, including questions such as "When is the dentist?". Showing the calendar on the kiosk works with any user's token. The kiosk listens for the script over its own Home Assistant connection. Home Assistant only lets administrators fire and follow the events the script runs on.

1. Import the blueprint:

    [![Open your Home Assistant instance and show the blueprint import dialog with a specific blueprint pre-filled.](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/redirect/blueprint_import/?blueprint_url=https%3A%2F%2Fgithub.com%2Fjxlarrea%2Fkiosk-satellite%2Fblob%2Fmain%2Fblueprints%2Fscript%2Fkiosk_satellite_calendar.yaml)

2. Create a script from it. Turn off **Show on the kiosk** if the calendar should stay closed while you ask.
3. Expose the script to Assist under **Settings, Voice assistants, Expose**.

Then ask the kiosk:

| Ask | What happens |
| --- | --- |
| "Add soccer practice for Leo on Thursday at 4" | A new event on Leo's calendar, an hour long unless you say when it ends. |
| "Add dinner with Sam and Maya on Friday at 7" | The event goes on both calendars and shows once, split between their colors. |
| "Add a camping trip for everyone from Friday to Sunday" | An all-day event of three days on every calendar. |
| "What's on tomorrow?" or "What does Leo have next week?" | The agent reads out the events, with whose they are. |
| "When is the dentist?" | It looks up to six months ahead. |
| "Move the dentist to 3" or "Move the dentist to Friday" | A new time keeps the day, a new day keeps the time, and the length stays the same. |
| "Rename Friday's dinner to pizza night" | A new title. A new place works the same way. |
| "Cancel Leo's soccer practice on Thursday" | That day only. Say "every time" to cancel the whole series, or "from Thursday on" to end it there. |
| "Show me next week" | The calendar opens on that week. |

[Realtime conversations](voice-satellite.md#realtime-conversations) manage the calendar the same way: with **Tools** on **Home Assistant**, the model sees the exposed script and calls it while the conversation runs.

The kiosk you are talking to opens the calendar on the day the request is about, and an event it added, found or changed has a ring around it for a few seconds. Any touch clears the ring.

The kiosk finds the people by the names of its calendars, their entities and their linked users under [Users & Roles](users.md), so "Leo" finds a calendar named Leo or Leo's personal calendar. Everyone, all or family (with no calendar called that) means every calendar. An event added for no one in particular goes on the first calendar in the list that is not [read only](#read-only-calendars). If the agent names someone with no calendar, it asks which one to use. With [Voice Match](voice-match.md#personal-commands) or an active non-Guest profile, "my calendar" is that user's **Personal calendar** under [Users & Roles](users.md) or the calendar matching their name. The personal calendar works by voice on any kiosk, even if it is not in the kiosk's list under **Settings > Calendar**. The calendar does not open on the screen in that case. If the calendar is in the list but turned off, "my calendar" does not use it.

When more than one event matches a change or a cancel, or the event repeats and you did not say which day, the agent asks which one. An event on several calendars changes or goes on all of them. Only calendars whose integration can take new events, change them or delete them can be changed by voice, such as Local Calendar, Google Calendar and CalDAV. A holiday calendar is read only, and so is any calendar with **Read only** on under **Settings > Calendar**. The agent says so when a calendar cannot do what you asked.

A request typed into Home Assistant's own chat reaches no kiosk until it names one, as in "add the dentist on the kitchen kiosk", which matches the kiosk's device name or ESPHome name. A kiosk named that way changes the calendar but does not open it.

**Manage the calendar using Voice Satellite** under **Settings, Calendar, Voice Calendar** and on the remote admin's **Calendar** page opens this guide.

## Fleet

The Calendar category carries the calendars with their names and colors along with the Display, To-do, Editing and Kiosk settings. User calendar links sync under **Users & Roles**. The calendars hidden with their chips and whether the to-do lists are open beside the calendar stay on each kiosk. See [Fleet Management](fleet.md).

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| The agent says it has no access to your calendar or no calendar tool | The agent only gets scripts that are exposed to Assist, and importing the blueprint does not create one. Check that a script made from the blueprint exists under **Settings, Automations & scenes, Scripts** in Home Assistant and that it is exposed under **Settings, Voice assistants, Expose**. |
| The agent waits about 20 seconds, then says it cannot reach the calendar or that no kiosk answered | The kiosk never took the request. Check that the token under **Settings, Home Assistant** belongs to an administrator. With any other token the kiosk does not listen for the script. The app log says "voice alarms, calls, calendar and music need an administrator token, not listening". A request typed into Home Assistant's own chat also has to name a kiosk. |
