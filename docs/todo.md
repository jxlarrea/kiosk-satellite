# To-do

Kiosk Satellite shows your Home Assistant to-do lists on the kiosk. Check items off, add new ones, set due dates and drag items into order on the touch screen. Every to-do list Home Assistant has shows up without being added, such as Local To-do, Shopping List, Google Tasks, Todoist, Bring! or Microsoft To Do. Changes made in Home Assistant, in the apps a list syncs with or by voice show on the kiosk at once.

Open it from **To-do** in [Quick Controls](drawer-menu.md) or [Compass navigation](navigation.md), from **Open To-do** under **Settings > To-do**, from a [To-do card](native-dashboards.md#to-do-card) on a native dashboard, from an **Open the to-do lists** [gesture](gestures.md) or from a dashboard button pointed at `ks://todo` (see [Dashboard Links](dashboard-links.md)).

The **Up next** [screensaver widget](screensavers.md#up-next) says how many items are due today and overdue with **Show to-do items** on.

The [Calendar](calendar.md#to-do-lists) view has the lists beside it with **Show to-do lists** on under **Settings, Calendar**.

## The lists

**Settings, To-do** on the kiosk and the **To-do** page of the remote admin list every to-do list in Home Assistant. A list created in Home Assistant later shows up at the end, switched on.

- **Order:** drag a list by its handle. On a wide pane the arrows move it too. The order here is the order of the lists in the view.
- **Switch:** turns a list off on every kiosk that syncs the lists.
- **Tap a list** to change it:

| Field | What it does |
| --- | --- |
| Name | The name the kiosk shows. Leave it as it is to keep Home Assistant's name. |
| Color | One of eight colors or Custom for any other. A list starts with the color for its place in the order. |
| Icon | The icon on the list's mark. A list linked as a user's **Personal to-do list** under [Users & Roles](users.md) shows their Home Assistant `person` photo instead. |
| Hide on this kiosk | Hides the list on this kiosk only. The other kiosks keep it. The list then says **Hidden on this kiosk** in its row. |

## The view

On a tablet the lists stand in a rail on the left, each with its count of open items. A red dot marks a list with something overdue. On a short screen such as the Echo Show 5, on a phone and on a tablet in portrait the lists are chips across the top that scroll sideways.

**Today** and **Upcoming** collect the dated items of every list:

| List | What it shows |
| --- | --- |
| Today | The overdue items first, then the ones due today, each with the list it is on. |
| Upcoming | The items due in the next seven days, by day. |

A list shows its open items, then the completed ones under **Completed**.

- **Check an item off** with its checkbox. It moves under Completed at once and a toast offers **Undo** for a few seconds, so a stray tap on a wall panel costs nothing. Tap the checkbox of a completed item to open it again.
- **Due dates** read in words: **Today**, **Tomorrow**, a weekday for the coming week, else the date, with the time for an item due at one. Today is marked in ochre and an overdue item in rust with the day it was due.
- **Drag an item** by its handle to move it. The handles show on a tablet and a phone while the list is sorted by **My order** and its integration lets items move.
- **Completed:** tap the heading to fold the section. **Clear** removes every completed item after asking.
- **The menu** in the corner sorts the open items by **My order**, **Due date** or **Name**, turns **Show completed** on or off and has **Clear completed**. These three stay on each kiosk.

On the Echo Show 5 the items flow down two columns and show no notes. On a phone the due date moves under the item's name.

While Home Assistant is unreachable a banner says so, the last items stay on screen and nothing can be changed.

## Adding and changing items

- **Add an item:** type it into **Add an item** over the list and press the keyboard's done key. The field keeps the keyboard for the next one. On **Today** the new item is due today and the box inside the field picks its list.
- **Add again:** the items completed before are offered under the field and narrow to what you type. A tap opens that item again. Turn it off with **Add again** in Settings.
- **Edit an item:** tap it to change its name, notes, due date and time, or to delete it. The editor is a dialog on a tablet and a page on a small screen.

The view only offers what a list's integration allows in Home Assistant. A list that takes no due dates shows no due date in the editor, and one that takes no new items shows no add field.

**Allow adding and editing items** and **Allow deleting items** under **Settings, To-do, Editing** take the add field, the editor, **Delete** and **Clear completed** away. Both are on by default. Checking items off always works.

## People

Home Assistant has no owner for a to-do list, so the link to a user is made under [Settings > Users & Roles](users.md). Pick a list as a user's **Personal to-do list** (along with their **Home Assistant person**) and the list shows that user's photo in the rail, the chips and the cards. Turning on **Keep personal calendar and to-do list private** on that user hides the list while another profile or **Guest** is active. None of this needs Ground Control. Opening the To-do view also focuses the active user's personal list when no live face focus overrides it.

With [Ground Control](ground-control.md), a person's list is resolved from their **Personal to-do list** under [Users & Roles](users.md) or a list matching their name.

That list is what "my list" means by voice with [Voice Match](voice-match.md#personal-commands) (or for the active non-Guest user when Voice Match is off). With [Face Recognition](vision-match.md#face-recognition), **Focus on who is at the kiosk** under **Settings > To-do > Ground Control Vision Match** shows the list of the person recognized at the kiosk. It is on by default and shows only with Face Recognition on.

- **Opening:** the view opens on that person's list instead of the **Open on** list. A [To-do card](native-dashboards.md#to-do-card) or a link that names a list still opens that one.
- **While it is open:** the view moves to the list of a person who comes to the kiosk, once for each person. It waits until the screen has not been touched for 5 seconds, and it waits while you type or edit an item. Pick another list and the view stays there until someone else is recognized.
- **Action card:** a small **To-do focused** card with the person's picture shows when the view first shows their list, once each time the view opens or someone else becomes the person at the kiosk. Turn it off with **Show face actions** under [Recognition Cards](vision-match.md#recognition-cards).

Someone with no list of their own changes nothing.

## Managing lists by voice

Home Assistant's own voice commands cover the basics with these lists, such as "add milk to the shopping list". Kiosk Satellite ships a blueprint for an LLM conversation agent (Qwen, Gemma, Gemini, Claude, OpenAI or any other agent that can control Home Assistant) that adds to, reads, checks off and removes items and knows whose list "my list" is. The agent understands the request in any language it speaks. Without the script below, an LLM agent asked "what's on my to-do list?" usually answers that it has no access to your lists.

The built-in **Home Assistant** conversation agent does not work for this. An LLM agent with **Prefer handling commands locally** turned on works fine.

> [!NOTE]
> The long-lived token under **Settings, Home Assistant** must belong to a Home Assistant administrator for "my list" to work. The kiosk tells the script whose list to use over its own Home Assistant connection. Home Assistant only lets administrators fire and follow the events the script runs on. A list named in the request and the shared list work with any token.

1. Import the blueprint:

    [![Open your Home Assistant instance and show the blueprint import dialog with a specific blueprint pre-filled.](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/redirect/blueprint_import/?blueprint_url=https%3A%2F%2Fgithub.com%2Fjxlarrea%2Fkiosk-satellite%2Fblob%2Fmain%2Fblueprints%2Fscript%2Fkiosk_satellite_todo.yaml)

2. Create a script from it and pick the shared list.
3. Expose the script to Assist under **Settings, Voice assistants, Expose**.

Then ask the kiosk:

| Ask | What happens |
| --- | --- |
| "What's on my to-do list?" | The agent reads the items still to do on the list of the person talking, or on the shared list. |
| "What's on the shopping list?" | It reads the list named, whoever asks. |
| "Add milk to the shopping list" | The item goes on the shopping list. |
| "Add a haircut to Leo's list" | The item goes on Leo's list. |
| "Add call the plumber to my list" | The item goes on the list of the person talking. |
| "Check off the recycling" | The item that matches is completed. |
| "Remove milk from the shopping list" | The item that matches is deleted. |

A list named in the request is the one used. The script matches the name to the names of Home Assistant's to-do lists and the agent offers the lists there are when none matches. "My list" and a request that names no list resolve to the speaker's **Personal to-do list** under [Users & Roles](users.md) with [Voice Match](voice-match.md#personal-commands) or the active non-Guest user's personal list when Voice Match is off. Anyone without a list of their own uses the shared list picked in the script.

[Realtime conversations](voice-satellite.md#realtime-conversations) manage the lists the same way: with **Tools** on **Home Assistant**, the model sees the exposed script and calls it while the conversation runs.

The view and the To-do cards follow Home Assistant, so an item added or checked off by voice shows on the kiosk right away.

**Manage to-do lists using Voice Satellite** under **Settings, To-do, Voice To-do** and on the remote admin's **To-do** page opens this guide.

## Settings

| Setting | Default | Notes |
| --- | --- | --- |
| Open on | Today | The list the view starts with: **Today**, **The first list** or **The list open last**. A [To-do card](native-dashboards.md#to-do-card) and a `ks://todo` link that name a list open that one. |
| Add again | On | Offers items completed before while adding. |
| Allow adding and editing items | On | Adds the add field and the item editor. |
| Allow deleting items | On | Adds **Delete** and **Clear completed**. |
| Focus on who is at the kiosk | On | Opens on the list of the person recognized at the kiosk. Shows only with Face Recognition on Ground Control. See [People](#people). |
| Close when idle | 2 minutes | Returns to the dashboard after no touch for this long when opened outside the Compass layout. Never keeps it open. |
| Show in Quick Controls | On | Opens [Quick Controls items](drawer-menu.md), where the To-do entry is turned on or off. Non-admin roles (including **Guest** while Kiosk Mode is locked) also need **Calendar & To-do** on their role under [Users & Roles](users.md). |

## How it reads Home Assistant

The kiosk reads the lists only while something needs them: the view while it is open, the calendar while it is open with **Show to-do lists** on, a To-do card while its dashboard shows, the Up next widget while the screensaver shows it with **Show to-do items** on, the Settings page while it is open and a plugin while it follows the lists. It uses the Home Assistant token from **Settings, Home Assistant**.

## Plugins

Plugins can read the lists with the names, colors, icons and people set here, whether a list is hidden on the kiosk and its count of open items. A plugin with code reads them with `getTodoLists` and the `todo.state` event, and a dashboard card template reads them as `todo_lists`. See [To-do lists](https://github.com/jxlarrea/kiosk-satellite-plugins/blob/main/docs/ks-api.md#to-do-lists) in the plugin docs.

## Fleet

The To-do category of [Fleet Management](fleet.md) carries the lists with their order, names, colors, icons and switches along with the Display, Editing and Kiosk settings. User list links sync under **Users & Roles**. The lists hidden with **Hide on this kiosk**, the sort order, **Show completed** and the list that was open last stay on each kiosk.

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| The agent says it has no access to your lists or no to-do tool | The agent only gets scripts that are exposed to Assist, and importing the blueprint does not create one. Check that a script made from the blueprint exists under **Settings, Automations & scenes, Scripts** in Home Assistant and that it is exposed under **Settings, Voice assistants, Expose**. |
