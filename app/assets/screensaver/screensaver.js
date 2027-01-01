'use strict';
const CFG = window.__ksScreensaver || {};
const content = document.getElementById('content');
const msgEl = document.getElementById('msg');

const bridge = (name, arg) => {
  try { window.flutter_inappwebview?.callHandler(name, arg); } catch (_) {}
};
const log = (m) => bridge('log', String(m));
const msg = (m) => { msgEl.textContent = m || ''; };

// Any tap wakes the device — the Flutter side dismisses. document-level so it
// works over the iframe (which is pointer-events:none) and any media element.
['pointerdown', 'click', 'keydown'].forEach((e) =>
  document.addEventListener(e, () => bridge('dismiss'), true));

/* ── Home Assistant websocket ─────────────────────────────────────────────
   A small client: authenticate with the token, issue id'd commands, and keep
   subscriptions open for the camera WebRTC handshake. */
class Hass {
  constructor(url, token) {
    this._base = url.replace(/\/$/, '');
    this._token = token;
    this._id = 1;
    this._pending = new Map();   // id -> {resolve, reject}
    this._subs = new Map();      // id -> callback
  }
  hassUrl(path = '') { return this._base + path; }
  connect() {
    const wsUrl = this._base.replace(/^http/, 'ws') + '/api/websocket';
    return new Promise((resolve, reject) => {
      const ws = new WebSocket(wsUrl);
      this._ws = ws;
      ws.onmessage = (ev) => {
        const m = JSON.parse(ev.data);
        if (m.type === 'auth_required') {
          ws.send(JSON.stringify({ type: 'auth', access_token: this._token }));
        } else if (m.type === 'auth_ok') {
          resolve();
        } else if (m.type === 'auth_invalid') {
          reject(new Error('auth invalid'));
        } else if (m.type === 'result') {
          const p = this._pending.get(m.id);
          if (p) {
            this._pending.delete(m.id);
            m.success ? p.resolve(m.result) : p.reject(new Error(m.error?.message || 'error'));
          }
        } else if (m.type === 'event') {
          const cb = this._subs.get(m.id);
          if (cb) cb(m.event);
        }
      };
      ws.onerror = () => reject(new Error('ws error'));
      ws.onclose = () => {
        this._pending.forEach((p) => p.reject(new Error('ws closed')));
        this._pending.clear();
      };
    });
  }
  send(msg) {
    const id = this._id++;
    return new Promise((resolve, reject) => {
      this._pending.set(id, { resolve, reject });
      this._ws.send(JSON.stringify({ ...msg, id }));
    });
  }
  // A subscription: the command stays open and streams events to cb until
  // unsubscribed. Used by the WebRTC offer handshake.
  subscribe(msg, cb) {
    const id = this._id++;
    this._subs.set(id, cb);
    this._ws.send(JSON.stringify({ ...msg, id }));
    return {
      id,
      close: () => {
        this._subs.delete(id);
        this._ws.send(JSON.stringify({ id: this._id++, type: 'unsubscribe_events', subscription: id }));
      },
    };
  }
  async signPath(path, expires = 3600) {
    const r = await this.send({ type: 'auth/sign_path', path, expires });
    return this.hassUrl(r.path);
  }
}

/* ── Transitions ──────────────────────────────────────────────────────────
   Add the new element on top, run the configured hand-off, then drop the
   ones under it — no black flash between items. Ken Burns drifts stills
   for their whole hold; video and camera streams supply their own motion
   and fall back to the crossfade. */
const TRANSITION = ['none', 'fade', 'slide', 'zoom', 'kenburns', 'random']
  .includes(CFG.mediaTransition) ? CFG.mediaTransition : 'fade';
const TDUR = { fade: 650, slide: 550, zoom: 650, kenburns: 850 };
const RANDOM_POOL = ['fade', 'slide', 'zoom', 'kenburns'];
let kbAnchor = 0;

