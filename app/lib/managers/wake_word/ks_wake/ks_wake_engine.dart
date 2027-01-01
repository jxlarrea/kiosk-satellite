import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import '../engine.dart';
import '../isolate_engine.dart';
import '../model_source.dart';
import 'ks_wake_isolate.dart';

/// Native KS-Wake two-stage QAT INT8 wake word and stop word engine.
///
/// Runs the shared 10 ms front-end and Stage 1 phonetic-articulatory backbone
/// plus per-keyword WFST lattices and Stage 2 bidirectional span verifiers
/// inside [ksWakeIsolateEntry] via `libks_wake.so`, returning sample-accurate
/// wake-word end boundaries for pre-roll trimming.
class KsWakeEngine extends IsolateWakeEngine {
  KsWakeEngine(
    super.log, {
    Future<Directory> Function()? cacheDirectory,
    Future<Uint8List> Function(String url)? reader,
    super.mic,
    super.spawner,
    super.micPermission,
  }) : _cacheDirectory = cacheDirectory ?? _defaultCacheDirectory,
       _reader = reader ?? readModelBytes;

  static const backboneAssetUrl =
      'asset:///assets/wake_words/ks_wake/ks_wake_backbone_v3_q8.kswake';
  static const _headerCompareBytes = 24;

  final Future<Directory> Function() _cacheDirectory;
  final Future<Uint8List> Function(String url) _reader;
  final Set<String> _loadedIds = {};

  /// The files the running engine loaded, by model id, and the digests of
  /// those someone asked about.
  final Map<String, String> _paths = {};
  final Map<String, Future<String?>> _digests = {};

  /// The shared backbone's id for [modelSha256].
  static const backboneId = 'backbone';

  static Future<Directory> _defaultCacheDirectory() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/ks_wake_models');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  @override
  String get tag => 'ks_wake';

  @override
  WakeWordEngineType get engineType => WakeWordEngineType.ksWake;

  @override
  void Function(SendPort) get isolateEntry => ksWakeIsolateEntry;

  @override
  bool get wakeEndIsAligned => true;

  @override
  String? modelPrecision(String id) => _loadedIds.contains(id) ? 'int8' : null;

  @override
  Future<String?> modelSha256(String id) async {
    final path = _paths[id];
    if (path == null) return null;
    return _digests.putIfAbsent(id, () => _digest(path));
  }

  // Off the main isolate: it is asked for while a voice turn starts.
  static Future<String?> _digest(String path) async {
    try {
      return await Isolate.run(
        () => '${sha256.convert(File(path).readAsBytesSync())}',
      );
    } catch (_) {
      return null;
    }
  }

  Future<String> _materialize(Directory dir, String name, String url) async {
    final bytes = await _reader(url);
    if (bytes.length < _headerCompareBytes) {
      throw StateError('KS-Wake model "$name" is truncated');
    }
    final target = File('${dir.path}/$name');
    if (await target.exists() && await target.length() == bytes.length) {
      final raf = await target.open();
      try {
        final existingHdr = await raf.read(_headerCompareBytes);
        var same = existingHdr.length == _headerCompareBytes;
        for (var i = 0; same && i < _headerCompareBytes; i++) {
          if (existingHdr[i] != bytes[i]) same = false;
        }
        if (same) return target.path;
      } finally {
        await raf.close();
      }
    }
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(target.path);
    return target.path;
  }

  @override
  Future<WakeModelPayload?> loadModels(WakeWordConfig config) async {
    _loadedIds.clear();
    _paths.clear();
    _digests.clear();
    final dir = await _cacheDirectory();
    final String backbonePath;
    try {
      backbonePath = await _materialize(
        dir,
        'ks_wake_backbone_v3_q8.kswake',
        backboneAssetUrl,
      );
      _paths[backboneId] = backbonePath;
    } catch (e) {
      log.error(tag, 'failed to prepare backbone: $e');
      return null;
    }

    final models = <Map<String, Object>>[];
    for (final ref in config.models) {
      try {
        final path = await _materialize(
          dir,
          '${ref.id}.kswake',
          ref.manifestUrl,
        );
        _loadedIds.add(ref.id);
        _paths[ref.id] = path;
        models.add({
          'id': ref.id,
          'wakeWord': ref.wakeWord,
          'path': path,
          'thresholdOffset': ref.thresholdOffset,
        });
        log.info(tag, 'prepared "${ref.id}" (int8)');
      } catch (e) {
        log.error(tag, 'failed to prepare "${ref.id}": $e');
      }
    }

    var hasStop = false;
    final stopRef = config.stopModel;
    if (stopRef != null && models.isNotEmpty) {
      try {
        final path = await _materialize(
          dir,
          '${stopRef.id}.kswake',
          stopRef.manifestUrl,
        );
        _loadedIds.add(stopRef.id);
        _paths[stopRef.id] = path;
        models.add({
          'id': stopRef.id,
          'wakeWord': stopRef.wakeWord,
          'path': path,
          'thresholdOffset': stopRef.thresholdOffset,
          'stop': true,
        });
        hasStop = true;
        log.info(tag, 'prepared stop model "${stopRef.id}" (int8)');
      } catch (e) {
        log.error(tag, 'failed to prepare stop model "${stopRef.id}": $e');
      }
    }

    return WakeModelPayload(
      models: models,
      hasStopModel: hasStop,
      extraInit: {'backbonePath': backbonePath},
    );
  }
}
