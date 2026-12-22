/// The page's half of Compass navigation.
///
/// The swipe itself is read on the Flutter side, from raw pointer events
/// that never enter the gesture arena, so the WebView keeps every touch as
/// it always did. What Flutter cannot see is the page: whether the finger
/// landed on something that owns its own drag (a slider, a color picker, a
/// map, a carousel, a swipeable card or a card that scrolls sideways) and
/// whether the page can still scroll the way a vertical swipe would go.
/// This probe answers both through the `ksCompassTouch` handler:
///
/// * `h`: a sideways swipe belongs to the page (a slider, a map, a dialog,
///   a sideways scroller, a carousel, a card with `touch-action: pan-y` or
///   `none`, or an element marked `data-ks-no-swipe`).
/// * `v`: an up or down swipe belongs to the page (2D or vertical controls,
///   dialogs, maps, `touch-action: pan-x` or `none`, or `data-ks-no-swipe`).
/// * `top` / `bottom`: every scroller under the finger, the document
///   included, is at its top or bottom, so a pull past that edge is the
///   kiosk's to take.
/// * `carousel`: with the dashboard carousel (carousel_script.dart) on and a
///   dashboard view on screen, whether it has a view before (`p`) and after
///   (`n`) the one on screen. A sideways swipe toward one is the carousel's.
///   Past the first or last view it is Compass's.
///
/// The carousel reads the same answer, so a touch a card owns moves neither.
///
/// Probes at `pointerdown` (before custom elements mutate or detach inner
/// shadow nodes) with `touchstart` follow-up, and upgrades the hint if a
/// card claims the active touch via `preventDefault()`, `setPointerCapture`,
/// range `input` or horizontal `scrollLeft` movement. Always injected,
/// acting only while `window.__ksCompassEnabled` says so.
const compassPageScript = r'''
(function () {
  if (window.__ksCompassProbe) return;
  window.__ksCompassProbe = true;

  var BLOCK = /^(input|textarea|select)$/;
  var MEDIA = /^(video|audio|canvas|iframe)$/;
  var SHELL = /^(html|body|home-assistant|home-assistant-main|ha-drawer|mwc-drawer|app-drawer-layout|app-header-layout|partial-panel-resolver|ha-panel-lovelace|hui-root|hui-view-container|hui-view|hui-masonry-view|hui-sections-view|hui-panel-view|hui-sidebar)$/;
  var ROLES = /^(slider|scrollbar|dialog|alertdialog)$/;
  var SIBLING_SLIDER = '.bubble-range-slider, .bubble-range-fill, .range-slider, [role="slider"], input[type="range"]';

  var active = null;

  // What the carousel may do with this touch, null while it is off or the
  // page is not on a view it moves between.
  function carouselReach() {
    try {
      return window.__ksCarouselReach ? window.__ksCarouselReach() : null;
    } catch (_) { return null; }
  }

  // Capture swipe gestures over cards: the carousel also takes swipes from
  // cards that only react to swipes. `hard` is what stays with the page
  // even then (a slider, a map, a dialog, a scroller).
  function greedy() {
    return window.__ksCarouselOverCards === true &&
        window.__ksCarouselEnabled === true;
  }

  function sideways(state) {
    return state.carousel && greedy() ? state.hard : state.h;
  }

  function send(state) {
    try {
      if (window.flutter_inappwebview && window.flutter_inappwebview.callHandler) {
        var msg = {
          h: sideways(state),
          v: state.v,
          top: state.top,
          bottom: state.bottom
        };
        if (state.carousel) msg.carousel = state.carousel;
        window.flutter_inappwebview.callHandler('ksCompassTouch', msg);
      }
    } catch (_) {}
  }

  // For the carousel: whether the page owns a sideways swipe of the touch
  // that is down, as known by now.
  window.__ksCompassOwnsSideways = function () {
    return !!active && sideways(active);
  };

  function upgrade(h, v, hard) {
    if (!active) return;
    var changed = false;
    if (hard && !active.hard) { active.hard = true; changed = true; }
    if (h && !active.h) { active.h = true; changed = true; }
    if (v && !active.v) { active.v = true; changed = true; }
    if (changed) send(active);
  }

  function visibleControl(el) {
    if (!el || el.hidden) return false;
    try {
      var st = getComputedStyle(el);
      if (st.display === 'none' || st.visibility === 'hidden') return false;
    } catch (_) {}
    return true;
  }

  function hasBackgroundSlider(n, name, cls) {
    if (name !== 'bubble-card' &&
        name.indexOf('slider-button') === -1 &&
        cls.indexOf('bubble-button-card') === -1 &&
        cls.indexOf('bubble-container') === -1) {
      return false;
    }
    try {
      var hit = (n.querySelector && n.querySelector(SIBLING_SLIDER)) ||
          (n.shadowRoot && n.shadowRoot.querySelector &&
           n.shadowRoot.querySelector(SIBLING_SLIDER));
      return visibleControl(hit);
    } catch (_) {
      return false;
    }
  }

  function optOut(n, cls) {
    if (cls.indexOf('swiper-no-swiping') !== -1) return 3;
    if (!n.getAttribute) return 0;
    if (n.hasAttribute && n.hasAttribute('data-no-swipe')) {
      var raw = (n.getAttribute('data-no-swipe') || '').toLowerCase();
      if (raw === 'false' || raw === '0') return 0;
      return 3;
    }
    if (n.hasAttribute && n.hasAttribute('data-ks-no-swipe')) {
      var v = (n.getAttribute('data-ks-no-swipe') || '').trim().toLowerCase();
      if (v === 'false' || v === '0') return 0;
      if (v === 'x' || v === 'h' || v === 'horizontal') return 1;
      if (v === 'y' || v === 'v' || v === 'vertical') return 2;
      return 3;
    }
    return 0;
  }

  function ownsControl(n, name, cls) {
    if (BLOCK.test(name) || MEDIA.test(name) || n.isContentEditable === true) {
      return true;
    }
    var role = n.getAttribute ? (n.getAttribute('role') || '') : '';
    if (role && ROLES.test(role)) return true;
    if (n.getAttribute && n.getAttribute('aria-modal') === 'true') return true;
    if (name.indexOf('slider') !== -1 ||
        cls.indexOf('slider') !== -1 ||
        name.indexOf('-range') !== -1 ||
        name.indexOf('range-') !== -1 ||
        name.indexOf('color-picker') !== -1 ||
        name.indexOf('color-temp') !== -1 ||
        name === 'bar-card' ||
        name.indexOf('dialog') !== -1 ||
        name.indexOf('-map') !== -1 ||
        name.indexOf('apexcharts') !== -1 ||
        name.indexOf('plotly') !== -1 ||
        cls.indexOf('noUi-') !== -1 ||
        cls.indexOf('range-fill') !== -1 ||
        cls.indexOf('range-bar') !== -1 ||
        cls.indexOf('range-track') !== -1 ||
        cls.indexOf('seekbar') !== -1 ||
        cls.indexOf('seek-bar') !== -1 ||
        cls.indexOf('color-wheel') !== -1 ||
        cls.indexOf('leaflet') !== -1 ||
        cls.indexOf('mapboxgl') !== -1 ||
        cls.indexOf('maplibregl') !== -1 ||
        cls.indexOf('bubble-pop-up') !== -1 ||
        cls.indexOf('bubble-backdrop') !== -1 ||
        cls.indexOf('bubble-scroll-lock') !== -1) {
      return true;
    }
    if ((cls.indexOf('swiper-vertical') !== -1 ||
         cls.indexOf('swiper-container-vertical') !== -1)) {
      return true;
    }
    return false;
  }

  function ownsSideways(n, name, cls) {
    if (cls.indexOf('slide-group') !== -1 &&
        cls.indexOf('slide-group--vertical') === -1) {
      return true;
    }
    if (name.indexOf('swipe') !== -1 ||
        cls.indexOf('swipe') !== -1 ||
        name.indexOf('carousel') !== -1 ||
        cls.indexOf('carousel') !== -1 ||
        cls.indexOf('embla') !== -1 ||
        cls.indexOf('splide') !== -1 ||
        cls.indexOf('flickity') !== -1 ||
        cls.indexOf('glide') !== -1 ||
        cls.indexOf('slick-') !== -1) {
      return true;
    }
    return hasBackgroundSlider(n, name, cls);
  }

  function isViewportShell(n, name) {
    if (SHELL.test(name)) return true;
    var vw = window.innerWidth || 0;
    var vh = window.innerHeight || 0;
    return vw > 0 && vh > 0 &&
        n.clientWidth >= vw - 8 && n.clientHeight >= vh - 96;
  }

  function inspectPath(path) {
    var h = false, v = false, top = true, bottom = true;
    // Told apart from `h` only when the carousel asks for it.
    var hard = !greedy();
    var scrollers = [];
    for (var i = 0; i < path.length; i++) {
      var n = path[i];
      if (!(n instanceof Element)) continue;
      var name = n.localName || '';
      var cls = (n.getAttribute && n.getAttribute('class')) || '';

      var mask = optOut(n, cls);
      if (mask & 1) { h = true; hard = true; }
      if (mask & 2) v = true;

      if ((!h || !v || !hard) && ownsControl(n, name, cls)) {
        h = true;
        v = true;
        if (!MEDIA.test(name)) hard = true;
      } else if (!h && ownsSideways(n, name, cls)) {
        h = true;
      }
      if (!hard && hasBackgroundSlider(n, name, cls)) hard = true;

      var style = null;
      if (!SHELL.test(name) && (!h || !v)) {
        style = getComputedStyle(n);
        var ta = (style.touchAction || '').toLowerCase();
        if (ta === 'none' || ta === 'pinch-zoom') {
          h = true;
          v = true;
        } else if (!isViewportShell(n, name)) {
          var panX = ta.indexOf('pan-x') !== -1 ||
              ta.indexOf('pan-left') !== -1 ||
              ta.indexOf('pan-right') !== -1;
          var panY = ta.indexOf('pan-y') !== -1 ||
              ta.indexOf('pan-up') !== -1 ||
              ta.indexOf('pan-down') !== -1;
          if (panY && !panX) h = true;
          if (panX && !panY) v = true;
        }
      }

      if ((!h || !hard) && n.scrollWidth > n.clientWidth + 2) {
        if (!style) style = getComputedStyle(n);
        var ox = style.overflowX;
        if (ox === 'auto' || ox === 'scroll' || ox === 'overlay' ||
            n.scrollLeft > 0) {
          h = true;
          hard = true;
        } else {
          scrollers.push([n, n.scrollLeft || 0]);
        }
      }

      if ((top || bottom) && n.scrollHeight > n.clientHeight + 4) {
        if (!style) style = getComputedStyle(n);
        var oy = style.overflowY;
        if (oy === 'auto' || oy === 'scroll' || oy === 'overlay') {
          if (n.scrollTop > 4) top = false;
          if (n.scrollTop + n.clientHeight < n.scrollHeight - 4) bottom = false;
        }
      }
    }
    var doc = document.scrollingElement || document.documentElement;
    if (doc) {
      if (doc.scrollTop > 4) top = false;
      if (doc.scrollTop + window.innerHeight < doc.scrollHeight - 4) {
        bottom = false;
      }
    }
    return {
      h: h,
      v: v,
      hard: h && hard,
      top: top,
      bottom: bottom,
      scrollers: scrollers
    };
  }

  function checkDefaultPrevented(e) {
    var cur = active;
    Promise.resolve().then(function () {
      if (cur && active === cur && e.defaultPrevented) upgrade(true, true);
    });
  }

  function onPointerDown(e) {
    if (window.__ksCompassEnabled !== true) return;
    if (e.pointerType && e.pointerType !== 'touch') return;
    if (e.isPrimary === false) {
      active = null;
      return;
    }
    var path = e.composedPath ? e.composedPath() : [];
    var state = inspectPath(path);
    state.pointerId = e.pointerId;
    state.moves = 0;
    state.carousel = carouselReach();
    active = state;
    if (e.defaultPrevented) {
      state.h = true;
      state.v = true;
    }
    send(state);
    checkDefaultPrevented(e);
  }

  function onTouchStart(e) {
    if (window.__ksCompassEnabled !== true) return;
    if (!e.touches || e.touches.length !== 1) {
      active = null;
      return;
    }
    var path = e.composedPath ? e.composedPath() : [];
    var next = inspectPath(path);
    if (e.defaultPrevented) {
      next.h = true;
      next.v = true;
    }
    if (!active) {
      next.moves = 0;
      next.carousel = carouselReach();
      active = next;
      send(next);
    } else {
      if (next.scrollers.length && !active.scrollers.length) {
        active.scrollers = next.scrollers;
      }
      upgrade(next.h, next.v, next.hard);
    }
    checkDefaultPrevented(e);
  }

  function onTouchMove(e) {
    if (!active || (active.h && active.v)) return;
    if (!e.touches || e.touches.length !== 1) return;
    if (++active.moves > 8) return;
    if (e.defaultPrevented) {
      upgrade(true, true);
      return;
    }
    var list = active.scrollers;
    for (var i = 0; i < list.length; i++) {
      var item = list[i];
      if (Math.abs((item[0].scrollLeft || 0) - item[1]) > 0.5) {
        upgrade(true, false, true);
        break;
      }
    }
    checkDefaultPrevented(e);
  }

  // A card taking the touch for itself. Listening for `gotpointercapture`
  // does not tell: the browser captures every touch for whatever it landed
  // on, an empty part of the page included, and fires that event for it.
  function onCapture(el, id) {
    if (!active || (active.h && active.v)) return;
    if (active.pointerId != null && active.pointerId !== id) return;
    var name = el.localName || '';
    if (SHELL.test(name) || isViewportShell(el, name)) return;
    upgrade(true, true);
  }

  var capture = Element.prototype.setPointerCapture;
  if (capture) {
    Element.prototype.setPointerCapture = function (id) {
      try { onCapture(this, id); } catch (_) {}
      return capture.apply(this, arguments);
    };
  }

  function onInput() {
    if (active) upgrade(true, true, true);
  }

  function onEnd(e) {
    if (!e.touches || e.touches.length === 0) active = null;
  }

  function onPointerEnd(e) {
    if (e.pointerType && e.pointerType !== 'touch') return;
    if (e.isPrimary === false) return;
    if (active && (active.pointerId == null || active.pointerId === e.pointerId)) {
      active = null;
    }
  }

  window.addEventListener('pointerdown', onPointerDown, { capture: true, passive: true });
  window.addEventListener('pointerup', onPointerEnd, { capture: true, passive: true });
  window.addEventListener('pointercancel', onPointerEnd, { capture: true, passive: true });
  window.addEventListener('touchstart', onTouchStart, { capture: true, passive: true });
  window.addEventListener('touchmove', onTouchMove, { capture: true, passive: true });
  window.addEventListener('touchend', onEnd, { capture: true, passive: true });
  window.addEventListener('touchcancel', onEnd, { capture: true, passive: true });
  window.addEventListener('input', onInput, { capture: true, passive: true });
})();
''';
