# Camera Streams

Kiosk Satellite can display up to twelve cameras in a full screen view. Your camera streams can come directly from Home Assistant, a Go2RTC server, or a direct WHEP endpoint. The app plays them natively, with no WebView, over WebRTC, HLS or MJPEG. WebRTC is the top choice because of its near realtime latency. For cameras or devices that do not support WebRTC, the app automatically switches to Go2RTC's HLS and MJPEG streams (for Go2RTC cameras), or Home Assistant's HLS and MJPEG streams (for Home Assistant cameras) so you always get a picture.

## Import Cameras from Home Assistant

Go to **Settings**, then **Camera Streams**, and select **Import cameras from Home Assistant**. Kiosk Satellite will ask your connected Home Assistant instance (version 2024.11 or newer) for every `camera.*` entity and add them automatically. 

Entities that support WebRTC will play using Home Assistant's built in WebRTC signaling over your existing connection. Cameras that only offer HLS (which covers most cameras without a dedicated WebRTC provider) will play [over HLS](#home-assistant-cameras-and-hls). For entities that cannot stream video at all, like UniFi package cameras, the app will play them [over MJPEG](#mjpeg-cameras). There is no need to configure Go2RTC URLs, ports, or WHEP. If you can see the picture in the Home Assistant frontend, it will work here.

If you run the import again later, the app merges any new entities while keeping your custom camera names and view layouts intact. It also updates the available stream types for each entity and flags any cameras that have disappeared or stopped streaming. Because Home Assistant provides its ICE server configuration to the WebRTC player, streams running through Home Assistant Cloud work perfectly as well.

## Add a Go2RTC Server

Go to **Settings**, then **Camera Streams**, and select **Add Go2RTC server**. Enter the base URL of a Go2RTC server that your device can reach on the network, like this:

```text
http://192.168.1.10:1984
```

The app fully supports basic authentication and self-signed TLS certificates. Once you save the server, tap **Import streams**. Kiosk Satellite will read your stream names from `/api/streams` without copying the actual source URLs into the camera views.

The Go2RTC API has access to powerful server features, so it is a good idea to protect it with authentication. Whenever possible, restrict access to just the paths the kiosk actually needs:

```yaml
api:
  allow_paths: [/api/streams, /api/webrtc]
```

Once imported, streams stay in Kiosk Satellite until you manually delete them. Running the import again will pull in new stream names while preserving your existing camera names and view arrangements. Any streams that are no longer available in Go2RTC will simply be marked as missing.

## Add a Camera Manually

If you prefer to add a camera manually, you can reference:
* A specific stream name from a configured Go2RTC server.
* A direct HTTP or HTTPS WHEP endpoint.
* A Home Assistant `camera.*` entity. The app will attempt to stream this via WebRTC if supported, and fall back to HLS if not, just like the automatic import.

Please note that raw RTSP URLs are not supported directly by the app player. To use an RTSP source, add it to Go2RTC first, and then reference that stream name in the app.

## Delete Unused Cameras

An import adds every camera it finds, including ones you never put in a view. To clear them, select **Delete unused cameras** at the bottom of the **Cameras** list, in on-device settings or Remote Admin. It deletes every camera that is not in any view and keeps the ones your views use. The row shows how many cameras it will delete and only appears while at least one camera is in no view. Running the import again brings a deleted camera back.

For Go2RTC cameras, you can configure an optional full screen stream. This lets you use a lightweight, lower resolution substream for the grid view, but automatically switch to a high resolution stream when you tap to focus on it full screen. A native dashboard Camera card works the same way: the card plays the regular stream and a tap on it or its full screen button opens the full screen stream.