function showElement(el, opts) {
  const still = !!(opts && opts.still);
  let t = TRANSITION === 'random'
    ? RANDOM_POOL[Math.floor(Math.random() * RANDOM_POOL.length)]
    : TRANSITION;
  if (t === 'kenburns' && !still) t = 'fade';
  el.classList.add('media');
  if (t === 'none') {
    el.classList.add('cut');
    content.appendChild(el);
    while (el.previousElementSibling) el.previousElementSibling.remove();
    return el;
  }
  el.classList.add('t-' + t);
  if (t === 'kenburns') {
    // The drift outlives the hold by the fade, so it never freezes on
    // screen; each slide anchors a different corner.
    el.style.setProperty('--kb-dur', (((opts && opts.holdMs) || 10000) + 2000) + 'ms');
    (el.querySelector('.photo') || el).style.transformOrigin =
      ['20% 20%', '80% 80%', '80% 20%', '20% 80%'][kbAnchor++ % 4];
  }
  content.appendChild(el);
  // Resolve the entry style now. A frame callback runs before that frame's
  // style pass, so without this the element is first styled with 'in'
  // already on and there is no start state to transition from (#1651).
  void getComputedStyle(el).opacity;
  requestAnimationFrame(() => {
    el.classList.add('in');
    // Only the push moves the incumbents; under the others they simply
    // sit beneath the opaque newcomer until removal.
    if (t === 'slide') {
      for (let p = el.previousElementSibling; p; p = p.previousElementSibling) p.classList.add('slide-out');
    }
    setTimeout(() => {
      // Sweep only what is still stacked beneath el. 'Everything except
      // el' here would raze elements appended while this timer was
      // pending — two quick shows used to annihilate each other and
      // leave the stage black.
      while (el.previousElementSibling) el.previousElementSibling.remove();
    }, TDUR[t]);
  });
  return el;
}

/* ── Fill the screen ──────────────────────────────────────────────────────
   The same recipe as the app's other photo modes. On 'smart', a photo
   shaped close enough to the panel (crop capped at a 1.45x ratio mismatch)
   is cover-fitted edge to edge, and one that keeps its full frame gets
   itself, blurred and dimmed, as the backdrop instead of black bars.
   'always' drops the cap and crops every photo to the edges; 'off' keeps
   every frame between black bars. */
function fillFor(img) {
  return fillForSize(img.naturalWidth, img.naturalHeight);
}

function fillForSize(w, h) {
  const mode = CFG.mediaFill;
  if (!mode || mode === 'off') return null;
  // Always answers before the shapes are read: nothing it shows is ever
  // framed, so an unreadable size has no decision to change.
  if (mode === 'always') return 'cover';
  const sw = window.innerWidth, sh = window.innerHeight;
  if (!w || !h || !sw || !sh) return null;
  const photo = w / h, screen = sw / sh;
  return Math.max(photo / screen, screen / photo) <= 1.45 ? 'cover' : 'backdrop';
}

/* The backdrop is a canvas, not a CSS filter: the blur is baked once at a
   fraction of the panel's size and the upscale finishes it, so nothing is
   filtered per frame while the photo drifts over it. A live filter on a
   full-screen layer is a standing GPU tax on the weak tablets kiosks run
   on. Cross-origin pixels taint the canvas, which only matters for reading
   it back, and nothing does. */
function backdropFor(img) {
  const c = document.createElement('canvas');
  c.className = 'backdrop';
  const ctx = c.getContext('2d');
  const hasFilter = typeof ctx.filter === 'string';
  // Without canvas filters the downscale itself is the blur; go smaller.
  const shrink = hasFilter ? 8 : 24;
  const W = Math.max(1, Math.round(window.innerWidth / shrink));
  const H = Math.max(1, Math.round(window.innerHeight / shrink));
  c.width = W; c.height = H;
  const iw = img.naturalWidth, ih = img.naturalHeight;
  // Cover the canvas with a margin: a blur fades to nothing at its edges,
  // and overdrawing keeps that fringe off screen.
  const s = Math.max(W / iw, H / ih) * 1.15;
  const dw = iw * s, dh = ih * s;
  ctx.fillStyle = '#000';
  ctx.fillRect(0, 0, W, H);
  if (hasFilter) ctx.filter = 'blur(' + Math.round(40 / shrink) + 'px)';
  ctx.drawImage(img, (W - dw) / 2, (H - dh) / 2, dw, dh);
  if (hasFilter) ctx.filter = 'none';
  ctx.fillStyle = 'rgba(0,0,0,0.6)';
  ctx.fillRect(0, 0, W, H);
  return c;
}

