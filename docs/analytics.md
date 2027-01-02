# Kiosk Satellite Analytics

Kiosk Satellite can share anonymized information about your installation. It helps decide which devices to test on, which features to keep working on and which crashes to fix first.

Everything on this page is optional. Open **Settings > Device > Kiosk Satellite Analytics** on the device or **Device > Kiosk Satellite Analytics** in the remote admin to turn any part of it off.
 
## What each switch shares

| Switch | What is sent | Why |
|---|---|---|
| **Basic analytics** | Device model and manufacturer, Android version, app version, CPU architecture, memory size, screen size and density, system language, time zone, the system WebView package and version and the screen brightness range the device reports. | Tells us which devices and Android releases to test on. |
| **Usage** | Which features are turned on, as switches, picks, counts and kinds only. For Voice Satellite, also roughly how many voice turns each assistant answered since the last report, as a range such as 1-5, never what was said. The same kind of range covers how often timers started, were set by hand or arrived from another kiosk, how often custom pages loaded, how often the calendar opened, how often the To-do view opened and items were checked off or added on the screen, how often user profiles switched, how often the URL Filter blocked a page and how many plugins were installed, updated or removed and how often the Music Library was opened, played from, searched or used to change the queue, never which pages, addresses, searches or music. The calendar is counted the same way: how many calendars and how many have a person, never their names, the people or the events. To-do lists add how many lists Home Assistant has, how many are switched off, hidden on the kiosk or linked to a person, the picks of **Settings > To-do** and whether the Up next widget lists to-do items, never the names of the lists, the people or the items. Users & Roles add how many local user profiles and custom roles exist, how many users have a PIN, a Home Assistant person or personal token, a Music Assistant account, a Ground Control profile, a personal dashboard or private calendar and to-do visibility, whether a user or Guest is the default on the kiosk and the picks under **Profile Switching on This Kiosk**, never user names, role names, entity ids, PINs or tokens. Native dashboards add whether one is in use, how many dashboards, views, cards and docks there are, which kinds of card they use, their User Interface picks and roughly how often they were opened, edited, made from a template, exported, imported or lost Home Assistant, never a dashboard's name, its entities or what it shows. Shared timers add how many kiosks the timers are shared with, never which kiosks or the names of the timers. Companion screens add whether the kiosk is one, whether it is paired and roughly how many sessions it showed or how many companion screens the kiosk has, never which kiosks. Ground Control adds its version, whether it runs as a Home Assistant app, in standalone Docker or with Python, its CPU architecture, the CUDA version of its CUDA image, whether its speaker model runs on the GPU, whether the GPU is used through CUDA, OpenVINO or Vulkan, how many people are enrolled and the Voice Match model it uses, never the names of the people or its address. Vision Match adds which of its features are on and how the settings that act on faces are set, never who was chosen. The [KS-Wake Improvement Program](microphone.md#submitting-recordings-to-improve-ks-wake) adds whether the kiosk joined, never the random ID of its submissions. Plugins from Community Plugins are named with their version. Any other plugin, such as a ZIP or a private repository, only adds to a count. | Shows which features people use so work goes where it matters. |
| **Diagnostics** | A crash report when the app stops unexpectedly: the stack trace, app and Android versions, process memory figures, thread count and a capped sample of known thread families. Unknown thread names are grouped as other. The exception is a name shared by 8 or more threads, which is how a thread leak shows up: only its leading letters are sent, up to the first digit or space. A name that looks like an address stays grouped as other. Restarts the app's own frame watchdog forced after the screen stopped drawing are reported the same way. Restarts you asked for are not. Each report goes out once, on the next start. | Lets us fix crashes nobody reported. |

Basic analytics and Usage are sent together, at most once a day, and only while the app is running. Diagnostics are sent on the next start after a crash.
 
## What is never sent

- Your Home Assistant address, tokens, passwords, dashboards, entity names, custom page names or addresses and URL Filter rules.
- Anything from the dashboard itself: screenshots, page content or what you tap.
- Voice audio, camera frames, photos or media. Wake word recordings are only sent when you [submit one yourself](microphone.md#submitting-recordings-to-improve-ks-wake), separately from analytics.
- Your device name, hostname, Wi-Fi network, IP address, MAC address, location or account details.
- Crash reports strip URLs, entity ids and file paths before they leave the device.

## How it is identified

Each installation generates a random id when analytics first runs. It is not derived from the hardware, it cannot be traced back to you and it changes if you turn every switch off and back on. It only exists so the same kiosk is not counted as a new install every day.

## Where it goes

Analytics are sent over HTTPS to `analytics.kiosksatellite.com`, a service run for Kiosk Satellite. The hostname sits behind Cloudflare, which terminates the connection at its edge like it does for any site it fronts. No other party receives the data and no analytics SDK is bundled with the app. Blocking that domain on your network stops all of it, with no effect on the app.

## Fleet management

The three switches sync with the Device category like any other setting, so a fleet decides once on the leader. Exclude the Device category from a profile to let each kiosk choose for itself.
