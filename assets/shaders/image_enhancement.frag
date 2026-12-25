#include <flutter/runtime_effect.glsl>

uniform vec2 u_targetSize;
uniform vec2 u_imageSize;
uniform vec4 u_source;
uniform float u_strength;
// Display colour matrix (rows of the RGB part of a ColorFilter.matrix, offsets
// already scaled to 0..1). Applying it here keeps the paint free of a separate
// ColorFilter, which Impeller would resolve through an offscreen pass on every
// repaint. Identity leaves the sharpened colour untouched.
uniform vec3 u_row0;
uniform vec3 u_row1;
uniform vec3 u_row2;
uniform vec3 u_offset;
// The reader's "Image scaling" choice: 0 nearest, 1 smooth (bilinear),
// 2 high quality (Catmull-Rom cubic evaluated here). The sampler itself stays
// at bilinear (or nearest) so the choice is honoured instead of capped.
uniform float u_sampling;
// 0 standard luminance sharpening, 1 edge-adaptive steepening (experimental).
uniform float u_method;
uniform sampler2D u_image;
out vec4 fragColor;

const vec3 kLuma = vec3(.2126, .7152, .0722);

vec4 sampleImage(vec2 uv) {
  return texture(u_image, clamp(uv, .5 / u_imageSize, 1.0 - .5 / u_imageSize));
}

vec3 straight(vec4 value) {
  return value.a > .0001 ? value.rgb / value.a : vec3(0.0);
}

// Catmull-Rom through the hardware bilinear unit: five taps instead of
// sixteen. The four corner taps, whose weights are small, are dropped and the
// remaining weights renormalised.
vec4 sampleCubic(vec2 uv) {
  vec2 position = uv * u_imageSize;
  vec2 centre = floor(position - .5) + .5;
  vec2 f = position - centre;
  vec2 w0 = f * (-.5 + f * (1.0 - .5 * f));
  vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
  vec2 w2 = f * (.5 + f * (2.0 - 1.5 * f));
  vec2 w3 = f * f * (-.5 + .5 * f);
  vec2 w12 = w1 + w2;
  vec2 t12 = (centre + w2 / w12) / u_imageSize;
  vec2 t0 = (centre - 1.0) / u_imageSize;
  vec2 t3 = (centre + 2.0) / u_imageSize;
  float total = w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y;
  vec4 sum = sampleImage(vec2(t12.x, t0.y)) * (w12.x * w0.y)
      + sampleImage(vec2(t0.x, t12.y)) * (w0.x * w12.y)
      + sampleImage(vec2(t12.x, t12.y)) * (w12.x * w12.y)
      + sampleImage(vec2(t3.x, t12.y)) * (w3.x * w12.y)
      + sampleImage(vec2(t12.x, t3.y)) * (w12.x * w3.y);
  vec4 value = sum / total;
  // Catmull-Rom can overshoot slightly; keep premultiplied colour valid.
  value.a = clamp(value.a, 0.0, 1.0);
  value.rgb = clamp(value.rgb, 0.0, value.a);
  return value;
}

void main() {
  vec2 uv = (u_source.xy + FlutterFragCoord().xy / u_targetSize * u_source.zw) / u_imageSize;
  // Source texels per output pixel. The sharpening footprint follows the
  // output grid (about 1.25 output pixels) so upscaled edges do not get a
  // halo several pixels wide; nearest keeps whole texels.
  vec2 perPixel = u_source.zw / u_targetSize;
  float radius = u_sampling < .5 ? 1.0 : clamp(1.25 * max(perPixel.x, perPixel.y), .5, 1.0);
  vec2 stepSize = radius / u_imageSize;
  vec4 center = u_sampling > 1.5 ? sampleCubic(uv) : sampleImage(uv);
  vec3 c = straight(center);
  vec3 n = straight(sampleImage(uv + vec2(0.0, -stepSize.y)));
  vec3 s = straight(sampleImage(uv + vec2(0.0, stepSize.y)));
  vec3 w = straight(sampleImage(uv + vec2(-stepSize.x, 0.0)));
  vec3 e = straight(sampleImage(uv + vec2(stepSize.x, 0.0)));
  float yc = dot(c, kLuma);
  float yn = dot(n, kLuma);
  float ys = dot(s, kLuma);
  float yw = dot(w, kLuma);
  float ye = dot(e, kLuma);
  // Luminance-only Laplacian: chroma is never sharpened, so coloured fringes
  // and chroma noise are not amplified. The soft threshold (coring) removes
  // the low-amplitude texture of JPEG blocks and mosquito noise before gain.
  float laplacian = 4.0 * yc - yn - ys - yw - ye;
  laplacian = sign(laplacian) * max(abs(laplacian) - .03, 0.0);
  vec3 shown;
  if (u_method > .5) {
    // Experimental edge-adaptive path: steepen the luminance transition of
    // real edges toward the local extremes, leave flat areas and low-contrast
    // texture alone. Original design, no third-party shader code.
    float ynw = dot(straight(sampleImage(uv + vec2(-stepSize.x, -stepSize.y))), kLuma);
    float yne = dot(straight(sampleImage(uv + vec2(stepSize.x, -stepSize.y))), kLuma);
    float ysw = dot(straight(sampleImage(uv + vec2(-stepSize.x, stepSize.y))), kLuma);
    float yse = dot(straight(sampleImage(uv + vec2(stepSize.x, stepSize.y))), kLuma);
    float lo = min(yc, min(min(min(yn, ys), min(yw, ye)), min(min(ynw, yne), min(ysw, yse))));
    float hi = max(yc, max(max(max(yn, ys), max(yw, ye)), max(max(ynw, yne), max(ysw, yse))));
    float range = hi - lo;
    float gate = smoothstep(.05, .22, range);
    float t = clamp((yc - lo) / max(range, .0001), 0.0, 1.0);
    float amount = clamp(u_strength * 1.5, 0.0, 1.0) * gate;
    float steepened = lo + mix(t, smoothstep(.2, .8, t), amount) * range;
    float delta = steepened - yc + clamp(laplacian * u_strength * .5, -.06, .06);
    shown = clamp(c + delta, 0.0, 1.0);
  } else {
    float delta = clamp(laplacian * u_strength, -.12, .12);
    // Limit enhancement to the local color range: no bright/dark ringing
    // beyond the source extrema, and preserve the center alpha at
    // transparent edges.
    vec3 low = min(c, min(min(n, s), min(w, e)));
    vec3 high = max(c, max(max(n, s), max(w, e)));
    shown = clamp(c + delta, low, high);
  }
  shown = clamp(
    vec3(dot(u_row0, shown), dot(u_row1, shown), dot(u_row2, shown)) + u_offset,
    0.0,
    1.0
  );
  fragColor = vec4(shown * center.a, center.a);
}
