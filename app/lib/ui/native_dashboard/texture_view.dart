import 'dart:convert';

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/plugin_cards.dart';
import '../compass/compass_touch_claims.dart';

/// The UI scale the dashboard under it is drawn at, the view's own or the
/// one of Settings, for what draws in the screen's own pixels.
class DashboardScaleScope extends InheritedWidget {
  const DashboardScaleScope({
    super.key,
    required this.scale,
    required super.child,
  });

  final double scale;

  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DashboardScaleScope>()?.scale;

  @override
  bool updateShouldNotify(DashboardScaleScope old) => old.scale != scale;
}

/// A texture card's surface: what a plugin's renderer draws on Android,
/// shown at the card's size in pixels. The renderer draws only while the
/// card shows: a view kept built off screen, or under the screensaver,
/// tells it to stop. [args] reach the renderer whenever they change, and
/// with [touch] on, touches do too, in the surface's pixels.
class PluginTextureView extends StatefulWidget {
  const PluginTextureView({
    super.key,
    required this.plugin,
    required this.renderer,
    this.args = const {},
    this.touch = false,
    this.scale = 1,
  });

  final String plugin;
  final String renderer;
  final Map<String, Object?> args;
  final bool touch;

  /// The dashboard's UI scale, which draws everything that much larger,
  /// where no [DashboardScaleScope] above says the one it is drawn at.
  final double scale;

  @override
  State<PluginTextureView> createState() => _PluginTextureViewState();
}

class _PluginTextureViewState extends State<PluginTextureView> {
  int? _texture;
  bool _creating = false;
  bool _gone = false;
  (int, int)? _size;
  String _args = '';
  bool? _shown;

  /// Pixels per logical pixel, with the UI scale.
  double _density = 1;

  CardTextureHost? get _host => cardTextureHost;

  bool get _published =>
      pluginCardRenderers.value[widget.plugin]?.contains(widget.renderer) ??
      false;

  @override
  void initState() {
    super.initState();
    pluginCardRenderers.addListener(_renderersChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _density =
        MediaQuery.devicePixelRatioOf(context) *
        (DashboardScaleScope.maybeOf(context) ?? widget.scale);
    // A view kept built but not shown, or covered, draws nothing.
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown != _shown) {
      _shown = shown;
      final texture = _texture;
      if (texture != null) _host?.visible(texture, shown);
    }
  }

  @override
  void didUpdateWidget(PluginTextureView old) {
    super.didUpdateWidget(old);
    if (old.plugin != widget.plugin || old.renderer != widget.renderer) {
      _drop();
      _renderersChanged();
      return;
    }
    final texture = _texture;
    final args = _encode(widget.args);
    if (texture != null && args != _args) {
      _args = args;
      _host?.args(
        texture,
        plainTemplateValue(widget.args) as Map<String, Object?>,
      );
    }
  }

  @override
  void dispose() {
    _gone = true;
    pluginCardRenderers.removeListener(_renderersChanged);
    _drop();
    super.dispose();
  }

  void _renderersChanged() {
    if (!_published) {
      if (_texture != null) setState(_drop);
      return;
    }
    if (_texture == null && mounted) setState(() {});
  }

  void _drop() {
    final texture = _texture;
    _texture = null;
    if (texture != null) _host?.dispose(texture);
  }

  /// Makes or resizes the surface for a box of [size] logical pixels.
  Future<void> _ensure(Size size) async {
    final host = _host;
    if (host == null || !_published || size.isEmpty) return;
    final px = (
      (size.width * _density).round().clamp(1, 4096),
      (size.height * _density).round().clamp(1, 4096),
    );
    final texture = _texture;
    if (texture != null) {
      if (px != _size) {
        _size = px;
        host.resize(texture, px.$1, px.$2);
      }
      return;
    }
    if (_creating) return;
    _creating = true;
    _size = px;
    _args = _encode(widget.args);
    final made = await host.create(
      widget.plugin,
      widget.renderer,
      px.$1,
      px.$2,
      _density,
      plainTemplateValue(widget.args) as Map<String, Object?>,
    );
    _creating = false;
    if (made == null) return;
    if (_gone || !_published) {
      host.dispose(made);
      return;
    }
    if (_shown == false) host.visible(made, false);
    setState(() => _texture = made);
  }

  void _touch(int action, PointerEvent e) {
    final texture = _texture;
    if (texture == null) return;
    _host?.touch(
      texture,
      action,
      e.localPosition.dx * _density,
      e.localPosition.dy * _density,
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget view = LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        if (size.isFinite) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _ensure(size);
          });
        }
        final texture = _texture;
        return SizedBox.expand(
          child: texture == null
              ? null
              : Texture(textureId: texture, filterQuality: FilterQuality.low),
        );
      },
    );
    if (widget.touch) {
      view = CompassClaimTouches(
        child: GestureDetector(
          // Touches belong to the renderer, not the card's own tap.
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          onLongPress: () {},
          onPanStart: (_) {},
          child: Listener(
            onPointerDown: (e) => _touch(0, e),
            onPointerMove: (e) => _touch(1, e),
            onPointerUp: (e) => _touch(2, e),
            onPointerCancel: (e) => _touch(3, e),
            child: view,
          ),
        ),
      );
    }
    return view;
  }
}

String _encode(Object? v) => jsonEncode(plainTemplateValue(v));

/// A copy of [v] as plain data, which the plugin channel carries and JSON
/// can hold: a color as `#rrggbbaa`, a number that is not finite as null
/// and anything else that is not a map, list, string, number or boolean as
/// text.
Object? plainTemplateValue(Object? v) => switch (v) {
  double(isFinite: false) => null,
  null || bool() || num() || String() => v,
  Color c =>
    '#${[c.r, c.g, c.b, c.a].map((x) => (x * 255).round().toRadixString(16).padLeft(2, '0')).join()}',
  Map m => {for (final e in m.entries) '${e.key}': plainTemplateValue(e.value)},
  List l => [for (final x in l) plainTemplateValue(x)],
  _ => '$v',
};
