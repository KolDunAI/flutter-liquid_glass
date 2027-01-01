#include <flutter/runtime_effect.glsl>

// Glass rim with a moving glint: a thin ring along a rounded rectangle whose
// brightness depends on how the edge is turned to the light. The signed
// distance field gives the ring, its gradient the edge normal; the glint sits
// on the side facing the light and on the opposite one, where the light
// leaves the glass, and fades in between.
//
// Ordinary paint shader (Paint.shader), so it works on Skia and Impeller.
// Coordinates are logical px, local to the rim. Floats by declaration order:
//   0,1: u_size    2: u_radius    3: u_width (ring)    4: u_px (one device px)
//   5,6: u_light   unit vector towards the light, y down
//   7: u_dispersion  angle between the red and the blue glint, radians
//   8..11: u_base  12..15: u_glint   rgba, unpremultiplied
//   16: u_spread  how much the light varies along a straight side, 0 = not
//   17..19: u_spot  light held at the edge: x, y, strength 0..1
//   20: u_spot_size  its radius (sigma)

uniform vec2 u_size;
uniform float u_radius;
uniform float u_width;
uniform float u_px;
uniform vec2 u_light;
uniform float u_dispersion;
uniform vec4 u_base;
uniform vec4 u_glint;
uniform float u_spread;
uniform vec3 u_spot;
uniform float u_spot_size;

out vec4 frag_color;

float lobe(vec2 n, float angle) {
  float s = sin(angle);
  float c = cos(angle);
  vec2 l = vec2(u_light.x * c - u_light.y * s, u_light.x * s + u_light.y * c);
  float f = dot(n, l);
  return f * f;
}

void main() {
  vec2 half_size = 0.5 * u_size;
  float r = min(u_radius, min(half_size.x, half_size.y));
  vec2 p = FlutterFragCoord().xy - half_size;
  vec2 q = abs(p) - (half_size - vec2(r));
  float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;

  // Ring from the contour u_width inwards, antialiased over one device px.
  float outer = clamp(0.5 - d / u_px, 0.0, 1.0);
  float inner = clamp(0.5 - (d + u_width) / u_px, 0.0, 1.0);
  float ring = outer - inner;
  if (ring <= 0.0) {
    frag_color = vec4(0.0);
    return;
  }

  // Exact SDF gradient: radial in the corners, axis-aligned on the sides.
  vec2 g = max(q, 0.0);
  float len = length(g);
  vec2 n = len > 0.0001
      ? g / len
      : (q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
  n *= vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);

  // A long straight side has one normal; leaning it outwards towards the
  // corners makes the glint run along the side instead of lighting it evenly.
  n = normalize(n + u_spread * p / half_size);

  // Each channel sees the light slightly turned, like in a prism.
  vec3 glint = vec3(lobe(n, -0.5 * u_dispersion), lobe(n, 0.0),
                    lobe(n, 0.5 * u_dispersion));
  vec2 v = (p + half_size - u_spot.xy) / u_spot_size;
  float spot = u_spot.z * exp(-0.5 * dot(v, v));
  glint = mix(glint, vec3(1.0), spot) * u_glint.a;
  float a = max(glint.r, max(glint.g, glint.b));

  vec3 rgb = u_glint.rgb * glint + u_base.rgb * u_base.a * (1.0 - a);
  float alpha = a + u_base.a * (1.0 - a);
  frag_color = vec4(rgb, alpha) * ring;
}
