import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/messages.dart';
import 'theme.dart';

enum CameraFacing {
  front,
  back,
  external;

  /// The facing for a Camera setting value.
  static CameraFacing of(Object? name) {
    final text = name is String ? name.split(':').first : name;
    return values.asNameMap()[text] ?? CameraFacing.front;
  }

  /// The one the camera button goes to.
  CameraFacing get next => values[(index + 1) % values.length];
}

enum TorchState { unavailable, off, on }

enum BarcodeFormat {
  qrCode(1 << 0, 'qr_code'),
  aztec(1 << 1, 'aztec'),
  dataMatrix(1 << 2, 'data_matrix'),
  pdf417(1 << 3, 'pdf417'),
  ean13(1 << 4, 'ean_13'),
  ean8(1 << 5, 'ean_8'),
  upcA(1 << 6, 'upc_a'),
  upcE(1 << 7, 'upc_e'),
  code128(1 << 8, 'code_128'),
  code39(1 << 9, 'code_39'),
  code93(1 << 10, 'code_93'),
  codabar(1 << 11, 'codabar'),
  itf(1 << 12, 'itf');

  const BarcodeFormat(this.bit, this.sdkName);

  final int bit;
  final String sdkName;
}

/// What a scan ended with: the code and its format, or why there is none.
/// The format and error names are the plugin SDK's.
class CodeScanOutcome {
  const CodeScanOutcome.read(String this.value, String this.format)
    : error = null;
  const CodeScanOutcome.failed(String this.error) : value = null, format = null;

  final String? value;
  final String? format;
  final String? error;

  Map<String, Object?> toJson() => error == null
      ? {'ok': true, 'value': value, 'format': format}
      : {'ok': false, 'error': error};
}

/// The scanner formats for SDK format names. Empty reads every format.
List<BarcodeFormat> codeScanFormats(List<String> names) => [
  for (final format in BarcodeFormat.values)
    if (names.contains(format.sdkName)) format,
];

/// Bitmask sent to the native zxing-cpp reader. Zero enables every format.
int barcodeFormatMask(List<BarcodeFormat> formats) =>
    formats.fold<int>(0, (mask, format) => mask | format.bit);

class ScannedBarcode {
  const ScannedBarcode({required this.value, this.format = 'qr_code'});

  final String value;
  final String format;
}

class BarcodePreviewTransform {
  const BarcodePreviewTransform({
    required this.bufferWidth,
    required this.bufferHeight,
    required this.rotationDegrees,
    required this.mirror,
    required this.handlesCropAndRotation,
  });

  final double bufferWidth;
  final double bufferHeight;
  final int rotationDegrees;
  final bool mirror;
  final bool handlesCropAndRotation;
}

class BarcodeScannerSession {
  const BarcodeScannerSession({
    required this.facing,
    required this.availableCameras,
    required this.torch,
    required this.transform,
    this.textureId,
    this.camera,
    this.cameraOptions = const [],
  });

  final int? textureId;
  final CameraFacing facing;
  final String? camera;
  final List<String> cameraOptions;
  final int availableCameras;
  final TorchState torch;
  final BarcodePreviewTransform transform;
}

class BarcodeScannerException implements Exception {
  const BarcodeScannerException(this.code, [this.message]);

  final String code;
  final String? message;
}

abstract class BarcodeScannerBackend {
  static BarcodeScannerBackend instance = MethodChannelBarcodeScanner();

  Stream<List<ScannedBarcode>> get barcodes;
  Stream<TorchState> get torchState;
  Stream<BarcodePreviewTransform> get transforms => const Stream.empty();

  Future<BarcodeScannerSession> start({
    required CameraFacing facing,
    required List<BarcodeFormat> formats,
  });

  Future<BarcodeScannerSession> startCamera({
    required CameraFacing facing,
    String? camera,
    required List<BarcodeFormat> formats,
  }) => start(facing: facing, formats: formats);

  Future<void> toggleTorch();

  Future<void> stop();

