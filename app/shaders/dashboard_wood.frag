#version 460 core
#include <flutter/runtime_effect.glsl>
// A board of wood for the Wood skin of native dashboards, sawn along its
// grain: growth rings that run across the picture and wander a little,
// each its own width and tone, the fibres between them, the pores of the
// wood as short dark dashes and a slow change of tone along the board.
// It is drawn once into a picture, for the page and for the sheet the
// cards are cut from, and never per frame.
//
// The picture's size, in its own pixels.
uniform vec2 uSize;
// Pixels of the picture per logical pixel, so a board looks the same on
// every screen.
uniform float uPixel;
// Where on the tree the board was cut: another place is another board.
uniform vec2 uSeed;
// The wood between two rings and the dark line of a ring.
uniform vec4 uLight;
uniform vec4 uDark;
// The room between two rings in logical pixels, how dark a ring gets, how
// much the fibres show and how dark the pores are.
uniform vec4 uGrain;
// How far the rings wander, how much the tone changes along the board,
// how much darker the picture's corners are, and how wide the fibres are
// against the rings.
uniform vec4 uFigure;
out vec4 fragColor;

// Dave Hoskins' hash without sine: the same on every GPU.
float hash(vec2 p) {
  vec3 q = fract(vec3(p.xyx) * .1031);
  q += dot(q, q.yzx + 33.33);
  return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3. - 2. * f);
  return mix(
    mix(hash(i), hash(i + vec2(1., 0.)), f.x),
    mix(hash(i + vec2(0., 1.)), hash(i + vec2(1., 1.)), f.x),
    f.y
  );
}

float fbm(vec2 p) {
  return noise(p) * .5 + noise(p * 2.03 + 17.1) * .27 +
    noise(p * 4.01 + 41.7) * .15 + noise(p * 8.05 + 9.3) * .08;
}

void main() {
  vec2 at = FlutterFragCoord().xy;
  // In ring widths, the grain running left to right.
  vec2 p = at / (uPixel * uGrain.x) + uSeed;
  // The rings wander slowly along the board and waver a little.
  float wander = fbm(vec2(p.x * .03, p.y * .16));
  float waver = noise(vec2(p.x * .21, p.y * 1.3));
  float r = p.y + (wander - .5) * 7. * uFigure.x + (waver - .5) * .5 * uFigure.x;
  // Rings of their own width: wide and narrow years.
  r += (noise(vec2(p.y * .37, 5.3)) - .5) * 1.6;
  float year = floor(r), s = r - year;
  // A ring darkens slowly toward its late wood and ends at once.
  float ring = smoothstep(.05, .78, s) * (1. - smoothstep(.86, 1., s));
  float tone = hash(vec2(year, 3.7));
  // The fibres: fine streaks many times longer than they are wide.
  float w = uFigure.w;
  float fibre = noise(vec2(p.x * .7, p.y * 19. * w)) * .55 +
    noise(vec2(p.x * 1.9, p.y * 47. * w)) * .45;
  // The pores, more of them in the late wood.
  float pore = noise(vec2(p.x * 2.6, p.y * 83. * w));
  pore = smoothstep(.74, .97, pore) * (.45 + .55 * ring);
  // The board's own slow change of tone.
  float figure = fbm(vec2(p.x * .017, p.y * .07) + 11.);
  float t = .3 + ring * uGrain.y * (.5 + .5 * tone) +
    (fibre - .5) * uGrain.z + (figure - .5) * uFigure.y;
  vec3 color = mix(uLight.rgb, uDark.rgb, clamp(t, 0., 1.));
  color *= 1. - pore * uGrain.w;
  // Darker toward the corners, as a lit table is.
  vec2 v = at / uSize - .5;
  color *= 1. - uFigure.z * dot(v, v) * 2.;
  // A grain of noise under one step of color, so slow changes do not band.
  color += (hash(at + 7.) - .5) / 255.;
  fragColor = vec4(color, 1.);
}
