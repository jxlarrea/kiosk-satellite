#version 460 core
#include <flutter/runtime_effect.glsl>
// A glass chip over the Weather Mood scene: a thick pane that bends the
// scene toward its middle along the rim, splits the colors a little where
// it bends, frosts lightly and takes light from the upper left. Highlights
// follow the brightness behind the chip, so the glass reads against a
// bright sky without glaring against a night one.
uniform vec2 uSize;
// The chip in the backdrop's pixels: left, top, width, height.
uniform vec4 uRect;
// Darkening from Background opacity, 0 to 1.
uniform float uTint;
// Device pixels per logical pixel, so the effect keeps its size.
uniform float uScale;
uniform sampler2D uBackdrop;
out vec4 fragColor;

// Where the light comes from: the upper left.
const vec2 kLight = vec2(-.7071, -.7071);
// A turn of the golden angle, which spreads the frost's readings evenly.
const mat2 kTurn = mat2(-.7374, .6755, -.6755, -.7374);

vec3 backdrop(vec2 pixel) {
  vec2 uv = clamp(pixel / uSize, vec2(0.), vec2(1.));
#ifdef IMPELLER_TARGET_OPENGLES
  // The input texture is stored upside down on OpenGL ES.
  uv.y = 1. - uv.y;
#endif
  return texture(uBackdrop, uv).rgb;
}

void main() {
  vec2 pixel = FlutterFragCoord().xy;
  // The engine may hand over only the clipped chip or the whole backdrop.
  bool cropped = abs(uSize.x - uRect.z) < 4. && abs(uSize.y - uRect.w) < 4.;
  vec2 origin = cropped ? vec2(0.) : uRect.xy;
  vec2 halfSize = uRect.zw * .5;
  vec2 center = origin + halfSize;
  float radius = halfSize.y;
  // Distance to the stadium's outline and the outward normal there.
  float spine = max(halfSize.x - radius, 0.);
  vec2 nearest = vec2(clamp(pixel.x, center.x - spine, center.x + spine), center.y);
  vec2 away = pixel - nearest;
  float reach = length(away);
  vec2 normal = reach > .001 ? away / reach : vec2(0., -1.);
  float depth = radius - reach;
  if (depth < 0.) {
    fragColor = vec4(backdrop(pixel), 1.);
    return;
  }
  // The pane is flat in the middle and rounds off over its bevel, like the
  // edge of a lens. There it shows the scene from further in: squeezed, and
  // turned over in the last stretch before the rim. The bevel takes no more
  // than half the way to the middle: a wider one squeezes most of a short
  // chip and smears soft clouds into streaks.
  float bevel = min(radius * .5, 18. * uScale);
  float along = clamp(depth / bevel, 0., 1.);
  float lens = 1. - sqrt(along * (2. - along));
  float pull = bevel * .9 * lens;
  vec2 view = pixel - normal * pull;
  // Lightly frosted, a little more where the glass bends: the sky still
  // shows through, softened. Glass bends blue further than red, so along
  // the bend the red is gathered from the outer side of each patch and the
  // blue from the inner, which leaves a faint fringe of color at the rim.
  float spread = (4.5 + 3. * lens) * uScale;
  float fringe = min(lens * 1.6, 1.);
  vec3 color = backdrop(view);
  vec2 weight = vec2(1.);
  vec2 dir = vec2(1., 0.);
  for (int i = 0; i < 12; i++) {
    dir = kTurn * dir;
    float ring = sqrt((float(i) + .5) / 12.);
    vec3 tap = backdrop(view + dir * spread * ring);
    vec2 share = 1. + vec2(1., -1.) * fringe * ring * dot(dir, normal);
    color += tap * vec3(share.x, 1., share.y);
    weight += share;
  }
  color /= vec3(weight.x, 13., weight.y);
  // Light on glass shows against a bright sky and glares against a dark
  // one, so every highlight follows the brightness behind the chip.
  float luma = dot(color, vec3(.2126, .7152, .0722));
  float light = mix(.35, 1., smoothstep(.03, .45, luma));
  float day = smoothstep(.15, .55, luma);
  // Colors run a little richer through the pane.
  color = max(mix(vec3(luma), color, 1.25), 0.);
  // Darken for legibility, keeping the scene's own contrast, then a faint
  // frosted lift.
  color = color * (1. - uTint * .5) + vec3(.06, .07, .09) * uTint * .12;
  // White text is hard to read over bright cloud, even darkened, so what
  // is still brighter than a middle gray is pulled most of the way down to
  // it. A blue sky and everything darker stay as they were. It follows
  // Background opacity, so a faint tint keeps the chip clear.
  float shown = dot(color, vec3(.2126, .7152, .0722));
  float over = max(shown - .4, 0.);
  color *= 1. - over * .7 * min(uTint * 2., 1.) / max(shown, .001);
  color += vec3(.03) * light;
  // A soft gloss across the upper left, like light on a curved pane.
  vec2 local = (pixel - origin) / uRect.zw;
  float gloss = 1. - smoothstep(.15, .75, local.x * .45 + local.y);
  color += vec3(.05) * gloss * light;
  // The side that faces the light and the side across from it.
  float facing = dot(normal, kLight);
  float lit = max(facing, 0.);
  float back = max(-facing, 0.);
  // The bevel is in its own shade just inside the lit rim, and across the
  // pane the light it gathered pools warm inside the far rim. Together
  // they give the pane its thickness.
  float inside = depth / uScale;
  float shade = exp(-pow((inside - 4.5) / 4., 2.));
  color *= 1. - .16 * shade * lit * day;
  color += vec3(1., .95, .88) * .2 * lens * lens * back * light;
  // The rim catches the light: a thin line all around, bright where it
  // faces the light and with an echo across from it.
  float line = exp(-pow(inside / 1.4, 2.));
  float shine = .22 + .78 * pow(lit, 1.5) + .4 * pow(back, 1.5);
  color += vec3(.5) * line * shine * light;
  fragColor = vec4(clamp(color, 0., 1.), 1.);
}