/* A still's stage: the photo, cover-fitted or framed over its backdrop.
   Built once the photo has pixels, since the decision needs its shape. */
function applyPhotoFill(img) {
  const wrap = img.parentElement;
  if (!wrap) return;
  const fill = fillFor(img);
  wrap.classList.toggle('cover', fill === 'cover');
  const old = wrap.querySelector('.backdrop');
  if (old) old.remove();
  if (fill === 'backdrop') {
    try { wrap.insertBefore(backdropFor(img), img); }
    catch (e) { log('media: backdrop failed ' + e); }
  }
}

function stillFor(img) {
  const wrap = document.createElement('div');
  img.classList.add('photo');
  wrap.appendChild(img);
  applyPhotoFill(img);
  return wrap;
}

/* A video slide follows the same rule on its own shape (issue #1298). One
   that keeps its frame sits between black bars: a blurred backdrop would
   have to blur every frame. Camera streams are left as they are. */
function applyVideoFill(v) {
  v.classList.toggle('cover', fillForSize(v.videoWidth, v.videoHeight) === 'cover');
}

// Reframe visible photos without restarting the playlist or its hold timer.
function refreshPhotoFill() {
  content.querySelectorAll('img.photo').forEach(applyPhotoFill);
  content.querySelectorAll('video.slide-video').forEach(applyVideoFill);
}
window.__ksPhotoFill = (fill) => {
  if (!['off', 'smart', 'always'].includes(fill)) return;
  CFG.mediaFill = fill;
  refreshPhotoFill();
};
// Video length changed while the screensaver is up: the next video follows
// it, the one playing keeps its own.
window.__ksVideoLength = (length) => {
  if (length !== 'full' && length !== 'interval' && !/^[1-9][0-9]*$/.test(String(length))) return;
  CFG.mediaVideoLength = length;
};
window.addEventListener('resize', refreshPhotoFill);

/* ── Camera WebRTC ────────────────────────────────────────────────────────
   HA's native signalling (camera/webrtc/*), the same flow as ha-web-rtc-player:
   capability check, offer as a subscription, trickle ICE, attach the stream.
   No go2rtc, no HLS. */
async function cameraSupportsWebrtc(hass, entity) {
  try {
    const caps = await hass.send({ type: 'camera/capabilities', entity_id: entity });
    return (caps?.frontend_stream_types || []).includes('web_rtc');
  } catch (_) { return false; }
}

function playCameraWebrtc(hass, entity) {
  return new Promise(async (resolve, reject) => {
    let pc, sub, settled = false;
    const done = (ok, err) => {
      if (settled) return;
      settled = true;
      if (ok) resolve(() => { try { sub?.close(); } catch (_) {} try { pc?.close(); } catch (_) {} });
      else { try { sub?.close(); } catch (_) {} try { pc?.close(); } catch (_) {} reject(err); }
    };
    try {
      let config = {};
      try {
        const c = await hass.send({ type: 'camera/webrtc/get_client_config', entity_id: entity });
        config = c?.configuration || {};
      } catch (_) {}
      pc = new RTCPeerConnection(config);
      pc.addTransceiver('video', { direction: 'recvonly' });
      pc.addTransceiver('audio', { direction: 'recvonly' });

      let sessionId = null;
      const localBuf = [];
      pc.onicecandidate = (e) => {
        if (!e.candidate) return;
        if (sessionId) {
          hass._ws.send(JSON.stringify({ id: hass._id++, type: 'camera/webrtc/candidate',
            entity_id: entity, session_id: sessionId, candidate: e.candidate.toJSON() }));
        } else {
          localBuf.push(e.candidate.toJSON());
        }
      };
      let attached = false;
      pc.ontrack = (e) => {
        if (attached) return;   // fires per track (video + audio) — attach once
        attached = true;
        const video = document.createElement('video');
        video.autoplay = true; video.muted = true; video.playsInline = true;
        video.setAttribute('muted', ''); video.setAttribute('playsinline', '');
        video.onerror = () => log('camera: video element error');
        video.srcObject = e.streams[0];
        showElement(video);
        // Autoplay is unreliable even muted inside a WebView; kick it.
        video.play().catch((err) => log('camera: play() failed: ' + err));
        done(true);
      };

      const offer = await pc.createOffer();
      await pc.setLocalDescription(offer);

      const remoteBuf = [];
      sub = hass.subscribe(
        { type: 'camera/webrtc/offer', entity_id: entity, offer: offer.sdp },
        async (event) => {
          if (event.type === 'session') {
            sessionId = event.session_id;
            localBuf.forEach((c) => hass._ws.send(JSON.stringify({ id: hass._id++,
              type: 'camera/webrtc/candidate', entity_id: entity, session_id: sessionId, candidate: c })));
            localBuf.length = 0;
          } else if (event.type === 'answer') {
            await pc.setRemoteDescription({ type: 'answer', sdp: event.answer });
            remoteBuf.forEach((c) => pc.addIceCandidate(c).catch(() => {}));
            remoteBuf.length = 0;
          } else if (event.type === 'candidate') {
            const cand = { candidate: event.candidate, sdpMLineIndex: 0 };
            if (pc.remoteDescription) pc.addIceCandidate(cand).catch(() => {});
            else remoteBuf.push(cand);
          } else if (event.type === 'error') {
            done(false, new Error(event.message || 'webrtc error'));
          }
        },
      );
      // If nothing attaches within a few seconds, fall back.
      setTimeout(() => done(false, new Error('webrtc timeout')), 8000);
    } catch (e) { done(false, e); }
  });
}

