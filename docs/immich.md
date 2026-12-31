# Kiosk Satellite Immich Screensaver

Kiosk Satellite can turn your device into a smart digital photo frame using an [Immich](https://immich.app/) server. Point it at your library or specific albums to enjoy full screen slideshows, customizable transition effects, an optional metadata overlay, and local image caching for instant loading. It even plays videos from your selection with audio muted.

## Setup

1. In Immich, generate an API key under **Account Settings > API Keys**. A full access key works great. If you prefer a restricted key, make sure to grant `album.read`, `asset.read`, and `asset.view` permissions. Add `person.read` if you plan to filter by people, `tag.read` for tag filtering (see [Filters](#filters)) and `face.read` for [Crop Around Faces](#crop-around-faces). Note that Immich separates viewing from downloading: `asset.view` handles the screen sized previews the screensaver uses, so `asset.download` is not required.
2. On your device, go to **Settings > Screensaver** and set the mode to **Immich Media** (or configure this from the Screensaver tab in the remote admin).
3. Enter your **Server address** (such as `http://immich.local:2283`) and your **API key**, then tap **Validate connection**. Validation tests the exact API endpoints the screensaver depends on, including album listings, asset searches, and preview fetches. If your key is missing a required permission, validation will explicitly name the issue rather than failing silently later. The preview check tests up to five assets from your selected source and passes on the first successful response. Once validated, the remaining settings will unlock. Updating the address or key will require validating again.

## Settings

The settings page is organized into five main sections: Server Connection, Media, Slideshow, Metadata, and Filters.

| Group | Setting | Default | Notes |
| --- | --- | --- | --- |
| Media | Media source | All media | Displays your whole library or specific albums you select from the server list, including shared albums. A shared album shows what everyone added to it, not only the media of the user the API key belongs to. Photos appearing in multiple selected albums are only shown once. Individual [scheduled screensaver](screensavers.md#schedule) entries for Immich Media can also override the album selection for specific times of day. |
| Media | Shared albums | No shared albums | Includes albums shared with or by this account alongside All media, either all shared albums (including ones shared later) or only the shared albums you select. Shown when Media source is All media. |
| Media | Photos only | off | Skips video assets during the slideshow. With videos on, a video whose buffering would not fit the device's memory is skipped on its own (the log says which), so a long phone video cannot crash a small kiosk. |
| Media | Cache media locally | on | Stores previews on the device for faster loading. |
| Media | Cache size (items) | 500 | Automatically purges the oldest cached files when full. Current usage displays beneath this field. |
| Slideshow | Seconds per image | 10 | Sets photo display duration. |
| Slideshow | Video length | Whole video | Whole video plays each video to its end. Same as photos stops a video once Seconds per image runs out. Up to 15 seconds, 30 seconds, 1 minute, 2 minutes or 5 minutes stops it at that length. A shorter video always plays to its end. |
| Slideshow | Shuffle | off | Displays media in random order instead of the server default (newest first). Each session picks up where the last one stopped, so every item shows once before any repeats. |
| Slideshow | Transition | Crossfade | Options include none, crossfade, slide, zoom, Ken Burns, or random. |
| Slideshow | Fill the screen | Smart | Controls how aggressively photos and videos are cropped to fit the screen. |
| Slideshow | Crop around faces | on | Moves the crop of a photo that fills the screen so the faces Immich found stay in view. Needs the `face.read` permission. Shown when Fill the screen is Smart or Always. |
| Slideshow | Crop videos | on | Crops videos to fill the screen the same way as photos. Turn it off to show every video whole between black bars, while photos keep filling the screen. Shown when Fill the screen is Smart or Always. |
| Slideshow | Pair portrait photos | on | Displays two portrait photos side by side in landscape mode. |
| Slideshow | Pair landscape photos | on | Displays two landscape photos one above the other in portrait mode. |
| Slideshow | Tap edges to change slides | on | A tap on the left or right fifth of the screen shows the previous or next photo instead of dismissing the screensaver. |
| Slideshow | Double tap to dismiss | off | A single tap does nothing and a double tap dismisses the screensaver, so a stray touch does not close a photo frame. Taps on the edges still change slides. Motion, detection, voice and Home Assistant still dismiss it as usual. |
| Slideshow | Show progress bar | off | Shows a thin bar along the edge of the screen that fills until the next slide. A video fills it over its own length, or over the Video length limit when the video is longer. The bar is hidden when the slideshow has only one item. |
| Slideshow | Progress bar position | Bottom | Runs the progress bar along the top or bottom edge of the screen. Shown when Show progress bar is on. |
| Slideshow | Progress bar color | White | Sets the color of the progress bar. Shown when Show progress bar is on. |
| Slideshow | Progress bar transparency | 20% | Sets how much of the photo shows through the progress bar, from 0 to 90 percent. Shown when Show progress bar is on. |
| Metadata | Show metadata | off | Displays photo details in a designated corner of the screen. |
| Metadata | Album name, Date taken, Camera details, Location | on | Toggles individual metadata lines. |
| Metadata | Description | off | Shows the description written for the photo in Immich at the bottom of the screen. |
| Metadata | Metadata position | Bottom left | Specifies which corner holds the photo details. |
| Metadata | Text scaling | 100% | Scales the details text, icons and spacing from 50% to 200% for the screen. |
| Filters | People | Anyone | Filter by specific recognized individuals. |
| Filters | Exclude people | No one | Exclude media containing specific individuals. |
| Filters | Tags | Any | Filter by specific Immich tags. |
| Filters | Exclude tags | No tags | Exclude media carrying specific Immich tags. |
| Filters | Favorites only | off | Limits the slideshow to photos marked as favorites in Immich. |
| Filters | Taken within | Any time | Restricts photos based on a rolling or pinned timeframe. |
| Filters | From | Any time | Defines the starting date for Since or Timeframe filters. |
| Filters | To | Today | Defines the ending date for the Timeframe filter. |

Your playlist refreshes from the server every time the screensaver starts. Any newly uploaded photos or album edits will show up during the next screensaver session.

Large libraries are fetched in rolling windows of 1,000 photos and videos so the entire selection is used without filling a small kiosk's memory. With **Shuffle** on, each window samples across the full library while tracking what has already been shown. With **Shuffle** off, windows step chronologically from newest to oldest. When multiple albums, people or tags are picked, each window is shared equally between them and a pick with less media than its share leaves the rest to the others.

## Filters

A full phone backup often contains receipts, documents, and screenshots alongside family memories. The **Filters** settings let you refine your source media so your screen displays only what belongs on a photo frame. Every active filter must be satisfied for a photo to appear, and photos are never duplicated. Archived media never appears, even inside a selected album, since Immich keeps it out of the timeline too.

* **People:** Displays media containing any of the selected individuals. Tap the row to select recognized people from your Immich library. Be sure to name your recognized face clusters in Immich first, as unnamed clusters will not appear in the picker. Individuals you have hidden in Immich will appear marked as **Hidden** with a struck out eye icon. Hiding someone in Immich only removes them from Immich's internal views, so both filters still work as expected.
* **Exclude people:** Automatically skips any media containing the specified people, regardless of who else is in the shot. Because Immich cannot perform this check directly, the kiosk requests person data for each asset and filters out matches locally.
* **Tags:** Limits media to assets tagged with specific keywords using full path names (e.g., `Family/Kids`).
* **Exclude tags:** Skips any media carrying one of the selected tags, no matter which albums, people or other tags it matches. Tag the handful of photos that do not belong on a shared screen (a `kiosk-hide` tag, say) and leave the rest of the library alone, so new uploads show up without any curation step. Immich tags are hierarchical, and excluding a parent tag also excludes everything under it. The search API cannot exclude by tag, so the kiosk lists the assets behind each excluded tag first and drops them from the playlist locally.
* **Favorites only:** Restricts playback to items you have starred or favorited in Immich. This is often the easiest way to curate a display list.
* **Taken within:** Filters photos outside a specific time window. Rolling options include the past month, 3 months, 1 year, 2 years, 5 years, or 10 years, moving along automatically with the calendar. Selecting **Since** or **Timeframe** pins a fixed window instead. **Since** reveals a **From** date to display everything taken from that point forward. **Timeframe** reveals both **From** and **To** dates, displaying photos taken between those dates inclusive. You can select dates directly from the calendar picker or tap the month header to jump straight to a year. Tapping **Clear** in the picker leaves an end open, while choosing **Any time** removes the filter entirely. Fixed date ranges work best for events like weddings or births where you want a consistent starting point.

Selecting multiple people or tags acts as an "OR" filter rather than an "AND" filter. Because Immich interprets a person search as everyone present in a single photo, the kiosk searches for each person individually and merges the results. Selected names are saved on the device so settings load instantly without querying the server. Saving your settings automatically rebuilds the list, ensuring renamed or merged people in Immich update seamlessly.

Selecting people requires the `person.read` API permission, while tags require `tag.read`. If these permissions are missing, the key will still validate and run the screensaver, but the filter pickers will display a message indicating which permission is needed. If your filters produce no matching assets, the screensaver displays a helpful status message ("No media matches the source and filters.") instead of staying on a black screen.

## Fill the Screen

Most users prefer photos to fill the entire display. The **Fill the screen** setting controls how much cropping is allowed to achieve that edge to edge look.

| Setting | Effect |
| --- | --- |
| Off | Displays the full uncropped photo, placing black bars where aspect ratios differ. |
| Smart (default) | Enlarges photos to fill the display if the aspect ratio is close to the screen's dimensions (allowing up to roughly a 25 percent crop on one axis). This accommodates standard 4:3 and 16:9 camera shots on landscape displays. For portrait or square photos where cropping would ruin the composition, the photo remains uncropped in the center while an enlarged, blurred, and dimmed version of the image serves as the background instead of black bars. |
| Always | Forces every photo to fill the panel regardless of aspect ratio. Nothing is ever letterboxed, but cropping can be severe. A 4:3 image on a 2:1 screen loses about a third of its height, and a portrait photo on a landscape screen is cropped down to a narrow horizontal strip. |

Videos follow the same rule. A video that is not enlarged keeps black bars instead of the blurred background, since blurring every frame would cost too much on a kiosk. With **Always**, a portrait video on a landscape screen loses most of its frame. Turn off **Crop videos** to show every video whole while photos still fill the screen.

A cropped photo keeps its center, unless **Crop around faces** moves the crop to the people in it (see [Crop Around Faces](#crop-around-faces)). A pet or any other off center subject can still be cropped out, most often with **Always**.

For portrait photos on landscape screens, the **Pair portrait photos** setting provides a much better solution without severe cropping, and **Pair landscape photos** does the same for landscape photos on portrait screens.

## Crop Around Faces

When **Fill the screen** crops a photo, the crop keeps the middle of it. On a portrait photo shown on a landscape screen with **Always**, that is often a torso with the head cut off. With **Crop around faces** on, which is the default, the crop moves to the faces Immich detected in the photo:

* Only the cropped direction moves. A photo cropped at the sides centers on the faces. A photo cropped at the top and bottom puts the faces a little above the middle, and a group too tall to fit keeps the top of it.
* Small faces in the background do not move the crop.
* With the **Ken Burns** transition, the zoom holds still on the faces instead of a corner, so it does not push them out of view.
* A photo with no faces, or one that is shown whole, keeps the centered crop and makes no extra request to the server.

The face positions come from Immich's face detection, so the API key needs the `face.read` permission. Without it, photos crop around the center as before and nothing else changes. The kiosk asks for the faces of a photo only when it will be cropped, and waits for them for up to 2 seconds while the photo loads. Answers are kept for the session. A key without `face.read`, or a photo Immich found no faces in, is asked again after 30 minutes, so a newly granted permission or a newly scanned photo is picked up without a restart.

## Pair Portrait Photos

Single portrait photos on a landscape display normally leave large blurred background areas on either side. With **Pair portrait photos** enabled (on by default), the app places two portrait photos side by side. Each photo occupies half the screen, filling the panel cleanly with photos rather than background blur. You can turn this setting off if you prefer each photo to appear solo.

A pair counts as a single slideshow entry: both photos display for the configured duration and transition together.

The pairing logic intelligently searches your playlist. When the playlist loads, each portrait photo looks ahead for the next available portrait image in the list and pairs up with it. This ensures that even if portrait shots are scattered randomly among landscape photos, every portrait photo gets paired. No photos are skipped or duplicated; the list order is simply rearranged following your shuffle settings.

To pair up, both images must be taller than they are wide (square images are excluded since fitting two on a screen would make them very small), and the device must be in landscape orientation. Videos are never paired. If an odd number of portrait photos leaves one without a partner, it displays on its own as usual. Photos are measured using the dimensions reported by Immich, which accounts for orientation EXIF tags automatically.

When the metadata overlay is enabled, a portrait pair displays two distinct sets of details: the left photo's information sits in the bottom left corner, and the right photo's details sit in the bottom right corner directly beneath each image. While a pair is on screen, any [widgets](screensavers.md#widgets) in those two bottom corners are temporarily hidden so details remain readable. They reappear automatically on the next single photo slide.

## Pair Landscape Photos

A portrait mounted tablet has the opposite problem: landscape photos either sit small between two blurred bands or lose their subject to a heavy crop. With **Pair landscape photos** enabled (on by default), the app stacks two landscape photos, one above the other, each filling half the screen's height. It works exactly like portrait pairing, only turned on its side: a pair counts as one slide, the playlist is rearranged so each landscape photo reaches ahead for the next landscape photo, square images and videos never pair, an odd photo out shows on its own and the device must be in portrait orientation. Each setting only acts on the screen shape it names, so leaving both on lets the same configuration follow the frame whichever way it is mounted.

With the metadata overlay on, a stacked pair puts each photo's details in the bottom corner of that photo, on the side your **Metadata position** setting names: the top photo's halfway down the screen and the bottom photo's in the screen's bottom corner. Only that bottom corner is taken from the [widgets](screensavers.md#widgets), so the top corners stay available to them.

## Metadata Overlay

Enabling **Show metadata** places photo details in a designated corner of the screen. Each line features a subtle icon and only displays when the photo actually contains that metadata:

* Album name: Displays the selected album name. If multiple or no albums are selected, it shows an album the photo belongs to.
* Date taken: Displays the capture date.
* Camera details: Shows the camera model, focal length, aperture, and ISO derived from EXIF data.
* Location: Displays city, state, and country information from EXIF data.

Each metadata line has its own toggle switch. If you point your screensaver at a single album, you may want to turn off the album line so it doesn't repeat on every photo. Turning off a specific toggle also prevents the app from querying that data. If you turn off all metadata lines, the overlay and its background vignette turn off completely, behaving just as if **Show metadata** were disabled.

When placed in a right hand corner, text and icons align to the right, mirroring the layout of right aligned widgets.

### Description

Turn on **Description** to show the description you wrote for the photo in Immich as a caption. A caption is too long for the corner, so it sits centered at the bottom of the screen and runs up to two lines. Anything longer ends with an ellipsis. It wraps in the space between the metadata corner and the opposite side when two lines fit there. On a narrower screen it moves above the corner details. The [At a Glance](screensavers.md#at-a-glance) row sits above the caption. Photos without a description show no caption. The caption follows **Text drop shadow**, **Text scaling** and **Vignette strength**. It works without any other metadata line, and the corner then stays free for widgets. It needs no extra request to Immich. In a portrait pair each photo's caption sits under that photo. In a stacked pair the top photo's caption sits halfway down the screen.

The **Text scaling** slider (50% to 200%) sizes the details text, icons and spacing for the screen and previews live while the screensaver is running. It stays out of [fleet](fleet.md) sync by default like the other scale settings, since it corrects for one panel. **Text drop shadow** is enabled by default and adds a defined shadow beneath metadata text. It is independent of the widget text shadow toggle and updates live. The overlay rests on a subtle dark vignette to keep text readable against bright photos. You can adjust the **Vignette strength** slider from 0 to 100 percent (40 percent by default). Setting it to 0 removes the vignette entirely, leaving clean text over the photo.

When a pair of portrait photos is on screen, the overlay overrides your corner selection and uses both bottom corners so each photo's metadata sits directly underneath it. A stacked pair of landscape photos keeps your chosen side and puts each photo's details in the bottom corner of that photo.

## Photo on Screen

The `getScreensaverPhotos` command of the remote API returns the asset ID and the details of the photo on screen, or of both photos of a pair. Use it in a Home Assistant script to archive or tag the photo you are looking at. See [Photos on screen](remote-api.md#photos-on-screen).

## The Local Cache

With **Cache media locally** enabled, every displayed photo is stored directly on the device. Subsequent playlist loops load images directly from local storage instead of downloading them over the network again. The app caches Immich's screen sized previews rather than full resolution originals, keeping individual file sizes down to a few hundred kilobytes instead of tens of megabytes. When the cache reaches its configured limit, the oldest and least recently viewed items are automatically purged. Lowering the cache limit triggers an immediate cleanup. Videos are never cached locally and will always stream directly from the server. A photo edited in Immich's editor is downloaded again the next time it shows, so the slideshow never shows an older copy of it.

The playlist itself is kept in memory between sessions, so a start does not wait on the server listing. It is refreshed in the background once it is ten minutes old, which is how long a new upload can take to appear, and it is rebuilt right away when you change the source or the filters. While the idle timer counts down toward the Immich screensaver the app also fetches the first photo ahead of time, so the screensaver opens on a photo instead of a black screen.

## Troubleshooting

* **Validation fails with a permission message:** Your API key is restricted. Ensure it has `album.read`, `asset.read`, and `asset.view` permissions enabled in Immich.
* **"The API key is missing the asset.view permission":** Your key can search assets but cannot fetch previews. Add `asset.view` to the key permissions in Immich. You do not need to generate a new key; changes apply immediately.
* **The People or Tags picker indicates a permission is missing:** The key lacks `person.read` (for people) or `tag.read` (for tags). Grant the missing permission in Immich. The rest of the screensaver functions fine without them.
* **Photos still crop around the center with Crop around faces on:** The key lacks `face.read`, which the app log notes once per session. Grant it in Immich and the crop follows faces within 30 minutes. Otherwise Immich found no faces in the photo: face detection runs as a background job in Immich, so recently uploaded photos may not have been scanned yet.
* **No individuals appear under People:** The picker relies on named individuals. Open Immich, assign names to your recognized face clusters on the People page, and reopen the picker. Hiding a person in Immich will not remove them from this list.
* **Validation passes but logs show a preview probe was skipped:** The selected asset does not have a preview generated on the server yet (it may still be processing, failed to generate, or belongs to an offline external library). Validation will test the next asset, and the screensaver will simply skip ungenerated photos during playback.
* **"Could not reach the Immich server":** The server address is incorrect, the server is offline, or the device cannot connect to your network. This message is reserved for true network transport errors (DNS failures, refused connections, or timeouts). If the server responds with an HTTP error code, the app displays that specific status instead. The screensaver will automatically attempt to reconnect (first after 15 seconds, then every minute), resuming the slideshow seamlessly once the connection recovers.
* **Diagnosing issues on the device:** Every failed Immich request is recorded with its endpoint URL and HTTP status in the app log (accessible via the Logs tab in the remote admin or at `GET /api/logs`), making it easy to diagnose issues without setting up network proxies.
* **Self-signed HTTPS certificates:** The app automatically accepts self signed certificate errors specifically for your configured Immich host. Note that videos play through the native system player, which enforces strict certificate checks. On a self signed HTTPS setup, photos will play normally, but videos will be skipped. Standard `http://` setups on local networks are completely unaffected.
* **A video fails to play:** The device lacks the required hardware codec, or you are using self signed HTTPS. Failed videos are logged and skipped automatically so the slideshow continues uninterrupted.
* **New photos do not show up:** The playlist refreshes when the screensaver starts up. If the screensaver is currently running, dismiss it once and let it restart to pull in new media.