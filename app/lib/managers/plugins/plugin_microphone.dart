import 'dart:async';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/command_registry.dart';
import '../../core/event_bus.dart';
import '../../core/events.dart';
import '../../core/logging.dart';
import '../../core/permissions.dart';
import '../audio/mic_hub.dart';
import '../settings/settings_manager.dart';

/// The shared microphone for plugins declaring the `microphone` capability.
///
/// PCM frames stay on the Android side (`MicRecorder` -> `PluginMicrophoneFrames`),
/// while this coordinator owns policy: the OS permission check, holding
/// [MicHub] open for non-passive claims, and pausing frame delivery while the
/// satellite is muted, a web page holds `getUserMedia` or Battery Saver pauses
/// background audio. Multiple plugins may listen at once.
class PluginMicrophone {
  PluginMicrophone({
    required this.bus,
    required this.commands,
    required this.settings,
    required this.log,
    MicHub? hub,
    Stream<Uint8List> Function()? micStream,
    Future<bool> Function()? permitted,
  }) : _hub = hub ?? MicHub.instance,
       _micStream = micStream ?? (() => (hub ?? MicHub.instance).stream()),
       _permitted = permitted ?? _defaultPermitted;

  final EventBus bus;
  final CommandRegistry commands;
  final SettingsManager settings;
  final Logger log;
  final MicHub _hub;
  final Stream<Uint8List> Function() _micStream;
  final Future<bool> Function() _permitted;

  /// Tells the plugin bridge that a claim ended here. Set by the plugin
  /// manager.
  void Function(Map<String, Object?> args)? notifyClosed;

  /// Tells the plugin bridge whether frame delivery is paused. Set by the
  /// plugin manager.
  void Function(Map<String, Object?> args)? notifyPaused;

  final _claims =
      <String, ({String id, String session, int claim, bool passive})>{};
  final _subs = <StreamSubscription<Object?>>[];
  StreamSubscription<Uint8List>? _micSub;
  Future<void> _pending = Future.value();
  bool _wakeMuted = false;
  bool _disposed = false;
  bool? _lastPausedSent;

  /// Frame delivery and any plugin hold on the shared capture pause while the
  /// satellite is muted, a browser page holds the microphone or Battery Saver
  /// pauses background audio.
  bool get paused =>
      _wakeMuted ||
      settings.batterySaverState.pauseBackgroundAudio ||
      _hub.browserCapturing.value;

  bool get _holdWanted =>
      !_disposed && !paused && _claims.values.any((c) => !c.passive);

  static Future<bool> _defaultPermitted() async =>
      await Permission.microphone.isGranted ||
      await ensureOsPermission(Permission.microphone);

  Future<void> init() async {
    final wake = await commands.execute('getWakeWordState', const {});
    if (wake.ok && wake.data is Map) {
      _wakeMuted = (wake.data as Map)['muted'] == true;
    }
    _subs
      ..add(
        bus.on<WakeWordStateChanged>().listen((e) {
          if (_wakeMuted == e.muted) return;
          _wakeMuted = e.muted;
          _onPolicyChanged();
        }),
      )
      ..add(bus.on<BatterySaverChanged>().listen((_) => _onPolicyChanged()));
    _hub.browserCapturing.addListener(_onPolicyChanged);
    _pushPaused(force: true);
  }

  void _pushPaused({bool force = false}) {
    final current = paused;
    if (!force && _lastPausedSent == current) return;
    _lastPausedSent = current;
    notifyPaused?.call({'paused': current});
  }

  void _onPolicyChanged() {
    _pushPaused();
    _sync();
  }

  /// A plugin's `openMicrophone`. Answers null when the claim stands,
  /// otherwise the reason it closed. Opening again updates the plugin's own
  /// claim in place.
  Future<String?> open(Map args) async {
    final id = args['id'];
    final session = args['session'];
    final number = args['claim'];
    final passive = args['passive'];
    if (id is! String ||
        session is! String ||
        number is! int ||
        passive is! bool) {
      return 'microphone_failed';
    }
    if (args['hasMicrophone'] == false) return 'no_microphone';
    final claim = (id: id, session: session, claim: number, passive: passive);
    _claims[id] = claim;
    if (!passive) {
      final ok = await _permitted();
      // Closed or replaced while waiting on the permission check.
      if (_disposed || _claims[id] != claim) return null;
      if (!ok) {
        _claims.remove(id);
        _sync();
        log.info('plugin:$id', 'microphone permission');
        return 'permission';
      }
    }
    _pushPaused(force: true);
    _sync();
    log.info(
      'plugin:$id',
      passive ? 'microphone open (passive)' : 'microphone open',
    );
    return null;
  }

  /// A plugin's `closeMicrophone`, or the bridge ending the claim.
  void close(Map args) {
    final id = args['id'];
    if (id is! String) return;
    final current = _claims[id];
    if (current == null ||
        current.session != args['session'] ||
        (args['claim'] is int && args['claim'] != current.claim)) {
      return;
    }
    _claims.remove(id);
    log.info('plugin:$id', 'microphone closed');
    _sync();
  }

  void _sync() {
    _pending = _pending.then((_) async {
      if (!_holdWanted) {
        final sub = _micSub;
        _micSub = null;
        await sub?.cancel();
        return;
      }
      if (_micSub != null) return;
      _micSub = _micStream().listen((_) {}, onError: _onMicError);
    }).catchError((Object e) {
      _onMicError(e);
    });
  }

  void _onMicError(Object error) {
    final sub = _micSub;
    _micSub = null;
    unawaited(sub?.cancel());
    final reason = error is PlatformException && error.code == 'permission'
        ? 'permission'
        : 'microphone_failed';
    final active = _claims.values.where((c) => !c.passive).toList();
    for (final claim in active) {
      _claims.remove(claim.id);
      log.warn('plugin:${claim.id}', 'microphone $reason: $error');
      notifyClosed?.call({
        'id': claim.id,
        'session': claim.session,
        'claim': claim.claim,
        'reason': reason,
      });
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _hub.browserCapturing.removeListener(_onPolicyChanged);
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    _claims.clear();
    _sync();
    await _pending;
  }
}