async function playCameraMjpeg(hass, entity) {
  const url = await hass.signPath(`/api/camera_proxy_stream/${entity}`);
  const img = document.createElement('img');
  img.src = url;
  showElement(img);
}

/* ── Playlist ─────────────────────────────────────────────────────────────*/
const cameraOf = (id) => (id || '').match(/^media-source:\/\/camera\/(camera\.[a-z0-9_]+)/i)?.[1] || null;
const isImage = (m, u) => /^image\//.test(m || '') || /\.(jpe?g|png|gif|webp|bmp|avif|svg)$/i.test(u || '');
const isVideo = (m, u) => /^video\//.test(m || '') || /\.(mp4|webm|ogg|mov)$/i.test(u || '');
// A leaf the slideshow can show. HA's Immich source marks every photo
// can_play false, so a leaf in the image class counts as well.
const isShowable = (c) => !c.can_expand && (c.can_play || c.media_class === 'image' || isImage(c.media_content_type));

async function resolvePlaylist(hass, mediaId, recursive) {
  const MAX = 12000, MAX_FOLDERS = 200, MAX_DEPTH = 5;
  let node;
  try { node = await hass.send({ type: 'media_source/browse_media', media_content_id: mediaId }); }
  catch (e) { return [mediaId]; }
  if (!node.children || !node.children.length) return [mediaId];

  const items = [];
  const folders = [[node, 0]];
  let folderCount = 0;
  while (folders.length && items.length < MAX && folderCount < MAX_FOLDERS) {
    const [n, depth] = folders.shift();
    for (const c of (n.children || [])) {
      if (isShowable(c)) items.push(c.media_content_id);
      else if (c.can_expand && recursive && depth < MAX_DEPTH) {
        try {
          const sub = await hass.send({ type: 'media_source/browse_media', media_content_id: c.media_content_id });
          folders.push([sub, depth + 1]);
          folderCount++;
        } catch (_) {}
      }
      if (items.length >= MAX) break;
    }
  }
  return items.length ? items : [mediaId];
}

function shuffle(a) {
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}

/* ── Playback loop ────────────────────────────────────────────────────────*/
let cleanup = null;      // teardown for the current camera stream, if any
const failedWebrtc = new Set();

/// The showing photo's hold timer, cleared when a step arrives before it
/// fires; a video or a camera has no hold, its end (or nothing) is the cue.
let hold = null;
let holdCallback = null, holdRemaining = 0, holdStarted = 0;
let photosActive = CFG.photoActive !== false;
let pendingPhoto = null;
let photoEpoch = 0;
let slideEpoch = 0;

/* Name the slide on screen to the app, which draws the photo's details over
   the page. A photo is named once it is drawn: building its backdrop and
   decoding it again can hold a slow device for seconds, and its details
   would sit over the photo before it all that time (#2279). The third frame
   after the hand-off is the first to run with the photo on screen. */
