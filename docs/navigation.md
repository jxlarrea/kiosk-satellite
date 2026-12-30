# Navigation

**Settings > Navigation** lays your kiosk views out in a Compass cross around a center view so you can swipe between them.

Navigation is the first entry in Settings under the **Kiosk Satellite** heading, followed by [Ground Control](ground-control.md). In the remote admin it sits right after **Overview**.

## Compass Layout

The center view is the one the kiosk rests on. Each side holds up to two views so you can swipe along a side:

- Swipe left to show the view on the right and swipe right to come back.
- Swipe down to show the view above and swipe up to come back.
- With views on both sides, swipe past the last view on one side to go to the last view on the opposite side. The same goes for up and down. Turn off **Loop views** to stop at the end instead. A row or column with views on one side only always stops at its ends.
- Swiping in a direction with no view from your current place pulls the view slightly and springs it back. From a view on a side, swipe back toward the center first before moving onto another side.

The **[Quick Controls](drawer-menu.md)** view holds switches and one-tap actions as quick controls, then **Settings** and the pages they open as square cards. When multiple users are configured under [Users & Roles](users.md) and **Allow manual profile switching** is on, the active user's pill sits in the top right of Quick Controls while the theme switcher sits at the bottom left. A new layout places Quick Controls on the left of the center. The first time the home dashboard opens on a device, a short tutorial overlay shows how swiping from the left edge reveals Quick Controls and Settings. Quick Controls is optional and can go on any side. With remote admin off, a layout without Quick Controls gets it on the left anyway so Settings can always be reached.

While a swipe is in motion, the view shrinks to show the views around it and the new view grows to fill the screen when you let go. Let go past a third of the screen or flick to move. A shorter swipe goes back. Set **Swipe animation** to **Slide** to move straight across without the zoom.

### What can go in the layout

