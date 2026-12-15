// Porthole glass: the lens, the edge glint and a trace of frost, drawn over a
// round scene. It samples nothing, so it costs one cheap pass per porthole.
//
// Output is premultiplied. Pixels outside the disc are transparent. There is
// no glow: the only light is a thin glint on the rim, a soft specular patch and
// a darkening towards the edge, which is what makes the glass read as thick.
//
// uGlint is where the One Sun light lands on the glass, in disc coordinates
// (-1..1, y down). Device tilt moves it. With no sensor it simply stays put.

#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;        // painted size in pixels
uniform vec2 uGlint;       // light position on the glass, disc units
uniform vec3 uLightColor;  // 0..1 RGB, from One Sun
uniform float uIntensity;  // 0..1, from One Sun
uniform float uFrost;      // 0..1, how much frost to show near the rim
uniform float uDark;       // 1 in dark mode, else 0

out vec4 fragColor;

float hash(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void main() {
  vec2 p = FlutterFragCoord().xy / uSize * 2.0 - 1.0;
  float r = length(p);
  float aa = 2.2 / min(uSize.x, uSize.y);
  float mask = 1.0 - smoothstep(1.0 - aa * 2.0, 1.0, r);
  if (mask <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }

  vec2 n = r > 0.0001 ? p / r : vec2(0.0, -1.0);
  vec2 l = normalize(uGlint + vec2(0.0001, 0.0));
  float facing = dot(n, l);

  // Thick glass: the rim darkens, more on the side away from the light.
  float band = smoothstep(0.70, 1.0, r);
  float shade = band * band * mix(0.20, 0.32, uDark) * (0.75 + 0.25 * (1.0 - facing) * 0.5);

  // The refracted ring just inside the rim: bright on the lit side, a faint
  // bounce on the far side.
  float ring = smoothstep(0.80, 0.90, r) * (1.0 - smoothstep(0.92, 0.985, r));
  float glint = ring * (pow(max(facing, 0.0), 3.0) * 0.85 +
                        pow(max(-facing, 0.0), 4.0) * 0.28);

  // A soft elongated specular patch where the light lands.
  vec2 q = p - uGlint * 0.78;
  vec2 t = vec2(-l.y, l.x);
  float along = dot(q, t);
  float across = dot(q, l);
  float spec = exp(-(along * along * 5.0 + across * across * 16.0));

  // Frost: fine grain, strongest at the rim and away from the highlight.
  float grain = vnoise(p * 15.0) * 0.6 + vnoise(p * 33.0) * 0.4;
  float frost = uFrost * smoothstep(0.55, 1.0, r) * (0.30 + 0.70 * grain);

  float lit = clamp(0.55 + 0.45 * uIntensity, 0.0, 1.0);
  float aw = clamp((glint * 0.85 + spec * 0.30) * lit + frost * 0.20, 0.0, 1.0);
  vec3 white = mix(vec3(1.0), uLightColor, 0.35);

  float a = aw + shade * (1.0 - aw);
  vec3 rgb = white * aw;
  fragColor = vec4(rgb, a) * mask;
}
