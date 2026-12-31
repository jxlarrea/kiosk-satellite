# Timers

Timers are set by voice or by hand and show in a full screen Timers view. Home Assistant holds every timer, so the same timer answers to voice, the screen, the remote admin and your automations. A kiosk can also share its timers, so they show and ring on other kiosks.

Open the view from **Timers** in [Quick Controls](drawer-menu.md), from **Manage timers** under **Settings > Timers**, from the **Open the timers** [gesture action](gestures.md), from a dashboard button pointed at `ks://timers` (see [Dashboard Links](dashboard-links.md)) or as a view of the [Compass layout](navigation.md). Each role's **Alarms & Timers** permission under [Users & Roles](users.md) decides whether non-admin users and locked **Guest** kiosks offer it in Quick Controls and Compass.

## The Timers view

A timer that starts opens the full screen Timers view. It opens again when a timer is close to finishing and when it finishes. The timer that ends first shows large at the top with its name, the time left as hours, minutes and seconds, a bar that runs down and **Pause** and **Cancel** buttons. The other timers are listed with the same time and bar, beside it on a wide and short screen such as an Echo Show 5 and under it everywhere else. With more than three, the list scrolls.

A finished timer takes the top in its alert color with **Time's up** and a **Dismiss** button. The stop word dismisses it too: say "OK stop" with KS-Wake or vsWakeWord or "stop" with the other wake word engines. Say it on its own. If you say the wake word first, the request goes to the voice assistant, which cannot dismiss a finished timer. **Settings > Voice Satellite > Wake Word** shows the word next to **Stop word**. It needs **Stop word interruption** on.

The X closes the view until the next timer starts, nears its end or finishes. The view closes by itself once the last timer is gone.

**Timers view scale** under **Settings > Timers** sets the size of the timer names, the buttons and the list of other timers, from 75 to 200 percent. The time of the first timer fills the room that is left. On a small screen such as an Echo Show, the list shows fewer timers at once and the names and buttons grow only as far as the screen allows, so nothing overlaps and the time stays readable. With a long name, the kiosk name and **Time's up** move to a line under it.

### Timers and the screensaver

The view sits under the screensaver, like the alarm list. A timer that starts dismisses the screensaver so the view shows, with **Show Timers view when a timer starts** on. A timer that only runs does not keep the screensaver away, so it comes back on its idle timer, unless **Pause screensaver while a timer runs** is on. The screensaver is dismissed and held back when a timer reaches the **Show Timers view when near completion** mark and when one finishes, so the view shows at full brightness. The screensaver can start again once the view is closed or that timer is gone.

## Setting timers by voice

Ask for a timer the way you would on any Assist satellite:

- "Set a timer for 10 minutes"
- "Set a pasta timer for 8 minutes"
- "Pause the pasta timer"
- "Add 2 minutes to my timer"
- "Cancel my timer"

Home Assistant has timers built in, so this works with the default **Home Assistant** conversation agent. No blueprint or LLM conversation agent is needed.

The kiosk needs [Voice Satellite](voice-satellite.md) enabled.

A named timer is easier to manage by voice. Home Assistant finds the timer you ask about by its name. A timer without a name is found by the length it was started with. Two timers on one kiosk with the same name cannot be told apart by voice.

## Setting and changing timers by hand

Timers can also be set from the Timers view and from the remote admin, with Voice Satellite enabled on the kiosk. Home Assistant holds them like the ones set by voice.

- **Set a timer:** tap **Set a timer** in the Timers view, beside the view's name while a timer runs. Pick hours, minutes and seconds on the wheels, give it a name if you want one and tap **Start**.
- **Change the time left:** tap a timer's time, move the wheels and tap **Set**. Home Assistant has no way to rename a timer, so the name stays.
- **Delete:** tap a timer's time and then **Delete**. Its **Cancel** button does the same.