| View | Also needs |
| --- | --- |
| Home Assistant dashboard | Any view, a [Custom Page](custom-pages.md) or an app page, picked in the dashboard picker. Add as many as the layout has room for. |
| Native dashboard | Any view of a [native dashboard](native-dashboards.md), picked in the dashboard picker. Add as many distinct views as the layout has room for. |
| Quick Controls | Nothing. |
| Music Library | A [Music Library](music-library.md) source set up. |
| Calendar | Nothing. |
| To-do | Nothing. |
| Alarms | Nothing. It shows the alarms list. |
| Timers | **Enable timers** on. It shows the [timers](timers.md#the-timers-view) or No timers while none runs. |
| Now Playing | The Sendspin player on. A swipe skips it while nothing is loaded. |
| Camera View | A [camera view](cameras.md) with cameras in it. |
| App Launcher | The App Launcher on with apps picked. |
| Intercom | The [intercom](intercom.md) on. |
| Plugin view | An enabled plugin in [Plugin Manager](plugins.md) that declares views. Each distinct plugin view can go in once. |

Home Assistant dashboard views, native dashboards and plugin views can go in the layout several times, each distinct view once. Every other kind of view goes in once, so there is one camera view at most. The center can be any of them. By default it is **Home Assistant**, using the active user's **Personal dashboard** under [Users & Roles](users.md) when one is set or the kiosk's default dashboard otherwise.

### Several dashboard views

All dashboard views show in the same page, so adding more does not load Home Assistant again. A swipe from one dashboard view to another switches the view in that page, as a tap on a dashboard tab does.

The swipe holds a picture of the view it lands on until the page has built that view. Cached swipe snapshots clear automatically whenever the active user profile or the light and dark theme changes so transitions never flash a previous user's view. The first swipe to a view after a start takes longest, since Home Assistant builds its cards then. A view on another dashboard takes longer than a view on the same dashboard. After 2.5 seconds the page shows as it is.

**Return to home dashboard view** goes back to the view picked for the place you are on, not to the default dashboard. Swipe to another dashboard view and that one is where the page returns.

That setting is for Home Assistant dashboard views. A native dashboard goes back to a view of its own with **Return when idle** in its [Dashboard settings](native-dashboards.md#dashboard-settings).

If the page moves to a dashboard view of the layout on its own, such as through a navigation card or the Dashboard view select in Home Assistant, the layout follows so that view is the one you swipe from next.

If the page goes anywhere else from a dashboard view, such as to **History** from Home Assistant's sidebar or to a view the layout does not hold, it is still that dashboard view's page. Open Quick Controls, the calendar or any other view that is not a Home Assistant dashboard view, go back and the page is where you left it. A swipe to another dashboard view shows that view, and the swipe back shows the first one's own view again. To take the page home after a while, use **Return to home dashboard view**.

### Going to a dashboard from another view

A command that asks for a dashboard view takes the kiosk there from any view. The Dashboard view select in Home Assistant, the **Go to a dashboard view** gesture action and a plugin's `haNavigate` move the kiosk to the dashboard view that holds the path. The view that was on screen, such as Timers or the calendar, closes.

A path the layout does not hold shows in the dashboard view on screen. From any other view it shows in the center if the center is a dashboard view. Otherwise it shows in the first dashboard view of the layout, counted up, right, down and then left.

A link to a native dashboard, such as `ks://dashboard/office`, works the same way. A native dashboard of the layout becomes the view on screen. One the layout does not hold closes the view on screen and shows over the center until you close it.

### A layout without Home Assistant dashboard views

With no Home Assistant dashboard view in the layout (for example when the center is a native dashboard and no side holds a Home Assistant view), Home Assistant's web page is not loaded unless dashboard view rotation or the **Home Assistant Dashboard** screensaver (set or on the schedule) needs it. When the page is not loaded, it takes no memory or processing and commands that move the page, such as the Dashboard view select in Home Assistant, do nothing and leave the screensaver up. A **Go to a dashboard view** action run at the kiosk, from a gesture or a native dashboard card, opens the view over the one on screen instead with a close button, like **Open a web page** does. A page opened that way does not get the [JavaScript API](js-api.md), so a custom page that uses `kioskSatellite` needs a Home Assistant dashboard view in the layout. Add a dashboard view and the page loads on it. Removing the last one at run time frees most of the page's memory and the rest is freed when the app next starts. The page's saved data, such as its Home Assistant login, stays on the device either way. A backup includes it and a restore writes it back, with or without a dashboard view in the layout.

### Editing the layout

On a tablet and in the remote admin, the layout shows as a map of the cross. Tap **Add** at the end of a side to place a view there. Tap a view to select it, then use **Move in**, **Move out**, **Replace** or **Remove** below the map. Tap the center view and **Replace** to pick another center.

On a phone, the layout shows as a list for each side with arrows to change the order.

### Swipes and the page

By default (**Swipe trigger** set to **Screen edges**), one-finger Compass swipes start at the screen edges and pull inward. Pull right from the left edge, left from the right edge, down from the top edge or up from the bottom edge. One-finger touches anywhere else on screen stay with the view so sliders, carousels, horizontal artwork strips and swipeable dashboard cards work without interference. If a recessed wall frame covers the screen edges, increase **Edge swipe width** so edge swipes can start further inward.

Two-finger parallel swipes work anywhere on screen while **Enable two-finger swipe** is on or **Swipe trigger** is set to **Two-finger swipe only**. Drag two fingers together in the same direction to move across your Compass layout without reaching for a screen edge. Pinch and zoom gestures are ignored. When **Swipe trigger** is set to **Two-finger swipe only**, all one-finger touches stay with the view even along the screen edges.

When **Swipe trigger** is set to **Anywhere on screen**, a one-finger swipe anywhere on screen also moves Compass unless it starts on a slider, a color picker, a carousel, a map or a card that scrolls sideways, including custom cards that restrict browser panning with CSS `touch-action` (`pan-y`, `pan-x` or `none`). Add `data-ks-no-swipe` to any element on a web page to keep one-finger swipes on that element with the page (or `data-ks-no-swipe="x"` and `data-ks-no-swipe="y"` for horizontal or vertical swipes only). On a dashboard or list that scrolls vertically, scroll to the top or bottom edge first before a one-finger interior swipe moves up or down.

A layout with one view has nowhere to swipe to, so Compass takes no swipes at all. Every touch goes to the view, including pulls from the screen edges and two-finger swipes. This suits a dashboard with its own swipe navigation. Quick Controls can only be left out of the layout while the remote admin is on. The exit gesture opens Settings then.

A swipe only works while the view on screen is the one in the layout. A camera view opened by a doorbell, a ringing alarm, an intercom call, an opened link or the screensaver keeps the swipe off until it closes.

### Dashboard carousel

A dashboard with several views can take one place in the layout. Turn on **Enable dashboard carousel** and a one-finger swipe moves between the views of the dashboard on screen. Swipe past its first or last view to move to the Compass view on that side. The swipe back lands on the dashboard view you left.

Home Assistant dashboards and native dashboards each have their own setting, both off by default:

- **Settings > Home Assistant > User Interface** has the one for Home Assistant dashboards. Swipe left for the next view and right for the previous one. Subviews and views hidden from the signed-in user are skipped. A swipe that starts on a slider, a map, a pop-up or a card with its own swipes stays with that card. Turn on **Capture swipe gestures over cards** to also move from cards that react to swipes, such as a video that fills the view. Sliders, maps, pop-ups and rows that scroll sideways keep their swipes either way.
- **Settings > Native Dashboards > User Interface** has the one for native dashboards, with a **Swipe direction**. See [Dashboard carousel](native-dashboards.md#dashboard-carousel).

The carousel works from anywhere on screen with **Swipe trigger** set to **Screen edges** or **Anywhere on screen**. In **Screen edges** mode, a pull inward from a screen edge skips the rest of the dashboard and moves straight to the Compass view on that side. A two-finger swipe does the same. With **Two-finger swipe only**, one finger moves between the dashboard's views and two fingers move between Compass views.

### Plugin overlays

A swipe that starts on a plugin overlay, such as a navigation bar, stays with the plugin. Overlays drawn over the dashboard show on dashboard views only. Overlays a plugin draws on top show over every view and move with the view while you swipe. A plugin's window shows over dashboard views, where swipes wait until you close it.

### The screensaver

The screensaver starts over any view after the idle timeout as it does over the dashboard. The view is still there when the screensaver ends. The **Home Assistant Dashboard** screensaver shows the dashboard over any view. A camera view is the exception: live cameras hold the screensaver off, as they do everywhere else. If **Return to center** comes due while the screensaver runs, the kiosk lands on the center when it ends unless a timer ended the screensaver to show the Timers view. Now Playing shown in the screensaver's place while music plays counts as the screensaver here, so **Return to center** leaves it up. If you open Now Playing yourself with a swipe, from Quick Controls or from the floating player, **Return to center** applies to it like any other view.

Views in the layout skip their own **Close when idle** and the camera view's **Auto-dismiss after**. **Return to center** decides when they go instead. Opened outside the layout, such as a camera view a doorbell opens, they keep their own setting.

### Pages opened from Home Assistant

A page opened by a dashboard link, the **Open URL** action or **Show Music Assistant** is not part of the layout. It shows over whatever view is on screen until you close it with its X or back, and swipes wait until then. **Close overlays** in Home Assistant closes it and goes back to the center view.

### Back, roles and Kiosk Mode

Back goes to the center view. At the center, back opens Quick Controls when the layout has it. Without Quick Controls, the exit gesture opens Settings.

The close button of a view goes to the center view too. The view in the center has no close button, since closing it would only open it again. This applies to the Music Library, Calendar, To-do, Alarms, Timers, App Launcher, Intercom, Now Playing and plugin views.

Now Playing in the center stays up when touched too. A tap, a double tap and a key press do not close it, alone or alongside a screensaver, and back opens Quick Controls. Motion, face, person and proximity detection do not close it either, whatever **Dismiss "Now Playing" on motion** and the screensaver's detection settings say. Alongside the Calendar screensaver, the calendar's X is hidden too. Swipe to another view to leave it.

When [Users & Roles](users.md) is configured or [Kiosk Mode](kiosk.md) is locked, the active user's role (the built-in **Guest** role when nobody is signed in) decides which side views a swipe can reach. Disallowed side views collapse automatically without leaving blank spaces in the cross. When a non-admin role has **Access other dashboards** off, only the user's personal or home dashboard view remains reachable. See [Different Compass Views Per User](user-customization.md#different-compass-views-per-user) for practical multi-user layouts. While Kiosk Mode is locked without an active admin user, Quick Controls shows only when **Allow Quick Controls while locked** is on, holding only the items permitted for the active role with **Settings** locked behind the PIN. Tap **Settings** or use the exit gesture and enter an admin or kiosk PIN to unlock full Quick Controls.

### Options

- **Swipe trigger** chooses **Screen edges** (the default), **Anywhere on screen** or **Two-finger swipe only**.
- **Edge swipe width** sets how far from each screen edge a one-finger swipe can start while **Swipe trigger** is set to **Screen edges**.
- **Enable two-finger swipe** allows two-finger parallel swipes anywhere on screen while **Swipe trigger** is set to **Screen edges** or **Anywhere on screen**.
- **Loop views** goes from the last view on one side to the last view on the opposite side. On by default.
- **Swipe animation** chooses **Zoom** or **Slide** when moving between views.
- **Show position while swiping** shows a small map of the layout in the corner with your place marked.
- **Return to center** goes back to the center view after no touch for this long. Set it to 0 to stay on the view. It waits while Hold Mode is on and while the Timers view shows a timer that has finished or reached the **Show Timers view when near completion** mark.
- **Quick Controls items** opens [Quick Controls items](drawer-menu.md) to pick which tiles and controls appear in the Quick Controls view and their order.

[Fleet Management](fleet.md) syncs Navigation with the other settings of its category.
