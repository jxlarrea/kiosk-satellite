/// The custom wake word models added to the kiosk: uploaded in the remote
/// admin or picked on the device, and passed from a fleet leader to its
/// followers. One folder per engine under the app's support directory:
///
///   ks_wake/        name.kswake
///   microwakeword/  name.json + name.tflite
///   vswakeword/     name.json + name.onnx
///   openwakeword/   name.onnx or name.tflite
///
/// A model is checked before it is kept: its manifest parses and its
/// weights load, so a bad file never reaches the engine.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:onnxruntime/onnxruntime.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import '../wake_word/engine.dart';
import '../wake_word/ks_wake/ks_wake_engine.dart' show KsWakeEngine;
import '../wake_word/ks_wake/ks_wake_ffi.dart';
import '../wake_word/model_source.dart' show readModelBytes;
import '../wake_word/mww/mww_manifest.dart';
import '../wake_word/oww/oww_isolate.dart' show loadOwwTflite;
import '../wake_word/oww/oww_model_store.dart' show isTfliteModel;
import '../wake_word/oww/oww_pipeline.dart';
import '../wake_word/oww/onnx_ir.dart';
import '../wake_word/vsww/manifest.dart';
import '../wake_word/vsww/ort_init.dart';
import 'wake_catalog.dart';

/// A model file refused, and why.
/// Why a file is refused: the English and the message that says it in the
/// kiosk's language, [code] its message id and [values] its placeholders.
class WakeModelError implements Exception {
  const WakeModelError(this.code, this.english, [this.values = const {}]);

  final String code;
  final String english;
  final Map<String, String> values;

  @override
  String toString() => english;
}

class RejectedWakeFile {
  const RejectedWakeFile(
    this.file,
    this.reason, {
    this.code = '',
    this.values = const {},
  });
  final String file;
  final String reason;

  final String code;
  final Map<String, String> values;

  Map<String, Object?> toJson() => {
    'file': file,
    'reason': reason,
    if (code.isNotEmpty) 'code': code,
    if (values.isNotEmpty) 'values': values,
  };
}

class CustomWakeModels {
  CustomWakeModels({
    required this.onChanged,
    required this.log,
    Directory? rootDir,
    Future<Uint8List> Function(String url)? modelReader,
  }) : _root = rootDir,
       _modelReader = modelReader ?? readModelBytes;

  /// The models changed: the engine and Home Assistant's selects follow.
  final void Function() onChanged;
  final void Function(String line) log;
  final Future<Uint8List> Function(String url) _modelReader;

  /// Largest file accepted. The biggest vsWakeWord models are a few MB.
  static const maxFileBytes = 64 * 1024 * 1024;

  static const _extensions = {'.kswake', '.json', '.tflite', '.onnx'};

  static final _ksWakeVersionSuffix = RegExp(
    r'_v\d+(?:_(?:q8|int8|dev))?$',
    caseSensitive: false,
  );

  /// The engines that take custom models: Amazon's listens only with the
  /// models the Echo image has.
  static final _engines = [
    for (final e in WakeWordEngineType.values)
      if (e != WakeWordEngineType.pryon) e,
  ];

  /// The models on the kiosk, complete ones only.
  List<CustomWakeWord> get models => _models;
  List<CustomWakeWord> _models = const [];

  /// Files and sizes of each model, by `folder/id`, for the lists.
  final _files = <String, List<({String name, int size})>>{};

  Directory? _root;

