#include <flutter/runtime_effect.glsl>
uniform vec2 uSize;
uniform float uStrength;
uniform float uRadius;
uniform float uLensMode;
uniform vec2 uLensCenter;
uniform vec2 uTilt;
uniform sampler2D uBackdrop;
out vec4 fragColor;

vec4 sampleBackdrop(vec2 uv) {
  return texture(uBackdrop, clamp(uv, 0.001, 0.999));
}

vec4 frost(vec2 uv, vec2 radius) {
  vec2 x = vec2(radius.x, 0.0);
  vec2 y = vec2(0.0, radius.y);
  vec4 color = sampleBackdrop(uv) * 4.0;
  color += (sampleBackdrop(uv + x) + sampleBackdrop(uv - x)
           + sampleBackdrop(uv + y) + sampleBackdrop(uv - y)) * 2.0;
  color += sampleBackdrop(uv + x + y) + sampleBackdrop(uv + x - y)
         + sampleBackdrop(uv - x + y) + sampleBackdrop(uv - x - y);
  return color / 16.0;
}

void main() {
  vec2 point = FlutterFragCoord().xy;
  vec2 uv = point / uSize;
  #ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
  #endif

  vec2 halfSize = uSize * .5;
  float radius = min(uRadius, min(halfSize.x, halfSize.y));
  vec2 p = point - halfSize;
  vec2 corner = abs(p) - (halfSize - vec2(radius));
  float distance = length(max(corner, 0.0)) + min(max(corner.x, corner.y), 0.0) - radius;

  vec2 gradient = sign(p) * normalize(max(corner, vec2(.001)));
  if (corner.x < 0.0 && corner.y < 0.0) {
    gradient = sign(p) * (corner.x > corner.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
  }

  float edge = 1.0 - smoothstep(0.0, max(1.0, radius * .78), -distance);
  float rim = 1.0 - smoothstep(0.0, max(2.0, radius * .22), -distance);
  vec2 shift = gradient * edge * edge * uStrength * min(radius, 22.0) / uSize;
  float dispWeight = edge * edge * uStrength * 0.65;

  if (uLensMode > .5) {
    vec2 delta = point - uLensCenter;
    float relative = clamp(length(delta) / max(uRadius, 1.0), 0.0, 1.0);
    float bend = 1.0 - sqrt(max(0.0, 1.0 - relative * relative));
    shift = delta * min(bend, .92) * (uStrength * 1.25) / uSize;
    dispWeight = relative * relative * uStrength * 0.85;
  }

  #ifdef IMPELLER_TARGET_OPENGLES
  shift.y = -shift.y;
  #endif

  bool floating = uLensMode < -.5;
  vec2 samplePoint = uv - shift;
  vec2 disp = shift * clamp(dispWeight, 0.0, 0.75);

  vec4 c;
  if (floating) {
    vec2 blurRadius = min(uLensCenter.x, 22.0) / uSize;
    vec4 center = frost(samplePoint, blurRadius);
    float r = sampleBackdrop(samplePoint + disp).r;
    float b = sampleBackdrop(samplePoint - disp).b;
    c = vec4(mix(center.r, r, .58 * edge), center.g, mix(center.b, b, .58 * edge), center.a);
  } else {
    float r = sampleBackdrop(samplePoint + disp).r;
    vec4 g = sampleBackdrop(samplePoint);
    float b = sampleBackdrop(samplePoint - disp).b;
    c = vec4(mix(g.r, r, .68), g.g, mix(g.b, b, .68), g.a);
  }

  vec2 lightDir = normalize(vec2(-.55 + uTilt.x * .52, -1.0 + uTilt.y * .42));
  float spec = max(0.0, dot(gradient, lightDir));
  float counterSpec = max(0.0, dot(gradient, -lightDir));
  float fresnel = edge * spec * (floating ? .24 : .12);
  float crispRim = rim * pow(spec, 1.9) * (floating ? .34 : .16);
  float caustic = rim * pow(counterSpec, 2.2) * (floating ? .11 : .05);

  fragColor = vec4(clamp(c.rgb + fresnel + crispRim + caustic, 0.0, 1.0), c.a);
}
