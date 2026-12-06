import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show RTCVideoValue;
import 'package:video_player/video_player.dart';

import 'camera_stream.dart';

/// The moving picture of a [CameraStream], fitted to its box with [fit]:
/// the WebRTC video, the HLS video or the latest MJPEG picture, whichever
/// the stream plays, and nothing before its first frame.
class CameraStreamPicture extends StatelessWidget {
  const CameraStreamPicture({
    super.key,
    required this.stream,
    this.fit = BoxFit.contain,
  });

  final CameraStream stream;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: stream,
    builder: (context, _) => _picture() ?? const SizedBox.shrink(),
  );

  Widget? _picture() {
    final peer = stream.peer;
    if (peer != null && peer.showing.value) {
      final id = peer.renderer.textureId;
      if (id == null) return null;
      return ValueListenableBuilder<RTCVideoValue>(
        valueListenable: peer.renderer,
        builder: (context, v, _) => _fitted(
          v.width > 0 ? Size(v.width, v.height) : const Size(16, 9),
          Texture(textureId: id, filterQuality: FilterQuality.medium),
        ),
      );
    }
    final video = stream.video;
    if (video != null && video.value.isInitialized) {
      final size = video.value.size;
      return _fitted(
        size.width > 0 ? size : const Size(16, 9),
        VideoPlayer(video),
      );
    }
    final mjpeg = stream.mjpeg;
    if (mjpeg != null) {
      return ValueListenableBuilder(
        valueListenable: mjpeg.frame,
        builder: (context, image, _) => image == null
            ? const SizedBox.shrink()
            : RawImage(
                image: image,
                fit: fit,
                filterQuality: FilterQuality.medium,
              ),
      );
    }
    return null;
  }

  Widget _fitted(Size size, Widget child) => FittedBox(
    fit: fit,
    clipBehavior: Clip.hardEdge,
    child: SizedBox(width: size.width, height: size.height, child: child),
  );
}
