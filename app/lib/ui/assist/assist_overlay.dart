import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show FramePhase;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../app_container.dart';
import '../../core/events.dart';
import '../../l10n/messages.dart';
import '../../managers/device/screen_capture.dart';
import '../../managers/settings/definitions.dart' as defs;
import '../../managers/voice/assist_view.dart';
import '../../managers/voice/voice_manager.dart';
import '../../managers/voice/voice_notice.dart';
import '../recognition_card_overlay.dart' show PersonDisc;
import '../text_snapshot.dart';
import '../theme.dart';
import '../toast.dart';
import '../voice_match_enroll_overlay.dart' show personColor;
import '../webview_server_trust.dart';
import 'art_aurora.dart';
import 'art_hal.dart';
import 'art_ink_blobs.dart';
import 'art_jarvis.dart';
import 'art_kitt.dart';
import 'art_lens_flares.dart';
import 'art_logo.dart';
import 'art_waveform.dart';
import 'assist_art.dart';
import 'assist_panels.dart';
import 'assist_skins.dart';

/// Native Voice Satellite's overlay: the skin's backdrop and art, the
/// command, the thinking indicator, the answer, and announcements, over
/// whatever the screen shows. Sits in the kiosk screen's announcement slot:
/// above the screensaver and the camera views, below Lockdown Mode's
/// shield. A double tap anywhere ends the turn or takes a lingering answer
/// down.
class AssistOverlay extends StatefulWidget {
  const AssistOverlay({super.key, required this.container});

  final AppContainer container;

  @override
  State<AssistOverlay> createState() => _AssistOverlayState();
}

/// Double tap dismisses a turn a plugin skin draws. It sits under the
/// plugin overlays that draw it, so a touchable one takes its own touches,
/// and over the screen under the turn, which a full screen turn keeps from
/// being touched.
class AssistPluginSkinTouch extends StatelessWidget {
  const AssistPluginSkinTouch({super.key, required this.container});

  final AppContainer container;

  @override
  Widget build(BuildContext context) {
    final c = container;
    return ListenableBuilder(
      listenable: Listenable.merge([
        c.voice.view,
        c.plugins.installed,
        c.plugins.enabled,
      ]),
      builder: (context, _) {
        final view = c.voice.view.value;
        if (!view.visible ||
            view.docked ||
            !c.plugins.voiceSkinRunning(
              c.settings.get(defs.voiceSkinOf(view.assistant)),
            )) {
          return const SizedBox.shrink();
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: c.voice.dismiss,
        );
      },
    );
  }
}

