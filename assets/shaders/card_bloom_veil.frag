#version 460 core
precision highp float;
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec4 uCardRect;
uniform float uCornerRadius;
uniform float uBloom;
uniform float uEdgeAura;
uniform float uTime;
uniform float uHasCardTex;
uniform float uFlipY;

uniform sampler2D uCardTex;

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

// Same prismatic palette as document_scan_beam.frag & portal_morph_transition.frag:
// royal violet -> electric cyan -> rose magenta -> warm amber-gold.
vec3 prismPalette(float t) {
  vec3 c = 0.56 + 0.44 * cos(6.2831853 * (t + vec3(0.06, 0.42, 0.74)));
  float l = dot(c, vec3(0.299, 0.587, 0.114));
  return clamp(mix(vec3(l), c, 1.30), 0.0, 1.0);
}

vec3 silkSpectrum(float phase) {
  vec3 c = vec3(0.56, 0.46, 0.64)
      + vec3(0.42, 0.36, 0.38) * cos(6.2831853 * (phase + vec3(0.00, 0.28, 0.60)));
  float l = dot(c, vec3(0.299, 0.587, 0.114));
  return clamp(mix(vec3(l), c, 1.26), 0.0, 1.0);
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  vec2 rectMin = uCardRect.xy;
  vec2 rectSize = max(uCardRect.zw, vec2(1.0));
  vec2 halfSize = rectSize * 0.5;
  vec2 center = rectMin + halfSize;

  float t = clamp(uBloom, 0.0, 1.0);
  float aura = clamp(uEdgeAura, 0.0, 1.0);

  // Subtle physical lift/zoom of the card window during the bloom surge.
  float surge = sin(min(t / 0.78, 1.0) * 3.14159265);
  float scale = 1.0 + 0.042 * surge * smoothstep(0.0, 0.12, t);
  vec2 scaledHalf = halfSize * scale;
  float scaledRadius = uCornerRadius * scale;

  vec2 localP = px - center;
  float sdf = sdRoundedBox(localP, scaledHalf, scaledRadius);
  float insideMask = 1.0 - smoothstep(-0.9, 0.9, sdf);

  // Seamless 360-degree integer-turn angular phase (zero atan seam).
  float angle = atan(localP.y, localP.x);
  float angleTurn = angle / 6.2831853;

  // Normalized coordinates inside the scaled card rect.
  vec2 uv = (localP / (scaledHalf * 2.0)) + vec2(0.5);
  vec2 aspectDelta = (uv - vec2(0.5)) * vec2(rectSize.x / max(rectSize.y, 1.0), 1.0);
  float radialDist = length(aspectDelta);

  // Smooth liquid iridescent field flowing diagonally + radially across the card.
  float swirl = sin(uv.x * 4.2 + uTime * 2.8) * 0.12
      + cos(uv.y * 3.6 - uTime * 2.2) * 0.10;
  float gradPhase = angleTurn * 1.0 + uv.x * 0.65 - uv.y * 0.45 - uTime * 0.48 + swirl;
  vec3 prismA = prismPalette(gradPhase);
  vec3 prismB = silkSpectrum(gradPhase + 0.34 + radialDist * 0.55);
  vec3 bloomColor = mix(prismA, prismB, 0.48 + 0.25 * sin(uTime * 2.4 + uv.x * 3.0));

  // Soft outer rim glow that spills gently onto the dark scrim around the window.
  float outerDist = max(0.0, sdf);
  float rimNorm = abs(sdf) / 7.5;
  float outerNorm = outerDist / 26.0;
  float crispRim = exp(-(rimNorm * rimNorm));
  float softHalo = exp(-(outerNorm * outerNorm));

  // Bloom envelope: rapid split-second cover (0.0 -> 0.42), luminous hold,
  // then clean dissolve (0.58 -> 1.0).
  float coverWave = smoothstep(0.0, 0.38, t);
  float dissolve = 1.0 - smoothstep(0.54, 1.0, t);
  float bloomActive = smoothstep(0.0, 0.05, t) * dissolve;

  // Expanding radial wash front that rapidly floods the card from center out.
  float frontRadius = mix(-0.08, 1.42, coverWave);
  float waveWobble = (sin(angle * 3.0 + uTime * 3.8) * 0.03
      + cos(angle * 5.0 - uTime * 2.6) * 0.015) * bloomActive;
  float frontSigned = (radialDist + waveWobble) - frontRadius;
  float coveredMask = (1.0 - smoothstep(-0.24, 0.18, frontSigned)) * bloomActive;
  float crestNorm = frontSigned / 0.13;
  float crestGlow = exp(-(crestNorm * crestNorm)) * smoothstep(0.0, 0.14, t)
      * (1.0 - smoothstep(0.36, 0.66, t));

  // Outer halo combines live tracking aura + recognition bloom spill.
  float haloStrength = max(aura * 0.48, bloomActive * 0.92);
  vec3 outerColor = bloomColor * (crispRim * 0.62 + softHalo * 0.48) * haloStrength;
  float outerAlpha = clamp((crispRim * 0.68 + softHalo * 0.44) * haloStrength, 0.0, 0.95);

  if (insideMask < 0.001) {
    vec3 outCol = outerColor + (hash(px) - 0.5) / 255.0;
    fragColor = vec4(clamp(outCol, 0.0, 1.0) * outerAlpha, outerAlpha);
    return;
  }

  // Inside the card window:
  // Mode A: Live tracking only (uHasCardTex < 0.5 & no active bloom cover).
  // Keep center crystal clear so the live camera feed shows cleanly, adding only
  // an ultra-soft inner edge sheen when live OCR starts locking on.
  float innerEdgeDist = max(0.0, -sdf);
  float innerEdgeNorm = innerEdgeDist / 16.0;
  float innerRim = exp(-(innerEdgeNorm * innerEdgeNorm));

  if (uHasCardTex < 0.5 && t < 0.001) {
    float rimAlpha = clamp(innerRim * aura * 0.52, 0.0, 0.65);
    vec3 rimCol = bloomColor * (0.9 + 0.25 * innerRim);
    vec3 finalCol = mix(outerColor, rimCol, insideMask);
    float finalAlpha = mix(outerAlpha, rimAlpha, insideMask);
    fragColor = vec4(clamp(finalCol, 0.0, 1.0) * finalAlpha, finalAlpha);
    return;
  }

  // Mode B: Split-second bloom wash over the frozen cropped card.
  vec3 cardSample = vec3(0.08);
  if (uHasCardTex > 0.5) {
    // Subtle chromatic glass refraction right on the expanding bloom crest.
    float disp = crestGlow * 0.014;
    vec2 dir = radialDist > 0.0001 ? aspectDelta / radialDist : vec2(0.0, 1.0);
    vec2 uvR = orientUv(uv + dir * (disp * 1.35));
    vec2 uvG = orientUv(uv + dir * (disp * 0.55));
    vec2 uvB = orientUv(uv - dir * (disp * 0.45));
    cardSample = vec3(
      texture(uCardTex, uvR).r,
      texture(uCardTex, uvG).g,
      texture(uCardTex, uvB).b
    );
    // Lift card contrast crisply as the wave covers it.
    vec3 lifted = clamp((cardSample - vec3(0.04)) * 1.12 + vec3(0.04), 0.0, 1.0);
    cardSample = mix(cardSample, lifted, coveredMask);
  }

  // Rich luminous silk gradient veil that genuinely covers the card at peak bloom.
  float veilCoverage = coveredMask * (0.76 + 0.14 * innerRim);
  vec3 litCard = mix(cardSample, bloomColor, veilCoverage);
  // Pearlescent specular sheen sweeping across the covered card.
  float sheenDelta = ((uv.x * 0.72 + uv.y * 0.48) - mix(-0.2, 1.35, t)) / 0.22;
  float sheen = exp(-(sheenDelta * sheenDelta)) * bloomActive * 0.34;
  litCard += bloomColor * crestGlow * 0.55;
  litCard += vec3(1.0, 0.98, 1.0) * (crestGlow * 0.32 + sheen);
  litCard += bloomColor * innerRim * 0.38 * bloomActive;

  // Card texture opacity fades cleanly back to live camera during dissolve tail.
  float cardAlpha = uHasCardTex > 0.5
      ? smoothstep(0.0, 0.06, t) * (1.0 - smoothstep(0.56, 0.96, t))
      : clamp(coveredMask * 0.88 + innerRim * aura * 0.45, 0.0, 1.0);

  vec3 blended = mix(outerColor, litCard, insideMask);
  float alpha = mix(outerAlpha, cardAlpha, insideMask);
  blended += (hash(px) - 0.5) / 255.0;

  // Premultiplied alpha output expected by Flutter FragmentShader.
  fragColor = vec4(clamp(blended, 0.0, 1.0) * alpha, clamp(alpha, 0.0, 1.0));
}
