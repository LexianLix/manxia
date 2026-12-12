#include <flutter/runtime_effect.glsl>

// Manxia 120Hz GPU AI Super-Resolution Filter (ui.ImageFilter.shader)
// Uses Flutter's automatic physical-pixel uSize + uInput binding so UV
// coordinates are 100% pixel-exact across all DPRs, scroll offsets, and zooms.
uniform vec2 uSize;
uniform float uMode;      // 1.0 = AI 动漫超清, 2.0 = 日漫墨线精修, 3.0 = 彩漫鲜活超清
uniform float uStrength;  // 0.0 .. 1.0
uniform sampler2D uInput;

out vec4 fragColor;

float luma(vec3 c) {
  return dot(c, vec3(0.299, 0.587, 0.114));
}

vec4 sampleAt(vec2 uv) {
  return texture(uInput, clamp(uv, vec2(0.0005), vec2(0.9995)));
}

void main() {
  vec2 uv = FlutterFragCoord().xy / max(uSize, vec2(1.0));
  #ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
  #endif

  vec2 px = 1.0 / max(uSize, vec2(1.0));

  vec4 center = sampleAt(uv);
  vec3 c  = center.rgb;
  vec3 n  = sampleAt(uv + vec2(0.0, -px.y)).rgb;
  vec3 s  = sampleAt(uv + vec2(0.0,  px.y)).rgb;
  vec3 w  = sampleAt(uv + vec2(-px.x, 0.0)).rgb;
  vec3 e  = sampleAt(uv + vec2( px.x, 0.0)).rgb;
  vec3 nw = sampleAt(uv + vec2(-px.x, -px.y)).rgb;
  vec3 ne = sampleAt(uv + vec2( px.x, -px.y)).rgb;
  vec3 sw = sampleAt(uv + vec2(-px.x,  px.y)).rgb;
  vec3 se = sampleAt(uv + vec2( px.x,  px.y)).rgb;

  // Local neighborhood min/max (protects small dialogue text from halo/ringing)
  vec3 mn = min(c, min(min(n, s), min(w, e)));
  vec3 mx = max(c, max(max(n, s), max(w, e)));
  vec3 mnAll = min(mn, min(min(nw, ne), min(sw, se)));
  vec3 mxAll = max(mx, max(max(nw, ne), max(sw, se)));

  // High-frequency & micro-contrast detail extraction (ZERO blur mixing!)
  vec3 avgCross = 0.25 * (n + s + w + e);
  vec3 avgDiag  = 0.25 * (nw + ne + sw + se);
  vec3 detail1  = c - avgCross;
  vec3 detail2  = c - avgDiag;

  float span = luma(mxAll) - luma(mnAll);
  float strength = clamp(uStrength, 0.0, 1.0);

  // Adaptive gain: boost soft blurry edges strongly, restrain already-sharp
  // black-on-white text edges so characters remain razor-clean.
  float adaptive = mix(1.85, 0.65, smoothstep(0.28, 0.82, span));
  // Ignore microscopic flat-area JPEG noise (< 0.015 luma span)
  float noiseGate = smoothstep(0.012, 0.045, span);
  float gain = adaptive * noiseGate * strength;

  vec3 sharpened = c + detail1 * gain + detail2 * (gain * 0.35);
  // Clamp tightly near local extrema so there is zero ringing or haloing
  vec3 headroom = vec3(0.05 * strength);
  vec3 result = clamp(sharpened, max(vec3(0.0), mnAll - headroom), min(vec3(1.0), mxAll + headroom));

  if (uMode > 1.5 && uMode < 2.5) {
    // Mode 2: 日漫墨线精修 — clean muddy grey paper & crisp black ink lines
    float lo = 0.05 * strength;
    float hi = 1.0 - 0.06 * strength;
    result = clamp((result - vec3(lo)) / max(hi - lo, 0.5), 0.0, 1.0);
  } else if (uMode >= 2.5) {
    // Mode 3: 彩漫鲜活超清 — crisp edges + gentle perceptual vibrance
    float avg = (result.r + result.g + result.b) / 3.0;
    float sat = max(result.r, max(result.g, result.b)) - min(result.r, min(result.g, result.b));
    float vib = (1.0 - sat) * 0.22 * strength;
    result = clamp(mix(vec3(avg), result, 1.0 + vib), 0.0, 1.0);
  }

  fragColor = vec4(clamp(result, 0.0, 1.0), center.a);
}