class _AssistOverlayState extends State<AssistOverlay>
    with TickerProviderStateMixin {
  AppContainer get c => widget.container;

  StreamSubscription<SettingChanged>? _settingsSub;
  StreamSubscription<VoiceNotice>? _errorSub;
  StreamSubscription<String>? _clearedSub;

  /// One clock for the bar and the dots, so their phases stay locked the
  /// way the skins' animations share a start time.
  late final ArtClock _clock;
  late final LevelGlide _glide = LevelGlide(c.voice.level);

  /// The last view with something on it, kept while the overlay fades out.
  AssistView _shown = AssistView.hidden;

  /// An opened result: ('image', url) or ('video', YouTube id).
  (String, String)? _lightbox;

  /// A video plays in the lightbox. The skin stops drawing until it closes:
  /// on some tablets the video drops frames while the art under it draws
  /// every frame.
  bool get _videoOpen => _lightbox?.$1 == 'video';

  void _setLightbox((String, String)? opened) {
    _lightbox = opened;
    _clock.paused = _videoOpen;
    _glide.paused = _videoOpen;
  }

  /// Where the docked bubble sits, fractions of the room around it.
  double _dockX = .5, _dockY = 1;
  final _dockKey = GlobalKey();

  void _readDockPosition() {
    final parts = c.settings.get(defs.voiceDockPosition).split(',');
    double part(int i, double fallback) {
      final v = i < parts.length ? double.tryParse(parts[i]) : null;
      return v != null && v.isFinite ? v.clamp(0, 1) : fallback;
    }

    _dockX = part(0, .5);
    _dockY = part(1, 1);
  }

  /// What was under the overlay when it opened, blurred once: the
  /// see-through skins' backdrop-filter. The browser keeps a blurred
  /// backdrop until what is under it changes; Impeller would blur the
  /// screen again every frame the bar or the dots move, which cost those
  /// skins a quarter of their frame rate. Until the capture lands the
  /// live filter stands in.
  ui.Image? _frozen;
  int _frozenGen = 0;

  /// The fade in has finished: before that the screen under the overlay
  /// still shows through it, so it cannot be hidden yet.
  bool _fadedIn = false;

  /// A covering overlay's hide starts with the words: the command, the
  /// answer and the result panels fade out over the backdrop, and only
  /// then does the overlay stop covering and fade out itself.
  ///
  /// While it covers, Flutter draws into its SurfaceView. The hide moves it
  /// back to the image view, and the paused SurfaceView keeps its last
  /// frame until the next covering turn draws into it again. On some
  /// devices (an Android 8.1 Lenovo ThinkSmart View on the legacy renderer)
  /// that old frame shows for a refresh when the next turn switches back.
  /// With the words gone first, it is the backdrop and the bar, much like
  /// the new turn at that moment, instead of the previous answer.
  bool _clearing = false;
  int _clearGen = 0;
  late final AnimationController _words = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
    value: 1,
  );

  /// Whether the backdrop hides the screen under it: opaque, or blurred
  /// once the capture is in place. Lens Flares draws over the live screen
  /// and a docked bubble sits on it. A plugin skin draws over the live
  /// screen too, unless its full screen overlay says it is opaque and is
  /// on screen in full (issue #1999).
  bool _backdropCovers(AssistView view) {
    if (view.docked) return false;
    final id = c.settings.get(defs.voiceSkinOf(view.assistant));
    if (c.plugins.voiceSkinRunning(id)) return c.plugins.voiceSkinCovers(id);
    final skin = assistSkinById(id);
    final chosen = c.settings.get(defs.voiceBackgroundOpacity).toDouble();
    final opacity = chosen < 0 ? skin.light.opacity : chosen / 100;
    return opacity >= 0.99 || (skin.blur > 0 && _frozen != null);
  }

  /// Reports whether the overlay hides the screen: the kiosk screen drops
  /// the dashboard's platform view from the frame and the browser stops
  /// compositing it. Hiding waits for the fade in; the report that it no
  /// longer covers goes out once the words have faded ([_clearing]), as the
  /// fade out starts, so the dashboard is drawing again under the fade out.
  void _syncCovers() {
    final view = _clearing ? _shown : c.voice.view.value;
    final covers =
        _fadedIn && (view.visible || _clearing) && _backdropCovers(view);
    if (c.voice.covers.value == covers) return;
    c.voice.covers.value = covers;
    c.browser.setCovered('voice', covered: covers);
  }

  /// Frame timings while the overlay is up, reported through voiceStatus
  /// so a skin's cost on a device can be read remotely.
  final _timings = <FrameTiming>[];
  bool _timing = false;

  void _onTimings(List<FrameTiming> timings) {
    _timings.addAll(timings);
    final now = _timings.last.timestampInMicroseconds(FramePhase.rasterFinish);
    _timings.removeWhere(
      (t) => now - t.timestampInMicroseconds(FramePhase.rasterFinish) > 3e6,
    );
    if (_timings.length < 2) return;
    final span =
        (now -
            _timings.first.timestampInMicroseconds(FramePhase.rasterFinish)) /
        1e6;
    double avg(Duration Function(FrameTiming) of) =>
        _timings.fold<int>(0, (a, t) => a + of(t).inMicroseconds) /
        _timings.length /
        1000;
    c.voice.overlayFrames = {
      'fps': span > 0 ? ((_timings.length - 1) / span).toStringAsFixed(1) : '0',
      'buildMs': avg((t) => t.buildDuration).toStringAsFixed(1),
      'rasterMs': avg((t) => t.rasterDuration).toStringAsFixed(1),
      'vsyncMs': avg((t) => t.vsyncOverhead).toStringAsFixed(1),
      'totalMs': avg((t) => t.totalSpan).toStringAsFixed(1),
      'skin': c.settings.get(defs.voiceSkinOf(_shown.assistant)),
      'artStepMs': ArtCost.stepMs.toStringAsFixed(1),
      'artPaintMs': ArtCost.paintMs.toStringAsFixed(1),
      'artSnapshotMs': ArtCost.snapshotMs.toStringAsFixed(1),
    };
  }

  void _watchFrames(bool on) {
    if (on == _timing) return;
    _timing = on;
    if (on) {
      _timings.clear();
      SchedulerBinding.instance.addTimingsCallback(_onTimings);
    } else {
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    }
  }

  @override
  void initState() {
    super.initState();
    _clock = ArtClock(this, running: false);
    c.voice.view.addListener(_onView);
    c.plugins.installed.addListener(_onPlugins);
    c.plugins.enabled.addListener(_onPlugins);
    c.plugins.overlays.addListener(_syncCovers);
    c.plugins.opaqueOverlaysShown.addListener(_syncCovers);
    _readDockPosition();
    _settingsSub = c.bus.on<SettingChanged>().listen((e) {
      if (!e.key.startsWith('voice.') || !mounted) return;
      setState(() {
        if (e.key == defs.voiceDockPosition.key) _readDockPosition();
      });
      _syncCovers();
    });
    _errorSub = c.voice.notices.stream.listen(_onNotice);
    _clearedSub = c.voice.clearedNotices.stream.listen(_onCleared);
  }

  @override
  void dispose() {
    c.voice.view.removeListener(_onView);
    c.plugins.installed.removeListener(_onPlugins);
    c.plugins.enabled.removeListener(_onPlugins);
    c.plugins.overlays.removeListener(_syncCovers);
    c.plugins.opaqueOverlaysShown.removeListener(_syncCovers);
    _watchFrames(false);
    _fadedIn = false;
    _syncCovers();
    _frozenGen++;
    _frozen?.dispose();
    _clearGen++;
    _words.dispose();
    _settingsSub?.cancel();
    _errorSub?.cancel();
    _clearedSub?.cancel();
    _clock.dispose();
    _glide.dispose();
    super.dispose();
  }

  /// A plugin draws [view]: the Skin setting of its assistant picks a
  /// plugin's voice skin and that plugin runs. Otherwise the overlay falls
  /// back to a built-in skin.
  bool _pluginSkin(AssistView view) => c.plugins.voiceSkinRunning(
    c.settings.get(defs.voiceSkinOf(view.assistant)),
  );

  void _onPlugins() {
    if (mounted && _shown.visible) setState(() {});
    _syncCovers();
  }

  void _onView() {
    final next = c.voice.view.value;
    if (!mounted) return;
    if (next.visible) {
      _stopClearing();
    } else if (_clearing) {
      return;
    } else if (_shown.visible && c.voice.covers.value) {
      _clearWords();
      return;
    }
    _applyView(next);
  }

  /// The words fade out while the overlay still covers ([_clearing]), and
  /// the hide carries on once a frame without them has been drawn.
  void _clearWords() {
    final gen = ++_clearGen;
    setState(() {
      _clearing = true;
      _setLightbox(null);
    });
    _words.reverse().then((_) async {
      // The frame the fade ended on goes to the screen before the next.
      await SchedulerBinding.instance.endOfFrame;
      if (gen != _clearGen || !mounted) return;
      _clearing = false;
      _applyView(c.voice.view.value);
    });
  }

  /// A turn came back before the words had gone: it shows as it is.
  void _stopClearing() {
    _clearGen++;
    _words.value = 1;
    _clearing = false;
  }

  /// The Home Assistant pictures of the people on the overlay, by person
  /// entity. Null while one is looked up and for someone without one.
  final _pictures = <String, String?>{};

  /// Looks up the pictures of the people in [view] not looked up yet.
  void _loadPictures(AssistView view) {
    if (!_showPicture) return;
    for (final person in {
      view.speakerPerson,
      for (final turn in view.earlier) turn.speakerPerson,
    }) {
      if (person.isEmpty || _pictures.containsKey(person)) continue;
      _pictures[person] = null;
      unawaited(
        c.groundControl.pictureOfPerson(person).then((url) {
          if (url != null && mounted) setState(() => _pictures[person] = url);
        }),
      );
    }
  }

  void _applyView(AssistView next) {
    _watchFrames(next.visible);
    // The next conversation looks again: a picture can change.
    if (next.visible && !_shown.visible) _pictures.clear();
    _loadPictures(next);
    if (next.visible) _clock.running = true;
    if (!next.visible) {
      _fadedIn = false;
      _syncCovers();
    }
    // A docked conversation has no backdrop to blur.
    if (next.visible && !_shown.visible && !next.docked) {
      unawaited(_freezeBackdrop(next));
    } else if (!next.visible) {
      _frozenGen++;
    } else if (next.assistant != _shown.assistant) {
      // A wake word took over an announcement: the frozen screen was
      // blurred for the other skin, and the live filter stands in.
      _frozenGen++;
      _frozen?.dispose();
      _frozen = null;
    }
    setState(() {
      if (next.visible) {
        _shown = next;
      } else {
        _setLightbox(null);
      }
    });
    _syncCovers();
  }

  Future<void> _freezeBackdrop(AssistView view) async {
    final gen = ++_frozenGen;
    // A plugin skin draws over the live screen.
    if (_pluginSkin(view)) return;
    final skin = assistSkinById(
      c.settings.get(defs.voiceSkinOf(view.assistant)),
    );
    final chosen = c.settings.get(defs.voiceBackgroundOpacity).toDouble();
    final opacity = chosen < 0 ? skin.light.opacity : chosen / 100;
    if (skin.blur <= 0 || opacity >= 0.99) return;
    if (skin.art == SkinArt.lensFlares) return;
    final width = MediaQuery.sizeOf(context).width;
    // Small: it is about to be blurred, and the backdrop covers most of it.
    final bytes = await ScreenCapture.capture(width: 640, quality: 85);
    if (bytes == null || gen != _frozenGen || !mounted) return;
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    final source = frame.image;
    final sigma = skin.blur * source.width / width;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImage(
      source,
      Offset.zero,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.clamp,
        ),
    );
    final picture = recorder.endRecording();
    final blurred = picture.toImageSync(source.width, source.height);
    picture.dispose();
    source.dispose();
    if (gen != _frozenGen || !mounted) {
      blurred.dispose();
      return;
    }
    setState(() {
      _frozen?.dispose();
      _frozen = blurred;
    });
    _syncCovers();
  }

  void _onNotice(VoiceNotice notice) {
    if (!mounted) return;
    final error = notice.severity == VoiceSeverity.error;
    final tag = 'voice-${notice.id}';
    // An error still up is not shown again, as Voice Satellite refreshes
    // one rather than re-animating it.
    if (error && currentToastTag == tag) return;
    // Voice Satellite's toasts: the title from the severity, the source
    // before the message, errors up for 10 seconds or until closed.
    // The kiosk's own wording is translated; an error Home Assistant sent
    // stays as it came.
    final pipeline = RegExp(r'^Pipeline "(.*)"$').firstMatch(notice.category);
    final category = pipeline != null
        ? l10n(context).voiceNoticePipeline(pipeline.group(1)!)
        : voiceText(context, notice.category);
    showToast(
      context,
      source: 'voice',
      title: voiceText(context, switch (notice.severity) {
        VoiceSeverity.error => 'Voice Satellite error',
        VoiceSeverity.warning => 'Voice Satellite warning',
        VoiceSeverity.notice => 'Voice Satellite notice',
      }),
      message: '$category: ${voiceText(context, notice.message)}',
      kind: switch (notice.severity) {
        VoiceSeverity.error => ToastKind.error,
        VoiceSeverity.warning => ToastKind.warning,
        VoiceSeverity.notice => ToastKind.info,
      },
      duration: switch (notice.severity) {
        VoiceSeverity.error => const Duration(seconds: 10),
        VoiceSeverity.warning => const Duration(seconds: 8),
        VoiceSeverity.notice => const Duration(seconds: 4),
      },
      actionLabel: error ? 'Close' : null,
      onAction: error ? () {} : null,
      tag: tag,
    );
  }

  /// The problem behind a notice cleared: its toast comes down, if it is
  /// still the one on screen.
  void _onCleared(String id) => dismissToast(tag: 'voice-$id');

  @override
  Widget build(BuildContext context) {
    final visible = c.voice.view.value.visible || _clearing;
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: Duration(milliseconds: visible ? 300 : 400),
        curve: Curves.ease,
        onEnd: () {
          if (c.voice.view.value.visible && mounted) {
            _fadedIn = true;
            _syncCovers();
          }
          if (!c.voice.view.value.visible && mounted) {
            _clock.running = false;
            setState(() {
              _shown = AssistView.hidden;
              _frozen?.dispose();
              _frozen = null;
            });
          }
        },
        child: !_shown.visible
            ? const SizedBox.shrink()
            // A plugin skin draws the turn in its own overlays, under this
            // one, and touches reach them. Results still show here.
            : _pluginSkin(_shown)
            ? _shown.docked
                  ? const SizedBox.shrink()
                  : _overScreensaver(_pluginContent(context, _shown))
            // Docked, touches reach the screen under it: only the caption
            // and the close button take them.
            : _shown.docked
            ? _docked(context, _shown)
            : _overScreensaver(
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: c.voice.dismiss,
                  child: _content(context, _localizedPreview(context, _shown)),
                ),
              ),
      ),
    );
  }

  /// The overlay draws over the screensaver, and a touch that lands on it
  /// is meant for it: it is marked on its way down, ahead of the kiosk
  /// screen's own report of the same touch, so the screensaver stays up.
  /// The docked bubble's surroundings are not marked: a touch there is on
  /// the screensaver.
  Widget _overScreensaver(Widget child) => Listener(
    behavior: HitTestBehavior.deferToChild,
    onPointerDown: (_) => c.screensaver.markControlTouch(),
    child: child,
  );

  /// Preview's sample turn in the kiosk's language. A real turn's words
  /// are never looked up: an answer that happens to read like one of the
  /// app's strings stays as the assistant said it.
  AssistView _localizedPreview(BuildContext context, AssistView view) =>
      view.command == VoiceManager.previewCommand &&
          view.answer == VoiceManager.previewAnswer
      ? view.copyWith(
          command: l10n(context).voicePreviewCommand,
          answer: l10n(context).voicePreviewAnswer,
        )
      : view;

  Widget _content(BuildContext context, AssistView view) {
    final settings = c.settings;
    final skin = assistSkinById(settings.get(defs.voiceSkinOf(view.assistant)));
    final theme = settings.get(defs.voiceTheme);
    final dark =
        skin.darkOnly ||
        switch (theme) {
          'dark' => true,
          'light' => false,
          _ => Theme.of(context).brightness == Brightness.dark,
        };
    final palette = skin.palette(dark);
    final chosen = settings.get(defs.voiceBackgroundOpacity).toDouble();
    final opacity = (chosen < 0 ? palette.opacity : chosen / 100).clamp(
      0.0,
      1.0,
    );
    final scale = settings.get(defs.voiceTextScale).toDouble() / 100;
    final mode = switch (view.phase) {
      _ when view.lingering => ArtMode.idle,
      AssistPhase.thinking => ArtMode.thinking,
      AssistPhase.speaking || AssistPhase.announcement => ArtMode.speaking,
      AssistPhase.listening => ArtMode.listening,
      AssistPhase.hidden => ArtMode.idle,
    };
    // The bar's .reactive (and the page's reactive-mode): listening or
    // speaking with the reactive bar on.
    final reactive =
        settings.get(defs.voiceReactiveBar) &&
        view.reactive &&
        mode != ArtMode.thinking;
    // Voice Only's light screen takes the app's own full screen ground (the
    // launcher's and the intercom's), drawn over the backdrop: the flat
    // paper tone alone reads as white.
    final ground = skin.voiceOnly && !dark;
    final color = ground
        ? const Color(0x00000000)
        : palette.backdrop.withValues(alpha: opacity);
    // backdrop-filter: blur shows only where the backdrop lets the screen
    // through: the frozen blurred screen under it once captured, the live
    // filter until then.
    final frozen = _frozen;
    final blurs = skin.blur > 0 && opacity < 0.99;
    Widget backdrop = SkinBackdrop(
      skin: skin,
      color: color,
      under: blurs ? frozen : null,
      cache: true,
    );
    if (blurs && frozen == null) {
      backdrop = BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: skin.blur, sigmaY: skin.blur),
        child: backdrop,
      );
    }
    if (skin.voiceOnly) {
      // The mark alone, as large as the screen allows.
      final size = MediaQuery.sizeOf(context);
      return Stack(
        fit: StackFit.expand,
        children: [
          backdrop,
          if (ground)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    for (final c in ksGroundGradient(
                      palette.backdrop,
                      Brightness.light,
                    ).colors)
                      c.withValues(alpha: opacity),
                  ],
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.all(math.min(size.width, size.height) * 0.08),
            child: LogoArt(
              mode: mode,
              reactive: reactive,
              level: _glide,
              clock: _clock,
            ),
          ),
        ],
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        // A playing video mutes the tickers under it: the art's own and the
        // answer's scroll. The clock and the level pause with [_lightbox].
        TickerMode(
          enabled: !_videoOpen,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Lens Flares paints its own black over everything under it.
              if (skin.art != SkinArt.lensFlares) backdrop,
              if (skin.art == SkinArt.waveform)
                WaveformArt(
                  dark: dark,
                  mode: mode,
                  reactive: reactive,
                  level: c.voice.level,
                ),
              if (skin.art == SkinArt.inkBlobs)
                InkBlobsArt(
                  dark: dark,
                  mode: mode,
                  reactive: reactive,
                  level: c.voice.level,
                ),
              if (skin.art == SkinArt.lensFlares)
                LensFlaresArt(
                  mode: mode,
                  reactive: reactive,
                  level: c.voice.level,
                ),
              if (skin.art == SkinArt.aurora)
                IgnorePointer(
                  child: AuroraArt(
                    dark: dark,
                    mode: mode,
                    reactive: reactive,
                    level: _glide,
                    clock: _clock,
                  ),
                ),
              // Jarvis's reactor, KITT's voice box and HAL's eye give way to a
              // result panel standing over them in portrait.
              if (skin.art.hasTopSlot)
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _panelAbove(context, view) ? 0 : 1,
                    duration: const Duration(milliseconds: 300),
                    child: _topArt(
                      skin,
                      mode,
                      reactive,
                      box: _topBox(context, skin, scale, view, reactive),
                    ),
                  ),
                ),
              SkinBarLayer(
                skin: skin,
                mode: mode,
                reactive: reactive,
                level: _glide,
                clock: _clock,
              ),
              // The words, which a covering hide fades out first ([_clearing]).
              Positioned.fill(
                child: FadeTransition(
                  key: assistWordsKey,
                  opacity: _words,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (view.phase == AssistPhase.announcement)
                        _announcement(context, skin, palette, scale, view)
                      else ...[
                        // With the whole conversation hidden, Jarvis, KITT and
                        // HAL show only their art: no thinking dots either.
                        if (!skin.art.hasTopSlot || !_conversationHidden)
                          _chat(context, skin, palette, scale, view, reactive),
                        if (primaryResult(view.results) case final result?)
                          _panel(context, skin, dark, scale, result),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_lightbox case (final kind, final value))
          Positioned.fill(child: _lightboxView(context, kind, value)),
      ],
    );
  }

  /// Under a plugin skin: only the results, which a plugin does not get.
  Widget _pluginContent(BuildContext context, AssistView view) {
    final settings = c.settings;
    final theme = settings.get(defs.voiceTheme);
    final dark = switch (theme) {
      'dark' => true,
      'light' => false,
      _ => Theme.of(context).brightness == Brightness.dark,
    };
    final skin = assistSkins.first;
    final scale = settings.get(defs.voiceTextScale).toDouble() / 100;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (view.phase != AssistPhase.announcement)
          if (primaryResult(view.results) case final result?)
            _panel(context, skin, dark, scale, result),
        if (_lightbox case (final kind, final value))
          Positioned.fill(child: _lightboxView(context, kind, value)),
      ],
    );
  }

  /// Every Conversation toggle is off.
  bool get _conversationHidden =>
      !c.settings.get(defs.voiceShowCommand) &&
      !c.settings.get(defs.voiceShowAnswer) &&
      !c.settings.get(defs.voiceShowTools);

  /// The art at the top of the screen, Jarvis's reactor, KITT's voice box
  /// or HAL's eye: full screen in [box], or docked ([compact]) over the
  /// bubble.
  Widget _topArt(
    AssistSkin skin,
    ArtMode mode,
    bool reactive, {
    Rect? box,
    bool compact = false,
  }) {
    final countdown = compact ? c.voice.dockCountdown : null;
    return switch (skin.art) {
      SkinArt.kitt => KittArt(
        mode: mode,
        reactive: reactive,
        level: _glide,
        clock: _clock,
        compact: compact,
        countdown: countdown,
        box: box,
      ),
      SkinArt.hal => HalArt(
        mode: mode,
        reactive: reactive,
        level: _glide,
        clock: _clock,
        compact: compact,
        countdown: countdown,
        box: box,
      ),
      _ => JarvisArt(
        mode: mode,
        reactive: reactive,
        level: _glide,
        clock: _clock,
        compact: compact,
        countdown: countdown,
        box: box,
      ),
    };
  }

  /// Where the top art goes full screen: room kept under it for the
  /// command and three lines of answer at the chosen text size, so a small
  /// screen still reads a whole answer, or the whole screen with the
  /// conversation hidden.
  Rect _topBox(
    BuildContext context,
    AssistSkin skin,
    double scale,
    AssistView view,
    bool reactive,
  ) {
    final settings = c.settings;
    final scaler = MediaQuery.textScalerOf(context);
    double line(double size) => scaler.scale(size) * skin.lineHeight;
    final lineScale = secondaryTextScale(scale);
    final command = settings.get(defs.voiceShowCommand);
    final answer = settings.get(defs.voiceShowAnswer);
    var chat = 0.0;
    if (command) chat += line(skin.userSize * lineScale) + 8 + skin.gap;
    if (answer) chat += 3 * line(skin.answerSize * scale) + 8;
    if (!command && !answer && settings.get(defs.voiceShowTools)) {
      chat += line(skin.toolSize * lineScale) + 8;
    }
    if (chat > 0) {
      chat += reactive ? skin.chatBottomReactive : skin.chatBottom;
    }
    return jarvisReactor(
      MediaQuery.sizeOf(context),
      _beside(context, view),
      chat: chat,
    );
  }

  /// A result panel stands at the top, over the chat: portrait.
  bool _panelAbove(BuildContext context, AssistView view) {
    final size = MediaQuery.sizeOf(context);
    return size.height > size.width && primaryResult(view.results) != null;
  }

  /// The chat's side insets while a result panel stands beside it, for
  /// art that keeps to the chat's column. None in portrait, where the
  /// panel sits above the chat.
  EdgeInsets _beside(BuildContext context, AssistView view) {
    final size = MediaQuery.sizeOf(context);
    final result = primaryResult(view.results);
    if (result == null || size.height > size.width) return EdgeInsets.zero;
    return EdgeInsets.only(
      left: size.width * 0.075,
      right: chatRightInset(size, result),
    );
  }

  /// A realtime conversation: the skin's bar along the edge for the whole
  /// of it, a caption card with the current exchange that fades while the
  /// room is quiet, and a close button. No backdrop, no art: the dashboard
  /// under it stays visible and usable.
  Widget _docked(BuildContext context, AssistView view) {
    final settings = c.settings;
    final skin = assistSkinById(settings.get(defs.voiceSkinOf(view.assistant)));
    final theme = settings.get(defs.voiceTheme);
    final dark =
        skin.darkOnly ||
        switch (theme) {
          'dark' => true,
          'light' => false,
          _ => Theme.of(context).brightness == Brightness.dark,
        };
    final palette = skin.palette(dark);
    final textScale = settings.get(defs.voiceTextScale).toDouble() / 100;
    final scale = textScale * dockedTextScale;
    final lineScale = secondaryTextScale(textScale) * dockedTextScale;
    final mode = switch (view.phase) {
      AssistPhase.thinking => ArtMode.thinking,
      AssistPhase.speaking || AssistPhase.announcement => ArtMode.speaking,
      AssistPhase.listening => ArtMode.listening,
      AssistPhase.hidden => ArtMode.idle,
    };
    final reactive =
        settings.get(defs.voiceReactiveBar) &&
        view.reactive &&
        mode != ArtMode.thinking;
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    // The skin's backdrop, which its text colors are made for, solid
    // enough to read over any dashboard.
    final bubble = palette.backdrop.withValues(
      alpha: math.max(0.94, palette.opacity),
    );
    final width = math.min(560.0, size.width - 32);
    final showCommand = settings.get(defs.voiceShowCommand);
    final showAnswer = settings.get(defs.voiceShowAnswer);
    final tools = settings.get(defs.voiceShowTools) ? view.tools : const [];
    final thinking = view.phase == AssistPhase.thinking && view.answer.isEmpty;
    // Aurora's glow fills the bottom of the bubble, under centered text.
    final aurora = skin.art == SkinArt.aurora;
    final lineAlign = aurora ? TextAlign.center : null;
    final said =
        (showCommand && view.command.isNotEmpty) ||
        (showAnswer && view.answer.isNotEmpty) ||
        tools.isNotEmpty;
    final lines = <Widget>[
      // The bubble says it hears before anything is said.
      if (!said && !thinking && view.phase == AssistPhase.listening)
        _shadowSnapshot(
          _commandLine(
            skin,
            _text(
              skin,
              palette.user,
              skin.userSize * lineScale,
              skin.userWeight,
              palette.userShadows,
            ),
            '',
            view.turn,
            rest: voiceText(context, 'Listening…'),
            textAlign: lineAlign,
          ),
          content: _lineContent(view.turn),
        ),
      // A realtime transcript arrives as it is spoken, so it wraps: one line
      // would hide the words coming in.
      if (showCommand && view.command.isNotEmpty)
        _shadowSnapshot(
          _commandLine(
            skin,
            _text(
              skin,
              palette.user,
              skin.userSize * lineScale,
              skin.userWeight,
              palette.userShadows,
            ),
            view.command,
            view.turn,
            textAlign: lineAlign,
          ),
          content: _lineContent(view.turn),
        ),
      for (final tool in tools) _toolLine(skin, palette, lineScale, tool),
      if (thinking && skin.thinkingDots && tools.isEmpty)
        ThinkingDots(
          skin: skin,
          colors: palette.dots,
          shadows: palette.toolShadows,
          scale: lineScale,
          clock: _clock,
        ),
      if (showAnswer && view.answer.isNotEmpty)
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight:
                MediaQuery.textScalerOf(
                  context,
                ).scale(skin.answerSize * scale) *
                1.3 *
                4,
          ),
          child: _RevealText(
            text: view.answer,
            streaming: view.streaming,
            current: true,
            playback: () => null,
            snapshot: true,
            style: _text(
              skin,
              palette.answer,
              skin.answerSize * scale,
              skin.answerWeight,
              palette.answerShadows,
            ),
            textAlign: aurora ? TextAlign.center : TextAlign.left,
          ),
        ),
    ];
    // The bubble: the exchange, and the skin's bar docked along its
    // bottom. Up for the whole conversation, a slim pill with just the bar
    // while nothing has been said. Voice Only shows the mark alone, no
    // bubble around it, fading as the conversation ends. Jarvis puts its
    // reactor above the exchange instead of a bar, its outer ring
    // unwinding as the conversation ends, KITT its voice box, the bar
    // under its columns shrinking, and HAL its eye, a red ring around the
    // chrome unwinding.
    final logoSide = (math.min(size.width, size.height) * 0.24).clamp(
      72.0,
      140.0,
    );
    final decoration = BoxDecoration(
      color: bubble,
      borderRadius: BorderRadius.circular(aurora ? 36 : 20),
      border: Border.all(color: palette.answer.withValues(alpha: 0.16)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x33000000),
          blurRadius: 16,
          offset: Offset(0, 4),
        ),
      ],
    );
    // The top slot: the art on top, the bubble hanging under it with
    // room kept for its tallest, so the reactor stays put while the bubble
    // grows with the answer. Touches on the empty room reach the screen.
    // The box holds the blocks at full stretch, past the outer ring.
    final reactorSide = (math.min(size.width, size.height) * 0.5).clamp(
      150.0,
      350.0,
    );
    const reactorGap = 28.0;
    final room = size.height - padding.vertical - 40 - reactorSide - reactorGap;
    final bubbleMax = math.min((size.height * 0.4).clamp(140.0, 360.0), room);
    final topSlot = skin.art.hasTopSlot;
    // With the whole conversation hidden it floats alone, no bubble.
    final alone = topSlot && _conversationHidden;
    final card = topSlot
        ? SizedBox(
            width: width,
            height: alone
                ? reactorSide
                : reactorSide + reactorGap + math.max(0.0, bubbleMax),
            child: Column(
              spacing: reactorGap,
              children: [
                SizedBox.square(
                  dimension: reactorSide,
                  child: _topArt(skin, mode, reactive, compact: true),
                ),
                if (!alone && lines.isNotEmpty && bubbleMax > 0)
                  AnimatedSize(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.ease,
                    alignment: Alignment.topCenter,
                    child: Container(
                      width: width,
                      constraints: BoxConstraints(maxHeight: bubbleMax),
                      clipBehavior: Clip.antiAlias,
                      decoration: decoration,
                      // Past its tallest, the newest lines stay in view.
                      child: SingleChildScrollView(
                        reverse: true,
                        physics: const NeverScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 6,
                          children: lines,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          )
        : skin.voiceOnly
        ? SizedBox.square(
            dimension: logoSide,
            child: IgnorePointer(
              child: LogoArt(
                mode: mode,
                reactive: reactive,
                level: _glide,
                clock: _clock,
                fade: c.voice.dockCountdown,
              ),
            ),
          )
        : aurora
        ? AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.ease,
            alignment: Alignment.bottomCenter,
            child: Container(
              width: width,
              clipBehavior: Clip.antiAlias,
              decoration: decoration,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AuroraArt(
                        dark: dark,
                        mode: mode,
                        reactive: reactive,
                        level: _glide,
                        clock: _clock,
                        reach: _dockedAuroraReach,
                        countdown: c.voice.dockCountdown,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 22, 28, 100),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 6,
                      children: [
                        for (final line in lines)
                          line is Row ? Center(child: line) : line,
                      ],
                    ),
                  ),
                ],
              ),
            ),
          )
        : AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.ease,
            alignment: Alignment.bottomCenter,
            child: Container(
              width: width,
              clipBehavior: Clip.antiAlias,
              decoration: decoration,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (lines.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: lines,
                      ),
                    ),
                  IgnorePointer(
                    child: DockedBarLayer(
                      bar: skin.barDocked,
                      mode: mode,
                      reactive: reactive,
                      level: _glide,
                      clock: _clock,
                      countdown: c.voice.dockCountdown,
                    ),
                  ),
                ],
              ),
            ),
          );
    // Anywhere on screen, where it was last dragged: its position is a
    // fraction of the room left around it, so a bubble that grows as the
    // answer comes in keeps to the edge it was put against.
    final placed = Padding(
      padding: EdgeInsets.fromLTRB(
        16 + padding.left,
        16 + padding.top,
        16 + padding.right,
        24 + padding.bottom,
      ),
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          children: [
            Align(
              alignment: Alignment(_dockX * 2 - 1, _dockY * 2 - 1),
              child: GestureDetector(
                key: _dockKey,
                behavior: topSlot
                    ? HitTestBehavior.deferToChild
                    : HitTestBehavior.opaque,
                // Ends it, as a double tap on the full screen overlay does.
                onDoubleTap: c.voice.dismiss,
                onPanUpdate: (d) {
                  final size = _dockKey.currentContext?.size;
                  if (size == null) return;
                  final freeX = box.maxWidth - size.width;
                  final freeY = box.maxHeight - size.height;
                  setState(() {
                    if (freeX > 0) {
                      _dockX = (_dockX + d.delta.dx / freeX).clamp(0, 1);
                    }
                    if (freeY > 0) {
                      _dockY = (_dockY + d.delta.dy / freeY).clamp(0, 1);
                    }
                  });
                },
                onPanEnd: (_) => c.settings.set(
                  defs.voiceDockPosition,
                  '${_dockX.toStringAsFixed(4)},${_dockY.toStringAsFixed(4)}',
                ),
                child: card,
              ),
            ),
          ],
        ),
      ),
    );
    // What is under it holds its last frame while the conversation runs.
    // A touch there wants it back: the first one wakes it and goes no
    // further, since a paused screensaver would let it through to the
    // dashboard and a paused page would take it without redrawing.
    return ValueListenableBuilder<bool>(
      valueListenable: c.voice.underlayPaused,
      child: _overScreensaver(placed),
      builder: (context, paused, child) => Stack(
        fit: StackFit.expand,
        children: [
          if (paused)
            Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (_) => c.voice.wakeUnderlay(),
            ),
          child!,
        ],
      ),
    );
  }

  /// Home Assistant hands out some media as paths on its own address.
  String _resolve(String url) {
    if (url.isEmpty || url.contains('://')) return url;
    final base = c.settings
        .get(defs.haUrl)
        .trim()
        .replaceFirst(RegExp(r'/+$'), '');
    return '$base${url.startsWith('/') ? '' : '/'}$url';
  }

  void _open(String kind, String value) {
    if (value.isEmpty) return;
    // Looking at a result keeps it up, and a video talks over nothing.
    c.voice.holdResults(silence: kind == 'video');
    setState(() => _setLightbox((kind, value)));
  }

  Widget _panel(
    BuildContext context,
    AssistSkin skin,
    bool dark,
    double scale,
    AssistResult result,
  ) {
    final size = MediaQuery.sizeOf(context);
    final portrait = size.height > size.width;
    final panel = _FadeIn(
      child: AssistResultPanel(
        result: result,
        skin: skin,
        dark: dark,
        scale: scale,
        resolve: _resolve,
        onOpen: _open,
      ),
    );
    if (portrait) {
      return Positioned(
        top: size.height * panelTop,
        left: 0,
        right: 0,
        child: Align(alignment: Alignment.topCenter, child: panel),
      );
    }
    return Positioned(
      top: 0,
      bottom: 0,
      right: size.width * 0.075,
      child: Align(alignment: Alignment.centerRight, child: panel),
    );
  }

  /// An opened image, or a YouTube video playing, over everything; a tap
  /// outside it goes back to the panel.
  Widget _lightboxView(BuildContext context, String kind, String value) {
    final size = MediaQuery.sizeOf(context);
    final close = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _setLightbox(null)),
      child: const ColoredBox(color: Color(0xEB000000)),
    );
    if (kind == 'image') {
      return Stack(
        fit: StackFit.expand,
        children: [
          close,
          IgnorePointer(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: size.width * 0.9,
                  maxHeight: size.height * 0.9,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    value,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    final width = (size.width * 0.9).clamp(0.0, 1200.0);
    final height = (width * 9 / 16).clamp(0.0, size.height * 0.9);
    final id = Uri.encodeComponent(value);
    // An embed needs a page around it with a real origin (YouTube refuses
    // one without a referrer): Home Assistant's address, as the
    // integration's page had.
    final html =
        '<!doctype html><html><head><meta name="viewport" '
        'content="width=device-width,initial-scale=1"></head>'
        '<body style="margin:0;background:#000;overflow:hidden">'
        '<iframe src="https://www.youtube-nocookie.com/embed/$id?autoplay=1" '
        'style="border:0;width:100vw;height:100vh" '
        'allow="autoplay; encrypted-media; picture-in-picture" '
        'allowfullscreen></iframe></body></html>';
    return Stack(
      fit: StackFit.expand,
      children: [
        close,
        Center(
          child: SizedBox(
            width: width,
            height: height,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: InAppWebView(
                key: ValueKey(value),
                initialData: InAppWebViewInitialData(
                  data: html,
                  baseUrl: WebUri(_resolve('/')),
                ),
                initialSettings: InAppWebViewSettings(
                  useHybridComposition: !c.settings.get(defs.legacyWebView),
                  mediaPlaybackRequiresUserGesture: false,
                  transparentBackground: true,
                  supportZoom: false,
                ),
                onReceivedServerTrustAuthRequest: (controller, challenge) async =>
                    webViewServerTrust('assist', c.settings, challenge),
                onReceivedClientCertRequest: (controller, challenge) async =>
                    webViewClientCert('assist', c.settings, challenge),
                // A renderer that ends leaves an empty frame rather than
                // taking the app down with it.
                onRenderProcessGone: (_, _) {},
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The command as the chat shows it. A line break in a speech to text
  /// result would take a whole line of the height the answer needs.
  String _commandText(AssistSkin skin, String command) =>
      '${skin.prefix}${command.trim().replaceAll(RegExp(r'\s+'), ' ')}';

  /// Whether the command lines show who is talking (Show who is talking).
  bool get _showSpeaker =>
      c.settings.get(defs.groundControlEnabled) &&
      c.settings.get(defs.voiceMatchEnabled) &&
      c.settings.get(defs.voiceMatchShowSpeaker);

  /// Appearance > Ground Control Voice Match: their name and their picture.
  bool get _showName =>
      _showSpeaker && c.settings.get(defs.voiceShowSpeakerName);
  bool get _showPicture =>
      _showSpeaker && c.settings.get(defs.voiceShowSpeakerPicture);

  /// What a command line of [turn] draws of its speaker, for the snapshot
  /// around it.
  Object _lineContent(AssistTurn turn) => (
    turn.command,
    turn.speaker,
    turn.speakerColor,
    _showName,
    _showPicture,
    _pictures[turn.speakerPerson],
  );

  /// The picture of who said [turn], or their initial, in a ring of their
  /// color: part of the command line, sized to its text.
  InlineSpan _speakerPicture(AssistTurn turn, double fontSize) {
    final color = personColor(turn.speakerColor, const Color(0xFF6B7280));
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.only(right: fontSize * 0.4),
          // The span is scaled with the text around it already.
          child: MediaQuery.withNoTextScaling(
            child: PersonDisc(
              name: turn.speaker,
              color: color,
              size: fontSize * _pictureScale,
              ring: fontSize * _pictureScale / 18,
              picture: _pictures[turn.speakerPerson],
              token: c.settings.get(defs.haToken),
              frameBuilder: (context, child, frame, _) =>
                  _pictureFrame(context, child, frame, color),
            ),
          ),
        ),
      ),
    );
  }

  /// The picture in its circle, the circle in the person's color until it
  /// has loaded. The docked bubble's lines are images of themselves, which
  /// are taken again once it has.
  static Widget _pictureFrame(
    BuildContext context,
    Widget child,
    int? frame,
    Color color,
  ) {
    if (frame == null) return ColoredBox(color: color);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) TextSnapshot.refresh(context);
    });
    return child;
  }

  /// A command line: who said it, their picture and their name in their
  /// color, when Voice Match knows, then the command. [rest] stands in for
  /// the command while there is none yet (Listening… on the docked bubble).
  Text _commandLine(
    AssistSkin skin,
    TextStyle style,
    String command,
    AssistTurn turn, {
    String rest = '',
    TextAlign? textAlign,
    int? maxLines,
  }) {
    final overflow = maxLines == null ? null : TextOverflow.ellipsis;
    final named = _showName;
    final pictured = _showPicture;
    if (turn.speaker.isEmpty || !(named || pictured)) {
      return Text(
        command.isEmpty ? rest : _commandText(skin, command),
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        style: style,
      );
    }
    final after = command.isEmpty
        ? rest
        : command.trim().replaceAll(RegExp(r'\s+'), ' ');
    return Text.rich(
      TextSpan(
        children: [
          if (skin.prefix.isNotEmpty) TextSpan(text: skin.prefix),
          if (pictured) _speakerPicture(turn, style.fontSize ?? 14),
          if (named)
            TextSpan(
              text: turn.speaker,
              style: TextStyle(
                color: speakerTextColor(
                  turn.speakerColor,
                  style.color ?? Colors.white,
                ),
                fontWeight: FontWeight.w600,
                fontVariations: fontVariationsFor(
                  skin.font,
                  style.fontSize ?? 14,
                  FontWeight.w600,
                ),
              ),
            ),
          if (after.isNotEmpty) TextSpan(text: named ? '  $after' : after),
        ],
      ),
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      style: style,
    );
  }

  /// A line of chat text, as the skin's .vs-chat-msg rule draws it:
  /// line-height normal, the skin's font, weight and shadows.
  TextStyle _text(
    AssistSkin skin,
    Color color,
    double size,
    FontWeight weight,
    List<CssShadow> shadows, {
    bool italic = false,
  }) => TextStyle(
    fontFamily: skin.font,
    fontSize: size,
    fontWeight: weight,
    fontVariations: fontVariationsFor(skin.font, size, weight),
    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
    height: skin.lineHeight,
    leadingDistribution: TextLeadingDistribution.even,
    color: color,
    shadows: shadows.isEmpty ? null : [for (final s in shadows) s.shadow],
  );

  /// A message box: padding 4px 0, max-width of the chat's width. A
  /// [fullWidth] line has no second line to wrap to, so it takes all of it.
  Widget _msg(
    AssistSkin skin,
    double chatWidth,
    Widget child, {
    double padding = 4,
    bool fullWidth = false,
    Key? key,
  }) => _FadeIn(
    key: key,
    dy: skin.fadeDy,
    ms: skin.fadeMs,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: fullWidth ? chatWidth : chatWidth * skin.msgMaxWidth,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: padding),
        child: child,
      ),
    ),
  );

  Widget _announcement(
    BuildContext context,
    AssistSkin skin,
    SkinPalette palette,
    double scale,
    AssistView view,
  ) {
    final size = MediaQuery.sizeOf(context);
    // .announcement-mode: centered on announcementTop, 85% wide; the
    // message keeps its own alignment inside it.
    final width = size.width * 0.85;
    return Positioned(
      left: (size.width - width) / 2,
      width: width,
      top: 0,
      height: size.height * skin.announcementTop * 2,
      child: Align(
        alignment: Alignment(skin.centered ? 0 : -1, 0),
        child: _msg(
          skin,
          width,
          Text(
            view.answer,
            textAlign: skin.centered ? TextAlign.center : TextAlign.left,
            style: _text(
              skin,
              palette.answer,
              skin.answerSize * scale,
              skin.answerWeight,
              palette.answerShadows,
            ),
          ),
        ),
      ),
    );
  }

  /// The tool line: the frozen dots and the tool's name beside them. The
  /// first reuses the thinking line (its padding), later ones are
  /// .tool-call lines (2px).
  Widget _toolLine(
    AssistSkin skin,
    SkinPalette palette,
    double scale,
    String name,
  ) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ThinkingDots(
        skin: skin,
        colors: palette.dots,
        shadows: palette.toolShadows,
        scale: scale,
        clock: _clock,
        idle: true,
      ),
      SizedBox(width: skin.toolMargin),
      Flexible(
        child: Padding(
          padding: const EdgeInsets.only(right: 2),
          child: _shadowSnapshot(
            Text(
              name,
              style: _text(
                skin,
                palette.tool,
                skin.toolSize * scale,
                skin.toolWeight,
                palette.toolShadows,
                italic: skin.toolItalic,
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _chat(
    BuildContext context,
    AssistSkin skin,
    SkinPalette palette,
    double scale,
    AssistView view,
    bool reactive,
  ) {
    final settings = c.settings;
    final size = MediaQuery.sizeOf(context);
    final result = primaryResult(view.results);
    final portrait = size.height > size.width;
    final left = size.width * 0.075;
    final right = chatRightInset(size, result);
    final chatWidth = size.width - left - right;
    final textAlign = skin.centered ? TextAlign.center : TextAlign.left;
    final thinkingPad = skin.dots == DotsStyle.logoBars ? 2.0 : 4.0;
    final showTools = settings.get(defs.voiceShowTools);
    final showCommand = settings.get(defs.voiceShowCommand);
    final showAnswer = settings.get(defs.voiceShowAnswer);
    final answerStyle = _text(
      skin,
      palette.answer,
      skin.answerSize * scale,
      skin.answerWeight,
      palette.answerShadows,
    );
    final lineScale = secondaryTextScale(scale);
    final userStyle = _text(
      skin,
      palette.user,
      skin.userSize * lineScale,
      skin.userWeight,
      palette.userShadows,
    );
    final textScaler = MediaQuery.textScalerOf(context);
    // In portrait a result panel stands at the top, down to half the
    // screen at most: the chat stays under it rather than running across.
    final underPanel = portrait && result != null;
    // Aurora's chat stands clear of the arc, which grows with the screen.
    // Under a panel it comes down into the glow for the room.
    final bottom = skin.art == SkinArt.aurora
        ? auroraReach(size) * (underPanel ? 0.8 : 1.2)
        : reactive
        ? skin.chatBottomReactive
        : skin.chatBottom;
    // Jarvis's, KITT's and HAL's chat starts under their art, so no line
    // crosses it.
    final underArt = skin.art.hasTopSlot && !underPanel;
    final top = underPanel
        ? math.max(
            skin.chatTop,
            size.height * (panelTop + panelMaxPortrait) + 16,
          )
        : underArt
        ? _topBox(context, skin, scale, view, reactive).bottom + 16
        : skin.chatTop;

    /// How tall the lines above a turn's answer stand: its command and
    /// tool lines, each with its padding and the gap after it.
    final showName = _showName;
    final showPicture = _showPicture;
    final showSpeaker = showName || showPicture;
    // The command's line: the command, or who is talking before it is in.
    bool commandLine(AssistTurn turn) =>
        showCommand &&
        (turn.command.isNotEmpty || (showSpeaker && turn.speaker.isNotEmpty));

    double aboveAnswer(AssistTurn turn) {
      var height = 0.0;
      if (commandLine(turn)) {
        final line = textScaler.scale(skin.userSize * lineScale);
        height += showPicture && turn.speaker.isNotEmpty
            ? math.max(line * skin.lineHeight, line * _pictureScale)
            : line * skin.lineHeight;
        height += 8 + skin.gap;
      }
      if (showTools) {
        final line = textScaler.scale(skin.toolSize * lineScale) * 1.3;
        height += turn.tools.length * (line + 8 + skin.gap);
      }
      return height;
    }

    // Every turn's lines, the earlier ones above the one in progress, as
    // Voice Satellite keeps a conversation on screen. Keys follow the turn
    // so a line keeps its state (and does not fade in again) as later
    // turns come in below it.
    List<Widget> turnLines(
      int n,
      AssistTurn turn, {
      required bool current,
      required bool dimmed,
    }) {
      final tools = showTools ? turn.tools : const <String>[];
      return [
        if (commandLine(turn))
          _msg(
            skin,
            chatWidth,
            key: ValueKey('$n.user'),
            fullWidth: true,
            _commandLine(
              skin,
              userStyle,
              turn.command,
              turn,
              textAlign: textAlign,
              maxLines: 1,
            ),
          ),
        // Frozen indicator lines dim once a later turn starts thinking.
        for (final (i, tool) in tools.indexed)
          _msg(
            skin,
            chatWidth,
            key: ValueKey('$n.tool$i'),
            padding: i == 0 ? thinkingPad : 2,
            AnimatedOpacity(
              opacity: dimmed ? 0.4 : 1,
              duration: const Duration(milliseconds: 400),
              curve: Curves.ease,
              child: _toolLine(skin, palette, lineScale, tool),
            ),
          ),
        if (current &&
            skin.thinkingDots &&
            view.phase == AssistPhase.thinking &&
            tools.isEmpty)
          _msg(
            skin,
            chatWidth,
            key: ValueKey('$n.thinking'),
            padding: thinkingPad,
            ThinkingDots(
              skin: skin,
              colors: palette.dots,
              shadows: palette.toolShadows,
              scale: lineScale,
              clock: _clock,
            ),
          ),
        if (showAnswer && turn.answer.isNotEmpty)
          _msg(
            skin,
            chatWidth,
            key: ValueKey('$n.answer'),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: () {
                  final cap =
                      size.height * (result != null && portrait ? 0.4 : 0.7);
                  if (!current) return cap;
                  // The turn in progress keeps its command on screen: the
                  // answer scrolls in what is left under the skin's top.
                  final room =
                      size.height - bottom - top - aboveAnswer(turn) - 8;
                  final line = textScaler.scale(skin.answerSize * scale) * 1.3;
                  return math.max(line, math.min(cap, room));
                }(),
              ),
              child: _RevealText(
                text: turn.answer,
                streaming: current && view.streaming,
                current: current,
                playback: () => c.voice.playback,
                style: answerStyle,
                textAlign: textAlign,
              ),
            ),
          ),
      ];
    }

    final current = view.earlier.length;
    final thinkingOn = view.phase != AssistPhase.listening;
    final lines = <Widget>[
      for (final (n, turn) in view.earlier.indexed)
        ...turnLines(
          n,
          turn,
          current: false,
          dimmed: n < current - 1 || thinkingOn,
        ),
      ...turnLines(current, view.turn, current: true, dimmed: false),
    ];
    // The chat grows up from its bottom edge; a long conversation's first
    // lines leave the top of the screen, as they do in Voice Satellite.
    Widget chat = OverflowBox(
      alignment: skin.centered ? Alignment.bottomCenter : Alignment.bottomLeft,
      minHeight: 0,
      maxHeight: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: skin.centered
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        spacing: skin.gap,
        children: lines,
      ),
    );
    if (underPanel || underArt) {
      // Under a portrait panel or the reactor they leave at its edge
      // instead, fading out over the first lines' worth below it.
      chat = ClipRect(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [Color(0x00000000), Color(0xFF000000)],
            stops: [0, bounds.height > 0 ? math.min(1, 24 / bounds.height) : 0],
          ).createShader(bounds),
          child: chat,
        ),
      );
    }
    return Positioned(
      left: left,
      right: right,
      top: underPanel || underArt ? top : 0,
      bottom: bottom,
      child: chat,
    );
  }
}

