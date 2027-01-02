#include <flutter/runtime_effect.glsl>

// The lens of a glass element, for ui.ImageFilter.shader on a backdrop layer
// (Impeller only). Near its edge the glass is curved like the rim of a drop:
// what lies behind is pulled from further inside, strongest at the very edge,
// and turns over there when the strength exceeds the bevel. The middle is
// flat and only gets the tone.
//
// In a backdrop filter FlutterFragCoord is in physical px of the whole window
// and u_size is the size of the whole backdrop, NOT of the element, so the
// place of the element comes in u_rect. Outside the shape the result is
// transparent, which leaves the picture below as it was: the shape needs no
// clip and its edge is antialiased.
//
// u_size and the sampler are set by the engine. Keep shape() equal to
// glass_material.frag.

uniform vec2 u_size;    // 0
uniform vec4 u_rect;    // 2  x, y, w, h
uniform vec4 u_geo;     // 6  radius, bevel, max displacement, dispersion
uniform vec4 u_wall;    // 10 container of a melting drop; w = 0: none
uniform vec2 u_wall_geo;  // 14 its radius, blend
uniform vec4 u_tone;    // 16 saturation, dim bright places, lift dark, blur
uniform vec4 u_under;   // 20 fill of the panel below, missing in the backdrop
uniform vec3 u_under_tone;  // 24 its saturation, dim, lift
uniform vec4 u_lay;     // 27 something drawn below since the snapshot (the
                        // track of a slider): x, y, w, h; w = 0: none
uniform vec2 u_lay_geo;  // 31 its radius, x where its colour changes
uniform vec4 u_lay_a;   // 33 colour left of that
uniform vec4 u_lay_b;   // 37 and right of it
uniform float u_keep;   // 41 1: all of the lens, 0: none (a drop dissolves)
uniform sampler2D u_texture_input;

out vec4 frag_color;

