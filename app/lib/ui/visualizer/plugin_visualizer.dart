import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../app_container.dart';
import '../../core/events.dart';
import '../../managers/sendspin/visualizer_manager.dart';
import '../../managers/settings/definitions.dart' as defs;
import '../lyrics_view.dart';
import '../plugin_overlay.dart' show pluginOverlayTheme;
import '../plugin_screensaver.dart' show pluginScreensaverAssetUrl;
import '../ui_scale.dart' show UiScaleScope;
import 'scene.dart';

/// The stage as a plugin reads it, for its view or its page.
Map<String, Object?> visualizerStage(
  VisualizerScene scene, {
  required bool drawsCover,
  required String layout,
  required String? panel,
}) {
  List<double> sides(Rect r) => [r.left, r.top, r.right, r.bottom];
  return {
    'width': scene.bounds.width,
    'height': scene.bounds.height,
    'focus': sides(scene.focus),
    'cover': drawsCover && scene.cover != null ? sides(scene.cover!) : null,
    'layout': layout,
    'panel': panel,
    'colors': [for (final color in scene.colors) color.toARGB32()],
    'intensity': scene.intensity,
  };
}

/// The stage in a page's terms: boxes with a position and a size, and CSS
/// colors.
Map<String, Object?> visualizerPageStage(Map<String, Object?> stage) {
  Object? box(Object? sides) => sides is List<double>
      ? {
          'x': sides[0],
          'y': sides[1],
          'width': sides[2] - sides[0],
          'height': sides[3] - sides[1],
        }
      : null;
  return {
    ...stage,
    'focus': box(stage['focus']),
    'cover': box(stage['cover']),
    'colors': [
      for (final color in stage['colors'] as List<int>)
        '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
    ],
  };
}

/// A plugin's visualizer: its Android view or its page. It gets the stage,
/// the song and the sound. The words and buttons stay Kiosk Satellite's,
/// and so does the fade that keeps it from running under them.
class PluginVisualizer extends StatefulWidget {
  const PluginVisualizer({
    super.key,
    required this.container,
    required this.plugin,
    required this.scene,
    required this.shown,
    required this.art,
    required this.layout,
    required this.panel,
  });

  final AppContainer container;

  /// What the plugin published (PluginManager.visualizers).
  final Map<String, Object?> plugin;
  final ValueListenable<VisualizerScene?> scene;
  final ValueListenable<bool> shown;
  final Uint8List? art;
  final String layout;
  final String? panel;

  @override
  State<PluginVisualizer> createState() => _PluginVisualizerState();
}

class _PluginVisualizerState extends State<PluginVisualizer> {
  AppContainer get c => widget.container;
  bool get _page => widget.plugin['entry'] is String;

  int? _view;
  InAppWebViewController? _controller;
  bool _failed = false;
  VisualizerSound? _sound;
  Timer? _lyrics;
  StreamSubscription<ActivityAttached>? _attached;

  /// A re-created Activity takes the views with it, so they are built
  /// again.
  int _epoch = 0;

  Object? _sentTrack;
  bool? _sentPlaying;

  bool get _ready => _page ? _controller != null : _view != null;

  @override
  void initState() {
    super.initState();
    widget.scene.addListener(_sendStage);
    widget.shown.addListener(_onShown);
    c.sendspin.nowPlaying.addListener(_onNowPlaying);
    c.sendspin.lyrics.addListener(_onNowPlaying);
    _attached = c.bus.on<ActivityAttached>().listen((_) {
      if (mounted) setState(() => _forget(++_epoch));
    });
  }

  @override
  void didUpdateWidget(PluginVisualizer old) {
    super.didUpdateWidget(old);
    if (!identical(old.art, widget.art)) _sendCover();
    if (old.layout != widget.layout || old.panel != widget.panel) _sendStage();
  }

  @override
  void dispose() {
    widget.scene.removeListener(_sendStage);
    widget.shown.removeListener(_onShown);
    c.sendspin.nowPlaying.removeListener(_onNowPlaying);
    c.sendspin.lyrics.removeListener(_onNowPlaying);
    unawaited(_attached?.cancel());
    _lyrics?.cancel();
    _sound?.close();
    super.dispose();
  }

  void _forget(int _) {
    _view = null;
    _controller = null;
    _sound?.close();
    _sound = null;
    _sentTrack = null;
    _sentPlaying = null;
  }

