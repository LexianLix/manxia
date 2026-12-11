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

  float edge = 1.0 - smoothstep(0.0, max(1.0, radius * .68), -distance);
  float rim = 1.0 - smoothstep(0.0, max(1.5, radius * .24), -distance);
  vec2 shift = gradient * edge * edge * uStrength * min(radius, 15.0) / uSize;
  float dispersionScale = edge * edge * uStrength * 0.24;

  if (uLensMode > .5) {
    vec2 delta = point - uLensCenter;
    float relative = clamp(length(delta) / max(uRadius, 1.0), 0.0, 1.0);
    float bend = 1.0 - sqrt(max(0.0, 1.0 - relative * relative));
    shift = delta * min(bend, .85) * uStrength / uSize;
    dispersionScale = relative * relative * uStrength * 0.34;
  }

  #ifdef IMPELLER_TARGET_OPENGLES
  shift.y = -shift.y;
  #endif

  bool floating = uLensMode < -.5;
  vec2 samplePoint = uv - shift;
  vec2 disp = shift * clamp(dispersionScale, 0.0, 0.42);

  vec4 c;
  if (floating) {
    vec2 blurRadius = min(uLensCenter.x, 20.0) / uSize;
    vec4 center = frost(samplePoint, blurRadius);
    float r = sampleBackdrop(samplePoint + disp).r;
    float b = sampleBackdrop(samplePoint - disp).b;
    c = vec4(mix(center.r, r, .32 * edge), center.g, mix(center.b, b, .32 * edge), center.a);
  } else {
    float r = sampleBackdrop(samplePoint + disp).r;
    vec4 g = sampleBackdrop(samplePoint);
    float b = sampleBackdrop(samplePoint - disp).b;
    c = vec4(mix(g.r, r, .45), g.g, mix(g.b, b, .45), g.a);
  }

  vec2 lightDir = normalize(vec2(-.58 + uTilt.x * .42, -1.0 + uTilt.y * .32));
  float spec = max(0.0, dot(gradient, lightDir));
  float counterSpec = max(0.0, dot(gradient, -lightDir));
  float fresnel = edge * spec * (floating ? .16 : .085);
  float crispRim = rim * pow(spec, 2.2) * (floating ? .22 : .10);
  float caustic = rim * pow(counterSpec, 2.5) * (floating ? .07 : .03);

  fragColor = vec4(clamp(c.rgb + fresnel + crispRim + caustic, 0.0, 1.0), c.a);
}