float round_rect(vec2 p, vec4 rect, float radius, out vec2 n) {
  vec2 half_size = 0.5 * rect.zw;
  float r = min(radius, min(half_size.x, half_size.y));
  vec2 c = p - rect.xy - half_size;
  vec2 q = abs(c) - (half_size - vec2(r));
  vec2 g = max(q, 0.0);
  float len = length(g);
  n = len > 0.0001 ? g / len
                   : (q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
  n *= vec2(c.x < 0.0 ? -1.0 : 1.0, c.y < 0.0 ? -1.0 : 1.0);
  return len + min(max(q.x, q.y), 0.0) - r;
}

// Distance to the shape, its outward normal, and how much the wall of the
// container is the contour here (0..1). Only the ends of the container pull
// the drop, not its long sides: left and right, or top and bottom when the
// blend is negative. The direction to an end is taken from a wide arc there,
// so that it turns evenly and the contour has no kinks.
float shape(vec2 p, out vec2 n, out float bare) {
  float a = round_rect(p, u_rect, u_geo.x, n);
  bare = 0.0;
  float k = abs(u_wall_geo.y);
  if (u_wall.z <= 0.0 || k <= 0.01) return a;
  vec2 e = u_wall_geo.y < 0.0 ? vec2(0.0, 1.0) : vec2(1.0, 0.0);
  vec2 w;
  float b = -round_rect(p, u_wall, u_wall_geo.x, w);
  float cap = min(0.5 * min(u_wall.z, u_wall.w),
                  max(1.5 * u_wall_geo.x, 0.5 * min(u_rect.z, u_rect.w)));
  float r = max(cap + round_rect(p, u_wall, cap, w), 1.0);
  float along = dot(w, e);
  float side = clamp(1.0 - 1.4 * abs(along), 0.0, 1.0);
  b += k * side * side * (3.0 - 2.0 * side);
  // true slope of b: the edge stays one pixel soft where b changes fast
  vec2 gb = -w;
  if (side > 0.0 && side < 1.0) {
    gb -= 8.4 * side * (1.0 - side) * k * sign(along) * (e - w * along) / r;
  }
  float h = max(k - abs(a - b), 0.0) / k;
  float wb = a < b ? 0.5 * h : 1.0 - 0.5 * h;
  vec2 g = mix(n, gb, wb);
  float gl = length(g);
  n = g / max(gl, 0.0001);
  bare = smoothstep(0.5, 0.95, wb);
  return (min(a, b) - h * h * k * 0.25) / max(gl, 0.35);
}

// Nothing of the drop shows outside the container; px = softness of its edge.
float within(vec2 p, float px) {
  if (u_wall.z <= 0.0) return 1.0;
  vec2 w;
  return clamp(0.5 - round_rect(p, u_wall, u_wall_geo.x, w) / px, 0.0, 1.0);
}

vec3 toned(vec3 c, vec3 tone) {
  float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
  c = mix(vec3(luma), c, tone.x);
  c *= 1.0 - tone.y * luma;
  c += (1.0 - c) * tone.z * (1.0 - luma);
  return clamp(c, 0.0, 1.0);
}

// The backdrop at p with what has been drawn over it since the snapshot.
vec4 backdrop(vec2 p) {
  vec2 uv = clamp(p, vec2(0.5), u_size - 0.5) / u_size;
  // Since Flutter 3.47 the backdrop is top-down on every backend; flipping it
  // there shows the other end of the screen in the glass.
#if defined(IMPELLER_TARGET_OPENGLES) && !defined(IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED)
  uv.y = 1.0 - uv.y;
#endif
  vec4 c = texture(u_texture_input, uv);
  float a = max(c.a, 0.0001);
  c.rgb /= a;
  if (u_under.a > 0.0) {
    c.rgb = mix(toned(c.rgb, u_under_tone), u_under.rgb, u_under.a);
  }
  if (u_lay.z > 0.0) {
    vec2 n;
    float d = round_rect(p, u_lay, u_lay_geo.x, n);
    vec4 l = mix(u_lay_a, u_lay_b, clamp(p.x - u_lay_geo.y + 0.5, 0.0, 1.0));
    c.rgb = mix(c.rgb, l.rgb, l.a * clamp(0.5 - d, 0.0, 1.0));
  }
  return vec4(c.rgb * a, a);
}

// What lies behind at p, split by colour along v (the prism of the edge),
// with a light blur for glass that floats over a sharp picture. Wide blurs
// are a separate filter: a few taps far apart would show as ghosts.
vec4 behind(vec2 p, vec2 v) {
  float r = u_tone.w;
  vec4 c = backdrop(p);
  bool split = dot(v, v) > 0.04;
  if (r < 0.3) {
    if (split) {
      c.r = backdrop(p + v).r;
      c.b = backdrop(p - v).b;
    }
    return c;
  }
  vec3 sum = c.rgb * 2.0;
  vec3 total = vec3(2.0);
  // Opposite taps share a colour, so no channel drifts to one side.
  for (int i = 0; i < 12; i++) {
    float a = 0.5235988 * float(i);
    float ring = mod(float(i), 2.0);
    vec3 w = vec3(mix(1.2, 0.6, ring));
    vec2 at = p + vec2(cos(a), sin(a)) * r * (1.0 + 0.9 * ring);
    if (split) {
      float k = mod(floor(float(i) * 0.5), 3.0);
      float s = 1.0 - k;
      at += v * s;
      w *= vec3(max(s, 0.0), 1.0 - abs(s), max(-s, 0.0)) * 2.4 + 0.2;
    }
    sum += backdrop(at).rgb * w;
    total += w;
  }
  return vec4(sum / total, c.a);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 n;
  float bare;
  float d = shape(p, n, bare);
  float mask = clamp(0.5 - d, 0.0, 1.0) * within(p, 1.0) * u_keep;
  // The wall keeps its own edge: the glass of the container goes through.
  if (u_wall.z > 0.0) {
    vec2 w;
    float in_wall = -round_rect(p, u_wall, u_wall_geo.x, w);
    mask *= smoothstep(0.0, max(u_geo.y, 1.0), in_wall);
  }
  // One exit from main(), see glass_material.frag.
  frag_color = vec4(0.0);
  if (mask > 0.0) {
    float h = clamp(1.0 + d / max(u_geo.y, 1.0), 0.0, 1.0);
    float bend = 1.0 - sqrt(max(1.0 - h * h, 0.0));
    float shift = u_geo.z * bend;

    vec4 col = behind(p - n * shift, n * shift * u_geo.w * bend);
    float a = max(col.a, 0.0001);
    vec3 c = col.rgb / a;
    frag_color = vec4(toned(c, u_tone.xyz) * a, a) * mask;
  }
}
