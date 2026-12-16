#version 460 core
precision highp float;
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec4 uDocRect;
uniform float uCornerRadius;
uniform float uScanY;
uniform float uTime;
uniform float uBeamIntensity;
uniform float uEnhance;
uniform float uBoxCount;
uniform vec4 uBox0;
uniform vec4 uBox1;
uniform vec4 uBox2;
uniform vec4 uBox3;
uniform vec4 uBox4;
uniform vec4 uBox5;
uniform float uFlipY;

uniform sampler2D uSourceTex;

out vec4 fragColor;

float hash(vec2 p) {
  vec2 cell = mod(floor(p), 289.0);
  float h = mod((cell.x * 34.0 + 1.0) * cell.x, 289.0);
  h += cell.y;
  h = mod((h * 34.0 + 1.0) * h, 289.0);
  return h / 289.0;
}

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec2 orientUv(vec2 uv) {
  vec2 clamped = clamp(uv, vec2(0.001), vec2(0.999));
  return vec2(clamped.x, mix(clamped.y, 1.0 - clamped.y, uFlipY));
}

vec3 prismPalette(float t) {
  // Violet -> electric cyan -> magenta/pink -> warm amber-gold
  vec3 c = 0.56 + 0.44 * cos(6.2831853 * (t + vec3(0.06, 0.42, 0.74)));
  float l = dot(c, vec3(0.299, 0.587, 0.114));
  return clamp(mix(vec3(l), c, 1.32), 0.0, 1.0);
}