/// A person's ring color (`#RRGGBB`) as a name on [text]'s background.
/// The ring colors are mid tones: on a dark skin they are lifted toward
/// white, so the name reads as well as the words after it.
Color speakerTextColor(String? hex, Color text) {
  final v = int.tryParse((hex ?? '').replaceFirst('#', ''), radix: 16);
  if (v == null) return text;
  final color = Color(0xFF000000 | v);
  return text.computeLuminance() > 0.5
      ? Color.lerp(color, Colors.white, 0.45)!
      : color;
}

/// The full-screen overlay's words, for tests.
const assistWordsKey = ValueKey('assist-words');

/// The speaker's picture on a command line, in sizes of its text.
const _pictureScale = 1.6;

/// The docked caption's text against the skin's full-screen sizes.
const dockedTextScale = 0.55;

/// The height unit of Aurora's glow in the docked bubble ([auroraReach]).
const _dockedAuroraReach = 100.0;

/// The command and tool lines' size for a Text size of [scale]. Above 100%
/// they grow at half the answer's rate, so a short screen keeps its height
/// for the answer.
double secondaryTextScale(double scale) =>
    scale > 1 ? 1 + (scale - 1) / 2 : scale;

/// A line's entry, as the skins animate new messages: opacity 0 to 1 while
/// it rises [dy] px, over [ms] with CSS's ease.
class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.child, this.dy = 8, this.ms = 300});
  final Widget child;
  final double dy;
  final int ms;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Duration(milliseconds: ms),
    curve: Curves.ease,
    builder: (context, t, child) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, dy * (1 - t)), child: child),
    ),
    child: child,
  );
}

