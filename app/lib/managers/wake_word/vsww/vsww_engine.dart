import 'dart:isolate';

import '../engine.dart';
import '../isolate_engine.dart';
import 'model_store.dart';
import 'vsww_isolate.dart';

typedef ModelStoreFactory = VswwModelStore Function();

/// Native vsWakeWord engine.
///
/// The heavy pipeline — ring buffer, log-mel features, ONNX inference, CTC
/// decode/match, detection gate — runs in [vswwIsolateEntry]; the base owns the
/// mic and the pre-roll. Native inference is the whole point of the handoff:
/// the ONNX runs natively instead of the WebGPU/WASM JS runner in the WebView.
///
/// Alone among the three, this engine can say where the wake word *ended*: its
/// CTC decode aligns the match to a frame, so the pre-roll trims to the wake
/// word's last sample rather than to the detection instant.
class VswwEngine extends IsolateWakeEngine {
  VswwEngine(
    super.log, {
    ModelStoreFactory? storeFactory,
    bool Function()? preferInt8,
    super.mic,
    super.spawner,
  }) : _store = (storeFactory ?? VswwModelStore.new)(),
       _preferInt8 = preferInt8 ?? (() => true);

  final VswwModelStore _store;

  /// Whether to try the quantized `int8/` sibling first (the "Prefer fp32
  /// vsWakeWord models" setting, inverted). Read per download so a toggle
  /// flip only needs an engine restart, not a new engine.
  final bool Function() _preferInt8;

  /// Precision actually loaded per model id ('int8' or 'fp32'), for the
  /// settings UIs. Only models fetched this session appear.
  final Map<String, String> _precisions = {};

  @override
  String? modelPrecision(String id) => _precisions[id];

  @override
  String get tag => 'vsww';

  @override
  WakeWordEngineType get engineType => WakeWordEngineType.vsWakeWord;

  @override
  void Function(SendPort) get isolateEntry => vswwIsolateEntry;

  @override
  bool get wakeEndIsAligned => true;

  @override
  Future<WakeModelPayload?> loadModels(WakeWordConfig config) async {
    final preferInt8 = _preferInt8();
    _precisions.clear();
    final models = <Map<String, Object>>[];
    for (final ref in config.models) {
      try {
        final model = await _store.fetch(
          ref.manifestUrl,
          preferInt8: preferInt8,
        );
        _precisions[ref.id] = model.precision;
        models.add({
          'id': ref.id,
          'wakeWord': ref.wakeWord,
          'manifestJson': model.manifestJson,
          'onnx': TransferableTypedData.fromList([model.onnxBytes]),
          // The integration resolved its Sensitivity setting into this
          // multiplier and hands us the final value.
          'confidenceScale': ref.confidenceScale,
          'playbackConfidenceScale': ?ref.playbackConfidenceScale,
        });
        log.info(
          tag,
          'downloaded "${ref.id}" (${model.precision}, ${model.onnxBytes.length} bytes)',
        );
      } catch (e) {
        log.error(tag, 'download "${ref.id}" failed: $e');
      }
    }

    // The stop classifier loads with the wake words but stays disarmed until
    // the card reports an interruptible state. A failure here is not fatal:
    // wake detection is still worth running without it.
    var hasStop = false;
    final stopRef = config.stopModel;
    if (stopRef != null) {
      try {
        final model = await _store.fetch(
          stopRef.manifestUrl,
          preferInt8: preferInt8,
        );
        _precisions[stopRef.id] = model.precision;
        models.add({
          'id': stopRef.id,
          'wakeWord': stopRef.wakeWord,
          'manifestJson': model.manifestJson,
          'onnx': TransferableTypedData.fromList([model.onnxBytes]),
          'confidenceScale': stopRef.confidenceScale,
          'stop': true,
        });
        hasStop = true;
        log.info(
          tag,
          'downloaded stop model "${stopRef.id}" (${model.precision}, ${model.onnxBytes.length} bytes)',
        );
      } catch (e) {
        log.error(tag, 'download stop model "${stopRef.id}" failed: $e');
      }
    }

    return WakeModelPayload(models: models, hasStopModel: hasStop);
  }
}
