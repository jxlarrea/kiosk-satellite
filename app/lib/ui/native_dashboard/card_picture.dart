import 'package:flutter/material.dart';

import '../resized_image.dart';

/// [url] with the size Home Assistant should send the picture at, when it
/// is a camera's still (`/api/camera_proxy/`): Home Assistant then scales
/// it down itself, to the nearest size that still covers [width] x
/// [height] pixels, so a 4K camera's megabyte becomes a few kilobytes on
/// the way here. Any other address comes back as it is.
String sizedCameraStill(String url, int width, int height) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.path.contains('/api/camera_proxy/')) return url;
  final query = uri.queryParametersAll;
  if (query.containsKey('width') || query.containsKey('height')) return url;
  return uri
      .replace(
        queryParameters: {
          ...query,
          'width': ['$width'],
          'height': ['$height'],
        },
      )
      .toString();
}

/// Lets [child] play multi-frame images even when Android's transition
/// animation scale is zero ([MediaQueryData.disableAnimations]), which kiosk
/// setup guides often turn off. [TickerMode] still pauses them while a
/// dashboard or view is offscreen.
Widget allowAnimatedImage(BuildContext context, Widget child) =>
    MediaQuery.disableAnimationsOf(context)
    ? MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: false),
        child: child,
      )
    : child;

/// A picture from the network on a card, decoded at the size of its box in
/// device pixels rather than its own, so it takes the memory of what is
/// drawn. When [url] changes, as a camera's still does every few seconds,
/// the picture before stays up until the new one is in and is then let go
/// rather than kept in the image cache.
class CardPicture extends StatefulWidget {
  const CardPicture({
    super.key,
    required this.url,
    this.headers = const {},
    this.fit = BoxFit.cover,
    required this.errorBuilder,
  });

  final String url;
  final Map<String, String> headers;
  final BoxFit fit;
  final ImageErrorWidgetBuilder errorBuilder;

  @override
  State<CardPicture> createState() => _CardPictureState();
}

class _CardPictureState extends State<CardPicture> {
  SizedImage? _last;

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final screen = MediaQuery.sizeOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final width =
            ((box.hasBoundedWidth ? box.maxWidth : screen.width) * ratio)
                .ceil()
                .clamp(1, 8192);
        final height =
            ((box.hasBoundedHeight ? box.maxHeight : screen.height) * ratio)
                .ceil()
                .clamp(1, 8192);
        final sized = sizedCameraStill(widget.url, width, height);
        final image = SizedImage.network(
          sized,
          unresizedSource: sized == widget.url ? null : widget.url,
          headers: widget.headers,
          width: width,
          height: height,
          cover: widget.fit != BoxFit.contain,
        );
        final last = _last;
        if (last != null && last != image) {
          PaintingBinding.instance.imageCache.evict(last);
        }
        _last = image;
        return allowAnimatedImage(
          context,
          Image(
            image: image,
            fit: widget.fit,
            gaplessPlayback: true,
            errorBuilder: widget.errorBuilder,
          ),
        );
      },
    );
  }
}