/// The answer's text as Voice Satellite streams it in: the newest eight
/// characters fading, in four pairs from full to a quarter opacity, and the
/// whole of it solid once it is complete. Home Assistant sends a voice
/// turn's answer whole, so it is revealed at about the pace an assistant
/// streams; a vs_show's arrives in pieces and is revealed as they come.
/// A long answer scrolls inside its box ([_PacedScroll]).
class _RevealText extends StatefulWidget {
  const _RevealText({
    required this.text,
    required this.streaming,
    required this.current,
    required this.playback,
    required this.style,
    required this.textAlign,
    this.snapshot = false,
  });

  final String text;

  /// More text is coming.
  final bool streaming;

  /// The turn in progress: an earlier turn's answer stops scrolling.
  final bool current;
  final Playback Function() playback;
  final TextStyle style;
  final TextAlign textAlign;

  /// A short answer, once all of it shows, is painted once with its
  /// shadows ([_shadowSnapshot]). A long one would take an image taller
  /// than some GPUs allow, so it stays live.
  final bool snapshot;

  /// The longest answer [snapshot] takes.
  static const snapshotChars = 400;

  @override
  State<_RevealText> createState() => _RevealTextState();
}

/// [text] painted once into an image while its shadows blur. Impeller keeps
/// no raster cache, so every blurred shadow on screen otherwise goes
/// through offscreen passes again on every frame the bar or the art moves.
/// Text without a blurred shadow stays as it is. [content] stands for what
/// the text shows where its spans hold widgets, which never compare equal.
Widget _shadowSnapshot(Text text, {Object? content}) {
  var bleed = 0.0;
  for (final s in text.style?.shadows ?? const <Shadow>[]) {
    if (s.blurRadius <= 0) continue;
    // Three standard deviations hold all of a Gaussian that shows.
    final sigma = 0.57735 * s.blurRadius + 0.5;
    final offset = math.max(s.offset.dx.abs(), s.offset.dy.abs());
    bleed = math.max(bleed, 3 * sigma + offset);
  }
  if (bleed == 0) return text;
  return TextSnapshot(
    content: (
      content ?? text.data ?? text.textSpan,
      text.style,
      text.textAlign,
    ),
    bleed: bleed.ceilToDouble(),
    child: text,
  );
}

