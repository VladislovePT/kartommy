#version 460 core
precision highp float;
#include <flutter/runtime_effect.glsl>

// Bends what is behind a rounded pane towards its edge, the way thick glass
// does, and splits the colours a little there. All lengths are in pixels of
// the screen.
uniform vec2 uSize;    // Set by the engine: the size of uBehind.
uniform vec4 uPane;    // Left, top, width, height.
uniform float uRadius;
uniform float uBevel;  // How wide the bent edge is.
uniform float uBend;   // How far the picture moves at the very edge.
uniform float uColour; // Above 1 makes colours stronger.
uniform sampler2D uBehind;

out vec4 fragColor;

vec4 behind(vec2 p) {
  vec2 uv = clamp(p, vec2(0.5), uSize - 0.5) / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uBehind, uv);
}

void main() {
  vec2 at = FlutterFragCoord().xy;
  vec2 mid = uPane.xy + uPane.zw * 0.5;
  vec2 q = at - mid;
  vec2 corner = abs(q) - (uPane.zw * 0.5 - uRadius);
  float inside = -(length(max(corner, 0.0)) + min(max(corner.x, corner.y), 0.0) - uRadius);
  // Away from the pane's edge, as a rounded rectangle.
  vec2 outward = corner.x > 0.0 && corner.y > 0.0
      ? normalize(corner)
      : (corner.x > corner.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
  outward *= vec2(q.x < 0.0 ? -1.0 : 1.0, q.y < 0.0 ? -1.0 : 1.0);

  float t = clamp(1.0 - inside / uBevel, 0.0, 1.0);
  vec2 shift = outward * (1.0 - sqrt(1.0 - t * t)) * uBend;
  vec4 colour = behind(at - shift);
  colour.r = behind(at - shift * 1.12).r;
  colour.b = behind(at - shift * 0.88).b;
  float grey = dot(colour.rgb, vec3(0.299, 0.587, 0.114));
  colour.rgb = clamp(mix(vec3(grey), colour.rgb, uColour), 0.0, 1.0);
  fragColor = colour;
}
