# Optimizations

The **Optimizations** group under **Settings > Home Assistant Configuration** contains the settings that keep your dashboard running fast and your connection stable. A wall mounted device operates differently than a laptop: it runs a single web page indefinitely, often on lower end hardware, and spends most of its life behind a screensaver or with the display turned off. Each optimization exists to address a specific bottleneck present in stock browser behavior.

All four options are located in the same place in both the on device settings menu and the remote admin's Home Assistant tab.

| Setting | Default | What it does |
| --- | --- | --- |
| Keep connected in the background | On | Prevents Home Assistant from disconnecting the WebSocket when the page is hidden. |
| Pause dashboard during screensaver | On | Stops rendering the active dashboard while a screensaver covers the screen. |
| Pause HA dashboard camera streams during screensaver | On | Releases supported muted dashboard camera streams until the screensaver closes. |
| Filter dashboard updates | On | Ignores entity updates that are not displayed on the active view. |

## Keep Connected in the Background

Home Assistant's frontend includes a per user setting that automatically closes its connection a few minutes after the page becomes hidden to conserve server resources. While this makes sense for a smartphone in a pocket, it creates problems for a wall mounted kiosk where the screen is frequently off. A closed connection means that waking the device forces you to wait while the dashboard reconnects.

When enabled (the default setting), Kiosk Satellite automatically overrides this preference for the kiosk's session on every page load, ensuring the WebSocket connection remains active no matter how long the screen stays off or hidden. You should only disable this if you explicitly want Home Assistant's stock disconnection behavior.

## Pause Dashboard During Screensaver

Screensavers are rendered natively by the app directly in front of the web dashboard. Standard web engines have no way of knowing they are obscured, so they continue rasterizing and compositing every animation, live chart, and camera refresh at full speed behind the screensaver. On a complex dashboard, this generates unnecessary heat and drains power.

When enabled, Kiosk Satellite temporarily hides the web view while a screensaver is active, stopping all visual rendering. It instantly restores the view the moment the screensaver is dismissed, ensuring you always wake up to a live page. 

Only visual rendering is paused; the underlying page logic remains active. The WebSocket stays connected, entity states continue updating in real time, and all voice features (wake words, voice interactions, announcements, and timers) operate normally.

Here is a performance comparison measured on a Galaxy Tab S8 displaying a complex dashboard (featuring animated power flow cards, live camera feeds, and roughly 5,000 subscribed entities) under a clock screensaver:

| Metric | Screensaver active (Setting OFF) | Screensaver active (Setting ON) |
| --- | --- | --- |
| App process CPU | 152% of one core | 57% of one core |
| Browser renderer CPU | 130% of one core | 35% of one core |
| GPU utilization | 70% busy | 0% (Fully idle) |
| CPU temperature | 68°C | 41°C |

Eliminating that unnecessary rendering significantly lowers internal temperatures. On this test dashboard, the CPU ran over 20°C cooler with the setting enabled. For a tablet mounted flush against a wall running 24/7, this temperature drop is crucial for long term hardware health and battery safety.

The efficiency gains depend on the complexity of your setup. A simple, mostly static dashboard has very little rendering work to pause, so the reduction in CPU and GPU usage will be smaller.

Enabling this setting automatically turns on **Keep connected in the background**, ensuring Home Assistant does not disconnect the backgrounded web view while it is paused.

Note: The **Dim** screensaver is the single mode that cannot benefit from this setting. Because the Dim screensaver keeps the dashboard visible at a lower brightness, visual rendering cannot be paused. All other screensaver modes draw a complete overlay in front of the dashboard and gain the full performance benefit.

This feature is verified and enabled by default on Snapdragon and MediaTek devices running Android 11 and newer. If your specific WebView implementation exhibits rendering glitches after waking from a screensaver, turn this option off and report your device model and Android version.

The exact same rendering pause occurs automatically whenever another opaque surface completely covers the dashboard, including:
* The settings menu
* A full screen camera view
* Media cast over DLNA
* Blackout Lockdown mode
* Overlay pages (such as the Music Assistant shortcut, tapped dashboard links, or external pages during view rotation)