For Home Assistant cameras, the **Add camera** and **Edit camera** dialogs include **Preferred protocol** in both on-device settings and Remote Admin. Choose **Auto**, **WebRTC**, **HLS** or **MJPEG**. Auto follows the **Prefer HLS over WebRTC** playback setting. An explicit choice starts with that protocol when the camera supports it and keeps the other available protocols as fallbacks. The preference applies to every view and the screensaver. It survives re-importing cameras. Choose MJPEG to skip WebRTC and HLS startup attempts on devices that cannot play them. MJPEG has no audio.

## Create a View

A view holds anywhere from one to twelve cameras, displayed in the exact order you set. In the view editor, your selected cameras appear in a list. You can add or remove cameras, and reorder them by dragging the handles (or tapping the arrows on a touch screen). If you want text labels to appear over the video feeds, toggle the **Show camera names** option.

The layout adapts automatically based on how many cameras you add:
* **One camera** fills the entire display.
* **Two cameras** split into columns in landscape mode, or rows in portrait mode.
* **Three cameras** arrange into a balanced, orientation aware layout.
* **Four cameras** create a perfect 2 by 2 grid.
* **Larger counts** build balanced grids where the first few cameras receive the largest tiles, automatically adjusting for portrait orientation.

If you are looking at a multi-camera grid, tap any camera to focus on it. To save resources, Kiosk Satellite will temporarily close the connections to the other cameras while you are focused on one. To go back to the grid, press Back, use the back swipe gesture, or double tap the focused video. 

To close the grid entirely and return to your Home Assistant dashboard, simply press Back, use the back swipe gesture, or double tap any camera in the grid. 

"Double tap to close" shows at the bottom of the screen for 2 seconds when a grid opens and when an expanded camera goes back to the grid. On a one-camera view or an expanded camera, a single tap shows it for 3 seconds. 

If you trigger a voice interaction, the app will temporarily hide the camera view so you can see the Voice Satellite interface. This includes any follow up conversation turns. Once the voice interaction finishes, your camera view and any previously focused camera will automatically reappear. However, if you explicitly close or change the view during that time, it cancels the automatic return.

## The Default View

Every installation includes a view named **Default**. This view cannot be deleted, but you are free to leave it empty if you do not want to use it. As soon as you add at least one camera to it, a **Camera View** tile appears in [Quick Controls](drawer-menu.md). This keeps your primary cameras just one swipe and a tap away, completely independent of any Home Assistant automations.

## Camera Screensaver

You can set your screensaver mode to **Camera Streams** to display your cameras after the device goes idle. Once enabled, open the settings page to choose which views to feature. The **Camera views** list dictates the rotation order, and **Seconds per camera view** sets how long each grid stays on screen before transitioning. This timer starts the moment the video actually appears. If you only select one view, it will simply stay on screen without rotating.

To keep performance smooth, the app completely shuts down the current grid before starting the streams for the next one. This ensures two views are never playing simultaneously, though it does result in a brief moment of a blank screen during the transition. 

Just like any other screensaver mode, touching the screen wakes the kiosk up. Because the cameras are acting as background scenery here, you cannot tap to focus or use gestures to close them. The screensaver's small corner clock is also hidden in this mode to ensure nothing obstructs the video feeds. 

By default, the **Mute all views** toggle is turned on. This ensures the screensaver remains completely silent, even if you have audio enabled for single camera views elsewhere. Any sound settings you configured will still apply normally when you open a camera view manually.

If you manually open a camera view, it prevents the screensaver from turning on at all. The screensaver also strictly sticks to its own configured views, ensuring the manual player and the screensaver never fight for control of the display.

## Home Assistant Integration

If you have **Expose kiosk entities** enabled in [ESPHome](esphome.md), every camera view you create generates a corresponding entity on the Kiosk Satellite device in Home Assistant:
* A **Show &lt;view name&gt;** button.
* A **Close camera view** button.
* An **Active camera view** sensor that reports the name of the currently visible view.
* A **Camera view** dropdown selector that lets you open any view by name, or set it to **Closed**.

