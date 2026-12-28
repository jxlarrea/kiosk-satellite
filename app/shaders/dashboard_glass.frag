#version 460 core
#include <flutter/runtime_effect.glsl>
// A native dashboard card or dialog made of Liquid Glass. It looks through
// two pictures of what lies behind the cards, taken once each time the
// backdrop changes: a sharp one and a softly frosted one. The flat core of
// the pane takes one sample of the frosted picture so large cards stay cheap
// on slow GPUs, while the wide meniscus magnifies and bends the sharp picture
// cleanly around the corners with subtle prismatic dispersion, a tight wet
// inner lip and a crisp dual-diagonal specular rim that tapers at the
// off-axis corners.
//
// The card's size, in the logical pixels it is drawn in.
uniform vec2 uSize;
// Where the card lies in the pictures: its left and top, then how many of
// the pictures' units one of its pixels covers each way.
uniform vec4 uPlace;
// The size of what the pictures show, in the same units.
uniform vec2 uBackdrop;
// The card's corner radii: top left, top right, bottom right, bottom left.
uniform vec4 uRadii;
// Device pixels per pixel of the card, for a crisp edge.
uniform float uPixel;
// The glass's tint and how much of it shows.
uniform vec4 uTint;
// How much of the middle is the blurred picture, 0 to 1.
uniform float uFrost;
// 1 where offscreen pictures are stored upside down.
uniform float uFlip;
// 1 draws the sharp picture as it is, to find out whether it is flipped.
uniform float uProbe;
// How far from the card's center, each way, the pane is flat whatever its
// corners: half its size less the widest its meniscus gets.
uniform vec2 uFlat;
// 1 where the sharp picture is art under the glass, such as a sky: it is
// drawn as it is, with only the light on the meniscus and the rim over it.
// 2 leaves the art out and draws only that light, to lay over moving art.
uniform float uArt;
uniform sampler2D uSharp;
uniform sampler2D uSoft;
out vec4 fragColor;

// 45-degree upper-left key light, producing opposing top-left and bottom-right
// specular arcs with clean inflection pinches at top-right and bottom-left.
const vec2 kLight = vec2(-.7071, -.7071);

vec2 place(vec2 at) {
  vec2 uv = clamp(at / uBackdrop, vec2(0.), vec2(1.));
  if (uFlip > .5) uv.y = 1. - uv.y;
  return uv;
}

// Distance to a rounded box's outline, negative inside.
float box(vec2 q, float r) {
  return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - r;
}

// The pane's optical body: tames only extreme glare so midtone colors never
// turn muddy, boosts chroma vibrancy so background colors stay jewel-like,
// applies the card's translucent tint and adds a subtle planar glass sheen.
vec3 dress(vec3 color, float rawLuma, float behind, vec2 local) {
  float knee = smoothstep(.52, .98, rawLuma);
  float compressed = .52 + max(rawLuma - .52, 0.) * .36;
  color *= mix(1., compressed / max(rawLuma, .001), knee * .78);
  float postLuma = dot(color, vec3(.2126, .7152, .0722));
  float vib = 1. + .34 * smoothstep(.02, .16, rawLuma);
  color = max(mix(vec3(postLuma), color, vib), vec3(0.));
  color = mix(color, uTint.rgb, uTint.a);
  float ambient = mix(.48, 1., smoothstep(.03, .48, behind));
  vec2 across = local / max(uSize, vec2(1.));
  float sheen = 1. - smoothstep(0., .62, across.x * .35 + across.y);
  float lift = .018 + .034 * sheen;
  return clamp(color + vec3(.92, .96, 1.) * (lift * ambient), 0., 1.);
}