/// Characters revealed a second.
const _revealRate = 120.0;

/// Voice Satellite's fade: four groups of two characters.
const _fadeGroups = 4;
const _charsPerGroup = 2;
const _fadeLength = _fadeGroups * _charsPerGroup;

class _RevealTextState extends State<_RevealText>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  double _shown = 0;
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void didUpdateWidget(_RevealText old) {
    super.didUpdateWidget(old);
    // A replaced text (a show's final answer) keeps what was revealed of
    // it, no more than its length.
    _shown = math.min(_shown, widget.text.length.toDouble());
    if (!_ticker.isActive && _shown < widget.text.length) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = _last == Duration.zero
        ? 1 / 60
        : (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final target = widget.text.length.toDouble();
    setState(() => _shown = math.min(target, _shown + _revealRate * dt));
    if (_shown >= target) {
      _ticker.stop();
      _last = Duration.zero;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    final count = _shown.floor().clamp(0, text.length);
    final complete = count >= text.length && !widget.streaming;
    final shown = text.substring(0, count);
    final Widget child;
    if (complete &&
        widget.snapshot &&
        text.length <= _RevealText.snapshotChars) {
      child = _shadowSnapshot(
        Text(shown, textAlign: widget.textAlign, style: widget.style),
      );
    } else if (complete || shown.length <= _fadeLength) {
      child = Text(shown, textAlign: widget.textAlign, style: widget.style);
    } else {
      final solid = shown.substring(0, shown.length - _fadeLength);
      final tail = shown.substring(shown.length - _fadeLength);
      child = Text.rich(
        TextSpan(
          style: widget.style,
          children: [
            TextSpan(text: solid),
            for (var g = 0; g < _fadeGroups; g++)
              TextSpan(
                text: tail.substring(
                  g * _charsPerGroup,
                  (g + 1) * _charsPerGroup,
                ),
                style: _faded(widget.style, (_fadeGroups - g) / _fadeGroups),
              ),
          ],
        ),
        textAlign: widget.textAlign,
      );
    }
    return _PacedScroll(
      text: text,
      complete: !widget.streaming,
      active: widget.current,
      playback: widget.playback,
      fade: (widget.style.fontSize ?? 36) * 1.25,
      child: child,
    );
  }

  /// [style] at [opacity], its shadows too, as a span's CSS opacity does.
  static TextStyle _faded(TextStyle style, double opacity) {
    final color = style.color ?? const Color(0xFF000000);
    return style.copyWith(
      color: color.withValues(alpha: color.a * opacity),
      shadows: [
        for (final s in style.shadows ?? const <Shadow>[])
          Shadow(
            color: s.color.withValues(alpha: s.color.a * opacity),
            offset: s.offset,
            blurRadius: s.blurRadius,
          ),
      ],
    );
  }
}

/// Seconds into the answer playing now and its length, or null.
typedef Playback = ({double elapsed, double duration})?;

/// Voice Satellite's reading-paced scroll (paced-scroll.js) for an answer
/// taller than its box: the text reaches its end about when the speech
/// does. Each frame the speed eases toward the pixels left over the
/// seconds of speech left, between 10 and 200 px/s. The seconds left come
/// from the player while it knows the answer's length (a streamed answer's
/// only once all of it has arrived), else from the script's estimate from
/// the words, counted from when the text is complete. Until the text is
/// complete or the speech has a clock, the scroll holds, since speech
/// starts at the top. The text fades out at an edge it runs past: at the
/// top once it has scrolled, at the bottom while more is below.
class _PacedScroll extends StatefulWidget {
  const _PacedScroll({
    required this.text,
    required this.complete,
    required this.active,
    required this.playback,
    required this.fade,
    required this.child,
  });

  /// How tall each edge's fade is, about a line of the text.
  final double fade;

  final String text;
  final bool complete;

  /// The turn in progress. A later turn's answer takes over the pacing.
  final bool active;
  final Playback Function() playback;
  final Widget child;

  @override
  State<_PacedScroll> createState() => _PacedScrollState();
}

const _minSpeed = 10.0;
const _maxSpeed = 200.0;
const _startSpeed = 30.0;
// Per 60 Hz frame, as the script eases.
const _ease = 0.12;
const _maxFrame = Duration(milliseconds: 100);

class _PacedScrollState extends State<_PacedScroll>
    with SingleTickerProviderStateMixin {
  final _controller = ScrollController();
  late final Ticker _ticker = createTicker(_tick);

  /// How far in each edge's fade is, 0..1: it grows over the first line
  /// scrolled (top) and shrinks over the last line left (bottom).
  double _top = 0;
  double _bottom = 0;
  Duration _last = Duration.zero;
  double _speed = 0;
  double _estimate = 0;

  /// Runs from the first frame the estimate paces, across the ticker's
  /// stops and starts.
  final _estimateClock = Stopwatch();

  @override
  void initState() {
    super.initState();
    if (widget.complete) {
      _finalize();
    } else {
      _nudge();
    }
    _fadeAfterLayout();
  }

  /// The fades once the text is laid out: its first layout sends no
  /// notification.
  void _fadeAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      final position = _controller.position;
      if (position.hasContentDimensions) _onScroll(position);
    });
  }

  @override
  void didUpdateWidget(_PacedScroll old) {
    super.didUpdateWidget(old);
    if (widget.text != old.text) _fadeAfterLayout();
    if (!widget.active) {
      _stop();
    } else if (widget.complete && (!old.complete || widget.text != old.text)) {
      _finalize();
    } else {
      _nudge();
    }
  }

  void _finalize() {
    _estimate = estimateSpeechSeconds(widget.text);
    _estimateClock
      ..stop()
      ..reset();
    _nudge();
  }

  /// The content may have grown: run, once it overflows, if the text is
  /// complete or the speech has a clock.
  void _nudge() {
    if (!widget.active || _ticker.isActive) return;
    if (!widget.complete && widget.playback() == null) return;
    _last = Duration.zero;
    _ticker.start();
  }

  /// Seconds of speech left: the player's, or the estimate's.
  double _remaining() {
    final playback = widget.playback();
    if (playback != null && playback.duration > 0) {
      // A live clock replaces the estimate: re-base it, so that if the
      // speech ends early the estimate does not resume midway.
      _estimateClock
        ..stop()
        ..reset();
      return playback.duration - playback.elapsed;
    }
    if (_estimate == 0) return 0;
    if (!_estimateClock.isRunning) _estimateClock.start();
    return _estimate - _estimateClock.elapsedMicroseconds / 1e6;
  }

  void _stop() {
    _ticker.stop();
    _last = Duration.zero;
  }

  void _tick(Duration elapsed) {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final max = position.maxScrollExtent;
    // Nothing overflows (yet): growth nudges it again.
    if (max <= 0) return _stop();
    if (_last == Duration.zero) {
      _last = elapsed;
      if (_speed == 0) _speed = _startSpeed;
      return;
    }
    var frame = elapsed - _last;
    if (frame > _maxFrame) frame = _maxFrame;
    _last = elapsed;
    final dt = frame.inMicroseconds / 1e6;
    final remaining = _remaining();
    final pos = position.pixels;
    final left = max - pos;
    if (remaining > 0.1 && left > 0) {
      final target = (left / remaining).clamp(_minSpeed, _maxSpeed);
      final ease = 1 - math.pow(1 - _ease, dt * 60).toDouble();
      _speed += (target - _speed) * ease;
    }
    final next = math.min(max, pos + _speed * dt);
    _controller.jumpTo(next);
    // At the end; text that grows past it restarts the scroll.
    if (next >= max) _stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _controller.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollMetrics metrics) {
    final fade = math.max(1.0, widget.fade);
    final top = (metrics.pixels / fade).clamp(0.0, 1.0);
    final bottom = ((metrics.maxScrollExtent - metrics.pixels) / fade).clamp(
      0.0,
      1.0,
    );
    if (top != _top || bottom != _bottom) {
      setState(() {
        _top = top;
        _bottom = bottom;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _onScroll(n.metrics),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) => _onScroll(n.metrics),
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) {
              final edge = bounds.height > 0
                  ? (widget.fade / bounds.height).clamp(0.0, 0.5)
                  : 0.0;
              // Opacity rises with the square of the distance from the
              // edge: a straight ramp leaves the outer rows at a visible
              // tenth or so, a faint line of the next row's tops.
              const steps = [0.0, 0.25, 0.5, 0.75, 1.0];
              Color at(double amount, double t) =>
                  Color.fromRGBO(0, 0, 0, 1 - amount * (1 - t * t));
              return LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  for (final t in steps) at(_top, t),
                  for (final t in steps.reversed) at(_bottom, t),
                ],
                stops: [
                  for (final t in steps) edge * t,
                  for (final t in steps.reversed) 1 - edge * t,
                ],
              ).createShader(bounds);
            },
            // The mask covers the box exactly, and where its edge falls
            // inside a pixel (a fractional device scale) that row is only
            // partly masked: the text stops a pixel short of it.
            child: ClipRect(
              clipper: const _InsetClip(),
              child: SingleChildScrollView(
                controller: _controller,
                physics: const ClampingScrollPhysics(),
                child: widget.child,
              ),
            ),
          ),
        ),
      );
}

/// A box's rect less a pixel at the top and the bottom.
class _InsetClip extends CustomClipper<Rect> {
  const _InsetClip();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, 1, size.width, math.max(1, size.height - 1));

  @override
  bool shouldReclip(_InsetClip oldClipper) => false;
}
