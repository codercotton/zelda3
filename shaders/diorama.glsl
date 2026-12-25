// Diorama: a subtle pseudo-3D look for the finished frame, in one pass.
//
// Use it with these keys in the [Graphics] part of the settings file:
//   OutputMethod = OpenGL
//   Shader = shaders/diorama.glsl
//
// It does three things:
//   Tilt:   the frame leans back like a tabletop, so the far (top) edge is a little narrower.
//   Relief: dark outlines and walls stand up from the ground. The light comes from the top
//           left: the ground on that side gets a thin highlight, the other side a short shadow.
//   Light:  the near edge is a little brighter than the far edge.
//
// The pixels stay readable because relief and light are worked out once for each game pixel,
// never inside one, and the tilt only blends the one screen pixel where two game pixels meet.
// There is no blur: the hearts and the dialogue are at the top and the bottom of the frame,
// where a tilt-shift blur would go.
//
// The numbers are: default, minimum, maximum, step. A default of 0 turns that part off.
#pragma parameter TILT "Tilt" 0.03 0.0 0.05 0.002
#pragma parameter RELIEF "Relief" 0.45 0.0 0.6 0.02
#pragma parameter LIGHT "Light" 0.14 0.0 0.2 0.01

uniform highp vec2 TextureSize;  // the frame, in game pixels

#ifdef VERTEX

in vec2 VertexCoord;
in vec2 TexCoord;
out highp vec2 uv;

void main() {
  gl_Position = vec4(VertexCoord * 2.0 - 1.0, 0.0, 1.0);
  uv = TexCoord;
}

#else

precision highp float;
uniform sampler2D Texture;
uniform float TILT;
uniform float RELIEF;
uniform float LIGHT;
in highp vec2 uv;  // 0,0 is the top left corner
out vec4 FragColor;

vec3 Pixel(ivec2 p) {
  return texelFetch(Texture, clamp(p, ivec2(0), ivec2(TextureSize) - 1), 0).rgb;
}

float Luma(ivec2 p) {
  return dot(Pixel(p), vec3(0.299, 0.587, 0.114));
}

// One game pixel with its light and shadow. The frame has no depth, so brightness stands in
// for it: a much darker pixel stands above this one. A pixel with darker ones on both sides is
// part of a thin stroke, such as a letter or a number. It gets no shadow, so text stays bright.
vec3 LitPixel(ivec2 p) {
  float here = Luma(p);
  vec4 drop = here - vec4(Luma(p - 1), Luma(p - 2), Luma(p + 1), Luma(p + 2));
  drop = smoothstep(0.15, 0.6, drop);
  float shadow = max(drop.x, 0.6 * drop.y) * (1.0 - max(drop.z, drop.w));
  float shine = drop.z;
  float light = mix(-LIGHT, LIGHT, (float(p.y) + 0.5) / TextureSize.y);
  return Pixel(p) * (1.0 + light + RELIEF * (0.5 * shine - shadow));
}

void main() {
  // The tabletop: x and y are -1 to 1, with y = 1 at the far edge. The near edge and the
  // height of the picture stay as they are.
  vec2 s = vec2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  float w = 1.0 - TILT * s.y;
  vec2 q = vec2(s.x * (1.0 + TILT), s.y - TILT) / w;
  vec2 at = vec2(q.x + 1.0, 1.0 - q.y) * 0.5 * TextureSize;

  // Sharp pixels: blend two neighbors only across the one screen pixel where they meet.
  vec2 size = clamp(fwidth(at), 1e-4, 1.0);
  vec2 corner = floor(at - 0.5);
  vec2 blend = clamp((at - 0.5 - corner - 0.5) / size + 0.5, 0.0, 1.0);
  ivec2 p = ivec2(corner);
  vec3 color = mix(mix(LitPixel(p), LitPixel(p + ivec2(1, 0)), blend.x),
                   mix(LitPixel(p + ivec2(0, 1)), LitPixel(p + 1), blend.x), blend.y);

  // Black beside the narrow far edge, with a smooth border.
  float inside = clamp((TextureSize.x * 0.5 - abs(at.x - TextureSize.x * 0.5)) / size.x + 0.5, 0.0, 1.0);
  FragColor = vec4(color * inside, 1.0);
}

#endif
