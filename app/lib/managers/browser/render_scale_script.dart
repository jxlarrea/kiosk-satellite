/// The Render scale setting, a percent, as the factor a WebView is laid out
/// at. 1.0 is the screen's own resolution and leaves everything as it is.
double renderScaleFactor(num percent) =>
    (percent.toDouble() / 100).clamp(0.5, 1.0).toDouble();

/// Makes `window.devicePixelRatio` report the render scale (issue #1846).
///
/// A WebView drawn at a lower render scale is a smaller view painted back
/// up to its place on the screen, and the viewport scale takes the factor
/// in so the page keeps its layout (viewport_zoom_script.dart). One CSS
/// pixel then covers that many fewer pixels of the view, but the ratio the
/// page reads is still the screen's. A chart, a map or a 3D scene sizes its
/// canvas as CSS size times devicePixelRatio, so it would go on drawing
/// every pixel of the full resolution and the WebView would scale the
/// result down: the cost the setting is there to cut. With the ratio
/// multiplied by the factor a canvas holds exactly the pixels the view
/// shows.
///
/// A document-start script for every frame: a canvas in an iframe card is
/// sized by its own window. The factor is fixed for the life of the
/// WebView, which is rebuilt when the setting changes. Media queries and
/// image sets keep answering for the screen's real ratio, which only costs
/// a sharper image than the view can show.
///
/// The attribute is replaceable, so a page may assign it. The setter turns
/// it into a plain value, as the browser's own does.
String renderScaleJs(double scale) =>
    '''
(function () {
  if (window.__ksRenderScale) return;
  var scale = $scale;
  var own = null;
  for (var o = window; o && !own; o = Object.getPrototypeOf(o)) {
    own = Object.getOwnPropertyDescriptor(o, 'devicePixelRatio');
  }
  if (!own || !own.get) return;
  window.__ksRenderScale = scale;
  var real = own.get;
  try {
    Object.defineProperty(window, 'devicePixelRatio', {
      configurable: true,
      enumerable: true,
      get: function () { return real.call(window) * scale; },
      set: function (value) {
        Object.defineProperty(window, 'devicePixelRatio', {
          configurable: true,
          enumerable: true,
          writable: true,
          value: value,
        });
      },
    });
  } catch (e) {
    window.__ksRenderScale = 0;
  }
})();
''';
