import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

const int ksWakeKwNone = 0;
const int ksWakeKwIsStop = 1 << 0;
const int ksWakeKwArmed = 1 << 1;

const int ksWakePlaybackIdle = 0;
const int ksWakePlaybackMusic = 1 << 0;
const int ksWakePlaybackTts = 1 << 1;
const int ksWakePlaybackAlarm = 1 << 2;

const int ksWakeEventNone = 0;
const int ksWakeEventDetection = 1;
const int ksWakeEventNearMiss = 2;

final class KsWakeSideband extends Struct {
  @Uint32()
  external int playbackFlags;

  @Float()
  external double echoActive;

  @Float()
  external double vadProb;

  @Float()
  external double speechClarity;

  @Array(4)
  external Array<Float> bandEchoRatio;
}

final class KsWakeEvent extends Struct {
  @Int32()
  external int kind;

  @Int32()
  external int keywordSlot;

  @Int64()
  external int startSample;

  @Int64()
  external int endSample;

  @Float()
  external double stage1Llr;

  @Float()
  external double stage2Score;

  @Float()
  external double acceptThreshold;

  @Float()
  external double minSlotScore;
}

typedef _CreateAuthNative = Pointer<Void> Function(Pointer<Utf8>, Uint64);
typedef _CreateAuth = Pointer<Void> Function(Pointer<Utf8>, int);

typedef _AddKeywordAuthNative =
    Int32 Function(Pointer<Void>, Pointer<Utf8>, Uint64, Uint32);
typedef _AddKeywordAuth =
    int Function(Pointer<Void>, Pointer<Utf8>, int, int);

typedef _DestroyNative = Void Function(Pointer<Void>);
typedef _Destroy = void Function(Pointer<Void>);

typedef _ResetNative = Void Function(Pointer<Void>);
typedef _Reset = void Function(Pointer<Void>);

typedef _SetThreadsNative = Void Function(Pointer<Void>, Int32);
typedef _SetThreads = void Function(Pointer<Void>, int);

typedef _SetArmedNative = Void Function(Pointer<Void>, Int32, Int32);
typedef _SetArmed = void Function(Pointer<Void>, int, int);

typedef _SetOffsetNative = Void Function(Pointer<Void>, Int32, Float);
typedef _SetOffset = void Function(Pointer<Void>, int, double);

typedef _SetCooldownNative = Void Function(Pointer<Void>, Int32, Int32);
typedef _SetCooldown = void Function(Pointer<Void>, int, int);

typedef _SetNearMissesNative = Void Function(Pointer<Void>, Int32);
typedef _SetNearMisses = void Function(Pointer<Void>, int);

typedef _ProcessedSamplesNative = Int64 Function(Pointer<Void>);
typedef _ProcessedSamples = int Function(Pointer<Void>);

typedef _ProcessS16Native =
    Int32 Function(
      Pointer<Void>,
      Pointer<Int16>,
      Pointer<KsWakeSideband>,
      Pointer<KsWakeEvent>,
      Int32,
    );
typedef _ProcessS16 =
    int Function(
      Pointer<Void>,
      Pointer<Int16>,
      Pointer<KsWakeSideband>,
      Pointer<KsWakeEvent>,
      int,
    );

typedef _SlotScoreNative = Float Function(Pointer<Void>, Int32);
typedef _SlotScore = double Function(Pointer<Void>, int);

typedef _EffThrNative =
    Float Function(Pointer<Void>, Int32, Pointer<KsWakeSideband>);
typedef _EffThr =
    double Function(Pointer<Void>, int, Pointer<KsWakeSideband>);

int _u64(int hi32, int lo32) =>
    ((hi32 & 0xFFFFFFFF) << 32) | (lo32 & 0xFFFFFFFF);

/// Computes the 64-bit path handshake token expected by `ks_ww_create_auth`
/// and `ks_ww_add_keyword_auth` in `libks_wake.so`.
int ksWakePathAuthTag(String path) {
  final bytes = utf8.encode(path);
  final mul1 = _u64(0xBF58476D, 0x1CE4E5B9);
  final xor2 = _u64(0xD6E8FEB8, 0x6659FD93);
  final mul2 = _u64(0x94D049BB, 0x133111EB);
  var h = _u64(0x628DD2C8, 0x38331B06) ^ _u64(0xDE5CC91F, 0x69798791);
  for (final b in bytes) {
    h = h ^ (b & 0xFF);
    h = h * mul1;
    h = h ^ (h >>> 31);
  }
  h = h ^ xor2;
  h = h * mul2;
  h = h ^ (h >>> 32);
  return h;
}

class KsWakeDecodedEvent {
  const KsWakeDecodedEvent({
    required this.kind,
    required this.keywordSlot,
    required this.startSample,
    required this.endSample,
    required this.stage1Llr,
    required this.stage2Score,
    required this.acceptThreshold,
    required this.minSlotScore,
  });

