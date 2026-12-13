// AzLit: relights a flat image from albedo, normal and ambient-occlusion maps.
//
// Inputs (all sampled with the same 0..1 UV):
//   uAlbedo  RGB colour, as rendered with no lighting
//   uNormal  RGB normal, 0..1 encoded camera-space, +Y up  (n = rgb*2-1)
//   uAO      greyscale ambient occlusion, 1 = open, 0 = fully occluded
//
// The result is scaled so that a flat surface facing the viewer, under the
// default overhead light, comes out about as bright as the albedo itself.

#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uOrigin;      // top-left of the painted rectangle, in pixels
uniform vec2 uSize;        // size of the painted rectangle, in pixels
uniform vec3 uLightDir;    // unit vector from surface towards the light
uniform vec3 uLightColor;  // 0..1 RGB
uniform float uIntensity;  // 0..1
uniform float uSoftness;   // 0..1, wraps the light round the form (haze)

uniform sampler2D uAlbedo;
uniform sampler2D uNormal;
uniform sampler2D uAO;

out vec4 fragColor;

void main() {
  vec2 uv = (FlutterFragCoord().xy - uOrigin) / uSize;
  vec4 albedo = texture(uAlbedo, uv);
  vec3 n = normalize(texture(uNormal, uv).rgb * 2.0 - 1.0);
  float ao = texture(uAO, uv).r;

  vec3 l = normalize(uLightDir);
  float ndl = dot(n, l);
  float lambert = max(ndl, 0.0);
  float wrapped = ndl * 0.5 + 0.5;
  float diffuse = mix(lambert, wrapped * wrapped, uSoftness);

  const float ambient = 0.35;
  vec3 lit = uLightColor * (uIntensity * diffuse * 0.65);
  vec3 light = (vec3(ambient) + lit) * ao;

  // albedo is premultiplied, so scaling rgb keeps alpha correct.
  fragColor = vec4(albedo.rgb * light, albedo.a);
}