function announceSlide(slide, drawn) {
  const epoch = ++slideEpoch;
  const send = () => { if (epoch === slideEpoch) bridge('slide', slide); };
  if (!drawn) { send(); return; }
  let frames = 3;
  const tick = () => { if (--frames > 0) requestAnimationFrame(tick); else send(); };
  requestAnimationFrame(tick);
}

function clearPhotoHold() {
  if (hold !== null) clearTimeout(hold);
  hold = null;
  holdCallback = null;
}

function resumePhotoHold() {
  if (!photosActive || !holdCallback || hold !== null) return;
  holdStarted = Date.now();
  hold = setTimeout(() => {
    const callback = holdCallback;
    hold = null;
    holdCallback = null;
    callback();
  }, Math.max(0, holdRemaining));
}

function startPhotoHold(callback, milliseconds) {
  clearPhotoHold();
  holdCallback = callback;
  holdRemaining = milliseconds;
  resumePhotoHold();
}

window.__ksPhotoActive = (active) => {
  photosActive = !!active;
  document.documentElement.classList.toggle('photo-paused', !photosActive);
  if (!photosActive) {
    if (hold !== null) {
      clearTimeout(hold);
      hold = null;
      holdRemaining -= Date.now() - holdStarted;
    }
  } else if (pendingPhoto) {
    const show = pendingPhoto;
    pendingPhoto = null;
    show();
  } else {
    resumePhotoHold();
  }
};
window.__ksPhotoActive(photosActive);

// How long a video may play before the next item, or null to play it to its
// end. Same as photos uses the photo interval and a number is a cap in
// seconds. A shorter video still ends on its own first.
function videoHoldMs(length, intervalMs) {
  if (length === 'interval') return intervalMs;
  if (!/^[1-9][0-9]*$/.test(String(length))) return null;
  return Number(length) * 1000;
}

async function playItem(hass, id, playlist, advance, intervalMs) {
  if (cleanup) { cleanup(); cleanup = null; }
  clearPhotoHold();
  pendingPhoto = null;
  const epoch = ++photoEpoch;
  const cam = cameraOf(id);
  if (cam) {
    announceSlide(null); // no photo details for a camera
    log('camera: ' + cam);
    let webrtc = false;
    try { webrtc = !failedWebrtc.has(cam) && await cameraSupportsWebrtc(hass, cam); } catch (e) { log('camera: caps error ' + e); }
    log('camera: webrtc supported = ' + webrtc);
    if (webrtc) {
      try { cleanup = await playCameraWebrtc(hass, cam); log('camera: webrtc attached'); return; }
      catch (e) { log('camera: webrtc failed ' + e); failedWebrtc.add(cam); }
    }
    try { await playCameraMjpeg(hass, cam); log('camera: mjpeg started'); } catch (e) { log('camera: mjpeg failed ' + e); advance(); }
    return;
  }
  // image or video
  let resolved;
  try { resolved = await hass.send({ type: 'media_source/resolve_media', media_content_id: id }); }
  catch (e) { advance(); return; }
  if (epoch !== photoEpoch) return;
  let url = resolved.url;
  if (url && url.startsWith('/')) url = hass.hassUrl(url);

  log('media: resolved ' + (resolved.mime_type || '?') + ' ' + (url || '').slice(0, 60));
  if (isVideo(resolved.mime_type, url)) {
    const v = document.createElement('video');
    v.className = 'slide-video';
    v.src = url; v.autoplay = true; v.muted = true; v.playsInline = true;
    v.loop = playlist.length === 1;
    // Only the slide on screen moves the deck: a video cut short by its
    // hold keeps playing under the hand-off and may end in the meantime.
    const current = () => { if (epoch === photoEpoch) advance(); };
    if (playlist.length > 1) v.addEventListener('ended', current);
    v.addEventListener('error', current);
    v.addEventListener('loadedmetadata', () => applyVideoFill(v));
    // Video length on Same as photos or a cap: a hold runs too, and the
    // first of it or the video's end moves on.
    const holdMs = videoHoldMs(CFG.mediaVideoLength, intervalMs);
    if (playlist.length > 1 && holdMs !== null) {
      v.addEventListener('playing', () => {
        if (epoch === photoEpoch && holdCallback === null) startPhotoHold(advance, holdMs);
      }, { once: true });
    }
    announceSlide({ id, video: true }); // no url, so no photo details
    showElement(v);
  } else {
    if (/^audio\//.test(resolved.mime_type || '')) {
      // A folder can hold sounds; there is nothing to show for one. Skip
      // now — pushing it through a broken <img> would also schedule a
      // phantom hold timer that later fires mid-photo and skips a slide.
      advance();
      return;
    }
    const img = document.createElement('img');
    img.onerror = advance;
    // Shown once there are pixels: the fill decision needs the photo's
    // shape, the hand-off then runs over a picture instead of a blank,
    // and the hold starts here too, not when the fetch starts.
    img.onload = () => {
      const show = () => {
        if (epoch !== photoEpoch) return;
        if (!photosActive) { pendingPhoto = show; return; }
        showElement(stillFor(img), { still: true, holdMs: intervalMs });
        announceSlide({ id, url }, true);
        if (playlist.length > 1) startPhotoHold(advance, intervalMs);
      };
      if (img.decode) img.decode().then(show, show); else show();
    };
    // A head start for the app's EXIF read while the image loads.
    bridge('photo', { id, url });
    img.src = url;
  }
}