  /// The view or the page is up: tell it everything it missed.
  void _start() {
    _sendStage();
    _sendCover();
    _onNowPlaying();
    _onShown();
  }

  void _onShown() {
    final shown = widget.shown.value && _ready;
    if (_page) {
      // A page's sound goes through here, a view's never leaves Android.
      if (shown && _sound == null) {
        final spec = widget.plugin;
        _sound = c.visualizer.listen(
          (data) => _tell('audio', data as String),
          page: true,
          bands: (spec['bands'] as num?)?.toInt() ?? 64,
          fps: (spec['fps'] as num?)?.toInt() ?? 60,
          waveform: spec['waveform'] == true,
          fft: spec['fft'] == true,
          microphoneSound: spec['microphone'] == true,
        );
      } else if (!shown) {
        _sound?.close();
        _sound = null;
      }
    }
    _followLyrics();
  }

  void _followLyrics() {
    final wanted =
        widget.shown.value &&
        _ready &&
        c.sendspin.lyrics.value.isNotEmpty &&
        c.sendspin.nowPlaying.value?['playing'] == true;
    if (!wanted) {
      _lyrics?.cancel();
      _lyrics = null;
    } else {
      _lyrics ??= Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => _sendTrack(),
      );
    }
  }

  void _onNowPlaying() {
    if (!_ready) return;
    _sendTrack();
    final playing = c.sendspin.nowPlaying.value?['playing'] == true;
    if (playing != _sentPlaying) {
      _sentPlaying = playing;
      _page
          ? unawaited(_tell('playing', '$playing'))
          : _call('viewPlaying', {'playing': playing});
    }
    _followLyrics();
  }

  void _sendStage() {
    final scene = widget.scene.value;
    if (scene == null || !_ready) return;
    final stage = visualizerStage(
      scene,
      drawsCover: widget.plugin['drawsCover'] == true,
      layout: widget.layout,
      panel: widget.panel,
    );
    _page
        ? unawaited(_tell('stage', jsonEncode(visualizerPageStage(stage))))
        : _call('viewStage', stage);
  }

  void _sendTrack() {
    final now = c.sendspin.nowPlaying.value;
    final track = {
      'title': '${now?['title'] ?? ''}',
      'artist': '${now?['artist'] ?? ''}',
      'album': '${now?['album'] ?? ''}',
      'lyric': currentLyric(c),
      'durationMs': (now?['durationMs'] as num?)?.toInt() ?? 0,
    };
    final text = jsonEncode(track);
    if (text == _sentTrack) return;
    _sentTrack = text;
    _page ? unawaited(_tell('track', text)) : _call('viewTrack', track);
  }

  void _sendCover() {
    if (!_ready) return;
    final art = widget.art;
    if (!_page) {
      _call('viewCover', {'bytes': art});
      return;
    }
    unawaited(
      _tell(
        'cover',
        art == null
            ? 'null'
            : jsonEncode(
                'data:${pictureMime(art)};base64,${base64Encode(art)}',
              ),
      ),
    );
  }

  void _call(String method, Map<String, Object?> args) => unawaited(
    VisualizerManager.channel
        .invokeMethod<void>(method, {...args, 'view': _view})
        .catchError((Object _) {}),
  );

  Future<void> _tell(String what, String json) async {
    try {
      await _controller?.evaluateJavascript(
        source: 'window.__ksVisualizer&&window.__ksVisualizer("$what",$json)',
      );
    } catch (_) {
      // The page is going away.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const SizedBox.expand();
    final scale = UiScaleScope.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        KeyedSubtree(
          key: ValueKey((scale, _epoch)),
          child: _page ? _webPage() : _androidView(context, scale),
        ),
        ValueListenableBuilder(
          valueListenable: widget.scene,
          builder: (context, scene, _) => scene == null || !scene.fades
              ? const SizedBox.shrink()
              : _Fade(scene: scene),
        ),
      ],
    );
  }

  Widget _androidView(BuildContext context, double scale) => AndroidView(
    viewType: 'kiosk_satellite/plugin_visualizer',
    creationParams: {
      'id': widget.plugin['pluginId'],
      'session': widget.plugin['session'],
      'key': widget.plugin['key'],
      'generation': widget.plugin['generation'],
      'scale': scale,
      'theme': c.plugins.overlayTheme(pluginOverlayTheme(Theme.of(context))),
    },
    creationParamsCodec: const StandardMessageCodec(),
    hitTestBehavior: PlatformViewHitTestBehavior.transparent,
    onPlatformViewCreated: (id) {
      if (!mounted) return;
      _view = id;
      _start();
    },
  );

  Widget _webPage() {
    // The spec's fields are the renderer's own, as a screensaver's are.
    final url = pluginScreensaverAssetUrl(widget.plugin);
    if (url == null) return const SizedBox.expand();
    return InAppWebView(
      initialUrlRequest: URLRequest(url: WebUri.uri(url)),
      initialUserScripts: UnmodifiableListView([
        UserScript(
          source: visualizerPageScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
      ]),
      initialSettings: InAppWebViewSettings(
        useHybridComposition: !c.settings.get(defs.legacyWebView),
        transparentBackground: true,
        webViewAssetLoader: WebViewAssetLoader(
          domain: url.host,
          httpAllowed: false,
          pathHandlers: [
            InternalStoragePathHandler(
              path: '/assets/',
              directory: widget.plugin['assetDirectory'] as String,
            ),
          ],
        ),
        javaScriptEnabled: true,
        javaScriptBridgeEnabled: false,
        blockNetworkLoads: true,
        allowFileAccess: false,
        allowContentAccess: false,
        allowFileAccessFromFileURLs: false,
        allowUniversalAccessFromFileURLs: false,
        domStorageEnabled: false,
        supportZoom: false,
        disableDefaultErrorPage: true,
        useShouldOverrideUrlLoading: true,
        mediaPlaybackRequiresUserGesture: true,
      ),
      shouldOverrideUrlLoading: (_, action) async =>
          action.request.url?.origin == url.origin &&
              action.request.url?.path == url.path
          ? NavigationActionPolicy.ALLOW
          : NavigationActionPolicy.CANCEL,
      onPermissionRequest: (_, request) async => PermissionResponse(
        resources: request.resources,
        action: PermissionResponseAction.DENY,
      ),
      onCreateWindow: (_, action) async => false,
      onLoadStop: (controller, _) {
        if (!mounted) return;
        _controller = controller;
        _start();
      },
      onRenderProcessGone: (_, detail) {
        if (!mounted) return;
        c.log.warn('visualizer', 'the page of a plugin visualizer crashed');
        setState(() {
          _forget(0);
          _failed = true;
        });
      },
    );
  }
}

