import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../../core/permissions.dart';
import '../audio/mic_hub.dart';
import '../settings/settings_manager.dart';

/// The type of a picture, read from its first bytes.
String pictureMime(Uint8List bytes) => switch (bytes) {
  [0x89, 0x50, 0x4E, 0x47, ...] => 'image/png',
  [0x52, 0x49, 0x46, 0x46, ...] => 'image/webp',
  [0x47, 0x49, 0x46, ...] => 'image/gif',
  _ => 'image/jpeg',
};

/// Where the music on Now Playing is made (SendspinManager.musicOrigin).
enum MusicOrigin { kiosk, plugin, elsewhere }

/// One look at the music, for the built-in visualizers (VisualizerBridge).
class SoundFrame {
  SoundFrame(this.values) : bands = (values.length - _head) ~/ 2;

  /// No sound at all.
  SoundFrame.silent([this.bands = 64])
    : values = Float32List(_head + bands * 2);

  static const _head = 6;

  final Float32List values;

  /// Bands per channel, low to high.
  final int bands;

  double get loudness => values[0];
  double get bass => values[1];
  double get mid => values[2];
  double get treble => values[3];

  /// 1 as a hit lands, falling to 0.
  double get onset => values[4];
  bool get beat => values[5] > 0;
  double left(int band) => values[_head + band];
  double right(int band) => values[_head + bands + band];
}

/// Which music visualizer Now Playing draws and whether it can draw one
/// now, plus the way its sound comes in. The sound is measured on the
/// Android side (PlaybackAudio), and only while a view listens.
class VisualizerManager extends Manager {
  VisualizerManager(
    super.bus,
    super.commands,
    super.log,
    this._settings, {
    required this.nowPlaying,
    required this.origin,
    Stream<Uint8List> Function()? micStream,
    Future<PermissionOutcome> Function()? micPermission,
    ValueListenable<bool>? browserCapturing,
  }) : _micStream = micStream ?? MicHub.instance.stream,
       _micPermission =
           micPermission ?? (() => requestOsPermission(Permission.microphone)),
       _browserCapturing = browserCapturing ?? MicHub.instance.browserCapturing;

  static const channel = MethodChannel('kiosk_satellite/visualizer');

  final SettingsManager _settings;
  final ValueListenable<Map<String, Object?>?> nowPlaying;
  final MusicOrigin Function() origin;
  final Stream<Uint8List> Function() _micStream;
  final Future<PermissionOutcome> Function() _micPermission;
  final ValueListenable<bool> _browserCapturing;

  /// The visualizers plugins publish (PluginManager.visualizers).
  ValueListenable<Map<String, Map<String, Object?>>> plugins = ValueNotifier(
    const {},
  );

  /// A visualizer's picture for the picker in Remote Admin, wired by the
  /// composition root: the app draws the built-in ones and plugins bring
  /// their own.
  Future<Uint8List?> Function(String style)? picture;

  @override
  String get name => 'visualizer';

  /// Whether Now Playing draws the visualizer: it is on and its sound can
  /// be measured. False leaves the view the way it is without one.
  final showing = ValueNotifier<bool>(false);

  /// Bumped when the pick or a plugin's own visualizer changes.
  final revision = ValueNotifier<int>(0);

  final _subs = <StreamSubscription<Object?>>[];
  StreamSubscription<Uint8List>? _micSub;
  bool _micAsking = false;
  bool _micRefused = false;
  bool _micSent = false;
  bool _muted = false;
  bool _kioskPlaying = false;

  /// The followed plugin player's sound has gone through this kiosk, so
  /// its pauses keep the visualizer.
  bool _pluginHeard = false;

  /// The visualizers on screen.
  int _views = 0;

  bool get enabled => _settings.get(sendspinVisualizer);

  /// The visualizer to draw: `halo`, `ridge` or a plugin's. Halo stands in
  /// for a plugin's that is not running.
  String get style {
    final value = _settings.get(sendspinVisualizerStyle);
    if (!isPluginVisualizer(value)) return value;
    return plugins.value.containsKey(value) ? value : 'halo';
  }

  /// What the plugin published for [style], null for a built-in one.
  Map<String, Object?>? get pluginStyle => plugins.value[style];

  /// The visualizer draws the album art itself, or around it.
  bool get drawsCover => switch (style) {
    'halo' => true,
    'ridge' => false,
    _ => pluginStyle?['drawsCover'] == true,
  };

  bool get _heardHere {
    if (_kioskPlaying) return true;
    return switch (origin()) {
      MusicOrigin.kiosk => true,
      MusicOrigin.plugin => _pluginHeard,
      MusicOrigin.elsewhere => false,
    };
  }

  /// The microphone may be used for this: the option is on and nothing
  /// silences it.
  bool get _micAllowed =>
      _settings.get(sendspinVisualizerMicrophone) &&
      !_micRefused &&
      !_muted &&
      !_browserCapturing.value &&
      !_settings.batterySaverState.pauseBackgroundAudio;