You can use a standard `button.press` action in your Home Assistant automations to trigger a specific view. Since view buttons use stable internal IDs, renaming a view in the app will not break your existing Home Assistant entities or automations.

## Snapshot While Connecting

A live stream can take a few seconds to show its first frame, longer for a camera on Wi-Fi. With **Show a snapshot while connecting** on (**Settings** > **Camera Streams** > **Playback**, on by default), each tile shows a still picture from the camera until the live picture replaces it. A stream that drops shows a fresh picture until it is back.

Each camera picks where the picture comes from with **Snapshot while connecting** in the **Add camera** and **Edit camera** dialogs:

- **From this camera**: a Home Assistant camera's own picture, the same one its entity shows on a dashboard.
- **From Go2RTC**: the current frame of a Go2RTC stream (`/api/frame.jpeg`). A camera in focus with a **Fullscreen stream** uses that stream's frame.
- **From a Home Assistant camera**: the picture of the camera entity picked under **Snapshot camera**. Use it when the stream comes from Go2RTC or a WHEP URL and the same camera is also in Home Assistant, or when Go2RTC is slow to return a frame.
- **From a URL**: the JPEG, PNG or WebP picture at the **Snapshot URL**. Use it when another server already keeps a current frame of the camera, such as Frigate's `http://frigate:5000/api/front_door/latest.webp?height=480`. For a server that asks for a login, put it in the URL as `http://user:password@host/...` and it is sent as Basic auth.
- **Off**: no picture. The tile stays black until the stream starts.

A WHEP camera has no picture of its own, so it shows one only with **From a Home Assistant camera** or **From a URL**. Some cameras keep their Home Assistant picture from the last motion event, so the picture can be older than the stream. **Connecting...** stays on the tile until the live picture shows.

## Sound

Camera playback is completely silent by default. If you navigate to **Settings**, then **Camera Streams**, and look under **Playback**, you can enable **Play sound for a single camera**. This allows audio to pass through only when a single camera is on screen. This applies to a view built with only one camera, or when you tap to focus a single camera from a larger grid. This is incredibly useful for baby monitor setups where hearing the room is just as important as seeing it.

Multi-camera grids will always remain silent regardless of this setting, preventing the chaotic noise of several microphones playing over each other. The sound plays at the media volume, and music playing on the kiosk keeps playing under it. Keep in mind that your camera must publish an audio track the app can actually decode. AAC and Opus are the most reliable choices. If a camera streams no audio, or uses an unsupported codec, it will simply play in silence.

## Zoom

The **Pinch to zoom a single camera** feature (found under **Settings** > **Camera Streams** > **Playback**) is enabled by default. Whenever a single camera fills the display, you can use two fingers to scale the picture up to five times its normal size. Once zoomed in, use one finger to pan around the image, and double tap to reset it. Because this zooming happens entirely on the screen, it places no extra demand on the camera itself and works flawlessly across any transport protocol. It is perfect for wide angle lenses where the subject is tucked away in a corner of the frame.

Zooming only works on single camera views or when you have tapped to focus a specific camera from a grid. It is disabled on multi-camera grids to prevent gesture confusion across different video tiles. 