  final int kind;
  final int keywordSlot;
  final int startSample;
  final int endSample;
  final double stage1Llr;
  final double stage2Score;
  final double acceptThreshold;
  final double minSlotScore;
}

/// FFI bindings for `libks_wake.so`, owning reusable native 10 ms hop buffers
/// so streaming audio allocates nothing on the Dart or native heap per hop.
class KsWakeNativeBindings {
  KsWakeNativeBindings._(
    this._createAuth,
    this._addKeywordAuth,
    this._destroy,
    this._reset,
    this._setThreads,
    this._setArmed,
    this._setOffset,
    this._setCooldown,
    this._setNearMisses,
    this._processedSamples,
    this._processS16,
    this._lastStage1Llr,
    this._lastStage2Score,
    this._effectiveThreshold,
    this._effectiveStage1Threshold,
  );

  final _CreateAuth _createAuth;
  final _AddKeywordAuth _addKeywordAuth;
  final _Destroy _destroy;
  final _Reset _reset;
  final _SetThreads _setThreads;
  final _SetArmed _setArmed;
  final _SetOffset _setOffset;
  final _SetCooldown _setCooldown;
  final _SetNearMisses _setNearMisses;
  final _ProcessedSamples _processedSamples;
  final _ProcessS16 _processS16;
  final _SlotScore _lastStage1Llr;
  final _SlotScore _lastStage2Score;
  final _EffThr _effectiveThreshold;
  final _SlotScore _effectiveStage1Threshold;

  static KsWakeNativeBindings? _cached;

  static DynamicLibrary? _openDefault() {
    if (Platform.isAndroid) {
      return DynamicLibrary.open('libks_wake.so');
    }
    final override = Platform.environment['KS_WAKE_LIB_PATH'];
    if (override != null && override.isNotEmpty) {
      return DynamicLibrary.open(override);
    }
    return null;
  }

  static KsWakeNativeBindings? load({DynamicLibrary? library}) {
    if (library == null && _cached != null) return _cached;
    final lib = library ?? _openDefault();
    if (lib == null) return null;
    final bindings = KsWakeNativeBindings._(
      lib.lookupFunction<_CreateAuthNative, _CreateAuth>('ks_ww_create_auth'),
      lib.lookupFunction<_AddKeywordAuthNative, _AddKeywordAuth>(
        'ks_ww_add_keyword_auth',
      ),
      lib.lookupFunction<_DestroyNative, _Destroy>('ks_ww_destroy'),
      lib.lookupFunction<_ResetNative, _Reset>('ks_ww_reset', isLeaf: true),
      lib.lookupFunction<_SetThreadsNative, _SetThreads>(
        'ks_ww_set_threads',
        isLeaf: true,
      ),
      lib.lookupFunction<_SetArmedNative, _SetArmed>(
        'ks_ww_set_keyword_armed',
        isLeaf: true,
      ),
      lib.lookupFunction<_SetOffsetNative, _SetOffset>(
        'ks_ww_set_keyword_threshold_offset',
        isLeaf: true,
      ),
      lib.lookupFunction<_SetCooldownNative, _SetCooldown>(
        'ks_ww_set_keyword_cooldown_ms',
        isLeaf: true,
      ),
      lib.lookupFunction<_SetNearMissesNative, _SetNearMisses>(
        'ks_ww_set_near_misses_enabled',
        isLeaf: true,
      ),
      lib.lookupFunction<_ProcessedSamplesNative, _ProcessedSamples>(
        'ks_ww_processed_samples',
        isLeaf: true,
      ),
      lib.lookupFunction<_ProcessS16Native, _ProcessS16>(
        'ks_ww_process_s16',
        isLeaf: true,
      ),
      lib.lookupFunction<_SlotScoreNative, _SlotScore>(
        'ks_ww_last_stage1_llr',
        isLeaf: true,
      ),
      lib.lookupFunction<_SlotScoreNative, _SlotScore>(
        'ks_ww_last_stage2_score',
        isLeaf: true,
      ),
      lib.lookupFunction<_EffThrNative, _EffThr>(
        'ks_ww_effective_threshold',
        isLeaf: true,
      ),
      lib.lookupFunction<_SlotScoreNative, _SlotScore>(
        'ks_ww_effective_stage1_threshold',
        isLeaf: true,
      ),
    );
    if (library == null) _cached = bindings;
    return bindings;
  }
}

class KsWakeNativeSession {
  KsWakeNativeSession._(
    this._b,
    this._ctx,
    this._pcm160,
    this._sideband,
    this._events,
  ) : _pcmView = _pcm160.asTypedList(hopSamples) {
    _sideband.ref.playbackFlags = ksWakePlaybackIdle;
    _sideband.ref.echoActive = 0.0;
    _sideband.ref.vadProb = 0.0;
    _sideband.ref.speechClarity = 1.0;
    for (var i = 0; i < 4; i++) {
      _sideband.ref.bandEchoRatio[i] = 1.0;
    }
  }

