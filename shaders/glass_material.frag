#include <flutter/runtime_effect.glsl>

// The body of a glass element: translucent fill, soft volume along the edge,
// a rim with two glints, the glow of a touch from inside, shadow and halo
// outside. One shape (rounded rectangle, or a drop that merges with the wall
// of its container) drives all of them, so the light always follows the
// contour that is really drawn. The lens (liquid_glass.frag) uses the same
// shape: keep shape() equal in both files.
//
// Ordinary paint shader, works on Skia and Impeller. Logical px, local.

uniform vec4 u_rect;    // 0  x, y, w, h of the shape
uniform vec4 u_geo;     // 4  radius, one device px, bevel, rim width
uniform vec4 u_wall;    // 8  container of a melting drop: x, y, w, h; w = 0: none
uniform vec2 u_wall_geo;  // 12 its radius, blend
uniform vec4 u_light;   // 14 direction (unit, y down), opposite side, focus
uniform vec4 u_fill;    // 18 rgba, unpremultiplied (all colours)
uniform vec4 u_rim;     // 22 contour where no light falls
uniform vec4 u_glint;   // 26
uniform vec2 u_volume;  // 30 light and shade inside the edge
uniform vec4 u_shadow;  // 32
uniform vec2 u_shadow_geo;  // 36 blur, offset down
uniform vec4 u_halo;    // 38
uniform float u_halo_blur;  // 42
uniform vec4 u_glow;    // 43 x, y, sigma, strength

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

vec4 over(vec4 top, vec4 below) { return top + below * (1.0 - top.a); }
vec4 pre(vec4 c) { return vec4(c.rgb * c.a, c.a); }

void main() {
  vec2 p = FlutterFragCoord().xy;
  // One exit from main(): several crash the Windows driver, see
  // https://github.com/flutter/flutter/issues/190809
  frag_color = vec4(0.0);
  float seen = within(p, u_geo.y);
  vec2 n;
  float bare;
  float d = shape(p, n, bare);
  float px = u_geo.y;
  float inside = clamp(0.5 - d / px, 0.0, 1.0);

  vec4 under = vec4(0.0);
  if (seen > 0.0 && inside < 1.0) {
    vec2 m;
    float s;
    float ds = shape(p - vec2(0.0, u_shadow_geo.y), m, s);
    float b = max(u_shadow_geo.x, 0.01);
    under = pre(u_shadow) * (1.0 - smoothstep(-b, b, ds)) * (1.0 - s);
    float hb = max(u_halo_blur, 0.01);
    under = over(pre(u_halo) * pow(1.0 - clamp(d / hb, 0.0, 1.0), 2.0) *
                     (1.0 - bare), under);
    frag_color = under;
  }

  if (seen > 0.0 && inside > 0.0) {
    vec4 body = pre(u_fill);
    // Volume: a soft light band on the lit side, a soft shade on the other.
    float facing = dot(n, u_light.xy);
    float band = clamp(1.0 + d / max(u_geo.z, 0.01), 0.0, 1.0);
    band *= band;
    body = over(vec4(1.0) * (u_volume.x * band * max(facing, 0.0)), body);
    body = over(vec4(0.0, 0.0, 0.0, u_volume.y * band * max(-facing, 0.0)), body);

    // A touch lights the material from inside.
    if (u_glow.w > 0.0) {
      vec2 v = (p - u_glow.xy) / max(u_glow.z, 1.0);
      body = over(vec4(1.0) * (u_glow.w * exp(-0.5 * dot(v, v))), body);
    }

    // Rim. On a long straight side the normal leans towards the corners, so the
    // glint runs out along it instead of lighting the whole side evenly.
    float ring = inside - clamp(0.5 - (d + u_geo.w) / px, 0.0, 1.0);
    if (ring > 0.0) {
      vec2 lean = n;
      if (u_wall.z <= 0.0) {
        vec2 c = (p - u_rect.xy) / max(u_rect.zw, vec2(1.0)) * 2.0 - 1.0;
        lean = normalize(n + 0.6 * c);
      }
      float f = dot(lean, u_light.xy);
      float lit = pow(abs(f), u_light.w) * (f < 0.0 ? u_light.z : 1.0);
      vec4 rim = over(pre(vec4(u_glint.rgb, u_glint.a * lit)),
                      pre(u_rim) * (1.0 - lit));
      body = over(rim * ring * (1.0 - bare), body);
    }
    frag_color = body * inside + under * (1.0 - inside);
  }
  frag_color *= seen;
}
