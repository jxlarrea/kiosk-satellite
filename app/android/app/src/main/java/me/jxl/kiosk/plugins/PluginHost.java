// SPDX-License-Identifier: Apache-2.0
package me.jxl.kiosk.plugins;

import java.util.Map;

/** Versioned host API. Access is scoped to the plugin and revoked when it stops. */
public interface PluginHost {
    /** SDK 1. Detached JSON-compatible data, or null. Errors have ok=false. */
    interface CommandCallback {
        void onResult(boolean ok, Object data, String error);
    }

    /** SDK 1, camera. Frames from openCamera, delivered one at a time on a camera thread of the plugin's own. */
    interface CameraListener {
        /** A new frame. Frames that arrive while this call still runs are skipped. */
        void onFrame(CameraFrame frame);
        /**
         * The camera closed and no frames follow. reason is "closed", "timeout", "busy", "disabled", "permission",
         * "no_camera" or "camera_failed".
         */
        default void onClosed(String reason) {}
    }

    /** SDK 1, microphone. Frames from openMicrophone, delivered one at a time on a microphone thread of the plugin's own. */
    interface MicrophoneListener {
        /** A new frame. Frames that arrive while this call still runs are skipped. */
        void onFrame(MicrophoneFrame frame);
        /**
         * The microphone closed and no frames follow. reason is "closed", "timeout", "permission", "no_microphone"
         * or "microphone_failed".
         */
        default void onClosed(String reason) {}
    }

    /** SDK 1, playback.audio. Frames from openPlaybackAudio, delivered one at a time on an audio thread of the plugin's own. */
    interface PlaybackAudioListener {
        /**
         * The sound being heard now. A frame that arrives while this call still runs is skipped. Frames stop shortly
         * after the music does and start again with it.
         */
        void onFrame(AudioFrame frame);
    }