/// `window.ksVisualizer` for a plugin's page. A handler set after its first
/// call still gets the latest value, so the order of the page's scripts does
/// not matter.
const visualizerPageScript = '''
(function () {
  if (window.ksVisualizer) return;
  var last = {}, on = {}, track = { cover: null };
  var api = {};
  ['stage', 'track', 'playing', 'audio'].forEach(function (name) {
    Object.defineProperty(api, 'on' + name, {
      get: function () { return on[name] || null; },
      set: function (f) { on[name] = f; if (typeof f === 'function' && name in last && name !== 'audio') f(last[name]); }
    });
    Object.defineProperty(api, name, { get: function () { return last[name]; } });
  });
  window.ksVisualizer = api;
  Object.defineProperty(window, '__ksVisualizer', { value: function (name, value) {
    if (name === 'track' || name === 'cover') {
      track = Object.assign({}, track, name === 'cover' ? { cover: value } : value);
      name = 'track'; value = track;
    }
    last[name] = value;
    if (typeof on[name] === 'function') on[name](value);
  } });
})();
''';

/// Keeps a plugin's drawing out from under the words beside it.
class _Fade extends StatelessWidget {
  const _Fade({required this.scene});

  final VisualizerScene scene;

  @override
  Widget build(BuildContext context) {
    final focus = scene.focus;
    final from = focus.left + focus.width * .62;
    final to = focus.left + focus.width * 1.05;
    return Stack(
      children: [
        Positioned(
          left: from,
          width: to - from,
          top: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  scene.ground.withValues(alpha: 0),
                  scene.ground.withValues(alpha: .92),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: to,
          right: 0,
          top: 0,
          bottom: 0,
          child: ColoredBox(color: scene.ground.withValues(alpha: .92)),
        ),
      ],
    );
  }
}
