#version 460 core
#include <flutter/runtime_effect.glsl>
// The softly frosted backdrop picture for Liquid Glass cards: a small copy
// of what lies behind the cards under a single-pass Gaussian blur. Using
// bilinear texture taps spaced under two texels apart covers past two
// standard deviations smoothly at less than half the texture bandwidth of
// the old 17x17 kernel.
//
// The size of the picture drawn, which is the small copy's own size.
uniform vec2 uSize;
// The blur's deviation, in the small copy's pixels.
uniform float uSigma;
// 1 where offscreen pictures are stored upside down.
uniform float uFlip;
uniform sampler2D uImage;
out vec4 fragColor;

void main() {
  vec2 at = FlutterFragCoord().xy;
  float sigma = max(uSigma, .001);
  float inv2Sigma2 = .5 / (sigma * sigma);
  float gap = sigma / 2.2;
  vec3 sum = vec3(0.);
  float total = 0.;
  for (int y = -5; y <= 5; y++) {
    for (int x = -5; x <= 5; x++) {
      vec2 off = vec2(float(x), float(y)) * gap;
      float weight = exp(-dot(off, off) * inv2Sigma2);
      vec2 uv = clamp((at + off + .5) / uSize, vec2(0.), vec2(1.));
      if (uFlip > .5) uv.y = 1. - uv.y;
      sum += texture(uImage, uv).rgb * weight;
      total += weight;
    }
  }
  fragColor = vec4(sum / total, 1.);
}
