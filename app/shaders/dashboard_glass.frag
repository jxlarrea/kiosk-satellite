#version 460 core
#include <flutter/runtime_effect.glsl>
// A native dashboard card made of thick glass. It looks through two
// pictures of what lies behind the cards, taken once: a sharp one and a
// blurred one. The middle of the pane shows the blurred picture, so what is
// written on the card stays readable, and the bevel bends the sharp one
// toward the middle with a faint fringe of color. Light comes from the
// upper left and follows the brightness behind the card, as on the Weather
// Mood chips. Nothing here reads the screen, so the card costs a few
// texture reads per pixel on any renderer.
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
// corners: half its size less the widest its bevel gets.
uniform vec2 uFlat;
// 1 where the sharp picture is art under the glass, such as a sky: it is
// drawn as it is, with only the light on the bevel and the rim over it.
// Bent and tinted, its crisp shapes would break up at the rim. 2 leaves the
// art out and draws only that light, to lay over art that moves.
uniform float uArt;
uniform sampler2D uSharp;
uniform sampler2D uSoft;
out vec4 fragColor;

// Where the light comes from: the upper left.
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

// The pane's own look over what shows through it: colors a little richer,
// under the tint, with a faint lift and a soft gloss across the upper left,
// like light on a curved pane. [luma] is the brightness of [color] and
// [behind] of the scene behind the card: light on glass shows against a
// bright scene and glares against a dark one, so it follows that.
vec3 dress(vec3 color, float luma, float behind, vec2 local) {
  float light = mix(.35, 1., smoothstep(.03, .45, behind));
  color = max(mix(vec3(luma), color, 1.2), 0.);
  color = mix(color, uTint.rgb, uTint.a);
  vec2 across = local / uSize;
  float gloss = 1. - smoothstep(.1, .7, across.x * .45 + across.y);
  return clamp(color + vec3(.025 + .05 * gloss) * light, 0., 1.);
}

void main() {
  vec2 local = FlutterFragCoord().xy;
  if (uProbe > .5) {
    fragColor = vec4(texture(uSharp, local / uSize).rgb, 1.);
    return;
  }
  vec2 halfSize = uSize * .5;
  vec2 p = local - halfSize;
  // Well inside the pane nothing of its edge shows: it is the blurred
  // picture under the tint and the gloss, with no distance to the rim to
  // work out. That is most of what a screen of cards draws, so a slow GPU
  // spends as little as it can on it.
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
  // The pane is flat in the middle and rounds off over its bevel, like the
  // edge of a lens. The way in from the rim follows a shape whose corners
  // are at least as round as the bevel is wide: on a squarer card it would
  // break along the diagonals.
  float bevel = min(14., limit * .5);
  float curve = min(max(radius, bevel), limit);
  vec2 q = abs(p) - (halfSize - curve);
  float depth = max(-box(q, curve), 0.);
  // The flat middle near a corner, past the bevel: the same one reading
  // of one picture.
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
  float along = clamp(depth / bevel, 0., 1.);
  float lens = 1. - sqrt(along * (2. - along));
  float pull = bevel * .9 * lens * (1. - min(uArt, 1.));
  // The bevel shows the scene from further in: squeezed, turned over in
  // the last stretch before the rim, and with blue bent further than red.
  vec2 view = uPlace.xy + (local - normal * pull) * uPlace.zw;
  vec3 clear = texture(uSharp, place(view)).rgb;
  vec2 split = normal * pull * .1 * uPlace.zw;
  if (dot(split, split) > .06) {
    clear.r = texture(uSharp, place(view + split)).r;
    clear.b = texture(uSharp, place(view - split)).b;
  }
  vec3 frosted = texture(uSoft, place(view)).rgb;
  // Frost fills the middle and thins out over the bevel, where the bend
  // shows.
  vec3 color = mix(clear, frosted, uFrost * (1. - .75 * lens));
  // Light on glass shows against a bright scene and glares against a dark
  // one, so every highlight follows the brightness behind the card.
  float luma = dot(frosted, vec3(.2126, .7152, .0722));
  float light = mix(.35, 1., smoothstep(.03, .45, luma));
  float day = smoothstep(.15, .55, luma);
  if (uArt > .5) {
    color = clear;
    // Close to the light on the rest of the card, whose scene is dark: a
    // rim that follows the art would step where the art ends.
    light = min(light, .5);
  } else {
    color = dress(color, dot(color, vec3(.2126, .7152, .0722)), luma, local);
  }
  // The side that faces the light and the side across from it.
  float facing = dot(normal, kLight);
  float lit = max(facing, 0.);
  float back = max(-facing, 0.);
  // The bevel is in its own shade just inside the lit rim, and across the
  // pane the light it gathered pools warm inside the far rim.
  float shade = exp(-pow((depth - 4.5) / 4., 2.));
  float dim = .14 * shade * lit * day;
  vec3 bright = vec3(1., .95, .88) * .18 * lens * lens * back * light;
  // The rim catches the light: a thin line all around, bright where it
  // faces the light and with an echo across from it.
  float line = exp(-pow(max(-dist, 0.) / 1.3, 2.));
  float shine = .25 + .75 * pow(lit, 1.5) + .4 * pow(back, 1.5);
  bright += vec3(.5) * line * shine * light;
  if (uArt > 1.5) {
    fragColor = vec4(bright, dim) * cover;
    return;
  }
  color = color * (1. - dim) + bright;
  fragColor = vec4(clamp(color, 0., 1.) * cover, cover);
}