async function runMedia() {
  const token = CFG.haToken, url = CFG.haUrl;
  if (!url || !token) { msg('Home Assistant is not connected.'); return; }
  if (!CFG.mediaId) { msg('No media selected.'); return; }
  msg('Loading…');
  log('media: connecting to ' + url + ' (token ' + (token ? token.length + ' chars' : 'MISSING') + ')');
  const hass = new Hass(url, token);
  try { await hass.connect(); } catch (e) { log('media: connect failed: ' + e); msg('Could not connect to Home Assistant: ' + e); return; }
  log('media: connected');

  // A single pick is never browsed: HA's Immich source answers a photo's id
  // with its whole album, which would turn one photo into a slideshow.
  let playlist = CFG.mediaIsFolder
    ? await resolvePlaylist(hass, CFG.mediaId, !!CFG.mediaRecursive)
    : [CFG.mediaId];
  log('media: playlist has ' + playlist.length + ' item(s); first=' + playlist[0]);
  if (CFG.mediaShuffle) playlist = shuffle(playlist);
  if (!playlist.length) { msg('Nothing to show.'); return; }
  msg('');

  const intervalMs = Math.max(2, Number(CFG.mediaIntervalSeconds) || 10) * 1000;
  let i = 0, advancing = false;
  const step = (by) => {
    if (!photosActive) { pendingPhoto = () => step(by); return; }
    if (advancing) return;       // ended + timeout can race
    advancing = true;
    i = (i + by + playlist.length) % playlist.length;
    setTimeout(() => { advancing = false; playItem(hass, playlist[i], playlist, advance, intervalMs); }, 50);
  };
  const advance = () => step(1);
  // The app's hand on the deck (the next and previous slide buttons in
  // Home Assistant). A slide's own hold is dropped so the new one gets a
  // full turn instead of the remainder of the old.
  window.__ksSlide = (dir) => { clearPhotoHold(); step(dir < 0 ? -1 : 1); };
  playItem(hass, playlist[i], playlist, advance, intervalMs);
}

function runWebsite() {
  if (!CFG.websiteUrl) { document.body.style.background = '#000'; return; }
  const f = document.createElement('iframe');
  f.referrerPolicy = 'no-referrer';
  f.allow = 'autoplay; fullscreen';
  f.src = CFG.websiteUrl;
  f.addEventListener('load', () => f.classList.add('in'));
  content.appendChild(f);
}

/* ── Pixel shift (burn-in) ────────────────────────────────────────────────*/
if (CFG.pixelShift) {
  setInterval(() => {
    const max = Math.min(24, window.innerWidth * 0.015);
    const x = (Math.random() * 2 - 1) * max, y = (Math.random() * 2 - 1) * max;
    content.style.transform = `translate(${x}px, ${y}px)`;
  }, 60000);
}

if (CFG.mode === 'website') runWebsite();
else runMedia();