If you close the view or leave focus mode, the zoom resets automatically. Note that while you are zoomed in, the standard back swipe gesture is repurposed for panning around the image. To back out, you will need to double tap: the first double tap removes the zoom, and the second double tap closes the view or sends you back to the grid. The app prevents you from dragging the picture past its physical edges. Also, zooming is disabled on the [camera screensaver](#camera-screensaver) since those feeds act purely as background scenery.

## Auto-dismiss

The **Auto-dismiss after** setting (located in **Settings** > **Camera Streams** > **Playback**) automatically closes a camera view after a specified amount of time, ranging from 30 seconds to 1 hour. A camera view in the [Compass](navigation.md) layout uses Return to center instead. The slider moves in 30 second steps up to 5 minutes, then in 5 minute steps. The default setting is 0, which keeps the view open indefinitely until you close it manually. This is highly recommended for quick check-ins. For example, if a custom clap sequence or corner tap brings up your cameras, auto-dismiss ensures the device naturally returns to your Home Assistant dashboard instead of streaming video forever.

The countdown timer automatically resets if you tap to focus a camera, as that indicates you are actively using the view. This timer applies no matter how the view was opened, whether by gesture, the app menu, Home Assistant automation, or the remote admin. The [camera screensaver](#camera-screensaver) ignores this setting completely, as it is designed to run continuous video loops while idle.

## Stream Codecs

When requesting a stream, Kiosk Satellite specifically asks for H.264, VP8, VP9, or AV1, deliberately excluding H.265. This is because Android devices often claim to support H.265 over WebRTC even when the physical hardware cannot decode it. When this happens, the stream connects and receives data, but fails to render a single frame. This results in a permanently blank screen with no errors in the logs to explain why.

By purposefully blocking H.265, a Go2RTC server that has an H.264 version of the stream will send that one. Go2RTC does not transcode on its own, so give the stream a second source that does it, like `ffmpeg:my_camera#video=h264` under the same stream name. Without one, Go2RTC answers `codecs not matched`, which Kiosk Satellite records in the App Logs. Alternatively, you can often fix this at the source by switching your camera's output to H.264, or by tapping into a dedicated H.264 substream.

If you are running the app on a newer, high end device that legitimately supports H.265 decoding, you can toggle **Allow H.265 streams** (found under **Settings** > **Camera Streams** > **Playback**). Just be aware that if your device cannot actually handle it, you will get a blank image.

Regardless of your settings, if a stream connects but fails to decode any frames, over WebRTC or HLS, the app will display a warning directly on the camera tile and write a detailed log entry naming the problematic codec. When a Go2RTC camera has both transports and neither one decodes the same codec, the tile stops switching between them and shows the warning. This makes diagnosing blank cameras incredibly straightforward.

## Go2RTC Cameras: WebRTC and HLS

Go2RTC cameras always attempt to stream over WebRTC first to take advantage of its near realtime latency. If WebRTC fails, they automatically fall back to Go2RTC's own HLS stream (`/api/stream.m3u8`). A failure could mean a stream that connects but decodes nothing or repeated connection drops. When the app switches to HLS, it notes the change in the App Logs. HLS plays the video stream using standard buffering through the device's hardware decoder, which works on virtually every device, though it does introduce a second or two of delay.

A Go2RTC stream whose video is JPEG, such as a camera that only gives MJPEG, plays over neither of the two. Go2RTC refuses its WebRTC offer with `codecs not matched: video:JPEG` and answers its HLS request with an empty playlist. Such a stream plays over Go2RTC's MJPEG stream instead, right after the refused offer. See [MJPEG Cameras](#mjpeg-cameras).

A WebRTC answer from Go2RTC includes any addresses listed under `candidates:` in its configuration. Go2RTC copies those entries into the answer without checking them, so an entry written like a TURN URL, such as `192.168.1.10:8555?transport=tcp`, produces a candidate with an invalid port that WebRTC refuses along with the whole answer. Kiosk Satellite drops such candidates before using the answer and writes a warning to the App Logs naming the line. Keep those entries as `host:port`, with an optional `/tcp` or `/udp` suffix.

If you are using a device you know struggles with WebRTC, you can enable **Prefer HLS over WebRTC** (**Settings** > **Camera Streams** > **Playback**). This reverses the priority, making Go2RTC's HLS stream the default and WebRTC the fallback. It is also a great tool for testing. The same setting puts HLS first for [Home Assistant cameras](#home-assistant-cameras-and-hls). WHEP cameras are strictly WebRTC and ignore it.

## Home Assistant Cameras and HLS

Most Home Assistant cameras lack a native WebRTC path unless you have specifically configured a provider like go2rtc. Because of this, they default to streaming over HLS, which is the exact same method the standard Home Assistant dashboard uses. Kiosk Satellite simply requests the stream and plays it using normal video buffering. This approach is highly compatible and works beautifully on almost any device, including Fire tablets. The only downside is a typical HLS latency of a few seconds. For this reason, if a camera supports both protocols, the app tries WebRTC first by default and falls back to HLS if necessary.

Because the app plays whatever stream Home Assistant provides, the H.265 decoding rules mentioned earlier still apply. If the device cannot decode the format, the camera tile will display a clear error message instead of sitting silently blank.

You can toggle **Prefer HLS over WebRTC** (**Settings** > **Camera Streams** > **Playback**) to reverse the default priority for Home Assistant cameras that support both. It does the same for [Go2RTC cameras](#go2rtc-cameras-webrtc-and-hls), and it is useful for testing or for older devices that struggle with WebRTC feeds.

To make things easy, every camera listed in your settings menu will clearly display which formats it supports, letting you verify its transport options at a glance.

## MJPEG Cameras

Every camera entity in Home Assistant is capable of serving its picture as an MJPEG stream, regardless of whether it supports true video streaming. Kiosk Satellite uses this as a fallback by default. If a camera fails on both WebRTC and HLS, it will automatically switch to MJPEG. For cameras that cannot stream video at all, like UniFi package cameras or other stills only entities, the app will use MJPEG right from the start.

With MJPEG, the frame rate depends entirely on what the camera can push, and there is absolutely no audio support. Each picture arrives at the camera's full resolution. The app decodes it at the size of its tile, so a 4K camera in a grid does not take the memory of a full 4K picture. Kiosk Satellite tries WebRTC and HLS first by default. Set **Preferred protocol** to **MJPEG** in the camera editor to start with MJPEG instead.

Go2RTC cameras play over MJPEG as well, from Go2RTC's own stream (`/api/stream.mjpeg`). Go2RTC has it only for a stream with JPEG video, which comes from the camera itself or from a second source like `ffmpeg:my_camera#video=mjpeg` under the same stream name. It is the last one tried, after WebRTC and HLS. A stream whose only video is JPEG goes to it right after its WebRTC offer is refused. Go2RTC cameras have no **Preferred protocol**.

## Performance

To optimize resources, the camera player is only created when a view is actually visible on screen. Cameras play natively through the device's own decoders, with no WebView, which saves hundreds of megabytes of memory on a grid. Camera audio is completely ignored during negotiation unless [sound is explicitly enabled](#sound) for a single camera, and any hidden cameras in a grid are immediately disconnected when you tap to focus on one. If the camera view is hidden for more than ten seconds (like when the screen turns off), the app releases the streams entirely to save power. They will instantly reconnect the moment the screen turns back on.

While a camera view is open, the dashboard under it is paused. The app stops drawing it and a native dashboard's own Camera cards stop playing, so the device only works on the cameras you are looking at. The dashboard picks up where it was when the view closes.

If the network connection drops briefly, the app gives it a few seconds to heal before trying to renegotiate the session. This means a spotty network connection might cause a quick stutter instead of a completely black tile.

Keep in mind that displaying four high resolution streams simultaneously can easily overwhelm the hardware decoders on older tablets. For multi-camera grids, it is highly recommended to use H.264 substreams set to 720p or lower, ideally with a reduced frame rate.

About three seconds after a WebRTC camera starts, the App Logs name the decoder it uses. If the hardware decoder did not take the stream, the line is a warning that names the software decoder in use and the hardware one it replaced. Errors from the WebRTC library itself are debug lines that start with `WebRTC library:` and often say why. `Cannot create media decoder` usually means the device has no hardware decoder left for another stream. `initDecode failed` means the decoder opened but refused the stream. These lines do not name the camera, so match them to the warning by time. Errors logged as a camera view closes are normal.