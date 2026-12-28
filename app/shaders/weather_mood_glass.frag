#version 460 core
#include <flutter/runtime_effect.glsl>
// A Liquid Glass chip over the Weather Mood scene: a clear, tensioned optical
// droplet that magnifies and bends the sky smoothly across a wide meniscus,
// clears its frost toward the curved edge so refracted clouds and prismatic
// dispersion read sharply, preserves rich sky colors and lights its edge with
// a tight wet lip and a dual-diagonal specular rim that tapers at the off-axis
// corners.
uniform vec2 uSize;
// The chip in the backdrop's pixels: left, top, width, height.
uniform vec4 uRect;
// Optical density from Background opacity, 0 to 1.
uniform float uTint;
// Device pixels per logical pixel, so the effect keeps its size.
uniform float uScale;
uniform sampler2D uBackdrop;
out vec4 fragColor;

// 45-degree upper-left key light, producing opposing top-left and bottom-right
// specular arcs with clean inflection pinches at top-right and bottom-left.
const vec2 kLight = vec2(-.7071, -.7071);
// A turn of the golden angle, which spreads the frost samples evenly.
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
  vec2 nearest = vec2(
    clamp(pixel.x, center.x - spine, center.x + spine),
    center.y
  );
  vec2 away = pixel - nearest;
  float reach = length(away);
  vec2 normal = reach > .001 ? away / reach : vec2(0., -1.);
  float depth = radius - reach;
  if (depth < 0.) {
    fragColor = vec4(backdrop(pixel), 1.);
    return;
  }

  // Wide quadratic-cubic liquid meniscus: zero slope where it meets the flat
  // core, smoothly magnifying and bending the scene all the way to the rim
  // without an inner pillow halo obscuring the refraction.
  float bevel = min(radius * .78, 26. * uScale);
  float u = clamp(depth / max(bevel, .001), 0., 1.);
  float t = 1. - u;
  float meniscus = t * t * (.65 + .35 * t);
  float pull = bevel * .82 * meniscus;
  vec2 view = pixel - normal * pull;

  // Silky frost behind the text in the core, clearing sharply across the
  // outer meniscus so the liquid lens bend and chromatic edge gleam clearly.
  float spread = mix(6.4, 1.1, meniscus) * uScale;
  vec3 color = backdrop(view);
  vec2 dir = vec2(1., 0.);
  for (int i = 0; i < 10; i++) {
    dir = kTurn * dir;
    float ring = sqrt((float(i) + .5) * .1);
    color += backdrop(view + dir * (spread * ring));
  }
  color *= 1. / 11.;

  // Crisp Snell chromatic dispersion along the curved outer meniscus only,
  // keeping the flat core at 11 texture reads.
  if (meniscus > .04) {
    vec2 split = normal * (pull * .20);
    float prism = smoothstep(.04, .20, meniscus) * .88;
    color.r = mix(color.r, backdrop(view + split).r, prism);
    color.b = mix(color.b, backdrop(view - split).b, prism);
  }

  float rawLuma = dot(color, vec3(.2126, .7152, .0722));
  float ambient = mix(.45, 1., smoothstep(.03, .48, rawLuma));
  float rimLight = mix(.72, 1., smoothstep(.03, .48, rawLuma));

  // Gentle optical transmittance veil that preserves blue skies and sunset
  // colors, only taming bright white clouds above middle luminance for text
  // contrast, then boosting chroma vibrancy so colors never turn slate-gray.
  color *= 1. - uTint * .26;
  float shown = dot(color, vec3(.2126, .7152, .0722));
  float knee = smoothstep(.38, .88, shown) * min(uTint * 1.5, 1.);
  float compressed = .38 + max(shown - .38, 0.) * .32;
  color *= mix(1., compressed / max(shown, .001), knee * .85);

  float postLuma = dot(color, vec3(.2126, .7152, .0722));
  float vib = 1. + .38 * smoothstep(.02, .16, rawLuma);
  color = max(mix(vec3(postLuma), color, vib), vec3(0.));

  // Subtle planar glass sheen across the upper face without foggy inner glow.
  float presence = mix(.35, 1., min(uTint * 2., 1.));
  vec2 across = (pixel - origin) / max(uRect.zw, vec2(1.));
  float sheen = 1. - smoothstep(0., .58, across.x * .35 + across.y);
  color += vec3(.90, .95, 1.) * ((.018 * uTint + .034 * sheen * ambient) * presence);

  // Tight wet meniscus lip 2.3 dp inside the rim plus a surgical 1 dp
  // dual-diagonal specular rim that pinches cleanly at off-axis corners.
  float facing = dot(normal, kLight);
  float lit = max(facing, 0.);
  float back = max(-facing, 0.);
  float bodyLuma = max(dot(color, vec3(.2126, .7152, .0722)), .08);
  vec3 tintHue = mix(vec3(1.), clamp(color / bodyLuma, 0., 1.6), .48);

  float inside = depth / max(uScale, .001);
  float lipArg = (inside - 2.3) * .72;
  float wetLip = exp(-lipArg * lipArg);
  vec3 lipGlow = (vec3(.065 * lit * lit) + tintHue * (.085 * back * back)) *
      wetLip * ambient;

  float rimArg = inside * .94;
  float rimLine = exp(-rimArg * rimArg);
  float litCurve = lit * sqrt(lit);
  float backCurve = back * back;
  vec3 rimColor = mix(vec3(1.), tintHue, .24 * back);
  float rimShine = .045 + .955 * litCurve + .64 * backCurve;

  color += lipGlow * presence;
  color += rimColor * (.74 * rimLine * rimShine * rimLight * presence);
  fragColor = vec4(clamp(color, 0., 1.), 1.);
}