  @override
  Future<void> init() async {
    channel.setMethodCallHandler(_onCall);
    try {
      _kioskPlaying = await channel.invokeMethod<bool>('playing') ?? false;
    } catch (_) {
      // No native side: a test, or a platform without it.
    }
    final wake = await commands.execute('getWakeWordState', const {});
    if (wake.ok && wake.data is Map) {
      _muted = (wake.data as Map)['muted'] == true;
    }
    _subs
      ..add(
        bus.on<SettingChanged>().listen((e) {
          if (!e.key.startsWith('sendspin.visualizer')) return;
          if (e.key == sendspinVisualizerMicrophone.key) {
            _micRefused = false;
            // Asked for as it is turned on, not when the music starts.
            if (e.value == true) unawaited(_askMicrophone());
          }
          if (e.key == sendspinVisualizerStyle.key) revision.value++;
          _refresh();
        }),
      )
      ..add(
        bus.on<WakeWordStateChanged>().listen((e) {
          _muted = e.muted;
          _refresh();
        }),
      )
      ..add(bus.on<BatterySaverChanged>().listen((_) => _refresh()));
    commands.register(
      Command(
        name: 'getVisualizerPicture',
        description: 'The picture a visualizer has in the picker.',
        handler: (p) async {
          final bytes = await picture?.call('${p['id'] ?? ''}');
          return CommandResult.ok(
            bytes == null
                ? null
                : {'mime': pictureMime(bytes), 'data': base64Encode(bytes)},
          );
        },
        params: const {'id': 'A value of sendspin.visualizer_style'},
      ),
    );
    nowPlaying.addListener(_refresh);
    plugins.addListener(_onPlugins);
    _browserCapturing.addListener(_refresh);
    _refresh();
  }

  void _onPlugins() {
    if (!isPluginVisualizer(_settings.get(sendspinVisualizerStyle))) return;
    revision.value++;
  }

  void _refresh() {
    if (origin() != MusicOrigin.plugin) {
      _pluginHeard = false;
    } else if (_kioskPlaying) {
      _pluginHeard = true;
    }
    final here = _heardHere;
    showing.value = enabled && (here || _micAllowed);
    _syncMicrophone(
      showing.value &&
          !here &&
          _views > 0 &&
          nowPlaying.value?['playing'] == true,
    );
  }

  Future<bool> _askMicrophone() async {
    if (_micAsking) return false;
    _micAsking = true;
    try {
      return await _micPermission() == PermissionOutcome.granted;
    } catch (_) {
      return false;
    } finally {
      _micAsking = false;
    }
  }

  void _syncMicrophone(bool wanted) {
    if (wanted != _micSent) {
      _micSent = wanted;
      _send('microphone', {'on': wanted});
    }
    if (!wanted) {
      final sub = _micSub;
      _micSub = null;
      unawaited(sub?.cancel());
      return;
    }
    // Holding the shared capture open is enough: its sound is measured
    // where it is recorded.
    _micSub ??= _micStream().listen(
      (_) {},
      onError: (Object e) {
        log.warn(name, 'microphone unavailable: $e');
        unawaited(_micSub?.cancel());
        _micSub = null;
        _micRefused = true;
        _refresh();
      },
    );
  }

  /// Now Playing opened: another try at a microphone that was refused.
  void opened() {
    if (!_micRefused) return;
    _micRefused = false;
    _refresh();
  }

  /// A visualizer came on screen, or left. The microphone is only held
  /// while there is one.
  void attach() {
    _views++;
    _refresh();
  }

  void detach() {
    _views--;
    _refresh();
  }

  Future<void> toggle() => _settings.set(sendspinVisualizer, !enabled);

  int _nextId = 0;
  final _listeners = <int, FutureOr<void> Function(Object data)>{};

  /// Frames for a built-in visualizer or, with [page], for a plugin's page
  /// as JSON text. At most [fps] a second, and none while nothing sounds.
  /// The next one waits until [onData] is done with the last.
  VisualizerSound listen(
    FutureOr<void> Function(Object data) onData, {
    int bands = 64,
    int fps = 60,
    bool page = false,
    bool waveform = false,
    bool fft = false,
    bool microphoneSound = false,
  }) {
    final id = ++_nextId;
    _listeners[id] = onData;
    _send('listen', {
      'id': id,
      'page': page,
      'bands': bands,
      'fps': fps,
      'waveform': waveform,
      'fft': fft,
      'sound': microphoneSound,
    });
    return VisualizerSound._(this, id);
  }

  void _send(String method, Map<String, Object?> args) => unawaited(
    channel.invokeMethod<void>(method, args).catchError((Object _) {}),
  );

  Future<Object?> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'frame':
      case 'page':
        final args = call.arguments as List;
        final data = args[1];
        await _listeners[args[0]]?.call(
          data is List ? SoundFrame(_floats(data)) : data as Object,
        );
      case 'playing':
        _kioskPlaying = call.arguments == true;
        _refresh();
    }
    return null;
  }

  static Float32List _floats(List data) => data is Float32List
      ? data
      : Float32List.fromList([for (final v in data) (v as num).toDouble()]);

  @override
  Future<void> dispose() async {
    nowPlaying.removeListener(_refresh);
    plugins.removeListener(_onPlugins);
    _browserCapturing.removeListener(_refresh);
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    _listeners.clear();
    await _micSub?.cancel();
    _micSub = null;
  }
}

/// A view's hold on the sound. Close it when the view goes.
class VisualizerSound {
  VisualizerSound._(this._manager, this._id);

  final VisualizerManager _manager;
  final int _id;

  void setRate(int fps) => _manager._send('rate', {'id': _id, 'fps': fps});

  void close() {
    if (_manager._listeners.remove(_id) == null) return;
    _manager._send('unlisten', {'id': _id});
  }
}
