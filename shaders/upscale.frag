#include <flutter/runtime_effect.glsl>

// Manxia Real-Time GPU AI Super-Resolution & Manga Ink Enhancer
// Combines FidelityFX CAS (Contrast-Adaptive Sharpening) + Anime4K-inspired
// dark-line push & de-haze in a single 120Hz GPU pass.
uniform vec2 uDstOrigin;
uniform vec2 uDstSize;
uniform vec2 uSrcOrigin;
uniform vec2 uSrcSize;
uniform vec2 uTexSize;
uniform float uMode;      // 1.0 = Anime4K Ultra, 2.0 = B&W Ink Crisp, 3.0 = Color Vivid HD
uniform float uStrength;  // 0.0 .. 1.0
uniform sampler2D uImage;

out vec4 fragColor;

float luma(vec3 c) {
  return dot(c, vec3(0.299, 0.587, 0.114));
}

vec3 sampleTex(vec2 uv) {
  vec2 clamped = clamp(uv, uSrcOrigin / uTexSize, (uSrcOrigin + uSrcSize) / uTexSize);
  return texture(uImage, clamped).rgb;
}

void main() {
  vec2 frag = FlutterFragCoord().xy;
  vec2 norm = clamp((frag - uDstOrigin) / max(uDstSize, vec2(1.0)), 0.0, 1.0);
  vec2 uv = (uSrcOrigin + norm * uSrcSize) / max(uTexSize, vec2(1.0));
  vec2 px = 1.0 / max(uTexSize, vec2(1.0));

  vec3 c  = sampleTex(uv);
  vec3 n  = sampleTex(uv + vec2(0.0, -px.y));
  vec3 s  = sampleTex(uv + vec2(0.0,  px.y));
  vec3 w  = sampleTex(uv + vec2(-px.x, 0.0));
  vec3 e  = sampleTex(uv + vec2( px.x, 0.0));
  vec3 nw = sampleTex(uv + vec2(-px.x, -px.y));
  vec3 ne = sampleTex(uv + vec2( px.x, -px.y));
  vec3 sw = sampleTex(uv + vec2(-px.x,  px.y));
  vec3 se = sampleTex(uv + vec2( px.x,  px.y));

  // Local neighborhood min/max for artifact-free CAS clamping
  vec3 mn = min(min(min(n, s), min(w, e)), c);
  vec3 mx = max(max(max(n, s), max(w, e)), c);
  vec3 mn2 = min(mn, min(min(nw, ne), min(sw, se)));
  vec3 mx2 = max(mx, max(max(nw, ne), max(sw, se)));
  mn = 0.5 * (mn + mn2);
  mx = 0.5 * (mx + mx2);

  // Adaptive sharpening weight (stronger on soft/blurry edges, zero on flat noise)
  vec3 rcpMx = 1.0 / max(mx, vec3(0.001));
  vec3 amp = clamp(min(mn, 2.0 - mx) * rcpMx, 0.0, 1.0);
  amp = sqrt(amp);

  float peak = mix(-0.125, -0.22, clamp(uStrength, 0.0, 1.0));
  vec3 wCas = amp * peak;
  vec3 rcpW = 1.0 / (1.0 + 4.0 * wCas);
  vec3 sharp = clamp((c + (n + s + w + e) * wCas) * rcpW, 0.0, 1.0);

  // Anime4K-style dark ink line push: tighten blurry manga strokes without halos
  float lc = luma(sharp);
  float lMin = min(min(luma(n), luma(s)), min(luma(w), luma(e)));
  float lMax = max(max(luma(n), luma(s)), max(luma(w), luma(e)));
  float edgeContrast = lMax - lMin;

  vec3 result = sharp;

  if (uMode < 1.5) {
    // Mode 1: Anime4K 动漫超清 — crisp line reconstruction + subtle local micro-contrast
    float darkPush = smoothstep(0.06, 0.35, edgeContrast) * (1.0 - smoothstep(0.18, 0.62, lc));
    vec3 darkest = min(c, min(min(n, s), min(w, e)));
    result = mix(sharp, darkest, darkPush * 0.34 * uStrength);
    // Gentle de-blocking on flat areas
    vec3 smoothAvg = (c * 4.0 + (n + s + w + e) * 2.0 + (nw + ne + sw + se)) / 16.0;
    float flatMask = 1.0 - smoothstep(0.015, 0.06, edgeContrast);
    result = mix(result, smoothAvg, flatMask * 0.16 * uStrength);
  } else if (uMode < 2.5) {
    // Mode 2: 日漫墨线精修 — clean muddy grey paper & deepen washed-out ink lines
    vec3 darkest = min(c, min(min(n, s), min(w, e)));
    float darkPush = smoothstep(0.04, 0.28, edgeContrast) * (1.0 - smoothstep(0.25, 0.72, lc));
    result = mix(sharp, darkest, darkPush * 0.45 * uStrength);
    // Levels stretch: lift muddy paper (>0.82) to crisp white, deepen grey ink (<0.28)
    result = clamp((result - vec3(0.06 * uStrength)) / max(1.0 - 0.14 * uStrength, 0.5), 0.0, 1.0);
  } else {
    // Mode 3: 彩漫鲜活超清 — crisp edges + perceptual vibrance boost
    float avg = (result.r + result.g + result.b) / 3.0;
    float sat = max(result.r, max(result.g, result.b)) - min(result.r, min(result.g, result.b));
    float vib = (1.0 - sat) * 0.24 * uStrength;
    result = clamp(mix(vec3(avg), result, 1.0 + vib), 0.0, 1.0);
    // Subtle S-curve contrast
    vec3 scurve = result * result * (3.0 - 2.0 * result);
    result = mix(result, scurve, 0.16 * uStrength);
  }

  fragColor = vec4(result, 1.0);
}