The only exception is a web page loaded on Home Assistant's own server address; because the app treats these as part of the dashboard itself, rendering continues.

## Pause HA Dashboard Camera Streams During Screensaver

Enabled by default. Pauses supported muted camera streams on the Home Assistant dashboard while an opaque screensaver covers it or the display is off during a screensaver. The visible Dim screensaver keeps dashboard cameras playing. This works independently of **Pause dashboard during screensaver**.

Home Assistant's standard camera component releases its WebRTC or HLS player through its normal cleanup lifecycle. MJPEG image sources are cleared as well. When the screensaver closes, the players are recreated and reconnect automatically. Expect a short delay before live video returns. Turning the toggle off restores the streams immediately without reloading the dashboard.

This setting applies only to camera streams inside Home Assistant's standard dashboard camera component. Custom camera components that use their own players are left alone. Unmuted camera streams keep playing to preserve intentional background audio. The device camera, person detection and the app's **Camera Streams** feature are unaffected. Voice Satellite and Home Assistant's connection continue running.

## Filter Dashboard Updates

A Home Assistant dashboard subscribes to every entity in your setup. A large smart home installation can broadcast thousands of state changes per minute to a tablet that might only display twenty or thirty of them. Older tablets spend considerable processing power handling this constant stream of data, causing visible stuttering when scrolling.

When enabled, Kiosk Satellite inspects the active dashboard view, identifies which entities are visually present, and filters out state updates for everything else before the web engine processes them. In testing on an Echo Show 5, this reduced the main thread browser load from 33% down to approximately 1%. 

While filtering is active, a status line beneath the setting shows real time telemetry detailing which entities are being tracked and what percentage of updates are being dropped. Tapping the tracked entity count opens a full list of allowed entities for easy verification.

The Home Assistant status pill on the remote admin Overview also shows **Watching N entities** when a filter is active or **Updates unfiltered** with an amber dot and status text when the view runs unfiltered. It uses the same warning style as the App Version tile. With **Filter dashboard updates** disabled, it shows only **Validated** with the normal green style. The count uses the existing allowlist and is refreshed at most once every 30 seconds while Overview is visible.

If a component enumerates `hass.states`, the status says the view reads all entity states. **Show scan details** in device settings and remote admin opens a copyable call stack from the first scan. The same diagnostic appears once in the Web Console log. The stack may point to a custom resource or function but cannot identify the exact card instance. A trace is captured only once per view visit while filtering is enabled, is limited to 4,096 characters and is fetched by the settings dialog only when requested. Normal entity reads and incoming updates do not capture traces. Filtering behavior stays the same.

The filter leaves [custom pages](custom-pages.md) alone, since they are your own code rather than Home Assistant's dashboard. While one is on screen, the status line says **Not used on custom pages** and the Overview's Home Assistant chip reads **Showing custom pages**.

As you navigate between different dashboard views, the filter updates automatically. If the app encounters a view containing dynamic or complex custom cards whose entity dependencies cannot be reliably parsed (such as heavily templated cards), it safely bypasses the filter for that specific view to prevent breaking your layout. This fallback mechanism ensures that, at worst, the dashboard simply reverts to standard, unfiltered Home Assistant behavior. This feature works best on dedicated, single view kiosk setups.

## Render Scale

**Render scale** under **Settings > Web Browsing**, right above **Zoom level**, draws web pages at a lower resolution and scales them up to fill the screen. It is for tablets with a 2.5K or 4K screen, where a dashboard that animates all day keeps the GPU drawing every one of those pixels. The setting is in the same place in the remote admin's Web Browsing tab.

The default is 100%, the screen's own resolution, and the slider goes down to 50%. At 75% a page is drawn with a little over half of the pixels and at 50% with a quarter. The page keeps its layout at every value: cards, text and buttons stay the size they were. Text gets softer as the value goes down, and that shows more on a screen with a low pixel density. Changing the value reloads the page.

The setting applies to:

- The Home Assistant dashboard and custom pages, including the Home Assistant Dashboard and Dim screensavers, which show the same page.
- A page opened over the dashboard: a link, a rotation page or the Music Assistant page.
- The Website screensaver.

Native dashboards, the Media screensaver, camera views and plugins are always drawn at the screen's own resolution.

How much it saves depends on what the page draws. Charts, maps, 3D scenes and other canvas content cost the GPU in proportion to the pixels they fill, so they gain the most. Measured on a Galaxy Tab S8 with a full screen WebGL animation:

| Render scale | Pixels drawn | GPU work per frame |
| --- | --- | --- |
| 100% | 2560 x 1600 | 100% |
| 75% | 1920 x 1200 | 60% |
| 50% | 1280 x 800 | 31% |

A dashboard whose load is CPU work, such as many cards that repaint at once or a busy script, gains little. A mostly static dashboard has nothing to save.

New [fleet profiles](fleet.md#excluded-by-default) leave **Render scale** out, since the right value depends on each screen.

## Measured Against Fully Kiosk

To demonstrate the impact of these optimizations, here is a direct comparison running the same production dashboard on the same hardware: once using a standard installation of Fully Kiosk Browser, and once using Kiosk Satellite with default optimization settings.

* **Test Hardware:** Galaxy Tab S8+ (Snapdragon 8 Gen 1, Android 16)
* **Dashboard Details:** Live camera card, animated graphs, and numerous updating sensor cards
* **Environment:** Both applications loaded the exact same dashboard URL from the same Home Assistant instance using the native system WebView.

Note on testing methodology: Kiosk Satellite maintained its built in microWakeWord engine (a live 16 kHz microphone capture stream) throughout the test. Fully Kiosk Browser does not offer an equivalent on device wake word feature.

While the dashboard is actively displayed on screen, CPU usage between the two apps is roughly equal (even with Kiosk Satellite running on device wake word processing). Kiosk Satellite shows slightly higher GPU utilization due to rendering through the Flutter compositor.

However, the key difference appears when the device is idle. Because a wall mounted kiosk spends most of its time sitting behind a screensaver, idle efficiency is what dictates long term device thermals. 

When idle, Fully Kiosk Browser continues rendering the web page at full speed beneath its screensaver, resulting in identical resource consumption whether active or idle. (Using Fully Kiosk's black screensaver does not alter this, as the web page continues rendering underneath the overlay). 

In contrast, Kiosk Satellite engages its **Pause dashboard during screensaver** optimization 30 seconds after the last touch:

| Metric (30 Seconds After Idle) | Fully Kiosk 1.60.1 | Kiosk Satellite |
| --- | --- | --- |
| Total App CPU Usage (All processes) | 21.7% | 8.6% |
| System CPU Usage | 34.0% | 16.2% |
| GPU Load | 52.3% | 0.0% (Idle) |
| SoC Temperature (Window Mean) | 52.7°C | 38.7°C |

Kiosk Satellite uses less than half the CPU processing power (while actively running local wake word detection), drops GPU utilization to zero, and lowers the System on Chip (SoC) temperature from 57°C down to 43°C within one minute of entering the screensaver. 

System memory (RAM) is the one area where Fully Kiosk holds an advantage: Kiosk Satellite uses a few hundred megabytes more RAM to run the Flutter framework, local wake word models, and internal caches on top of the web engine. On modern devices with ample memory this is an easy trade off, though it is worth considering if you are deploying to a device with severely constrained RAM.

**Testing Methodology:**
* Each application was tested independently with the opposing app force closed.
* Tests were conducted back to back on the same Wi-Fi network and Home Assistant instance.
* Each test session started from a cooled baseline temperature (below 46°C on the home screen).
* CPU metrics represent system jiffies across all app processes (including the WebView renderer) sampled over a two minute window against total 8 core capacity.
* RAM metrics represent Proportional Set Size (PSS) summed across all relevant processes.
* GPU load was captured directly from the Adreno driver's busy cycle counters over the test window.
* Temperatures represent the hottest CPU cluster thermal zone sampled at three second intervals.
