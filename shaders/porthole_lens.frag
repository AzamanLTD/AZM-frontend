// Porthole dive lens: used as an image filter on the page that is being
// revealed. The refraction is a bell around the growing circular edge, so it
// peaks half-way through the dive and is zero at both ends, which is what makes
// the page feel like it passes through the glass. A touch of colour fringe
// sells the glass; the edge takes a small darkening.
//
// First uniform is the engine-supplied size and the first sampler is the page.

#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;        // filled by the engine
uniform vec2 uCentre;      // centre of the reveal, pixels
uniform float uRadius;     // radius of the reveal, pixels
uniform float uStrength;   // 0..1, peaks mid-transition

uniform sampler2D uTex;

out vec4 fragColor;

vec4 tap(vec2 px) {
  vec2 uv = clamp(px / uSize, 0.0, 1.0);
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uTex, uv);
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 d = frag - uCentre;
  float r = length(d);
  float rn = r / max(uRadius, 1.0);

  float edge = exp(-pow((rn - 0.92) / 0.30, 2.0));
  float pull = uStrength * (0.11 * edge + 0.03);
  vec2 dir = r > 0.001 ? d / r : vec2(0.0);

  vec2 s = frag - d * pull;
  float fringe = uStrength * edge * 3.2;
  vec4 cr = tap(s - dir * fringe);
  vec4 cg = tap(s);
  vec4 cb = tap(s + dir * fringe);

  float dim = 1.0 - 0.10 * uStrength * edge;
  fragColor = vec4(vec3(cr.r, cg.g, cb.b) * dim, cg.a);
}
