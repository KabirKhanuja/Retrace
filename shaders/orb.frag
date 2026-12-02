// Retrace assistant orb: raymarched liquid-glass metaballs with thin-film
// (oil-slick) iridescence, Fresnel rim and specular highlights.
#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;

uniform vec2 uSize;
uniform float uTime;
uniform float uEnergy; // 0 idle … 1 loud voice
uniform float uDark;   // 0 light theme, 1 dark theme

out vec4 fragColor;

float smin(float a, float b, float k) {
  float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
  return mix(b, a, h) - k * h * (1.0 - h);
}

float map(vec3 p) {
  float t = uTime;
  float s = 1.05 + uEnergy * 0.25;
  vec3 c1 = vec3(sin(t * 0.70) * 0.34, cos(t * 0.90) * 0.24, sin(t * 0.50) * 0.20) * s;
  vec3 c2 = vec3(cos(t * 0.60 + 2.0) * 0.38, sin(t * 0.80 + 1.0) * 0.30, cos(t * 0.40) * 0.20) * s;
  vec3 c3 = vec3(sin(t * 0.50 + 4.0) * 0.30, cos(t * 0.70 + 3.0) * 0.32, sin(t * 0.60 + 2.0) * 0.20) * s;
  float r = 0.40 + uEnergy * 0.06;
  float d = length(p - c1) - r;
  d = smin(d, length(p - c2) - r * 0.82, 0.42);
  d = smin(d, length(p - c3) - r * 0.72, 0.42);
  d += (0.025 + uEnergy * 0.03) * sin(p.x * 6.0 + t * 1.7) * sin(p.y * 5.0 - t * 1.3) * sin(p.z * 4.0 + t);
  return d;
}

vec3 calcNormal(vec3 p) {
  vec2 e = vec2(0.0015, 0.0);
  return normalize(vec3(
    map(p + e.xyy) - map(p - e.xyy),
    map(p + e.yxy) - map(p - e.yxy),
    map(p + e.yyx) - map(p - e.yyx)));
}

// Thin-film interference approximated with a phase-shifted cosine palette.
vec3 film(float x) {
  return 0.5 + 0.5 * cos(6.28318 * (x + vec3(0.0, 0.33, 0.67)));
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 uv = (frag - 0.5 * uSize) / min(uSize.x, uSize.y) * 2.0;
  uv.y = -uv.y;

  vec3 ro = vec3(0.0, 0.0, 3.4);
  vec3 rd = normalize(vec3(uv * 0.43, -1.25));

  float t = 0.0;
  float d = 1.0;
  float minD = 10.0;
  for (int i = 0; i < 72; i++) {
    d = map(ro + rd * t);
    minD = min(minD, d);
    if (d < 0.0012 || t > 6.0) break;
    t += d * 0.92;
  }
  // Anti-aliased silhouette: fade by how close the ray came to the surface.
  float px = 2.0 / min(uSize.x, uSize.y);
  float edge = 1.0 - smoothstep(0.0, px * 1.6, minD);
  if (edge <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }

  vec3 p = ro + rd * t;
  vec3 n = calcNormal(p);
  vec3 v = -rd;
  float ndv = clamp(dot(n, v), 0.0, 1.0);
  float fres = pow(1.0 - ndv, 1.8);

  // Iridescent sheen, drifting over the surface and over time.
  float thick = 0.5 * fres + 0.3 * n.y - 0.18 * n.x + 0.12 * sin(p.x * 3.0 + uTime * 0.6) + uTime * 0.025;
  vec3 iri = film(thick);

  // Pull the rainbow towards the brand palette (indigo, orange, yellow).
  vec3 indigo = vec3(0.216, 0.188, 0.667);
  vec3 orange = vec3(1.0, 0.396, 0.247);
  vec3 yellow = vec3(1.0, 0.784, 0.361);
  vec3 violet = vec3(0.62, 0.40, 1.0);
  vec3 brand = mix(mix(indigo, violet, iri.b), mix(orange, yellow, iri.g), smoothstep(0.25, 0.75, iri.r));
  vec3 col = mix(iri, brand, 0.35) * 1.12;
  // A second, inner film band, like light caught inside the glass.
  float inner = smoothstep(0.18, 0.32, 1.0 - ndv) * (1.0 - smoothstep(0.32, 0.5, 1.0 - ndv));
  vec3 innerCol = film(thick + 0.5) * 0.9;

  // Environment and highlights.
  vec3 r = reflect(-v, n);
  float sky = smoothstep(-0.2, 1.0, r.y);
  float k1 = pow(max(dot(r, normalize(vec3(-0.45, 0.75, 0.55))), 0.0), 60.0);
  float k2 = pow(max(dot(r, normalize(vec3(0.7, -0.15, 0.7))), 0.0), 18.0);
  vec3 spec = vec3(1.0) * (k1 * 1.6 + k2 * 0.35);

  // Glass: clear-ish core, saturated rim.
  vec3 core = mix(vec3(0.95, 0.94, 1.0), vec3(0.12, 0.10, 0.34), uDark);
  float w = clamp(0.2 + fres * 1.5, 0.0, 1.0);
  vec3 c = mix(core, col, w);
  c = mix(c, innerCol, inner * 0.55);
  c += sky * 0.05 + spec;
  float a = clamp(mix(0.5, 0.45, uDark) + w * 0.6 + inner * 0.25 + k1, 0.0, 1.0) * edge;

  fragColor = vec4(c * a, a);
}