  Widget buildPreview(
    BarcodeScannerSession session,
    BarcodePreviewTransform transform,
  ) {
    final id = session.textureId;
    if (id == null) return const ColoredBox(color: Colors.black);
    final rawW = transform.bufferWidth > 0 ? transform.bufferWidth : 1280.0;
    final rawH = transform.bufferHeight > 0 ? transform.bufferHeight : 720.0;
    final turns = ((transform.rotationDegrees ~/ 90) % 4 + 4) % 4;
    if (transform.handlesCropAndRotation) {
      final swapped = turns.isOdd;
      return FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: swapped ? rawH : rawW,
          height: swapped ? rawW : rawH,
          child: Texture(textureId: id),
        ),
      );
    }
    Widget view = SizedBox(
      width: rawW,
      height: rawH,
      child: Texture(textureId: id),
    );
    if (turns != 0) {
      view = RotatedBox(quarterTurns: turns, child: view);
    }
    if (transform.mirror) {
      view = Transform.flip(flipX: true, child: view);
    }
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: view,
    );
  }
}

class MethodChannelBarcodeScanner extends BarcodeScannerBackend {
  MethodChannelBarcodeScanner() {
    _channel.setMethodCallHandler(_onCall);
  }

  static const _channel = MethodChannel('kiosk_satellite/barcode_scanner');

  final _barcodes = StreamController<List<ScannedBarcode>>.broadcast();
  final _torch = StreamController<TorchState>.broadcast();
  final _transforms = StreamController<BarcodePreviewTransform>.broadcast();

  @override
  Stream<List<ScannedBarcode>> get barcodes => _barcodes.stream;

  @override
  Stream<TorchState> get torchState => _torch.stream;

  @override
  Stream<BarcodePreviewTransform> get transforms => _transforms.stream;

  Future<void> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'barcodes':
        final list = call.arguments as List?;
        if (list == null || list.isEmpty) return;
        final parsed = <ScannedBarcode>[];
        for (final item in list) {
          if (item is Map) {
            final value = item['value'];
            final format = item['format'];
            if (value is String) {
              parsed.add(
                ScannedBarcode(
                  value: value,
                  format: format is String ? format : 'unknown',
                ),
              );
            }
          }
        }
        if (parsed.isNotEmpty) _barcodes.add(parsed);
      case 'torch':
        _torch.add(_parseTorch(call.arguments as String?));
      case 'transform':
        final map = call.arguments as Map?;
        if (map != null) {
          _transforms.add(_parseTransform(map));
        }
    }
  }

  static TorchState _parseTorch(String? raw) => switch (raw) {
    'on' => TorchState.on,
    'off' => TorchState.off,
    _ => TorchState.unavailable,
  };

  static BarcodePreviewTransform _parseTransform(Map<dynamic, dynamic> map) =>
      BarcodePreviewTransform(
        bufferWidth: (map['bufferWidth'] as num?)?.toDouble() ?? 1280.0,
        bufferHeight: (map['bufferHeight'] as num?)?.toDouble() ?? 720.0,
        rotationDegrees: (map['rotationDegrees'] as num?)?.toInt() ?? 0,
        mirror: map['mirror'] as bool? ?? false,
        handlesCropAndRotation: map['handlesCropAndRotation'] as bool? ?? false,
      );

  @override
  Future<BarcodeScannerSession> start({
    required CameraFacing facing,
    required List<BarcodeFormat> formats,
  }) => startCamera(facing: facing, formats: formats);

  @override
  Future<BarcodeScannerSession> startCamera({
    required CameraFacing facing,
    String? camera,
    required List<BarcodeFormat> formats,
  }) async {
    try {
      final reply = await _channel.invokeMapMethod<String, Object?>('start', {
        'facing': facing.name,
        'camera': ?camera,
        'formatMask': barcodeFormatMask(formats),
      });
      if (reply == null) {
        throw const BarcodeScannerException('camera_failed');
      }
      final availableList = reply['availableCameras'];
      return BarcodeScannerSession(
        textureId: (reply['textureId'] as num?)?.toInt(),
        facing: CameraFacing.of(reply['facing']),
        camera: reply['camera'] as String?,
        cameraOptions: availableList is List
            ? availableList.whereType<String>().toList()
            : const [],
        availableCameras: (reply['cameras'] as num?)?.toInt() ?? 1,
        torch: _parseTorch(reply['torch'] as String?),
        transform: _parseTransform(reply),
      );
    } on PlatformException catch (e) {
      throw BarcodeScannerException(e.code, e.message);
    }
  }

  @override
  Future<void> toggleTorch() => _channel.invokeMethod<void>('toggleTorch');

  @override
  Future<void> stop() => _channel.invokeMethod<void>('stop');
}

