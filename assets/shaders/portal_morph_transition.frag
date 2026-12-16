#version 460 core
precision highp float;
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uMorph;
uniform float uTime;
uniform float uIsDarkDest;
uniform vec2 uOrigin;
uniform float uFlipBeforeY;
uniform float uFlipAfterY;

uniform sampler2D uBeforeTex;
uniform sampler2D uAfterTex;

out vec4 fragColor;

float hash(vec2 p) {
  vec2 cell = mod(floor(p), 289.0);
  float h = mod((cell.x * 34.0 + 1.0) * cell.x, 289.0);
  h += cell.y;
  h = mod((h * 34.0 + 1.0) * h, 289.0);
  return h / 289.0;
}

vec2 orientUv(vec2 uv, float flipY) {
  vec2 clamped = clamp(uv, vec2(0.001), vec2(0.999));
  return vec2(clamped.x, mix(clamped.y, 1.0 - clamped.y, flipY));
}

vec3 spectralHalo(float phase) {
  // Optical glass iridescence: rose-magenta -> royal violet -> ice cyan -> soft peach.
  vec3 c = vec3(0.56, 0.44, 0.62)
      + vec3(0.42, 0.36, 0.38) * cos(6.2831853 * (phase + vec3(0.00, 0.28, 0.60)));
  float l = dot(c, vec3(0.299, 0.587, 0.114));
  return clamp(mix(vec3(l), c, 1.24), 0.0, 1.0);
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 uv = px / max(uSize, vec2(1.0));
  vec2 aspect = vec2(uSize.x / max(uSize.y, 1.0), 1.0);

  vec2 delta = (uv - uOrigin) * aspect;
  float dist = length(delta);
  vec2 dir = dist > 0.0001 ? delta / dist : vec2(0.0, 1.0);
  vec2 dirUv = dir / aspect;
  float angle = atan(delta.y, delta.x);

  vec2 maxExtent = max(uOrigin, vec2(1.0) - uOrigin) * aspect;
  float maxRadius = max(length(maxExtent), 0.1);

  float t = clamp(uMorph, 0.0, 1.0);
  float midPulse = sin(t * 3.14159265);

  // Soft organic undulation with integer frequencies (seamless 360 deg, no faceting).
  float wobble = (sin(angle * 3.0 + uTime * 2.4) * 0.014
      + cos(angle * 5.0 - uTime * 1.8) * 0.006) * midPulse * maxRadius;
  float d = dist + wobble;

  float radius = mix(-0.04, 1.18, t) * maxRadius;
  float bandWidth = mix(0.10, 0.23, midPulse) * maxRadius;
  float signedDist = d - radius;

  float reveal = 1.0 - smoothstep(-bandWidth * 0.48, bandWidth * 0.34, signedDist);

  float ringNorm = signedDist / (bandWidth * 0.42);
  float wideSpread = signedDist < 0.0 ? (bandWidth * 0.78) : (bandWidth * 1.40);
  float ringWideNorm = (signedDist - bandWidth * 0.14) / wideSpread;
  float coreNorm = signedDist / (bandWidth * 0.15);
  float ring = exp(-(ringNorm * ringNorm));
  float ringWide = exp(-(ringWideNorm * ringWideNorm));
  float coreCrest = exp(-(coreNorm * coreNorm));

  float envelope = smoothstep(0.0, 0.06, t) * (1.0 - smoothstep(0.80, 1.0, t));

  // --- BEFORE texture: stretched liquid chromatic melt at the wave boundary ---
  float beforeDisp = ring * 0.082 * envelope;
  vec3 beforeSharp = vec3(
    texture(uBeforeTex, orientUv(uv - dirUv * (beforeDisp * 1.70), uFlipBeforeY)).r,
    texture(uBeforeTex, orientUv(uv - dirUv * (beforeDisp * 1.05), uFlipBeforeY)).g,
    texture(uBeforeTex, orientUv(uv - dirUv * (beforeDisp * 0.42), uFlipBeforeY)).b
  );
  vec3 beforeSmear = vec3(
    texture(uBeforeTex, orientUv(uv - dirUv * (beforeDisp * 2.95), uFlipBeforeY)).r,
    texture(uBeforeTex, orientUv(uv - dirUv * (beforeDisp * 2.10), uFlipBeforeY)).g,
    texture(uBeforeTex, orientUv(uv - dirUv * (beforeDisp * 1.25), uFlipBeforeY)).b
  );
  vec3 beforeCol = mix(beforeSharp, beforeSmear, ring * 0.48);

  // --- AFTER texture: subtle convex lens emergence + chromatic edge fringe ---
  float afterDisp = ring * 0.044 * envelope;
  float bulgeStrength = (1.0 - smoothstep(0.0, 0.62, t)) * ring * 0.034;
  vec2 afterBaseUv = uv - dirUv * bulgeStrength;
  vec3 afterCol = vec3(
    texture(uAfterTex, orientUv(afterBaseUv + dirUv * (afterDisp * 1.30), uFlipAfterY)).r,
    texture(uAfterTex, orientUv(afterBaseUv + dirUv * (afterDisp * 0.65), uFlipAfterY)).g,
    texture(uAfterTex, orientUv(afterBaseUv - dirUv * (afterDisp * 0.15), uFlipAfterY)).b
  );

  vec3 color = mix(beforeCol, afterCol, reveal);

  // Integer-turn angular phase eliminates any branch-cut seam.
  float spectrumPhase = (angle / 6.2831853) * 2.0 + (d / maxRadius) * 1.85 - uTime * 0.75;
  vec3 prism = spectralHalo(spectrumPhase);
  float paperEnergy = dot(beforeCol, vec3(0.299, 0.587, 0.114));

  float ringGlow = ring * (0.42 + 0.44 * paperEnergy) * envelope;
  float auroraGlow = ringWide * 0.34 * envelope;

  if (uIsDarkDest > 0.5) {
    color += prism * (ringGlow + auroraGlow);
    color += vec3(1.0, 0.96, 1.0) * coreCrest * (0.16 + 0.22 * paperEnergy) * envelope;
  } else {
    vec3 tinted = mix(color, prism, clamp(ringGlow * 0.55 + auroraGlow * 0.32, 0.0, 0.72));
    color = mix(tinted, color + prism * 0.22, 0.28 * envelope);
    color += vec3(1.0) * coreCrest * 0.16 * envelope;
  }

  color += (hash(px) - 0.5) / 255.0;
  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
