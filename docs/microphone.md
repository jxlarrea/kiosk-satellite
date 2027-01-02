# Microphone Settings

Navigate to **Settings > Screen & Audio > Microphone settings**.

By default the kiosk records from Android's microphone source, the same path a recorder app uses, and runs its own echo canceller over it. The rest of this page is escape hatches for devices whose Android audio stack is miscalibrated or behaving unpredictably. None of them is a universal upgrade: each trades off a specific capability, and applying them to a device that already hears you well will degrade detection. The exception is the microphone channel selector, which can offer a real quality boost on specialized hardware. It only appears when such hardware is selected.

## When You Need Them

The primary symptom requiring these adjustments is a kiosk that only triggers when you speak directly next to it, regardless of how high you set the wake word sensitivity. Sensitivity controls how strictly the AI model evaluates the audio it receives, but it cannot compensate if the incoming audio signal itself is simply too quiet.

Before adjusting anything, measure your actual input level. Go to **Settings > Voice Satellite > Wake Word Tester** to view the live **Mic level**, which displays a linear RMS value of the microphone signal:

| Mic Level | Meaning |
| --- | --- |
| Below 0.005 | Far too quiet. Detection will be completely unreliable at any distance. |
| 0.01 to 0.02 | Low input. Works up close, but rarely succeeds from across the room. |
| 0.05 to 0.1 | Healthy speech level. This is the optimal range expected by wake word models. |
| Above 0.3 sustained | Too hot. Loud speech will clip and distort. |

Speak at a normal volume from the distance where you typically use the device. If a standard voice recorder app sounds fine but the tester displays a very low value, the issue lies within Android's capture path rather than the physical microphone.

The tester's **Play last 10 seconds** button plays back exactly what the wake word engine heard, on the kiosk's speaker. Say the wake word from your usual spot, then listen. Harsh distortion on loud syllables means the signal is clipping. A faint or muffled recording means it is too quiet or in the wrong format.

To review activations after they happen, turn on **Enable wake word diagnostics** on **Settings > Voice Satellite > Wake word diagnostics**. The kiosk then keeps its last 10 wake word activations and, separately, its last 10 near misses: moments when the score reached 75% of the threshold and fell back without triggering. Each entry shows its score, the threshold it had to clear, the peak and average level of the audio and a 3 second clip you can play on the device or in the remote admin. An activation clip tells you whether a trigger came from you or from the TV. A near miss clip lets you hear why a wake word you said did not register. A clip marked **Clipped** reached full scale, so lower the gain. Turning diagnostics off deletes the recordings.

### Submitting recordings to improve KS-Wake

Help improve KS-Wake by submitting recordings of false positives and near misses through the **KS-Wake Improvement Program**, at the top of **Settings > Voice Satellite > Wake word diagnostics** on the device and in Remote Admin.

1. Press **Join**, read how recordings are used and press **Accept and join**. This also turns on wake word diagnostics.
2. Press the upload button next to an activation or near miss. Listen to the recording, then press **Submit**.

Submit false positives, where the kiosk activated but nobody said the wake word. Submit near misses too, where someone said the wake word but the kiosk did not activate. Do not submit correct detections. Only recordings of KS-Wake wake words and its stop word can be submitted. Nothing is ever sent without pressing **Submit**.

Press **Leave** at any time to hide the upload buttons. Wake word diagnostics stays on until you turn it off. Recordings you already submitted are kept. Each kiosk joins on its own.

By joining you accept the following:

- Recordings are used to improve wake words. They help validate the models and some are also used to train improved versions of existing models.
- All wake word models remain the property of the author of Kiosk Satellite, including models improved with your recordings.
- A recording holds everything the microphone heard, including voices. Listen to it first and only submit it if everyone you can hear agrees.

A submission is anonymous. This is everything it holds:

| What | Details |
|---|---|
| **Recording** | The 3 second clip, as the wake word engine heard it, and the day it was made. |
| **Detection** | The wake word, whether it was an activation or a near miss, its scores and thresholds, where the word sits in the clip, the sensitivity settings and whether the stop word was active. |
| **Model** | The ID and checksums of the wake word model and whether it is a custom one. |
| **Audio** | The echo cancellation method in use and why it was picked, noise suppression, gain, capture mode and format, microphone channel, the type of microphone such as built-in or USB, the media volume and whether the kiosk was playing sound. |
| **Device** | Manufacturer, model, Android version, CPU architecture, memory size, the Kiosk Satellite Edition image if it runs one and the system language. |
| **App** | The app's version and language. |
| **Random ID** | Made on the first submission and used for nothing else. It shows which recordings came from the same kiosk. A kiosk set up from another one's configuration gets its own. |

