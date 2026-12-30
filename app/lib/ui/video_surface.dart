/// Opening a video the way a broken hardware decoder will accept.
///
/// Flutter renders a texture into an `ImageReader` on API 29 and up, and
/// that reader holds up to 7 images, so the native window asks the decoder
/// for 8 buffers beyond its own. Some MediaTek AVC decoders cap their
/// output port well below the sum and refuse every count ACodec tries
/// (issue #374, reproduced on an Echo Show 8):
///
///     [OUTPUT] ... nBufferCountActual(6)
///     [OMX.MTK.VIDEO.DECODER.AVC] setting nBufferCountActual to 14 failed: -22
///     ... 13, 12, 11 ...
///     Failed to allocate buffers after transitioning to IDLE state
///     Decoder init failed: OMX.MTK.VIDEO.DECODER.AVC
///
/// A SurfaceView keeps only two or three buffers back, so the same file and
/// the same decoder start fine through a platform view. The texture stays
/// the default everywhere - it composites inside Flutter and costs less -
/// and only a device that fails this way pays for the second attempt.
///
/// Samsung Exynos devices start on the platform view instead (issue #894).
/// Their decoders hand out SBWC compressed frames, and importing those
/// into Flutter's GPU context leaks the decompressed copies: a Galaxy Tab
/// S9 FE grew by gigabytes of EGL memory and never gave it back. A
/// SurfaceView passes the frames to SurfaceFlinger, which reads SBWC as is.
///
/// Google Pixels start there too (issue #1024). Flutter's texture draws the
/// decoder's whole buffer and skips its crop, so a 1080p video decoded into
/// 1088 rows showed a green line along the bottom.
///
/// x86 and x86_64 builds start there as well (issue #2242). Mesa and VA-API
/// decoders can hand out tiled NV12 frames that show horizontal bands when
/// imported through Flutter's ImageReader texture.
library;

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

import '../managers/device/device_details.dart';
import 'ui_scale.dart' show UiScaleExempt;

/// Options for a muted video that plays alongside other sound, like a
/// screensaver slide (issue #924). The plugin's default asks Android for
/// audio focus even at volume 0, and the music playing on the device
/// goes quiet for as long as the video runs.
///
/// The plugin keeps this flag process-wide and only changes it when a
/// controller passes options, so every controller in the app passes one
/// of these two explicitly. Otherwise a DLNA video would inherit the
/// screensaver's choice, or the other way round.
final mutedVideoOptions = VideoPlayerOptions(mixWithOthers: true);

/// Options for a video whose sound is the point, like a DLNA cast. It
/// takes audio focus and other players pause or duck as usual.
final audibleVideoOptions = VideoPlayerOptions(mixWithOthers: false);

/// Asked once per process: the answer is a property of the device. The
/// answer is kept, not the Future: a Future delivers to the zone it was
/// made in, so one made in a widget test never answers the tests after it.
bool? _platformVideoFirst;

/// Whether a player error is the video decoder refusing to start, rather
/// than a URL, a network or a container the device cannot read.
///
/// ExoPlayer's message reaches Dart as the plugin's
/// "Video player had error `<exception>`" string, so the match is on wording,
/// not a type. All three spellings below have been seen in the field.
bool isVideoDecoderFailure(Object error) {
  final text = error.toString();
  return text.contains('MediaCodecVideoRenderer error') ||
      text.contains('Decoder init failed') ||
      text.contains('DecoderInitializationException');
}

/// Builds a controller with [build] and initializes it, retrying once on a
/// decoder failure with [VideoViewType.platformView].
///
/// [build] must return a fresh controller for the view type it is handed;
/// the failed one is disposed before the retry. [onFallback] reports the
/// first error when the retry happens, for the log. The returned controller
/// is initialized and owned by the caller. [platformViewFirst] skips the
/// texture altogether; left null, the device decides.
Future<VideoPlayerController> openVideo(
  VideoPlayerController Function(VideoViewType viewType) build, {
  void Function(Object error)? onFallback,
  bool? platformViewFirst,
}) async {
  if (platformViewFirst ??
      (_platformVideoFirst ??= await DeviceDetails.platformVideoFirst())) {
    final only = build(VideoViewType.platformView);
    try {
      await only.initialize();
      return only;
    } catch (_) {
      await only.dispose();
      rethrow;
    }
  }
  final first = build(VideoViewType.textureView);
  try {
    await first.initialize();
    return first;
  } catch (e) {
    await first.dispose();
    if (!isVideoDecoderFailure(e)) rethrow;
    onFallback?.call(e);
    final second = build(VideoViewType.platformView);
    try {
      await second.initialize();
      return second;
    } catch (_) {
      await second.dispose();
      rethrow;
    }
  }
}

/// Fits a [VideoPlayer] of [size] into its box with [fit] (issue #2248).
///
/// A texture player is laid out at [size] and scaled by a [FittedBox]. A
/// platform view player is backed by an Android `SurfaceView`, which takes
/// the unscaled layout size of its render box, so laying a 1080p or 4K
/// stream out at its pixel dimensions creates an oversized `SurfaceView`
/// behind a small card. For [VideoViewType.platformView] the player is
/// carved out of `UiScaler` and laid out directly at its fitted on-screen
/// size, clipped when [fit] overflows the slot.
class FittedVideoPlayer extends StatelessWidget {
  const FittedVideoPlayer({
    super.key,
    required this.controller,
    required this.size,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
  });

  final VideoPlayerController controller;
  final Size size;
  final BoxFit fit;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final source = size.width > 0 && size.height > 0
        ? size
        : const Size(16, 9);
    Widget scaled() => FittedBox(
      fit: fit,
      alignment: alignment,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: source.width,
        height: source.height,
        child: VideoPlayer(controller),
      ),
    );
    if (controller.viewType != VideoViewType.platformView) return scaled();
    return UiScaleExempt(
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (!constraints.hasBoundedWidth ||
              !constraints.hasBoundedHeight ||
              constraints.maxWidth <= 0 ||
              constraints.maxHeight <= 0) {
            return scaled();
          }
          final slot = constraints.biggest;
          final sizes = applyBoxFit(fit, source, slot);
          final target = sizes.source.width > 0 && sizes.source.height > 0
              ? Size(
                  source.width * sizes.destination.width / sizes.source.width,
                  source.height *
                      sizes.destination.height /
                      sizes.source.height,
                )
              : slot;
          Widget player = SizedBox.fromSize(
            size: slot,
            child: OverflowBox(
              alignment: alignment,
              minWidth: target.width,
              maxWidth: target.width,
              minHeight: target.height,
              maxHeight: target.height,
              child: VideoPlayer(controller),
            ),
          );
          if (target.width > slot.width + 0.01 ||
              target.height > slot.height + 0.01) {
            player = ClipRect(child: player);
          }
          return player;
        },
      ),
    );
  }
}