    /** SDK 1, host.read, host.control, screensaver.mode or voice.speak. Asynchronous documented KS commands. */
    default void executeCommand(String command, Map<String, Object> arguments, CommandCallback callback) { throw new UnsupportedOperationException("SDK 1 required"); }
    /** SDK 1, host.read or voice.speak. Events arrive through onEvent("ks." + event, payload). */
    default void subscribe(String event) { throw new UnsupportedOperationException("SDK 1 required"); }
    /** SDK 1. Stop observing an event. All subscriptions end with the session. */
    default void unsubscribe(String event) { throw new UnsupportedOperationException("SDK 1 required"); }
    /**
     * SDK 1, ha. Send one Home Assistant websocket command without its id, such as {type: "call_service", domain,
     * service, service_data, target}. KS signs in with its own token and numbers the message. data is HA's result. On
     * failure, error reads "code: message" and data holds {code, message}. Credential commands are refused.
     */
    default void haCall(Map<String, Object> message, CommandCallback callback) { throw new UnsupportedOperationException("Home Assistant access is unavailable"); }
    /**
     * SDK 1, ha. Start a Home Assistant subscription, such as subscribe_trigger or render_template, under a key of the
     * plugin's choosing. The callback says whether HA accepted it. Events arrive through
     * onEvent("ks.ha.subscription." + key, payload) until haUnsubscribe or the end of the session. At most 16.
     */
    default void haSubscribe(String key, Map<String, Object> message, CommandCallback callback) { throw new UnsupportedOperationException("Home Assistant access is unavailable"); }
    /** SDK 1, ha. End a subscription. Unknown keys are ignored. */
    default void haUnsubscribe(String key) { throw new UnsupportedOperationException("Home Assistant access is unavailable"); }
    /**
     * SDK 1, ma. Run one Music Assistant API command, such as "player_queues/play_media" with {queue_id, media}, through
     * the kiosk's own Music Assistant connection and token. data is Music Assistant's result. On failure, error reads
     * "code: message" and data holds {code, message}. Players, queues, the library and metadata are open. Server
     * configuration, sign-in, users and tokens are refused.
     */
    default void maCall(String command, Map<String, Object> args, CommandCallback callback) { throw new UnsupportedOperationException("Music Assistant access is unavailable"); }
    /**
     * SDK 1, ma. Hear Music Assistant events under a key of the plugin's choosing. The filter is {events: [names],
     * objectId}, such as {events: ["queue_updated"], objectId: queueId}, with objectId optional. Events arrive through
     * onEvent("ks.ma.subscription." + key, payload) until maUnsubscribe or the end of the session. At most 16.
     */
    default void maSubscribe(String key, Map<String, Object> filter, CommandCallback callback) { throw new UnsupportedOperationException("Music Assistant access is unavailable"); }
    /** SDK 1, ma. End a subscription. Unknown keys are ignored. */
    default void maUnsubscribe(String key) { throw new UnsupportedOperationException("Music Assistant access is unavailable"); }
    /**
     * SDK 1, camera. Receive frames from the device camera, through the same session motion detection uses. Options:
     * size "320x240", "640x480" (default) or "1280x720", fps 1 to 15 (default 5), facing "default", "front" or
     * "back", format "luminance" (default) or "nv21" and timeoutSeconds 5 to 600 (default 60). The camera closes when
     * the time is up. Call it again to change the options or restart the time. One plugin holds the camera at a time.
     */
    default void openCamera(Map<String, Object> options, CameraListener listener) { throw new UnsupportedOperationException("Camera access is unavailable"); }
    /** SDK 1, camera. Stop the frames. The listener hears onClosed("closed"). */
    default void closeCamera() { throw new UnsupportedOperationException("Camera access is unavailable"); }
    /**
     * SDK 1, microphone. Receive 16 kHz mono PCM16 frames from the shared microphone capture, after echo
     * cancellation, noise suppression and microphone gain. Options: passive (boolean, default false: true listens
     * only while wake word detection or another feature already holds the microphone open and never opens it on its
     * own) and timeoutSeconds (0 to 3600, default 0 for no time limit). Frames pause while the satellite is muted,
     * a web page holds the microphone or Battery Saver pauses background audio, and resume afterwards. Multiple
     * plugins may listen at once. Call it again to change the options or restart the time.
     */
    default void openMicrophone(Map<String, Object> options, MicrophoneListener listener) { throw new UnsupportedOperationException("Microphone access is unavailable"); }
    /** SDK 1, microphone. Stop the frames. The listener hears onClosed("closed"). */
    default void closeMicrophone() { throw new UnsupportedOperationException("Microphone access is unavailable"); }
    /**
     * SDK 1, barcode. Show the KS scanner and answer with the first code it reads as {value, format}. Options: formats,
     * a list from "qr_code", "aztec", "data_matrix", "pdf417", "ean_13", "ean_8", "upc_a", "upc_e", "code_128",
     * "code_39", "code_93", "codabar" and "itf" (default all), facing "default", "front" or "back", timeoutSeconds
     * 5 to 120 (default 30), title up to 80 characters and message up to 200. On failure error and data.code are
     * "canceled", "timeout", "busy", "disabled", "permission", "no_camera", "camera_failed" or "unavailable".
     */
    default void scanBarcode(Map<String, Object> options, CommandCallback callback) { throw new UnsupportedOperationException("Barcode scanning is unavailable"); }
    /** SDK 1, barcode. Close this plugin's scanner. Its callback reports "canceled". */
    default void cancelBarcodeScan() { throw new UnsupportedOperationException("Barcode scanning is unavailable"); }
    /** SDK 1, shizuku. Current availability, permission, backend UID and version. Does not prompt. */
    default Map<String, Object> shizukuState() { throw new UnsupportedOperationException("Shizuku is unavailable"); }
    /** SDK 1, shizuku. Run an absolute executable with separate arguments after the user grants KS access. */
    default void executeShizuku(String[] command, int timeoutMs, CommandCallback callback) { throw new UnsupportedOperationException("Shizuku is unavailable"); }
    /** SDK 1, device.owner. Whether KS is the device owner, as {owner: boolean}. Older KS releases throw. */
    default Map<String, Object> deviceOwnerState() { throw new UnsupportedOperationException("Device owner access is unavailable"); }
    /**
     * SDK 1, device.owner. An Android setting's current value, or null when it is unset. namespace is "global",
     * "secure" or "system". Android may refuse to show some keys and throws SecurityException for them.
     */
    default String readDeviceSetting(String namespace, String key) { throw new UnsupportedOperationException("Device owner access is unavailable"); }
    /**
     * SDK 1, device.owner. Change an Android setting through KS's device owner admin, with DevicePolicyManager's
     * setGlobalSetting, setSecureSetting or setSystemSetting (Android 9 and later). Android decides which keys a
     * device owner may change and throws SecurityException for the rest. Throws IllegalStateException when KS is
     * not the device owner. Each change is written to the plugin's log.
     */
    default void writeDeviceSetting(String namespace, String key, String value) { throw new UnsupportedOperationException("Device owner access is unavailable"); }
    /**
     * SDK 1, playback.audio. Receive the music this device plays as levels, spectrum and beats: its own Sendspin
     * speaker, AirPlay and plugin players. Options: bands 16 to 256 (default 64), fps 10 to 60 (default 60), waveform
     * and fft (default false). Nothing is measured while nobody listens, so close it when you no longer need it. A
     * second call replaces the first.
     */
    default void openPlaybackAudio(Map<String, Object> options, PlaybackAudioListener listener) { throw new UnsupportedOperationException("Playback audio is unavailable"); }
    /** SDK 1, playback.audio. Stop the frames. */
    default void closePlaybackAudio() { throw new UnsupportedOperationException("Playback audio is unavailable"); }
    /**
     * SDK 1, visualizer. Register a music visualizer drawn by an Android view, which the user can pick for Now Playing.
     * Does not turn it on. The factory runs each time Now Playing shows it. Publishing the same key again replaces it.
     */
    default void publishVisualizer(String key, String title, VisualizerSpec spec, VisualizerFactory factory) { throw new UnsupportedOperationException("Visualizers are unavailable"); }
    /**
     * SDK 1, visualizer. Register a music visualizer drawn by a page under assets/, for WebGL or canvas. The page gets
     * window.ksVisualizer and sets its onstage, ontrack, onplaying and onaudio handlers. It has no network access.
     */
    default void publishVisualizerAsset(String key, String title, String entry, VisualizerSpec spec) { throw new UnsupportedOperationException("Visualizers are unavailable"); }
    /** SDK 1, visualizer. Remove a visualizer. Now Playing shows Halo if it was picked. */
    default void removeVisualizer(String key) { throw new UnsupportedOperationException("Visualizers are unavailable"); }
    /** SDK 1, screensaver. Register self-contained HTML as a stock screensaver mode. Does not activate it. */
    default void publishScreensaver(String key, String title, String html) { throw new UnsupportedOperationException("Screensavers are unavailable"); }
    /** SDK 1, screensaver. Register an HTML path relative to assets/ with scalar JSON data. Assets load on demand. */
    default void publishScreensaverAsset(String key, String title, String entry, Map<String, Object> data) { throw new UnsupportedOperationException("Screensaver assets are unavailable"); }
    /**
     * SDK 1, screensaver. Register a native screensaver drawn by an Android view, under the same keys and limits as
     * the HTML renderers, replacing any renderer with this key. Does not activate it. While the screensaver shows it,
     * KS builds the view through the factory on the main thread to fill the screen, with the KS theme and UI scale.
     * Touches stay with KS. onDestroy means the screensaver is gone, so stop updating the view.
     */
    default void publishScreensaverView(String key, String title, OverlayFactory factory) { throw new UnsupportedOperationException("Native screensavers are unavailable"); }
    /**
     * SDK 1, screensaver. As above, but with touch true single taps reach the view and a double tap closes the
     * screensaver. Draw your own hint, such as "Double tap to close". Older KS releases throw.
     */
    default void publishScreensaverView(String key, String title, OverlayFactory factory, boolean touch) { throw new UnsupportedOperationException("Touch screensavers are unavailable"); }
    /**
     * SDK 1, screensaver and host.control. As above, but with alarms true an alarm rings on this screensaver instead
     * of on its own screen, as on Clock with Let alarms take over. It needs touch true. Follow alarm.state and draw
     * the ringing alarm with its Snooze and Stop (snoozeAlarm, stopAlarm). While it rings only those commands and a
     * double tap end it, and a double tap moves the alarm to its own screen. Older KS releases throw.
     */
    default void publishScreensaverView(String key, String title, OverlayFactory factory, boolean touch, boolean alarms) { throw new UnsupportedOperationException("Alarm screensavers are unavailable"); }
    /**
     * SDK 1, screensaver and host.control. As above, but with closes true KS stops closing the screensaver on a double
     * tap, during an alarm too. Every touch is the view's, and it closes the screensaver itself with stopScreensaver.
     * It needs touch true. Motion, a face, the wake word and the back button still close it. Older KS releases throw.
     */
    default void publishScreensaverView(String key, String title, OverlayFactory factory, boolean touch, boolean alarms, boolean closes) { throw new UnsupportedOperationException("Screensavers that close themselves are unavailable"); }
    /** SDK 1, screensaver. Remove a renderer. KS retains the session with a black background. */
    default void removeScreensaver(String key) { throw new UnsupportedOperationException("Screensavers are unavailable"); }
    /**
     * SDK 1, player. Offer a player under Media Player > Player, listed under This device as the plugin's name and the
     * title, such as "Radio: Internet Archive". KS calls listener.onActivate once the user picks it and
     * onDeactivate when the pick moves on. Publishing again under the same key changes the title. key is 1 to 40
     * lowercase letters, digits and underscores, title up to 80 characters. At most two players per plugin.
     */
    default void publishPlayer(String key, String title, PlayerListener listener) { throw new UnsupportedOperationException("Players are unavailable"); }
    /** SDK 1, player. Withdraw a player. A pick that names it stays and shows the player as unavailable. */
    default void removePlayer(String key) { throw new UnsupportedOperationException("Players are unavailable"); }
    /** Publish a bounded chart snapshot. SDK 1. */
    default void publishSeries(String key, Map<String, Object> chart) { throw new UnsupportedOperationException("Charts are unavailable"); }
    /** Remove this session's chart with the given key. */
    default void removeSeries(String key) { throw new UnsupportedOperationException("Charts are unavailable"); }
    /**
     * SDK 1, dashboard.card, dashboard.skin or view. Publishes {@code data} that the plugin's native dashboard cards, skin card
     * templates and view templates read as {@code data.<key>}, such as the operations of a vector drawing or values to show. Data is maps, lists,
     * strings, numbers, booleans and null: at most 16 keys and 64 KB in all, and ten changes per second. Publish changes of
     * state, not frames: a drawing's animation channels run in the app. The data ends with the session.
     */
    default void publishCardData(String key, Map<String, Object> data) { throw new UnsupportedOperationException("Dashboard card data is unavailable"); }
    /** SDK 1, dashboard.card, dashboard.skin or view. Removes the card data published under {@code key}. */
    default void removeCardData(String key) { throw new UnsupportedOperationException("Dashboard card data is unavailable"); }
    /**
     * SDK 1, dashboard.card or view. Publishes a renderer that draws texture blocks: a card or view template's {@code texture} block
     * naming {@code key} shows a surface the renderer draws into. At most eight renderers.
     */
    default void publishCardRenderer(String key, CardRenderer.Factory factory) { throw new UnsupportedOperationException("Texture cards are unavailable"); }
    /** SDK 1, dashboard.card or view. Removes the renderer published under {@code key}. Its cards show nothing until it is published again. */
    default void removeCardRenderer(String key) { throw new UnsupportedOperationException("Texture cards are unavailable"); }