// Returns x = locked pill mask (0..1), y = crossing flash (0..1)
vec2 evalHighlightBox(
  vec4 box,
  vec2 docUv,
  float docAspect,
  float scanY,
  float enhanceAmt,
  float fullLocked
) {
  if (box.z <= box.x || box.w <= box.y) {
    return vec2(0.0);
  }
  vec2 center = 0.5 * (box.xy + box.zw);
  vec2 halfSize = 0.5 * (box.zw - box.xy);
  vec2 p = (docUv - center) * vec2(docAspect, 1.0);
  vec2 b = halfSize * vec2(docAspect, 1.0);
  float r = min(min(b.x, b.y) * 0.42, 0.012);
  float sdf = sdRoundedBox(p, b, r);
  float inside = 1.0 - smoothstep(-0.0025, 0.0025, sdf);
  float lockProgress = max(fullLocked, smoothstep(box.y - 0.01, box.w + 0.035, scanY)) * enhanceAmt;
  float flashBand = smoothstep(box.y - 0.05, box.y + 0.02, scanY)
      * (1.0 - smoothstep(box.w, box.w + 0.11, scanY))
      * (1.0 - fullLocked * 0.65);
  return vec2(inside * lockProgress, inside * flashBand);
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 docMin = uDocRect.xy;
  vec2 docSize = max(uDocRect.zw, vec2(1.0));
  vec2 docHalf = docSize * 0.5;
  vec2 docCenter = docMin + docHalf;
  float docAspect = docSize.x / docSize.y;

  float docSdf = sdRoundedBox(px - docCenter, docHalf, uCornerRadius);
  float docMask = 1.0 - smoothstep(-0.85, 0.85, docSdf);

  vec2 docUv = (px - docMin) / docSize;

  // Subtle organic curve along the scan wave front.
  float waveCurve = sin(docUv.x * 5.2 + uTime * 2.1) * 0.0065
      + cos(docUv.x * 9.0 - uTime * 1.6) * 0.003;
  float waveY = uScanY + waveCurve;
  float dy = docUv.y - waveY;

  float beamCore = exp(-(dy * dy) / (0.044 * 0.044));
  float beamWide = exp(-(dy * dy) / (0.145 * 0.145));
  float beamRibbon = exp(-(dy * dy) / (0.013 * 0.013));

  vec3 prism = prismPalette(docUv.x * 0.88 - uTime * 0.24 + dy * 1.15);

  float horizOverflow = max(0.0, abs(px.x - docCenter.x) - docHalf.x) / docSize.x;
  float horizGlowMask = exp(-(horizOverflow * horizOverflow) * 24.0);
  float edgeDistance = max(0.0, docSdf) / (docSize.x * 0.20);
  float edgeGlow = exp(-(edgeDistance * edgeDistance) * 1.9);

  float bottomDelta = (docUv.y - 1.02) / 0.19;
  float bottomAnchor = exp(-(bottomDelta * bottomDelta)) * smoothstep(0.68, 1.05, uScanY);
  vec3 bgAura = prism * (beamWide * 0.72 + bottomAnchor * 0.24)
      * horizGlowMask * edgeGlow * uBeamIntensity;

  vec3 docCol = vec3(0.0);
  if (docMask > 0.001) {
    float refractAmt = beamCore * uBeamIntensity;
    vec2 ripple = vec2(
      sin(docUv.y * 30.0 - uTime * 4.5) * 0.0020,
      -dy * 0.095
    ) * refractAmt;
    float chroma = 0.011 * refractAmt;

    vec2 uvR = orientUv(docUv + ripple + vec2(chroma * 0.45, -chroma));
    vec2 uvG = orientUv(docUv + ripple);
    vec2 uvB = orientUv(docUv + ripple + vec2(-chroma * 0.45, chroma));

    vec3 sampled = vec3(
      texture(uSourceTex, uvR).r,
      texture(uSourceTex, uvG).g,
      texture(uSourceTex, uvB).b
    );

    vec3 rawPhoto = sampled * vec3(0.75, 0.74, 0.72);
    vec3 cleanScan = clamp((sampled - vec3(0.07)) * 1.19 + vec3(0.06), 0.0, 1.0);
    float fullLocked = step(1.5, uEnhance);
    float enhanceAmt = clamp(uEnhance, 0.0, 1.0);
    float scannedMask = max(fullLocked, 1.0 - smoothstep(-0.035, 0.035, dy)) * enhanceAmt;
    docCol = mix(rawPhoto, cleanScan, scannedMask);

    vec2 boxResult = vec2(0.0);
    if (uBoxCount > 0.5) boxResult = max(boxResult, evalHighlightBox(uBox0, docUv, docAspect, waveY, enhanceAmt, fullLocked));
    if (uBoxCount > 1.5) boxResult = max(boxResult, evalHighlightBox(uBox1, docUv, docAspect, waveY, enhanceAmt, fullLocked));
    if (uBoxCount > 2.5) boxResult = max(boxResult, evalHighlightBox(uBox2, docUv, docAspect, waveY, enhanceAmt, fullLocked));
    if (uBoxCount > 3.5) boxResult = max(boxResult, evalHighlightBox(uBox3, docUv, docAspect, waveY, enhanceAmt, fullLocked));
    if (uBoxCount > 4.5) boxResult = max(boxResult, evalHighlightBox(uBox4, docUv, docAspect, waveY, enhanceAmt, fullLocked));
    if (uBoxCount > 5.5) boxResult = max(boxResult, evalHighlightBox(uBox5, docUv, docAspect, waveY, enhanceAmt, fullLocked));

    if (boxResult.x > 0.001) {
      float luma = dot(cleanScan, vec3(0.299, 0.587, 0.114));
      float inkMask = 1.0 - smoothstep(0.24, 0.62, luma);
      vec3 lockedPill = mix(vec3(0.055, 0.058, 0.070), vec3(0.99, 0.99, 1.0), inkMask);
      docCol = mix(docCol, lockedPill, boxResult.x * 0.94);
    }

    docCol += prism * boxResult.y * 0.35 * uBeamIntensity;
    docCol += prism * (beamCore * 0.50 + beamWide * 0.18) * uBeamIntensity;
    docCol += vec3(1.0, 0.97, 1.0) * beamRibbon * 0.32 * uBeamIntensity;

    float rim = smoothstep(-5.0, 0.0, docSdf) * beamWide * uBeamIntensity;
    docCol += prism * rim * 0.35;
  }

  vec3 color = mix(bgAura, docCol, docMask);
  color += (hash(px) - 0.5) / 255.0;
  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