  static const int hopSamples = 160;
  static const int hopBytes = hopSamples * 2;
  static const int maxEvents = 8;

  final KsWakeNativeBindings _b;
  Pointer<Void> _ctx;
  final Pointer<Int16> _pcm160;
  final Int16List _pcmView;
  final Pointer<KsWakeSideband> _sideband;
  final Pointer<KsWakeEvent> _events;
  bool _closed = false;

  static KsWakeNativeSession? create(
    String backbonePath, {
    int threads = 1,
    KsWakeNativeBindings? bindings,
  }) {
    final b = bindings ?? KsWakeNativeBindings.load();
    if (b == null) return null;
    final cPath = backbonePath.toNativeUtf8();
    Pointer<Void> ctx = nullptr;
    try {
      ctx = b._createAuth(cPath, ksWakePathAuthTag(backbonePath));
    } finally {
      calloc.free(cPath);
    }
    if (ctx == nullptr) return null;
    b._setThreads(ctx, threads);
    return KsWakeNativeSession._(
      b,
      ctx,
      calloc<Int16>(hopSamples),
      calloc<KsWakeSideband>(1),
      calloc<KsWakeEvent>(maxEvents),
    );
  }

  int addKeyword(String keywordPath, {required int flags}) {
    if (_closed) return -1;
    final cPath = keywordPath.toNativeUtf8();
    try {
      return _b._addKeywordAuth(
        _ctx,
        cPath,
        ksWakePathAuthTag(keywordPath),
        flags,
      );
    } finally {
      calloc.free(cPath);
    }
  }

  void reset() {
    if (!_closed) _b._reset(_ctx);
  }

  void setKeywordArmed(int slot, bool armed) {
    if (!_closed) _b._setArmed(_ctx, slot, armed ? 1 : 0);
  }

  void setKeywordThresholdOffset(int slot, double offset) {
    if (!_closed) _b._setOffset(_ctx, slot, offset);
  }

  void setKeywordCooldownMs(int slot, int cooldownMs) {
    if (!_closed) _b._setCooldown(_ctx, slot, cooldownMs);
  }

  void setNearMissesEnabled(bool enabled) {
    if (!_closed) _b._setNearMisses(_ctx, enabled ? 1 : 0);
  }

  void updateSideband({
    required int playbackFlags,
    required double echoActive,
    double speechClarity = 1.0,
  }) {
    if (_closed) return;
    _sideband.ref.playbackFlags = playbackFlags;
    _sideband.ref.echoActive = echoActive;
    _sideband.ref.speechClarity = speechClarity;
  }

  int get processedSamples => _closed ? 0 : _b._processedSamples(_ctx);

  double lastStage1Llr(int slot) =>
      _closed ? -10.0 : _b._lastStage1Llr(_ctx, slot);

  double lastStage2Score(int slot) =>
      _closed ? 0.0 : _b._lastStage2Score(_ctx, slot);

  double effectiveThreshold(int slot) =>
      _closed ? 0.99 : _b._effectiveThreshold(_ctx, slot, _sideband);

  double effectiveStage1Threshold(int slot) =>
      _closed ? 1.0 : _b._effectiveStage1Threshold(_ctx, slot);

  /// Processes one 160-sample (10 ms) little-endian PCM16 hop starting at
  /// [byteOffset] inside [bytes].
  int processHopBytes(
    Uint8List bytes,
    int byteOffset,
    List<KsWakeDecodedEvent> out,
  ) {
    if (_closed) return 0;
    final bd = ByteData.sublistView(bytes, byteOffset, byteOffset + hopBytes);
    for (var i = 0; i < hopSamples; i++) {
      _pcmView[i] = bd.getInt16(i * 2, Endian.little);
    }
    final n = _b._processS16(_ctx, _pcm160, _sideband, _events, maxEvents);
    for (var i = 0; i < n; i++) {
      final ev = (_events + i).ref;
      out.add(
        KsWakeDecodedEvent(
          kind: ev.kind,
          keywordSlot: ev.keywordSlot,
          startSample: ev.startSample,
          endSample: ev.endSample,
          stage1Llr: ev.stage1Llr,
          stage2Score: ev.stage2Score,
          acceptThreshold: ev.acceptThreshold,
          minSlotScore: ev.minSlotScore,
        ),
      );
    }
    return n;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    if (_ctx != nullptr) {
      _b._destroy(_ctx);
      _ctx = nullptr;
    }
    calloc.free(_pcm160);
    calloc.free(_sideband);
    calloc.free(_events);
  }
}
