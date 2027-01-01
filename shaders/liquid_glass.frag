#include <flutter/runtime_effect.glsl>

// Liquid-glass backdrop filter: edge refraction, chromatic rim,
// saturation boost and a specular rim. Deliberately NO blur taps here:
// widely spaced manual taps ghost on busy backdrops ("tripling"), so
// the frosted blur is composed in Dart as a real engine Gaussian blur
// AFTER this shader (ImageFilter.compose). This pass is 3 samples.
//
// Intended for ui.ImageFilter.shader (Impeller only — see the Dart
// fallback in liquid_glass.dart). Contract for ImageFilter.shader:
//   * the FIRST float uniform must be a vec2 (u_size) — the engine
//     overwrites it with the bound backdrop texture size;
//   * the FIRST sampler must be the filter input texture.
// All other floats are addressed by declaration order, samplers excluded:
//   2: u_radius      corner radius, physical px
//   3: u_refraction  max inward lens displacement, physical px
//   4: u_bevel       refraction band width inward from the edge, physical px
//   5: u_saturation  1.0 = neutral, >1 = boosted (typical 1.35)
//   6: u_specular    rim highlight strength, 0..1 (typical 0.28)
//   7..10: u_tint    vec4(r, g, b, a) unpremultiplied, mixed over the result

uniform vec2 u_size;
uniform sampler2D u_texture_input;
uniform float u_radius;
uniform float u_refraction;
uniform float u_bevel;
uniform float u_saturation;
uniform float u_specular;
uniform vec4 u_tint;

out vec4 frag_color;

// Signed distance to a rounded rectangle centred at the origin.
float sd_round_rect(vec2 p, vec2 half_size, float r) {
  vec2 q = abs(p) - (half_size - vec2(r));
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 size = u_size;
  vec2 half_size = 0.5 * size;
  float r = min(u_radius, 0.5 * min(size.x, size.y));
  float bevel = max(u_bevel, 1.0);

  float d = sd_round_rect(p - half_size, half_size, r);
  float edge_dist = -d;  // >0 inside, 0 at the border

  // Outward normal from the SDF gradient (correct on straight edges
  // and corners); zero at the exact centre, where profile is 0 anyway.
  float e = 1.0;
  vec2 pc = p - half_size;
  vec2 grad = vec2(
    sd_round_rect(pc + vec2(e, 0.0), half_size, r) -
        sd_round_rect(pc - vec2(e, 0.0), half_size, r),
    sd_round_rect(pc + vec2(0.0, e), half_size, r) -
        sd_round_rect(pc - vec2(0.0, e), half_size, r));
  vec2 n = grad / max(length(grad), 0.0001);

  // Refraction as an inward lens bulge: displacement is 0 at the rim
  // (continuous with the unfiltered backdrop outside — no seam, no
  // clamped-edge streaks duplicating the border), peaks mid-band and
  // fades to 0 at bevel px inside. Sampling goes INWARD (-n), so the
  // sample position never leaves the element rect.
  float t = clamp(edge_dist / bevel, 0.0, 1.0);
  float lens = sin(3.14159265 * t);
  vec2 sp = p - n * (lens * u_refraction);

  // Since Flutter 3.47 the backdrop texture is top-down on every backend;
  // flipping it there shows the other end of the screen in the glass.
  vec2 uv = sp / size;
#if defined(IMPELLER_TARGET_OPENGLES) && !defined(IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED)
  uv.y = 1.0 - uv.y;
#endif

  vec4 col = texture(u_texture_input, uv);

  // Chromatic aberration at the rim only: R/B channels split along the
  // edge normal, strongest at the border (the prismatic Liquid Glass
  // fringe). Kept tiny (1.8px) so it never samples far outside.
  float rim_profile = pow(1.0 - t, 2.0);
  float ca_amt = rim_profile * 0.85;
  if (ca_amt > 0.001) {
    vec2 ca = n * (rim_profile * 1.8) / size;
#if defined(IMPELLER_TARGET_OPENGLES) && !defined(IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED)
    ca.y = -ca.y;
#endif
    col.r = mix(col.r, texture(u_texture_input, uv + ca).r, ca_amt);
    col.b = mix(col.b, texture(u_texture_input, uv - ca).b, ca_amt);
  }

  // Work unpremultiplied, then re-premultiply on output.
  float a = max(col.a, 0.0001);
  vec3 c = col.rgb / a;

  // Saturation boost (liquid glass deepens the backdrop colour).
  float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
  c = mix(vec3(luma), c, u_saturation);

  // Specular rim: light from the top-left, soft shade at the bottom.
  float rim_t = clamp(edge_dist / (bevel * 0.45), 0.0, 1.0);
  float rim = pow(1.0 - rim_t, 2.0);
  float spec = rim * pow(max(dot(n, normalize(vec2(-0.45, -1.0))), 0.0), 1.5);
  float shade = rim * max(dot(n, normalize(vec2(0.0, 1.0))), 0.0);
  c += vec3(1.0) * spec * u_specular;
  c -= shade * u_specular * 0.35;

  c = mix(c, u_tint.rgb, clamp(u_tint.a, 0.0, 1.0));
  c = clamp(c, 0.0, 1.0);

  frag_color = vec4(c * a, a);
}