    /**
     * SDK 1, view. Bind a native Android view factory to a view declared under "views" in the plugin manifest
     * without a "template". Replacing an existing factory rebuilds the view if it is currently on screen.
     */
    default void registerView(String key, PluginViewFactory factory) { throw new UnsupportedOperationException("Plugin views are unavailable"); }
    /** SDK 1, view. Withdraw the native view factory for {@code key}. Unknown keys are ignored. */
    default void unregisterView(String key) { throw new UnsupportedOperationException("Plugin views are unavailable"); }

    /** SDK 1. Publish or update a tile on the Remote Admin Overview Status panel. Level is "on", "warn", "off" or "". */
    default void publishStatusTile(String key, String title, String level, String text) { throw new UnsupportedOperationException("Status tiles are unavailable"); }
    /** Remove this session's status tile with the given key. */
    default void removeStatusTile(String key) { throw new UnsupportedOperationException("Status tiles are unavailable"); }
    /** SDK 1. Fire a trigger declared in the manifest. Gestures mapped to it run their actions. At most four per second, extras are dropped. */
    default void fireTrigger(String id) { throw new UnsupportedOperationException("Gesture triggers are unavailable"); }
    /**
     * SDK 1. Run the action the user chose in an "action" setting. The setting is its key, or for a list row field
     * the list key, the row index and the field key joined by dots, such as "items.2.action". The callback hears
     * ok=false with an error when nothing is chosen, Lockdown Mode is on or the action fails. At most four per
     * second. Plugins cannot change action settings, so only the user decides what runs.
     */
    default void runAction(String setting, CommandCallback callback) { throw new UnsupportedOperationException("Action settings are unavailable"); }
    /** SDK 1, overlay. Show a native overlay, or replace the one with this key. Never blocks: KS builds its view later on the main thread through the factory. At most four per plugin. */
    default void showOverlay(String key, OverlaySpec spec, OverlayFactory factory) { throw new UnsupportedOperationException("Native overlays are unavailable"); }
    /** SDK 1, overlay. Remove an overlay. Unknown keys are ignored. */
    default void hideOverlay(String key) { throw new UnsupportedOperationException("Native overlays are unavailable"); }
    /**
     * SDK 1, overlay.system. Show a native overlay over other apps, or replace the one with this key. It needs the
     * Display over other apps permission and works while KS runs in the background, also when its screen was never
     * opened. KS hides it while KS itself is in front or Lockdown Mode is on and removes it when the session ends.
     * Never blocks: KS builds the view later on the main thread through the factory. At most four per plugin.
     */
    default void showSystemOverlay(String key, OverlaySpec spec, OverlayFactory factory) { throw new UnsupportedOperationException("System overlays are unavailable"); }
    /** SDK 1, overlay.system. Remove a system overlay. Unknown keys are ignored. */
    default void hideSystemOverlay(String key) { throw new UnsupportedOperationException("System overlays are unavailable"); }
    /**
     * SDK 1, overlay.system. Whether system overlays can show right now, as {available: boolean, reason: String}. The
     * reason is "" while they can, else "permission", "foreground", "lockdown" or "no_screen". Changes arrive as
     * onEvent("system_overlay.state", state).
     */
    default Map<String, Object> systemOverlayState() { throw new UnsupportedOperationException("System overlays are unavailable"); }
    /**
     * SDK 1, overlay. Keep the dashboard clear of a bar: Home Assistant pads its views, dialogs and toasts by these
     * distances from each edge, 0 to 4096 dp, so nothing hides under the bar. All zero clears it, and so does the end
     * of the session. With several plugins, each edge keeps the largest.
     */
    default void setContentInsets(int left, int top, int right, int bottom) { throw new UnsupportedOperationException("Content insets are unavailable"); }
    /** True on a device without a screen, where overlays, windows and screensavers are never shown. A plugin that declares "headless": true checks this and skips them. */
    default boolean isHeadless() { return false; }
    /**
     * SDK 1. An application Context scoped to this plugin session, on devices with or without a screen, for system
     * services, broadcast receivers and bound services. File, cache, database and SharedPreferences paths belong to
     * this plugin. Bound services and registered receivers are released automatically if they remain when the session
     * ends. Use overlays, views or screensavers for UI, runAction or executeCommand to open apps, device.owner methods
     * for Android settings and openCamera or openMicrophone for the camera and microphone.
     */
    default android.content.Context applicationContext() { throw new UnsupportedOperationException("Application context is unavailable"); }
    /** Show or update this plugin's one floating window. Text is plain text. */
    void showWindow(String title, String message, String buttonLabel);
    void hideWindow();
    void log(String message);
    /** SDK 1. Absolute path to a verified library private to this session. */
    default String nativeLibraryPath(String name) { throw new UnsupportedOperationException("SDK 1 required"); }
    /** SDK 1. Verified DEX container, for a plugin-owned helper process. */
    default String packagePath() { throw new UnsupportedOperationException("SDK 1 required"); }
    /** SDK 1. Absolute path to a verified, read-only file under the package's assets folder, such as a font for Typeface.createFromFile. */
    default String assetPath(String name) { throw new UnsupportedOperationException("Plugin assets are unavailable"); }
    /** SDK 1. Open a verified file under the package's assets folder for reading. The caller closes the stream. */
    default java.io.InputStream openAsset(String name) throws java.io.IOException { throw new UnsupportedOperationException("Plugin assets are unavailable"); }
    /**
     * SDK 1. Absolute path to a directory of the plugin's own for files it downloads or creates, such as sound packs.
     * It is created on the first call and survives restarts and updates. KS does not check or sync these files and
     * settings exports leave them out. The user can clear them on the plugin subpage, which stops the plugin and
     * starts it again without them. Uninstalling deletes them. Older Kiosk Satellite releases throw.
     */
    default String dataDirectory() { throw new UnsupportedOperationException("Plugin storage is unavailable"); }
    /** SDK 1. Display a runtime status in the plugin subpage. */
    default void status(String message, boolean error) { throw new UnsupportedOperationException("SDK 1 required"); }
    /** SDK 1. Persist settings changed by plugin actions or Home Assistant. */
    default void saveSettings(Map<String, Object> values) { throw new UnsupportedOperationException("SDK 1 required"); }
    /**
     * SDK 1. Save only the named settings. Every other saved value stays, secrets included. Use it to fill in
     * settings that depend on a choice. Like saveSettings, it does not call configure.
     */
    default void updateSettings(Map<String, Object> values) { throw new UnsupportedOperationException("Setup controls are unavailable"); }
    /**
     * SDK 1. Report on a run that a settings button or a choices refresh started: "running" with progress text,
     * then "success" or "error" with the outcome. Returns false once the run was canceled, replaced or timed out,
     * so stop its work. A run with nothing reported for 60 seconds fails.
     */
    default boolean setupResult(String run, String state, String message) { throw new UnsupportedOperationException("Setup controls are unavailable"); }
    /**
     * SDK 1, setup controls. Report on a run with an optional http or https link, such as a local setup, pairing or
     * download page. Settings pages offer a link button (labeled linkLabel, up to 40 characters, or "Open link" when
     * null or blank) and a Copy link button. Pass null or "" for url to clear any link from an earlier step of the
     * run. URLs must be http or https without credentials, up to 2000 characters. Older Kiosk Satellite releases
     * throw.
     */
    default boolean setupResult(String run, String state, String message, String url, String linkLabel) { throw new UnsupportedOperationException("Setup result links are unavailable"); }
    /**
     * SDK 1. Ask the person who started a run to confirm a step, such as trusting a certificate fingerprint. The
     * answer arrives as onEvent("settings.confirm", {run, accepted}). One question per run at a time. Returns
     * false once the run is over.
     */
    default boolean confirmSetup(String run, String title, String message, String confirmLabel) { throw new UnsupportedOperationException("Setup controls are unavailable"); }
    /**
     * SDK 1. List the choices of a string setting or list row field declared with "choices": "plugin". The setting
     * stores the ID. labels may be null, and a null label shows its ID. At most 200, with labels up to 80
     * characters. key is the setting key or the dotted path of a list row field. KS keeps the latest list for each
     * key, also across restarts, until the plugin lists that key again.
     */
    default void setSettingChoices(String key, String[] ids, String[] labels) { throw new UnsupportedOperationException("Setup controls are unavailable"); }
    /**
     * SDK 1, setup controls. Lists the choices of a string setting or list row field declared with "choices":
     * "plugin". Each map holds id (required, 1 to 512 characters), label (up to 120, defaults to the id), group (up
     * to 120, choices with the same group show under one heading, in the order groups first appear) and detail (up
     * to 120, a secondary line), value (up to 40, shown on the right the way an entity shows its state), category (up to
     * 40, the chips above the list filter by it) and icon (an MDI name such as "mdi:thermometer"). At most 2000
     * choices. key is the setting key or the dotted
     * path of a list row field, such as "panels.tiles.sensor".
     */
    default void setSettingChoices(String key, java.util.List<java.util.Map<String, Object>> choices) { throw new UnsupportedOperationException("Rich setting choices are unavailable"); }