Your country and region are looked up from your IP address because they help with accents. The address itself is not stored. Your name, the kiosk's name, your accounts, your network and your Home Assistant are never part of a submission.

Submissions are sent over HTTPS to `submissions.kiosksatellite.com`, which sits behind Cloudflare. They are separate from [Kiosk Satellite Analytics](analytics.md), which never includes audio.

The **Microphone level** row at the bottom of Microphone settings shows the same level without the tester. It opens the microphone itself when no wake word engine is running, so it also works before Voice Satellite has started. A bar that never moves means no audio reaches the app and the app log says why.

## Capture Mode

**Raw microphone** is the default and the right choice for almost every device. **Voice communication** records on Android's call audio path instead. Some OEM ROMs only deliver a working microphone there: the level stays empty on the raw microphone, or the microphone goes silent after the kiosk plays a chime or an answer and only comes back when a microphone setting changes. Pick **Voice communication** on those devices.

Voice communication only changes where the kiosk records from. Android attaches its own echo canceller, noise suppressor or gain control to the call path on many devices, and the kiosk turns them off, so only its own echo canceller, noise suppression and gain apply. Chimes and answers still play as media. Processing a ROM does inside its audio driver cannot be turned off from an app, so check the level in the wake word tester after switching.

The kiosk also falls back on its own: when every format on the picked mode reads silence, it tries the other capture sources before giving up (see [Capture Format](#capture-format)).

## Echo Cancellation

On by default. It removes the kiosk's own playback from the microphone with KS-AEC, a dual-head hybrid adaptive DSP and INT8 neural echo canceller, so wake word detection works over music and realtime conversations do not trigger on the assistant's own answers. KS-AEC runs natively at 10 ms frames across 64-bit and 32-bit Android processors with NEON support. If a processor lacks NEON or cannot keep up in real time, WebRTC's echo canceller (AEC3) takes its place. The app log shows which canceller runs each time the microphone opens.

It covers everything the kiosk plays itself: chimes, timers, text to speech, the realtime assistant's voice, intercom calls, alarms, the Sendspin player and audio sent over DLNA. Every listening feature receives the cleaned microphone, with a phoneme-preserving tap feeding wake word detection, adaptive volume room-noise metering and acoustic clap detection while a clean human-ear voice tap feeds Assist, Voice Match, realtime conversations, intercom calls, plugins and the RTSP stream. Sound from web pages and the audio of DLNA videos are not covered. Wake word audio only passes through the canceller while audio plays and for a short tail afterward, so an idle wake word microphone passes through untouched. With KS-AEC active, capture frames arrive 30 ms later whether or not audio plays.

The kiosk does not use Android's own echo canceller, noise suppressor or gain control. Android's canceller only worked on the phone call capture path, which some custom ROMs deliver 20 dB quieter than the microphone source, and on most devices it let the assistant trigger on its own output. Devices that process the microphone in their own firmware, such as the Meta Portal, keep doing so and KS-AEC cleans what their hardware canceller leaves behind without clipping speech.

Turn it off only if a microphone with its own canceller sounds worse with a second one over it. Wake word detection will then receive the kiosk's raw speaker output.

### Echo Cancellation Method

Picks the canceller: **Automatic (default)**, **KS-AEC** or **AEC3**, WebRTC's echo canceller. Automatic runs KS-AEC and measures how much of the kiosk's own sound remains while audio plays. If an adaptive canceller inside a vendor audio driver alters the echo in a way that leaves too much residual behind, the kiosk switches to AEC3 between two sounds. Once the test settles, the setting shows the result as **KS-AEC (detected)** or **AEC3 (detected)** and keeps it. The test takes about 30 seconds of playback across one or more answers, chimes or songs. Speaking over an answer does not count against KS-AEC.

Pick **Automatic** to run the test again. A system update runs it again automatically, since a firmware update can change how the device delivers microphone audio. Pick **KS-AEC** or **AEC3** to skip the test.

## Noise Suppression

Off by default, including on the Kiosk Satellite Edition Echo Show and Echo Dot images, because modern speech recognition and speaker verification models perform best on un-denoised microphone audio. Leave it off for best voice command recognition accuracy unless steady microphone hiss or mains hum is noticeable in intercom calls or RTSP camera audio streams. With it on and KS-AEC active, steady microphone hiss and 50/60 Hz mains hum are reduced on the voice tap (with late room reverberation tails damped on intercom calls and camera streams while dereverberation is omitted on voice recognition turns and voice cleanup is bypassed during voiceprint enrollment). When AEC3 runs instead or when **Echo cancellation** is off, WebRTC's noise suppressor is applied to that same voice tap on demand. In both cases the wake word tap stays untouched, so wake word detection, adaptive volume room-noise metering and acoustic clap detection do not change and an idle kiosk spends no extra CPU on denoising.

## Microphone Gain

Adjusts the captured audio from -24 to 36 dB after echo cancellation and noise suppression, so a boost never clips the speaker's echo before the canceller removes it. The wake word engine, the stop word classifier and the speech to text stream sent to Home Assistant all receive the adjusted signal.

To calibrate this, keep the wake word tester open and adjust the gain until normal speech from your usual distance reads around 0.05. As a baseline rule, every 6 dB doubles the signal level; for example, if the tester reads 0.012, you will need roughly 12 dB of gain to hit the target 0.05 mark.

This amplification does not improve the signal to noise ratio, nor is it designed to: background room noise is amplified equally alongside speech. However, it is effective because two of the three supported wake word engines perform no internal level normalization. If audio arrives significantly below the levels used during model training, detection will fail regardless of how clean the audio is. Avoid applying excessive gain, as clipped speech creates severe distortion that breaks recognition.

## Capture Format

The app consumes 16 kHz mono audio and by default asks Android for exactly that, leaving the platform to convert from whatever the microphone records. Some sound cards record at 48 kHz stereo and nothing else, among them the I2S codecs used by Raspberry Pi audio HATs and most USB audio interfaces. Android normally converts in between. A custom ROM whose audio HAL hands the requested format straight to the sound card cannot, and the capture then fails in one of three ways: the open is refused, the reads return nothing, or the card's frames arrive misread as 16 kHz mono, which sounds like noise or crackle and shows on the level meter as a signal that never becomes a detection.

When the ROM's audio configuration itself blocks the microphone, no format helps. The [Raspberry Pi 4](raspberry-pi.md) guide covers two such cases and their fixes.

Capture therefore walks a short ladder of formats: 16 kHz mono, then 48 kHz stereo, then 48 kHz mono. After those it tries the other capture sources: Android's voice recognition source, then whichever of the microphone and call sources **Capture mode** did not pick. That covers firmware such as the Meta Portal Mini's, which hands the microphone source nothing but zeros. A kiosk only reaches them when every format on the picked mode read silence. If one of them delivers audio while the picked mode never did, the kiosk opens it first until the app restarts or the mode changes. It steps to the next one when an open is refused, when the capture reads nothing but zeros or errors for two seconds, when a read delivers nothing at all for three seconds or when the delivered frame rate does not match the rate it was opened at. That last check is what catches a format lie: a capture opened at 16 kHz mono that is really fed 48 kHz stereo arrives six times too fast, and an old HAL that hands over mono under a stereo label arrives at half speed with the pitch doubled. When a stream arriving six times too fast (or matching the byte rate of 48 kHz stereo) contains 16 kHz three-channel 24-bit audio in 32-bit frames, such as on the Echo Show 15 (2nd gen) on Fire OS 7, slot 1 is unpacked and scaled to 16 kHz mono 16-bit audio in place instead of stepping down the ladder. Some devices slow the microphone down while they play a sound, so a rate that comes in short while the kiosk plays something is measured again afterward instead of counting against the format. Too many frames counts at any time. The capture in use is closed before the next format opens. Android otherwise attaches the new capture to the stream that is already open and converts it, so the sound card never switches format. Each step is logged with the rate it delivers, so the log says which format the device ended on and why.

Silence alone proves little, since some microphones hand over exact zeros whenever the room is quiet. A format that has delivered audio is trusted and is only questioned after thirty seconds of silence. When every format on the ladder reads silence, capture returns to the one that delivered audio earlier, or to the first one when none did, and waits a minute before trying the ladder again, doubling that wait up to ten minutes. A microphone that really stopped is retried within minutes, while one that is merely quiet is not reopened every two seconds. Some audio HALs gate a quiet room to exact zeros, such as the Rockchip HAL on many PoE wall panels. If a run of zeros ends with audio on its own, the format is gating rather than dead, so silence never moves capture off it again until the app restarts. After ten minutes of silence it is only reopened on the same format and source.

The built-in microphone on the Echo Show, Echo Dot and Echo (2nd gen) images has no ladder. It always records 16 kHz mono from the microphone source. On the Echo Dot and Echo (2nd gen) images that stream combines all of the device's microphones and follows the voice around the device (see [Echo Dot (2nd gen)](echo-dot.md#microphones), [Echo Dot (3rd gen)](echo-dot-3rd-gen.md#microphones), [Echo Dot (5th gen)](echo-dot-5th-gen.md#microphones) and [Echo (2nd gen)](echo-2nd-gen.md#microphones)). The privacy button feeds that source zeros, and the voice recognition and call sources go through Amazon's audio processing, which on the Echo Show 8 (2nd gen) also silences all playback. Silence there only reopens the same format after ten minutes. A USB or Bluetooth microphone on these images walks the ladder like on any other device.

* **Automatic** (Default): Starts at 16 kHz mono. Most devices never leave it.
* **48 kHz stereo**: Starts at 48 kHz stereo, the sound card's own format, and keeps 16 kHz mono as the last resort. Pick this when the microphone works in other apps but the wake word tester shows nothing, or a level that never becomes a detection.

Anything but 16 kHz mono is converted in the app with a proper low-pass filter ahead of the rate change, so a microphone that really records at 48 kHz loses only what it hears above 8 kHz. A microphone channel selection still applies: the capture opens wide enough to include the chosen channel and forwards that channel alone. Bluetooth and 16 kHz microphones work in either setting, the platform simply converts the other way, so the setting costs nothing on a device that does not need it, but it also gains nothing there.

## Microphone Channel

This row only appears when the microphone selected under Audio Devices explicitly reports more than one physical audio channel. Most built in tablet microphones are single channel, so most devices will never see this option.

Multichannel USB microphone arrays often route differently processed signals to each channel. For example, the reSpeaker XVF3800 delivers call tuned audio on channel 1 (including aggressive noise suppression and automatic gain control intended for human listeners) and a clean voice signal with fixed gain and minimal processing on channel 2 (the exact output recommended by XMOS for speech recognition engines).

* **Downmix** (Default): Averages all available channels together into a single stream, matching historical app behavior. On a multichannel array like the one described above, this blends the call processed audio into the clean channel.
* **Channel N**: Isolates and feeds that specific channel directly to the wake word engine, the stop word classifier, and speech to text processing.

If a multichannel array yields poor wake word performance under Downmix, select its dedicated recognition channel (channel 2 on the XVF3800). If a previously selected channel becomes unavailable (for example, if the array is unplugged and replaced with a simple microphone), the capture automatically falls back to Downmix rather than going silent.

## Microphones That Cut Quiet Sound

Some ROMs run their own noise suppression and gain control inside the audio driver, before any app receives the audio. The Rockchip driver on many PoE wall panels is one of them. Normal speech comes out at a steady level, but anything below a fixed threshold comes out as exact silence. The level meter drops to zero between words and wake word diagnostics clips show long runs of silence before and after the wake word. Speech from across the room falls under the threshold, so the wake word only triggers close to the panel.

No setting in the app can bring that audio back. Microphone gain and noise suppression only change what the driver hands over. Every capture mode and capture format goes through the same driver. If you need the wake word to work from across the room on one of these panels, use a USB microphone. Android records USB audio through a separate driver that does not apply this processing.

## Notes

* Adjusting any of these settings temporarily reopens the microphone. Detection pauses briefly and resumes automatically.
* All settings are applied when the capture session starts, meaning they remain fully active when the screen is off and during background listening.
* Plugins that declare the `microphone` capability receive the same 16 kHz mono PCM stream after echo cancellation, noise suppression and microphone gain, pausing automatically while the satellite is muted, a web page holds the microphone or Battery Saver pauses background audio. Install only plugins you trust. See [Microphone](https://github.com/jxlarrea/kiosk-satellite-plugins/blob/main/docs/microphone.md) in the plugin SDK.
* These options are also available in the remote admin interface under Screen & Audio.