  Future<Directory> _dir([String? sub]) async {
    final root = _root ??= Directory(
      '${(await getApplicationSupportDirectory()).path}/custom_wake_words',
    );
    final dir = Directory(sub == null ? root.path : '${root.path}/$sub');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> init() => _reload(notify: false);

  // ── the list ───────────────────────────────────────────────────────────

  Future<void> _reload({bool notify = true}) async {
    final found = <CustomWakeWord>[];
    _files.clear();
    for (final engine in _engines) {
      final folder = engineFolder(engine);
      final dir = await _dir(folder);
      final names = <String, int>{
        await for (final f in dir.list())
          if (f is File) f.uri.pathSegments.last: await f.length(),
      };
      final stems = {for (final n in names.keys) _stem(n)}.toList()..sort();
      for (final stem in stems) {
        final json = names.containsKey('$stem.json');
        final String? weights = switch (engine) {
          WakeWordEngineType.ksWake =>
            names.containsKey('$stem.kswake') ? '$stem.kswake' : null,
          WakeWordEngineType.microWakeWord =>
            json && names.containsKey('$stem.tflite') ? '$stem.tflite' : null,
          WakeWordEngineType.vsWakeWord =>
            json && names.containsKey('$stem.onnx') ? '$stem.onnx' : null,
          WakeWordEngineType.openWakeWord =>
            names.containsKey('$stem.onnx')
                ? '$stem.onnx'
                : names.containsKey('$stem.tflite')
                ? '$stem.tflite'
                : null,
          WakeWordEngineType.pryon => null,
        };
        // Half a model: a fleet transfer still arriving, or a pair missing
        // its other file. Not offered until it is whole.
        if (weights == null) continue;
        final single =
            engine == WakeWordEngineType.openWakeWord ||
            engine == WakeWordEngineType.ksWake;
        final main = single ? weights : '$stem.json';
        found.add(
          CustomWakeWord(
            engine: engine,
            id: stem,
            phrase: await _phraseOf(engine, stem, File('${dir.path}/$main')),
            url: File('${dir.path}/$main').uri.toString(),
          ),
        );
        _files['$folder/$stem'] = [
          if (json && !single) (name: '$stem.json', size: names['$stem.json']!),
          (name: weights, size: names[weights]!),
        ];
      }
    }
    _models = found;
    if (notify) onChanged();
  }

  static String _stem(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }

  static String _ext(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(dot).toLowerCase() : '';
  }

  /// The phrase the model answers to: its manifest's wake word (or vsWakeWord's
  /// name), else the file name, title-cased when it reads like an id.
  static Future<String> _phraseOf(
    WakeWordEngineType engine,
    String stem,
    File main,
  ) async {
    var phrase = '';
    if (engine != WakeWordEngineType.openWakeWord &&
        engine != WakeWordEngineType.ksWake) {
      try {
        final json = jsonDecode(await main.readAsString());
        if (json is Map) {
          phrase = '${json['wake_word'] ?? json['name'] ?? ''}'.trim();
        }
      } catch (_) {}
    }
    var fallbackStem = stem;
    if (engine == WakeWordEngineType.ksWake) {
      final stripped = stem.replaceFirst(_ksWakeVersionSuffix, '');
      if (stripped.isNotEmpty) fallbackStem = stripped;
    }
    if (phrase.isEmpty || !phrase.contains(' ')) {
      phrase = wakeWordPhraseFor(phrase.isEmpty ? fallbackStem : phrase);
    }
    return phrase;
  }

  /// The models for the lists, with their files and sizes.
  List<Map<String, Object?>> describe() => [
    for (final m in _models)
      {
        'engine': engineFolder(m.engine),
        'id': m.id,
        'wakeWord': m.phrase,
        'files': [
          for (final f in _files['${engineFolder(m.engine)}/${m.id}'] ?? [])
            {'name': f.name, 'size': f.size},
        ],
      },
  ];

  // ── adding ─────────────────────────────────────────────────────────────

  /// Refuses what is not a model file name: no folders, only the four
  /// extensions.
  static WakeModelError? _checkName(String name) {
    if (name.isEmpty ||
        name.contains('/') ||
        name.contains(r'\') ||
        name.startsWith('.')) {
      return const WakeModelError('voiceModelNotFileName', 'Not a file name.');
    }
    if (!_extensions.contains(_ext(name))) {
      return const WakeModelError(
        'voiceModelBadExtension',
        'Only .kswake, .json, .tflite and .onnx files are models.',
      );
    }
    return null;
  }

  static WakeModelError _tooLarge(String name) => WakeModelError(
    'voiceModelTooLarge',
    '$name is larger than 64 MB.',
    {'name': name},
  );

  /// Takes one uploaded file into the staging folder, to be checked with
  /// the others of the same upload by [commit].
  Future<void> stage(String name, Stream<List<int>> body, int? length) async {
    final bad = _checkName(name);
    if (bad != null) throw bad;
    if (length != null && length > maxFileBytes) throw _tooLarge(name);
    final dir = await _dir('.staging');
    final part = File('${dir.path}/$name.part');
    final sink = part.openWrite();
    var written = 0;
    try {
      await for (final chunk in body) {
        written += chunk.length;
        if (written > maxFileBytes) throw _tooLarge(name);
        sink.add(chunk);
      }
      await sink.close();
    } catch (_) {
      await sink.close().catchError((_) {});
      await part.delete().catchError((_) => part);
      rethrow;
    }
    if (written == 0 || (length != null && written != length)) {
      await part.delete();
      throw WakeModelError(
        'voiceModelIncomplete',
        '$name arrived incomplete.',
        {'name': name},
      );
    }
    await part.rename('${dir.path}/$name');
  }

  /// A file picked on the device, into the staging folder.
  Future<void> stageCopy(String path) async {
    final file = File(path);
    await stage(
      file.uri.pathSegments.last,
      file.openRead(),
      await file.length(),
    );
  }

  /// Checks what was staged, keeps each complete and working model in its
  /// engine's folder (replacing one of the same name) and clears the
  /// staging folder. Returns the models kept and the files refused.
  Future<Map<String, Object?>> commit() async {
    final staging = await _dir('.staging');
    final files = <String, File>{
      await for (final f in staging.list())
        if (f is File && !f.path.endsWith('.part')) f.uri.pathSegments.last: f,
    };
    final byGroup = <String, (String, Map<String, File>)>{};
    for (final e in files.entries) {
      final stem = _stem(e.key);
      final ext = _ext(e.key);
      final key = ext == '.kswake' ? '$stem.kswake' : stem;
      final (_, group) = byGroup.putIfAbsent(key, () => (stem, {}));
      group[ext] = e.value;
    }
    final added = <Map<String, Object?>>[];
    final rejected = <RejectedWakeFile>[];
    for (final entry in byGroup.values) {
      final (stem, group) = entry;
      final names = [for (final f in group.values) f.uri.pathSegments.last];
      try {
        final (engine, keep) = await _classify(stem, group);
        final dir = await _dir(engineFolder(engine));
        // A model of the same name is replaced whole: a new .onnx must not
        // leave an old .tflite of the same openWakeWord name behind.
        await for (final old in dir.list()) {
          if (old is File && _stem(old.uri.pathSegments.last) == stem) {
            await old.delete();
          }
        }
        for (final f in keep) {
          await f.rename('${dir.path}/${f.uri.pathSegments.last}');
        }
        added.add({'engine': engineFolder(engine), 'id': stem});
        log('custom model ${engineFolder(engine)}/$stem added');
      } catch (err) {
        final reason = err is StateError ? err.message : '$err';
        for (final n in names) {
          rejected.add(
            err is WakeModelError
                ? RejectedWakeFile(
                    n,
                    reason,
                    code: err.code,
                    values: err.values,
                  )
                : RejectedWakeFile(n, reason),
          );
        }
        log('custom model $stem refused: $reason');
      }
    }
    await _clear(staging);
    if (added.isNotEmpty) await _reload();
    return {
      'added': added,
      'rejected': [for (final r in rejected) r.toJson()],
    };
  }

  Future<void> _clear(Directory dir) async {
    await for (final f in dir.list()) {
      await f.delete(recursive: true).catchError((_) => f);
    }
  }

  /// Which engine a group of files with one name is for, and the files to
  /// keep, once its model has loaded. Throws a [StateError] saying what is
  /// wrong.
  Future<(WakeWordEngineType, List<File>)> _classify(
    String stem,
    Map<String, File> group,
  ) async {
    final kswake = group['.kswake'];
    if (kswake != null) {
      await _check(_Check.ksWake, await kswake.readAsBytes());
      await _checkKsWakeNative(kswake);
      return (WakeWordEngineType.ksWake, [kswake]);
    }
    final json = group['.json'];
    final tflite = group['.tflite'];
    final onnx = group['.onnx'];
    if (json != null) {
      Object? manifest;
      try {
        manifest = jsonDecode(await json.readAsString());
      } catch (_) {
        throw WakeModelError(
          'voiceModelBadJson',
          '$stem.json is not valid JSON.',
          {'file': '$stem.json'},
        );
      }
      if (manifest is! Map) {
        throw WakeModelError(
          'voiceModelNotManifest',
          '$stem.json is not a manifest.',
          {'file': '$stem.json'},
        );
      }
      if (manifest['micro'] is Map || manifest['type'] == 'micro') {
        if (tflite == null) {
          throw WakeModelError(
            'voiceModelMwwNeedsTflite',
            'A microWakeWord model needs $stem.tflite too.',
            {'file': '$stem.tflite'},
          );
        }
        if (MwwManifest.fromJson(manifest.cast<String, Object?>()) == null) {
          throw WakeModelError(
            'voiceModelMwwBadManifest',
            '$stem.json is not a valid microWakeWord manifest.',
            {'file': '$stem.json'},
          );
        }
        await _check(_Check.micro, await tflite.readAsBytes());
        return (WakeWordEngineType.microWakeWord, [json, tflite]);
      }
      if (manifest['format'] == 'vs-wake-word-ctc-v1') {
        if (onnx == null) {
          throw WakeModelError(
            'voiceModelVswwNeedsOnnx',
            'A vsWakeWord model needs $stem.onnx too.',
            {'file': '$stem.onnx'},
          );
        }
        try {
          if (!VswwManifest.fromJson(manifest.cast<String, dynamic>()).isCtc) {
            throw const FormatException();
          }
        } catch (_) {
          throw WakeModelError(
            'voiceModelVswwBadManifest',
            '$stem.json is not a valid vsWakeWord manifest.',
            {'file': '$stem.json'},
          );
        }
        await _check(_Check.onnx, await onnx.readAsBytes());
        return (WakeWordEngineType.vsWakeWord, [json, onnx]);
      }
      throw WakeModelError(
        'voiceModelUnknownManifest',
        '$stem.json is neither a microWakeWord nor a vsWakeWord manifest.',
        {'file': '$stem.json'},
      );
    }
    // No manifest: an openWakeWord classifier, in either format.
    final model = onnx ?? tflite;
    if (model == null) {
      throw WakeModelError(
        'voiceModelNoModelFile',
        'No model file for $stem.',
        {'name': stem},
      );
    }
    if (onnx != null && tflite != null) {
      throw WakeModelError(
        'voiceModelBothFormats',
        'Add either $stem.onnx or $stem.tflite, not both.',
        {'onnx': '$stem.onnx', 'tflite': '$stem.tflite'},
      );
    }
    final bytes = await model.readAsBytes();
    try {
      await _check(_Check.oww, bytes);
    } catch (e) {
      if (tflite != null) {
        throw WakeModelError(
          'voiceModelNotOwwTflite',
          '$stem.tflite is not an openWakeWord model. A microWakeWord model '
              'needs its $stem.json too.',
          {'file': '$stem.tflite', 'json': '$stem.json'},
        );
      }
      rethrow;
    }
    return (WakeWordEngineType.openWakeWord, [model]);
  }

  /// Loads the model in a short lived isolate, off the UI.
  static Future<void> _check(_Check kind, Uint8List bytes) async {
    final error = await Isolate.run(() => _load(kind, bytes));
    if (error != null) {
      throw WakeModelError(error.code, error.english, error.values);
    }
  }

  /// When `libks_wake.so` is available, verifies that the native runtime
  /// accepts [kswake] as a keyword slot against the shared backbone.
  Future<void> _checkKsWakeNative(File kswake) async {
    if (KsWakeNativeBindings.load() == null) return;
    final root = await _dir();
    final cacheDir = Directory('${root.parent.path}/ks_wake_models');
    if (!await cacheDir.exists()) await cacheDir.create(recursive: true);
    final backboneFile = File('${cacheDir.path}/ks_wake_backbone_v3_q8.kswake');
    if (!await backboneFile.exists()) {
      final bytes = await _modelReader(KsWakeEngine.backboneAssetUrl);
      final tmp = File('${backboneFile.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(backboneFile.path);
    }
    final backbonePath = backboneFile.path;
    final keywordPath = kswake.path;
    final error = await Isolate.run(
      () => _loadKsWakeNative(backbonePath, keywordPath),
    );
    if (error != null) {
      throw WakeModelError(error.code, error.english, error.values);
    }
  }

  Future<void> _purgeKsWakeCache(String id) async {
    final root = await _dir();
    final cached = File('${root.parent.path}/ks_wake_models/$id.kswake');
    if (await cached.exists()) {
      await cached.delete().catchError((_) => cached);
    }
  }

  // ── removing ───────────────────────────────────────────────────────────

  Future<bool> delete(String folder, String id) async {
    final engine = _engineOf(folder);
    if (engine == null || _checkName('$id.json') != null) return false;
    final dir = await _dir(folder);
    var removed = false;
    await for (final f in dir.list()) {
      if (f is File && _stem(f.uri.pathSegments.last) == id) {
        await f.delete();
        removed = true;
      }
    }
    if (removed) {
      if (engine == WakeWordEngineType.ksWake) {
        await _purgeKsWakeCache(id);
      }
      log('custom model $folder/$id deleted');
      await _reload();
    }
    return removed;
  }

  static WakeWordEngineType? _engineOf(String folder) {
    for (final e in _engines) {
      if (engineFolder(e) == folder) return e;
    }
    return null;
  }

  // ── the fleet ──────────────────────────────────────────────────────────

  /// Every file with its SHA-256, by `folder/name`: what a leader compares
  /// with a follower's.
  Future<Map<String, String>> manifest() async {
    final out = <String, String>{};
    for (final engine in _engines) {
      final folder = engineFolder(engine);
      final dir = await _dir(folder);
      await for (final f in dir.list()) {
        if (f is! File || f.path.endsWith('.part')) continue;
        final name = f.uri.pathSegments.last;
        out['$folder/$name'] = (await sha256.bind(f.openRead()).first)
            .toString();
      }
    }
    return out;
  }

  /// The file at [path] (`folder/name`), for a leader sending it on.
  Future<File?> file(String path) async {
    final parts = path.split('/');
    if (parts.length != 2 ||
        _engineOf(parts[0]) == null ||
        _checkName(parts[1]) != null) {
      return null;
    }
    final f = File('${(await _dir(parts[0])).path}/${parts[1]}');
    return await f.exists() ? f : null;
  }

  /// A file from the fleet leader, written straight into place: the leader
  /// already checked it. Complete models appear once their last file lands.
  Future<void> receive(String path, Stream<List<int>> body, int? length) async {
    final parts = path.split('/');
    if (parts.length != 2 || _engineOf(parts[0]) == null) {
      throw StateError('Not a model path.');
    }
    final bad = _checkName(parts[1]);
    if (bad != null) throw bad;
    final dir = await _dir(parts[0]);
    final part = File('${dir.path}/${parts[1]}.part');
    final sink = part.openWrite();
    var written = 0;
    try {
      await for (final chunk in body) {
        written += chunk.length;
        if (written > maxFileBytes) throw StateError('Larger than 64 MB.');
        sink.add(chunk);
      }
      await sink.close();
    } catch (_) {
      await sink.close().catchError((_) {});
      await part.delete().catchError((_) => part);
      rethrow;
    }
    if (length != null && written != length) {
      await part.delete();
      throw StateError('Arrived incomplete.');
    }
    await part.rename('${dir.path}/${parts[1]}');
    _scheduleReload();
  }

  /// Removes a file the fleet leader no longer has.
  Future<void> remove(String path) async {
    final f = await file(path);
    if (f == null) return;
    await f.delete();
    final parts = path.split('/');
    if (parts.length == 2 && parts[0] == 'ks_wake') {
      await _purgeKsWakeCache(_stem(parts[1]));
    }
    _scheduleReload();
  }

  /// A leader sends files one at a time: the engine and Home Assistant
  /// follow once, after the last.
  Timer? _reloadTimer;
  void _scheduleReload() {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(const Duration(seconds: 2), () => _reload());
  }

  void dispose() => _reloadTimer?.cancel();
}

enum _Check { ksWake, micro, onnx, oww }

/// What the checking isolate found wrong with a model: a [WakeModelError]'s
/// parts, sent back across the isolate.
typedef _LoadError = ({
  String code,
  String english,
  Map<String, String> values,
});

_LoadError _loadError(
  String code,
  String english, [
  Map<String, String> values = const {},
]) => (code: code, english: english, values: values);

/// In the checking isolate: null when the model loads, else what is wrong.
_LoadError? _load(_Check kind, Uint8List bytes) {
  try {
    switch (kind) {
      case _Check.ksWake:
        if (!_isValidKsWakeKeywordPack(bytes)) {
          return _loadError(
            'voiceModelNotKsWake',
            'Not a KS-Wake wake word model.',
          );
        }
      case _Check.micro:
        if (!isTfliteModel(bytes)) {
          return _loadError('voiceModelNotTflite', 'Not a TFLite model.');
        }
        Interpreter.fromBuffer(bytes).close();
      case _Check.onnx:
        if (isTfliteModel(bytes)) {
          return _loadError('voiceModelNotOnnx', 'Not an ONNX model.');
        }
        _onnxSession(bytes).release();
      case _Check.oww:
        if (isTfliteModel(bytes)) {
          final interpreter = loadOwwTflite(bytes);
          final input = interpreter.getInputTensor(0);
          input.data = Uint8List(input.numBytes());
          interpreter
            ..invoke()
            ..close();
          return null;
        }
        final session = _onnxSession(bytes);
        final input = OrtValueTensor.createTensorWithDataList(
          Float32List(OwwPipeline.embeddingWindow * OwwPipeline.embeddingDim),
          [1, OwwPipeline.embeddingWindow, OwwPipeline.embeddingDim],
        );
        final options = OrtRunOptions();
        try {
          final out = session.run(options, {session.inputNames.first: input});
          final value = out.isEmpty ? null : out.first?.value;
          for (final o in out) {
            o?.release();
          }
          if (value == null) {
            return _loadError('voiceModelNotOww', 'Not an openWakeWord model.');
          }
        } catch (_) {
          return _loadError(
            'voiceModelOwwWindow',
            'Not an openWakeWord model: it does not take the 16 x 96 '
                'embedding window.',
          );
        } finally {
          input.release();
          options.release();
          session.release();
        }
    }
    return null;
  } catch (e) {
    return _loadError('voiceModelNoLoad', 'The model does not load: $e', {
      'error': '$e',
    });
  }
}

OrtSession _onnxSession(Uint8List bytes) {
  ensureOrtInit();
  final patched = Uint8List.fromList(bytes);
  downgradeIrVersion(patched);
  final options = OrtSessionOptions();
  try {
    return OrtSession.fromBuffer(patched, options);
  } finally {
    options.release();
  }
}

_LoadError? _loadKsWakeNative(String backbonePath, String keywordPath) {
  final session = KsWakeNativeSession.create(backbonePath);
  if (session == null) return null;
  try {
    final slot = session.addKeyword(keywordPath, flags: ksWakeKwNone);
    if (slot < 0) {
      return _loadError(
        'voiceModelNotKsWake',
        'Not a KS-Wake wake word model.',
      );
    }
    return null;
  } finally {
    session.close();
  }
}

const _kswwSaltA = <int>[
  0x91, 0x4D, 0xE2, 0x88, 0x5F, 0x73, 0xA7, 0x1E,
  0x7C, 0xFA, 0x35, 0x62, 0xD9, 0x28, 0x6B, 0xCE,
  0x44, 0x85, 0x6F, 0xD3, 0x92, 0x7E, 0x1B, 0xA9,
  0xF5, 0x3E, 0x68, 0x2D, 0xE6, 0x54, 0xB9, 0x73,
];

const _kswwSaltB = <int>[
  0xC7, 0xCC, 0x7A, 0xCA, 0x77, 0x63, 0xFC, 0xCA,
  0x63, 0x3C, 0xBB, 0x77, 0x7B, 0x67, 0xBB, 0x91,
  0x69, 0x4C, 0x6F, 0xAD, 0x73, 0x66, 0x7E, 0x0D,
  0x65, 0xEE, 0x17, 0x31, 0xBA, 0xD3, 0x0D, 0x19,
];

const _kswwAuthLe = <int>[0x1E, 0xC7, 0x93, 0x5F, 0x88, 0xE2, 0xD4, 0xB6];

const _kswwRequiredKeywordTensors = <String>{
  '#9f825c1825153556', // kw.meta
  '#db77a5a9a4560e15', // wfst.nodes_i32
  '#8de842a97884b214', // wfst.nodes_f32
  '#8ce7d0cd56b454fb', // wfst.arcs_i32
  '#1cb2a9cd17434246', // wfst.arcs_f32
  '#5b6affc82fdcb31a', // s2.in_proj.w_q
  '#d0f1ac0e26d18f6d', // s2.slot_emb
  '#02cd36f8f84bf7eb', // s2.head_fc2.w_q
};

final _kswwHashNamePattern = RegExp(r'^#[0-9a-f]{16}$');

int _rotl32(int x, int n) =>
    (((x & 0xFFFFFFFF) << n) & 0xFFFFFFFF) | ((x & 0xFFFFFFFF) >>> (32 - n));

void _chachaQr(Uint32List st, int a, int b, int c, int d) {
  st[a] = (st[a] + st[b]) & 0xFFFFFFFF;
  st[d] = _rotl32(st[d] ^ st[a], 16);
  st[c] = (st[c] + st[d]) & 0xFFFFFFFF;
  st[b] = _rotl32(st[b] ^ st[c], 12);
  st[a] = (st[a] + st[b]) & 0xFFFFFFFF;
  st[d] = _rotl32(st[d] ^ st[a], 8);
  st[c] = (st[c] + st[d]) & 0xFFFFFFFF;
  st[b] = _rotl32(st[b] ^ st[c], 7);
}

int _crc32Ieee(Uint8List data, int length) {
  var crc = 0xFFFFFFFF;
  for (var i = 0; i < length; i++) {
    crc ^= data[i];
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) != 0 ? ((crc >>> 1) ^ 0xEDB88320) : (crc >>> 1);
    }
  }
  return (~crc) & 0xFFFFFFFF;
}

/// Validates a host-locked `KSWW0002` keyword pack (`modelKind == 2`),
/// decrypting its directory and payload with the Kiosk Satellite host key,
/// verifying the inner IEEE CRC32 and checking required WFST and Stage 2
/// verifier tensor entries.
bool _isValidKsWakeKeywordPack(Uint8List bytes) {
  if (bytes.length < 32) return false;
  if (String.fromCharCodes(bytes.sublist(0, 8)) != 'KSWW0002') return false;

  final hdr = ByteData.sublistView(bytes, 0, 24);
  final ver = hdr.getUint32(8, Endian.little);
  final packedMeta = hdr.getUint32(12, Endian.little);
  final nEntries = packedMeta & 0xFFFF;
  final modelKind = (packedMeta >>> 16) & 0xFFFF;
  if (ver != 2 || modelKind != 2 || nEntries == 0 || nEntries > 1024) {
    return false;
  }
  final dirEnd = 24 + nEntries * 88;
  if (dirEnd + 4 > bytes.length) return false;

  final nonceLo = hdr.getUint32(16, Endian.little);
  final nonceHi = hdr.getUint32(20, Endian.little);

  final material = BytesBuilder(copy: false);
  for (var i = 0; i < 32; i++) {
    material.addByte(_kswwSaltA[i] ^ _kswwSaltB[i]);
  }
  material.add(utf8.encode('me.jxl.kiosk_satellite'));
  material.add(_kswwAuthLe);
  material.add(bytes.sublist(16, 24));
  final key32 = Uint8List.fromList(sha256.convert(material.toBytes()).bytes);
  final keyBd = ByteData.sublistView(key32);

  final decrypted = Uint8List.fromList(bytes);
  final init = Uint32List(16)
    ..[0] = 0x61707865
    ..[1] = 0x3320646E
    ..[2] = 0x79622D32
    ..[3] = 0x6B206574
    ..[12] = 1
    ..[13] = nonceLo
    ..[14] = nonceHi
    ..[15] = 0x4B535732;
  for (var i = 0; i < 8; i++) {
    init[4 + i] = keyBd.getUint32(i * 4, Endian.little);
  }

  final w = Uint32List(16);
  final ks = Uint8List(64);
  final ksBd = ByteData.sublistView(ks);
  final bodyLen = decrypted.length - 24;
  var counter = 1;
  for (var pos = 0; pos < bodyLen; pos += 64) {
    w.setAll(0, init);
    w[12] = counter;
    counter = (counter + 1) & 0xFFFFFFFF;
    for (var r = 0; r < 10; r++) {
      _chachaQr(w, 0, 4, 8, 12);
      _chachaQr(w, 1, 5, 9, 13);
      _chachaQr(w, 2, 6, 10, 14);
      _chachaQr(w, 3, 7, 11, 15);
      _chachaQr(w, 0, 5, 10, 15);
      _chachaQr(w, 1, 6, 11, 12);
      _chachaQr(w, 2, 7, 8, 13);
      _chachaQr(w, 3, 4, 9, 14);
    }
    for (var i = 0; i < 16; i++) {
      ksBd.setUint32(i * 4, (w[i] + init[i]) & 0xFFFFFFFF, Endian.little);
    }
    final chunk = (pos + 64 <= bodyLen) ? 64 : (bodyLen - pos);
    for (var i = 0; i < chunk; i++) {
      decrypted[24 + pos + i] ^= ks[i];
    }
  }

  final decBd = ByteData.sublistView(decrypted);
  final storedCrc = decBd.getUint32(decrypted.length - 4, Endian.little);
  final calcCrc = _crc32Ieee(decrypted, decrypted.length - 4);
  if (storedCrc != calcCrc) return false;

  final seenTensors = <String, int>{};
  for (var i = 0; i < nEntries; i++) {
    final entryOff = 24 + i * 88;
    var nameEnd = entryOff;
    while (nameEnd < entryOff + 48 && decrypted[nameEnd] != 0) {
      nameEnd++;
    }
    final name = ascii
        .decode(decrypted.sublist(entryOff, nameEnd), allowInvalid: true)
        .toLowerCase();
    if (!_kswwHashNamePattern.hasMatch(name)) return false;

    final offLo = decBd.getUint32(entryOff + 72, Endian.little);
    final offHi = decBd.getUint32(entryOff + 76, Endian.little);
    final lenLo = decBd.getUint32(entryOff + 80, Endian.little);
    final lenHi = decBd.getUint32(entryOff + 84, Endian.little);
    if (offHi != 0 || lenHi != 0) return false;
    if (offLo < dirEnd || offLo + lenLo + 4 > decrypted.length) return false;
    seenTensors[name] = lenLo;
  }

  for (final req in _kswwRequiredKeywordTensors) {
    if (!seenTensors.containsKey(req)) return false;
  }
  if (seenTensors['#9f825c1825153556'] != 64) return false;
  return true;
}
