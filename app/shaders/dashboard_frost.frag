#version 460 core
#include <flutter/runtime_effect.glsl>
// The blurred picture the glass cards frost with: a small copy of what lies
// behind the cards under a wide Gaussian blur, made in one pass. The
// engine's own blur takes several passes, which cost a slow GPU on OpenGL
// ES a frame each, and came out much weaker there than asked for.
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
  // Seventeen readings each way, out to past two deviations. Each lies
  // between four pixels and takes all four in, and they are closer than
  // two pixels apart, so the blur has no steps in it.
  float gap = uSigma / 3.6;
  vec3 sum = vec3(0.);
  float total = 0.;
  for (int y = -8; y <= 8; y++) {
    for (int x = -8; x <= 8; x++) {
      vec2 off = vec2(float(x), float(y)) * gap;
      float weight = exp(-dot(off, off) / (2. * uSigma * uSigma));
      vec2 uv = clamp((at + off + .5) / uSize, vec2(0.), vec2(1.));
      if (uFlip > .5) uv.y = 1. - uv.y;
      sum += texture(uImage, uv).rgb * weight;
      total += weight;
    }
  }
  fragColor = vec4(sum / total, 1.);
}