/// Camera preview surface inside [CodeScanner].
class CodeScannerPreview extends StatelessWidget {
  const CodeScannerPreview({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.expand(child: child);
}

/// Full-screen scanner for QR codes and barcodes. The setup wizard reads
/// the token QR code Home Assistant shows next to a new long-lived access
/// token with it, and plugins with the barcode capability read any code.
/// Pops with [result] of the first code read, or of why it ended: closed
/// (`canceled`), [timeout] passed (`timeout`), [cancel] completing with
/// its reason or, with [closeOnError], a camera that does not start
/// (`camera_failed`). The camera stops before the scanner pops, so the
/// next session can bind it at once.
///
/// The screen light button turns the screen white around a smaller
/// preview, so a front camera has light on the code (issue #1148). It
/// starts as [screenLight] and reports each change to [onScreenLight], so
/// the caller can keep it for the next scan. [lightScreen] runs with true
/// while the light is up and false once it goes or the scanner closes, to
/// put the panel at full brightness meanwhile.
class CodeScanner extends StatefulWidget {
  const CodeScanner({
    super.key,
    required this.title,
    required this.help,
    this.source,
    this.formats = const [],
    this.facing = CameraFacing.front,
    this.camera,
    this.timeout,
    this.cancel,
    this.closeOnError = false,
    this.screenLight = false,
    this.onScreenLight,
    this.lightScreen,
    this.result = _outcome,
  });

  final String title;
  final String help;

  /// Who asked for the scan, shown under [help].
  final String? source;
  final List<BarcodeFormat> formats;
  final CameraFacing facing;
  final String? camera;
  final Duration? timeout;
  final Future<String>? cancel;
  final bool closeOnError;
  final bool screenLight;
  final ValueChanged<bool>? onScreenLight;
  final ValueChanged<bool>? lightScreen;

  /// What the route pops with for an outcome.
  final Object? Function(CodeScanOutcome outcome) result;

  static Object? _outcome(CodeScanOutcome outcome) => outcome;

  @override
  State<CodeScanner> createState() => _CodeScannerState();
}

class _CodeScannerState extends State<CodeScanner> {
  late final BarcodeScannerBackend _backend = BarcodeScannerBackend.instance;
  StreamSubscription<List<ScannedBarcode>>? _barcodeSub;
  StreamSubscription<TorchState>? _torchSub;
  StreamSubscription<BarcodePreviewTransform>? _transformSub;

  BarcodeScannerSession? _session;
  BarcodePreviewTransform? _transform;
  TorchState _torch = TorchState.unavailable;
  String? _error;

  /// A capture can carry several frames' worth of hits. Pop exactly once.
  bool _done = false;
  bool _switching = false;
  int _epoch = 0;
  late bool _light = widget.screenLight;
  bool _lit = false;
  Timer? _timeout;
  Timer? _failure;

  /// Two-dimensional codes are square. Everything else reads best in a
  /// wide frame.
  bool get _square =>
      widget.formats.isNotEmpty &&
      widget.formats.every(
        (f) =>
            f == BarcodeFormat.qrCode ||
            f == BarcodeFormat.aztec ||
            f == BarcodeFormat.dataMatrix,
      );

  @override
  void initState() {
    super.initState();
    _barcodeSub = _backend.barcodes.listen(_onDetect);
    _torchSub = _backend.torchState.listen((state) {
      if (mounted && !_done) setState(() => _torch = state);
    });
    _transformSub = _backend.transforms.listen((transform) {
      if (mounted && !_done) setState(() => _transform = transform);
    });
    final timeout = widget.timeout;
    if (timeout != null) {
      _timeout = Timer(
        timeout,
        () => _finish(const CodeScanOutcome.failed('timeout')),
      );
    }
    widget.cancel?.then((reason) => _finish(CodeScanOutcome.failed(reason)));
    _syncBrightness();
    unawaited(_startCamera(widget.facing, camera: widget.camera));
  }

  /// Full brightness only while the light shows and the scanner is open.
  void _syncBrightness() {
    final lit = _light && !_done;
    if (lit == _lit) return;
    _lit = lit;
    widget.lightScreen?.call(lit);
  }

  /// Starts [target], or the next camera after it the device has.
  Future<void> _startCamera(
    CameraFacing target, {
    String? camera,
    int fallbacks = 2,
  }) async {
    final epoch = ++_epoch;
    try {
      final session = await _backend.startCamera(
        facing: target,
        camera: camera,
        formats: widget.formats,
      );
      if (!mounted || _done || epoch != _epoch) return;
      setState(() {
        _session = session;
        _transform = session.transform;
        _torch = session.torch;
        _error = null;
      });
    } on BarcodeScannerException catch (e) {
      if (!mounted || _done || epoch != _epoch || e.code == 'canceled') return;
      if (fallbacks > 0 && e.code == 'unsupported') {
        await _startCamera(target.next, fallbacks: fallbacks - 1);
        return;
      }
      setState(() {
        _session = null;
        _torch = TorchState.unavailable;
        _error = e.code;
      });
      // The message stays up for a moment, so the person sees why it closed.
      if (widget.closeOnError && _failure == null) {
        _failure = Timer(
          const Duration(seconds: 3),
          () => _finish(const CodeScanOutcome.failed('camera_failed')),
        );
      }
    } catch (_) {
      if (!mounted || _done || epoch != _epoch) return;
      setState(() {
        _session = null;
        _torch = TorchState.unavailable;
        _error = 'camera_failed';
      });
      if (widget.closeOnError && _failure == null) {
        _failure = Timer(
          const Duration(seconds: 3),
          () => _finish(const CodeScanOutcome.failed('camera_failed')),
        );
      }
    }
  }

  Future<void> _flipCamera() async {
    final session = _session;
    if (_switching || _done || session == null || session.availableCameras <= 1) {
      return;
    }
    setState(() => _switching = true);
    try {
      final choices = session.cameraOptions;
      if (choices.length > 1) {
        final current = session.camera ?? session.facing.name;
        final next = choices[(choices.indexOf(current) + 1) % choices.length];
        await _startCamera(CameraFacing.of(next), camera: next);
      } else {
        await _startCamera(session.facing.next);
      }
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  /// Only the layout changes. The camera keeps running and the timeout
  /// keeps counting.
  void _toggleLight() {
    setState(() => _light = !_light);
    widget.onScreenLight?.call(_light);
    _syncBrightness();
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _failure?.cancel();
    unawaited(_barcodeSub?.cancel());
    unawaited(_torchSub?.cancel());
    unawaited(_transformSub?.cancel());
    if (!_done) {
      _done = true;
      _epoch++;
      unawaited(_backend.stop().catchError((_) {}));
    }
    _syncBrightness();
    super.dispose();
  }

  void _onDetect(List<ScannedBarcode> barcodes) {
    for (final barcode in barcodes) {
      final value = barcode.value.trim();
      if (value.isNotEmpty) {
        _finish(CodeScanOutcome.read(value, barcode.format));
        return;
      }
    }
  }

  Future<void> _finish(CodeScanOutcome outcome) async {
    if (_done) return;
    _done = true;
    _epoch++;
    _syncBrightness();
    _timeout?.cancel();
    _failure?.cancel();
    try {
      await _backend.stop();
    } catch (_) {
      // A camera that never started has nothing to stop.
    }
    if (mounted) Navigator.of(context).pop(widget.result(outcome));
  }

  /// The preview under the screen light: the viewfinder's shape, small
  /// enough to leave most of the screen white.
  Size _previewSize(Size screen) {
    final scale = math.min(1.0, screen.shortestSide * 0.45 / 240);
    return _square ? Size.square(240 * scale) : Size(320 * scale, 200 * scale);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The screen, not a LayoutBuilder: the scanner starts its camera as it
    // mounts, which must not happen during layout.
    final full = MediaQuery.sizeOf(context);
    final small = _previewSize(full);
    final session = _session;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish(const CodeScanOutcome.failed('canceled'));
      },
      child: Scaffold(
        backgroundColor: _light ? Colors.white : Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // The preview keeps its place in the tree in both layouts and
            // only changes size so toggling the screen light never restarts
            // the camera.
            Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                width: _light ? small.width : full.width,
                height: _light ? small.height : full.height,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(
                    _light ? Ks.radiusCard : 0,
                  ),
                ),
                child: CodeScannerPreview(
                  child: _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              l10n(context).setupQrCameraFailed,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                        )
                      : session == null
                      ? const ColoredBox(color: Colors.black)
                      : _backend.buildPreview(
                          session,
                          _transform ?? session.transform,
                        ),
                ),
              ),
            ),
            // Viewfinder: a rounded frame in the middle, the copy above and
            // below it, everything readable over any camera image. Under
            // the screen light the preview's own edge is the frame.
            if (!_light)
              Center(
                child: Container(
                  width: _square ? 260 : 320,
                  height: _square ? 260 : 200,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white70, width: 3),
                    borderRadius: BorderRadius.circular(Ks.radiusCard),
                  ),
                ),
              ),
            SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                    child: Text(
                      widget.title,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontFamily: Ks.displayFont,
                        fontWeight: FontWeight.w600,
                        color: _light ? Colors.black87 : Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(
                      widget.help,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: _light ? Colors.black54 : Colors.white70,
                      ),
                    ),
                  ),
                  if (widget.source != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                      child: Text(
                        widget.source!,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _light ? Colors.black45 : Colors.white54,
                        ),
                      ),
                    ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 16,
                      children: [
                        _RoundAction(
                          icon: Icons.close,
                          tooltip: l10n(context).commonCancel,
                          onTap: () =>
                              _finish(const CodeScanOutcome.failed('canceled')),
                        ),
                        _RoundAction(
                          icon: Icons.flip_camera_android_outlined,
                          tooltip: l10n(context).setupQrFlipCamera,
                          onTap:
                              session != null &&
                                  !_switching &&
                                  session.availableCameras > 1
                              ? _flipCamera
                              : null,
                        ),
                        _RoundAction(
                          icon: _torch == TorchState.on
                              ? Icons.flashlight_off_outlined
                              : Icons.flashlight_on_outlined,
                          tooltip: _torch == TorchState.on
                              ? l10n(context).setupQrFlashOff
                              : l10n(context).setupQrFlashOn,
                          onTap:
                              session != null &&
                                  !_switching &&
                                  _torch != TorchState.unavailable
                              ? () => unawaited(_backend.toggleTorch())
                              : null,
                        ),
                        _RoundAction(
                          icon: _light
                              ? Icons.light_mode
                              : Icons.light_mode_outlined,
                          tooltip: _light
                              ? l10n(context).setupQrScreenLightOff
                              : l10n(context).setupQrScreenLightOn,
                          onTap: _toggleLight,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The scanner's round dark action button, legible over the camera image.
class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black54,
    shape: const CircleBorder(),
    clipBehavior: Clip.antiAlias,
    child: IconButton(
      iconSize: 26,
      padding: const EdgeInsets.all(14),
      color: Colors.white,
      disabledColor: Colors.white38,
      icon: Icon(icon),
      tooltip: tooltip,
      onPressed: onTap,
    ),
  );
}