    /**
     * SDK 1, setup controls. Turns a choices setting or list row field off or back on, such as while the device its
     * choices come from cannot be reached. Off, its picker and its Refresh button do not open and the saved choice
     * still shows. Every choice starts on in a new session. key is the setting key or the dotted path of a list row
     * field, as for setSettingChoices.
     */
    default void setSettingChoicesEnabled(String key, boolean enabled) { throw new UnsupportedOperationException("Turning choices off is unavailable"); }
    /** SDK 1. Register or update an RGB light. Commands arrive as light.<key>. */
    default void publishLight(String key, String name, String[] effects, Map<String, Object> state) { throw new UnsupportedOperationException("SDK 1 required"); }
    default void removeLight(String key) { throw new UnsupportedOperationException("SDK 1 required"); }
    /** SDK 1, entities. Numeric state or null for unknown. Metadata: unit, deviceClass, stateClass, accuracyDecimals. */
    default void publishSensor(String key, String name, Map<String, Object> metadata, Double state) { throw new UnsupportedOperationException("SDK 1 required"); }
    default void removeSensor(String key) { throw new UnsupportedOperationException("SDK 1 required"); }
    /** SDK 1, entities. Text state (up to 512 characters) or null for unknown. */
    default void publishTextSensor(String key, String name, String state) { throw new UnsupportedOperationException("SDK 1 required"); }
    default void removeTextSensor(String key) { throw new UnsupportedOperationException("SDK 1 required"); }
    /** SDK 1, entities. Boolean state or null for unknown. Empty deviceClass means none. */
    default void publishBinarySensor(String key, String name, String deviceClass, Boolean state) { throw new UnsupportedOperationException("SDK 1 required"); }
    default void removeBinarySensor(String key) { throw new UnsupportedOperationException("SDK 1 required"); }
    /** SDK 1, entities. Confirmed boolean state. Commands arrive as switch.KEY with {on: boolean}. */
    default void publishSwitch(String key, String name, boolean state) { throw new UnsupportedOperationException("SDK 1 required"); }
    default void removeSwitch(String key) { throw new UnsupportedOperationException("SDK 1 required"); }
    /** SDK 1, entities. Changes arrive as select.KEY with {option: string}. Publish the applied option to confirm it. */
    default void publishSelect(String key, String name, String[] options, String state) { throw new UnsupportedOperationException("SDK 1 required"); }
    default void removeSelect(String key) { throw new UnsupportedOperationException("SDK 1 required"); }
    /**
     * SDK 1, entities. A number with a nullable state. Metadata: min (default 0), max (default 100), step (default 1),
     * unit and mode ("auto", "slider" or "box"). Changes arrive as number.KEY with {value: double}. Publish the
     * applied value to confirm it.
     */
    default void publishNumber(String key, String name, Map<String, Object> metadata, Double state) { throw new UnsupportedOperationException("Plugin numbers are unavailable"); }
    default void removeNumber(String key) { throw new UnsupportedOperationException("Plugin numbers are unavailable"); }
}