The remote admin does the same from its **Timers** page. See [Remote admin](#remote-admin).

A timer another kiosk shares can be changed and cancelled the same way. The change is made on the kiosk that owns it.

A dashboard on the kiosk can list, change and start timers through the JS API too. See [All timers on a dashboard](js-api.md#all-timers-on-a-dashboard).

Plugins with the `host.read` capability can read the same list and follow its changes. Plugins with `host.control` can start, pause, resume, change, cancel and dismiss timers. See [Timers](https://github.com/jxlarrea/kiosk-satellite-plugins/blob/main/docs/ks-api.md#timers) in the plugin SDK documentation.

## When a timer finishes

The timer sound repeats until the timer is dismissed with **Dismiss** or the stop word. **Timer sound** picks the sound, built in or from the sounds folder. **Timer sound volume** sets its level under the assistant volume. **Mute timer alerts** shows the alert without the sound.

If nobody is around to dismiss a timer, two settings put a limit on the alert. Both are **Never** by default and can be set from 15 seconds to 30 minutes:

- **Silence after** stops the sound after that long. The finished timer stays on screen until it is dismissed, so you can still see that it ended when you come back. Music paused or lowered for the alert comes back, and the stop word still dismisses the timer.
- **Dismiss after** dismisses the finished timer after that long, as a tap on **Dismiss** does. The sound stops, the alert closes and Home Assistant gets the `dismissed` timer event.

They work together. With **Silence after** at 1 minute and **Dismiss after** at 10 minutes, the timer rings for a minute and stays on screen for ten. Both count from the last timer that finished, so a second timer that finishes while the first one is quiet rings again.

With **Speak when a timer ends** on, Home Assistant says a phrase between the sounds: "Your timer is up." or, for a named timer, "Your pasta timer is up." Both phrases can be changed. The **Text to Speech** group picks the engine, the language and the voice. With no engine picked, the first one Home Assistant has speaks it.

## Pills

To get the floating pills back, set **Show timers as** to **Pills** under **Settings > Timers**. The **Pills** page that then shows on the Timers page holds their settings. Tap a pill to pause it and double tap it to cancel. The full screen view then opens only from the menu, a gesture, a link or Compass.

## Timers on your own dashboard

If a dashboard on the kiosk draws the timers itself, set **Show timers as** to **Audio only** under **Settings > Timers**. The Timers view then stays closed when a timer starts, nears its end or finishes and no pills are drawn.

On a native dashboard, the **Timers** card shows them for you. See [Timers card](native-dashboards.md#timers-card).

Everything else about timers stays as it is. Timers set by voice, the `vs_` actions, the timer entities, the `esphome.kiosk_satellite_timer` event and the [JS API](js-api.md#all-timers-on-a-dashboard) work as before. A finished timer rings until it is dismissed. The stop word dismisses it and so does `controlTimer(id, 'dismiss')` from the dashboard. **Silence after** and **Dismiss after** still apply. Timers other kiosks share ring the same way.

The Timers view still opens from the menu, a gesture, a link or Compass. Opened that way, it shows a finished timer with **Dismiss**.

A finished timer does not dismiss the screensaver with this choice. Call `stopScreensaver()` from the dashboard if its own alert must show right away.

## Shared timers

Home Assistant keeps a timer on the satellite it was started on. Shared timers show and ring it on other kiosks as well.

1. On the kiosk where timers are started, open **Settings > Timers > Shared timers** and turn on **Share timers**.
2. Tap **Share with** and pick the kiosks that should run its timers.

Each kiosk has its own list. The bedroom kiosk can share with the office, the kitchen and the living room while the kitchen kiosk shares only with the living room.

On the kiosks picked, the timer shows in the Timers view or as a pill, with the name of the kiosk it comes from. The countdown and the alert stay in step with the kiosk that owns the timer. Pause, Cancel and Dismiss work from any of them and apply everywhere. Mute timer alerts, Silence after, Speak when a timer ends, **Show timers as** and the pill settings are each kiosk's own. **Dismiss after** follows the kiosk that owns the timer: when it dismisses the timer, the alert closes on every kiosk.

On a device with status lights, such as an Echo Dot, a shared timer shows on the lights like one of its own: they pulse while it rings and count it down with **Show the countdown** on. See [LED Control](led-control.md).

The timer stays in Home Assistant as before. Voice commands, the `vs_` actions, the timer sensors and the `esphome.kiosk_satellite_timer` event work only on the kiosk that owns it.

Requirements:

- **Remote admin** and **Find other kiosks** must be on for every kiosk involved. The requests between kiosks use the remote admin port.
- **Show shared timers**, on by default, must be on for the kiosks picked. Shared timers are refused on a kiosk with it off.
- The sharing kiosk runs Voice Satellite in the app. The kiosks picked do not need Voice Satellite.

> [!NOTE]
> Shared timers need no password or key. Any device on the network can send a timer to a kiosk while **Show shared timers** is on. Turn it off for a kiosk on a network you do not trust.

The timer list is sent again every 30 seconds while timers run, which covers an update that got lost. Timers from a kiosk that sends nothing for 100 seconds are dropped.

## Turning timers off

If you handle timers your own way in Home Assistant, such as with custom intents, scripts or an LLM tool, turn off **Enable timers** under **Settings > Timers**. The kiosk then tells Home Assistant that it has no timers:

- Home Assistant answers its own timer sentences on this kiosk with "Device does not support timers", and LLM agents get no timer tools for it. Your own intents and tools are the only ones left.
- The Timers view, the pills and shared timers are gone. The kiosk does not share its timers and does not show the ones other kiosks share. The **Timers** tile in Quick Controls is hidden and a swipe skips the Timers view of the Compass layout. A layout with Timers in the center shows the dashboard the kiosk starts on instead. The **Open the timers** gesture action and `ks://timers` do nothing.
- The **VS Timers**, **VS Next timer** and **VS Mute timers** entities and the `vs_` timer actions are removed from the kiosk's ESPHome device.

The rest of the Timers page hides while the switch is off and keeps its settings for when timers are back on. Turning the switch on or off restarts the kiosk's ESPHome server, so Home Assistant picks up the change within a few seconds. Timers running on the kiosk at that moment are cancelled and a ringing timer stops. [Alarms](alarms.md) are not affected.

## Timer settings

**Settings > Timers** holds everything about timers. The main page has the switch, **Timers view scale**, **Show timers as** and the timers themselves. The rest is on pages listed under the timers: the page of the choice picked in **Show timers as**, then **Shared timers** and **When a timer ends**. The **Full screen view** page shows with **Show timers as** on **Full screen view** and the **Pills** page with it on **Pills**. With **Audio only**, neither shows.

| Group or page | Setting | What it does |
|---|---|---|
| | Enable timers | On by default. Off, the kiosk has no timers and the other rows hide. See [Turning timers off](#turning-timers-off). |
| | Timers view scale | From 75 to 200 percent, 100 by default. The size of the timer names, the buttons and the list of other timers in the Timers view. See [The Timers view](#the-timers-view). |
| | Show in Quick Controls | Opens [Quick Controls items](drawer-menu.md), where the **Timers** tile is turned on or off. |
| | Show timers as | **Full screen view** by default. **Full screen view** opens the Timers view when a timer starts, nears its end or finishes. **Pills** floats the timers over the screen. **Audio only** shows no timer on screen, for a dashboard that draws them itself. Timers ring with every choice. See [Timers on your own dashboard](#timers-on-your-own-dashboard). |
| Timers | Manage timers | Opens the Timers view. In the remote admin, the list of timers itself. |
| **Full screen view** page | Show Timers view when a timer starts | On by default. Off, starting a timer leaves the screen as it is and the view waits for the near completion mark or the finish. |
| | Show Timers view when near completion | From 30 seconds to 5 minutes, 1 minute by default. The Timers view opens again once a running timer has that long left, if it was closed or another view was opened after the timer started. The screensaver is dismissed and held. Each timer does it once. |
| | Pause screensaver while a timer runs | Off by default. Keeps the screensaver from starting while the Timers view is open with a running timer on it. A paused timer does not count. The screensaver starts as usual once the view is closed or another view is in front. |
| **Pills** page | Show the timer name, Timer pill scale | The name beside the time and the size of the pills. The pills can be dragged anywhere. |
| | Show finished timer pills, Show the name on the alert | Whether a finished timer shows a pill and its name. Without the pill, the stop word still ends the alert. The full screen view always shows a finished timer with its name. |
| **Shared timers** page | Share timers, Share with, Show shared timers | Run this kiosk's timers on other kiosks too. See [Shared timers](#shared-timers). |
| **When a timer ends** page | Timer sound, Timer sound volume | The sound that repeats until the timer is dismissed, built in or from the sounds folder. Its volume is set under the assistant volume. |
| | Ignore master volume | Off by default. Plays the timer sound and the spoken phrase on the Android alarm stream, the way [alarms](alarms.md) ring. See [Timers on a quiet kiosk](#timers-on-a-quiet-kiosk). |
| | Mute timer alerts, Speak when a timer ends | **Mute timer alerts** shows the alert without the sound. **Speak when a timer ends** says a phrase between the alert sounds. |
| | Silence after, Dismiss after | **Never** by default, or from 15 seconds to 30 minutes. **Silence after** stops the sound and keeps the finished timer on screen. **Dismiss after** dismisses it as a tap on **Dismiss** does. See [When a timer finishes](#when-a-timer-finishes). |
| | Text to speech engine, Language, Voice | Shown with **Speak when a timer ends** on. The Home Assistant text to speech entity that speaks the phrase, with its language and voice. With no engine picked, the first one Home Assistant has speaks it. |
| Voice timers | Manage timers using Voice Satellite | Opens [Setting timers by voice](#setting-timers-by-voice). |

Most rows show only with Voice Satellite enabled on the kiosk. Fleet profiles sync these settings with the **Timers** category. **Share with** and the timer sound stay on each kiosk.

### Timers on a quiet kiosk

The timer sound is a share of the master volume, so a kiosk turned down for quiet music also rings quietly. If timers must be heard there, turn on **Ignore master volume**. **Timer sound volume** then sets how loud the sound and the spoken phrase are. The master volume and the assistant volume have no effect on them, even when the kiosk is muted.

**Timer sound volume** is 100% by default, which is as loud as the kiosk can play. Lower it if that is too much.

Good to know:

- The Android alarm volume is raised to its top while a sound plays and put back when it ends.
- A timer that ends while an alarm rings plays at the alarm's volume.
- If **Play sounds on** is set to another speaker, timers play at that speaker's volume.
- If the selected speaker is a Bluetooth call route, the timer stays under the master volume. So does every timer on Android TV, where one volume covers every sound.
- If the Voice Satellite integration runs your timers inside a Home Assistant dashboard, the switch covers the timer sound but not the phrase. Native dashboards are not affected.

## Remote admin

The **Timers** page lists the kiosk's timers with their time left, counting down. **Set a timer** starts one, a row or its edit button opens the time left and the bin cancels it. The same settings as on the kiosk follow the list.

## Home Assistant

The kiosk's timers reach Home Assistant three ways:

- **Entities.** **VS Timers** counts the timers that are running or paused. **VS Next timer** is a timestamp of when the soonest running timer ends. **VS Mute timers** is the **Mute timer alerts** switch. See [Home Assistant entities and actions](voice-satellite.md#home-assistant-entities-and-actions).
- **Actions.** `vs_start_timer`, `vs_list_timers`, pause, resume, cancel and add or remove time, for automations and dashboard buttons. They are listed in the same section.
- **Events.** Every timer fires an `esphome.kiosk_satellite_timer` event when it starts, changes, is cancelled, finishes or its alert is dismissed. See [Timer events](voice-satellite.md#timer-events).

Home Assistant 2026.12 and later also add a **Timers** entity to the kiosk's device. Its `timer_list` actions start, pause, resume, cancel, finish and add or remove time from the kiosk's timers. The kiosk shows each change right away. Removing a finished timer there does not dismiss its alert on the kiosk. Changes from the kiosk go through this entity, so two timers with the same name or duration can each be changed on their own. Older versions change a timer by its name or starting duration.

Home Assistant sends no timer changes while the kiosk is not connected to it. When the kiosk connects again, it checks its timers against the ones Home Assistant holds. A timer that finished in the meantime rings if it finished at most 15 minutes ago. An older one is removed without a ring. A timer that was cancelled is removed. A paused or changed timer shows its new time. After an app restart, the timers Home Assistant still holds come back on screen. Home Assistant forgets its timers when it restarts, so the kiosk removes them as well, apart from any that finished in the last 15 minutes, which ring. If Home Assistant does not answer the check yet, the kiosk tries again for the next few minutes. A change to a timer that Home Assistant no longer has removes it from the kiosk.

## Fleets

A [fleet](fleet.md) profile syncs the timer settings with its **Timers** category. **Share with** and the timer sound stay on each kiosk.