void main() {
  vec2 local = FlutterFragCoord().xy;
  if (uProbe > .5) {
    fragColor = vec4(texture(uSharp, local / uSize).rgb, 1.);
    return;
  }
  vec2 halfSize = uSize * .5;
  vec2 p = local - halfSize;
  // Well inside the pane nothing of its meniscus shows: one sample of the
  // frosted picture under the optical body, with no distance field to work
  // out. Most of a screen of cards takes this fast path.
  vec2 inside = uFlat - abs(p);
  if (uFrost >= 1. && inside.x >= 0. && inside.y >= 0.) {
    vec3 middle = texture(uSoft, place(uPlace.xy + local * uPlace.zw)).rgb;
    float brightness = dot(middle, vec3(.2126, .7152, .0722));
    fragColor = vec4(dress(middle, brightness, brightness, local), 1.);
    return;
  }
  vec2 side = vec2(p.x < 0. ? -1. : 1., p.y < 0. ? -1. : 1.);
  float limit = min(halfSize.x, halfSize.y);
  // Away from a corner a rounded box does not depend on its radius, so the
  // four quarters meet without a seam.
  float corner = p.x < 0.
      ? (p.y < 0. ? uRadii.x : uRadii.w)
      : (p.y < 0. ? uRadii.y : uRadii.z);
  float radius = min(corner, limit);
  float dist = box(abs(p) - (halfSize - radius), radius);
  float cover = clamp(.5 - dist * uPixel, 0., 1.);
  if (cover <= 0.) {
    fragColor = vec4(0.);
    return;
  }
  // Wide liquid meniscus around the rounded perimeter, unobscured by inner
  // fog so the refracted background bends crisply around the corners.
  float bevel = min(22., limit * .65);
  float curve = min(max(radius, bevel), limit);
  vec2 q = abs(p) - (halfSize - curve);
  float depth = max(-box(q, curve), 0.);
  // The flat middle near a corner, past the meniscus: the same single sample.
  if (depth >= bevel && uFrost >= 1.) {
    vec3 middle = texture(uSoft, place(uPlace.xy + local * uPlace.zw)).rgb;
    float brightness = dot(middle, vec3(.2126, .7152, .0722));
    fragColor = vec4(
        dress(middle, brightness, brightness, local) * cover, cover);
    return;
  }
  vec2 normal = side * (q.x > 0. && q.y > 0.
      ? normalize(q)
      : (q.x > q.y ? vec2(1., 0.) : vec2(0., 1.)));
  float u = clamp(depth / max(bevel, .001), 0., 1.);
  float t = 1. - u;
  float meniscus = t * t * (.65 + .35 * t);
  float pull = bevel * .84 * meniscus * (1. - min(uArt, 1.));

  vec2 view = uPlace.xy + (local - normal * pull) * uPlace.zw;
  vec3 clear = texture(uSharp, place(view)).rgb;
  if (meniscus > .05 && uArt < .5) {
    vec2 split = normal * (pull * .18) * uPlace.zw;
    float prism = smoothstep(.05, .22, meniscus) * .88;
    clear.r = mix(clear.r, texture(uSharp, place(view + split)).r, prism);
    clear.b = mix(clear.b, texture(uSharp, place(view - split)).b, prism);
  }
  vec3 frosted = texture(uSoft, place(view)).rgb;
  // Frost fills the core and clears into glossy liquid refraction at the rim.
  vec3 color = mix(clear, frosted, uFrost * (1. - .90 * meniscus));

  float luma = dot(frosted, vec3(.2126, .7152, .0722));
  float ambient = mix(.48, 1., smoothstep(.03, .48, luma));
  float rimLight = mix(.74, 1., smoothstep(.03, .48, luma));
  if (uArt > .5) {
    color = clear;
    ambient = min(ambient, .52);
    rimLight = min(rimLight, .64);
  } else {
    color = dress(color, dot(color, vec3(.2126, .7152, .0722)), luma, local);
  }

  float facing = dot(normal, kLight);
  float lit = max(facing, 0.);
  float back = max(-facing, 0.);
  float bodyLuma = max(dot(color, vec3(.2126, .7152, .0722)), .08);
  vec3 tintHue = uArt > .5
      ? vec3(1.)
      : mix(vec3(1.), clamp(color / bodyLuma, 0., 1.6), .45);

  // Tight wet meniscus lip 2.3 dp inside the rim, vanishing to exact zero
  // past the meniscus so the flat interior join has no seam.
  float edgeIn = max(-dist, 0.);
  float lipArg = (edgeIn - 2.3) * .72;
  float wetLip = exp(-lipArg * lipArg) * smoothstep(0., .15, t);
  vec3 bright = (vec3(.06 * lit * lit) + tintHue * (.08 * back * back)) *
      wetLip * ambient;

  // Crisp 1 dp dual-diagonal specular rim with clean off-axis corner pinches.
  float edgeArg = edgeIn * .92;
  float rimLine = exp(-edgeArg * edgeArg);
  float litCurve = lit * sqrt(lit);
  float backCurve = back * back;
  vec3 rimColor = mix(vec3(1.), tintHue, .22 * back);
  float rimShine = .045 + .955 * litCurve + .64 * backCurve;
  bright += rimColor * (.72 * rimLine * rimShine * rimLight);

  if (uArt > 1.5) {
    fragColor = vec4(clamp(bright, 0., 1.), 0.) * cover;
    return;
  }
  fragColor = vec4(clamp(color + bright, 0., 1.) * cover, cover);
}
