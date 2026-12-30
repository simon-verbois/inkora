#version 460 core
#include <flutter/runtime_effect.glsl>

// Liquid glass over a backdrop: a thick rounded slab whose bevel works as a
// lens, with colour dispersion and a lit rim. The engine sets u_size and
// u_texture; lengths are in the same physical pixels as FlutterFragCoord.
uniform vec2 u_size;
uniform vec4 u_rect;
uniform float u_radius;
uniform float u_band;
uniform float u_shift;
// Positive darkens bright backdrops (dark themes), negative lifts dark ones.
uniform float u_tone;
uniform float u_pixel;
uniform float u_soft;
// 0 to 1: the pane leaving or arriving.
uniform float u_fade;
uniform sampler2D u_texture;

out vec4 fragColor;

// A backdrop shader filter reads upright on every backend, OpenGL ES included.
vec4 tap(vec2 point) {
  return texture(u_texture, clamp(point / u_size, 0.0, 1.0));
}

// A golden-angle disc; only small floating controls run this.
vec4 backdrop(vec2 point) {
  vec4 sum = vec4(0.0);
  for (int i = 0; i < 8; i++) {
    float radius = sqrt((float(i) + 0.5) / 8.0) * u_soft;
    float angle = float(i) * 2.39996;
    sum += tap(point + radius * vec2(cos(angle), sin(angle)));
  }
  return sum / 8.0;
}

void main() {
  vec2 point = FlutterFragCoord().xy;
  vec2 extent = u_rect.zw * 0.5;
  vec2 centred = point - (u_rect.xy + extent);
  vec2 q = abs(centred) - (extent - u_radius);
  float inside = -(length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - u_radius);
  // A rounder corner for the normal, so the lens has no diagonal crease.
  float soft = max(u_radius, min(u_band, min(extent.x, extent.y)));
  vec2 s = abs(centred) - (extent - soft);
  vec2 normal = (s.x > 0.0 && s.y > 0.0)
      ? normalize(s)
      : (s.x > s.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
  normal *= sign(centred);

  // Circular bevel: flat in the middle, steep at the very edge.
  float x = clamp(1.0 - inside / u_band, 0.0, 1.0);
  float bend = (1.0 - sqrt(1.0 - x * x * 0.985)) * u_shift;
  vec2 offset = -normal * bend;
  vec4 middle = backdrop(point + offset);
  vec3 color = middle.rgb;
  float alpha = middle.a;
  // Dispersion only shows where the bevel bends, so the flat middle is spared.
  if (bend > u_pixel) {
    color.r = backdrop(point + offset * 1.12).r;
    color.b = backdrop(point + offset * 0.88).b;
  }

  float luma = dot(color, vec3(0.299, 0.587, 0.114));
  color = mix(vec3(luma), color, 1.6);
  color = u_tone > 0.0
      ? color * (1.0 - u_tone * luma)
      : mix(color, vec3(1.0), -u_tone * (1.0 - luma));

  // Specular rim, brightest where the edge faces the light or its opposite.
  float facing = abs(dot(normal, normalize(vec2(-0.55, -1.0))));
  float rim = 1.0 - smoothstep(0.4 * u_pixel, 1.6 * u_pixel, inside);
  float glow = exp(-max(inside, 0.0) / (5.0 * u_pixel));
  color += rim * (0.10 + 0.62 * pow(facing, 3.0)) +
      glow * (0.04 + 0.12 * facing * facing);
  // Premultiplied over the untouched backdrop, so a fade needs no extra layer.
  fragColor = vec4(clamp(color, 0.0, 1.0), alpha) * u_fade;
}
