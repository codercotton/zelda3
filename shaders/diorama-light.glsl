// Diorama, pass 1 of 2 (diorama.glslp): light and shadow, one time for each game pixel.
//
// The game gives the world without its HUD in WorldTexture (Ppu.worldOffset in snes/ppu.h). The
// alpha of a pixel names its layer, so this pass knows the characters from the ground.
//
// The numbers are: default, minimum, maximum, step. A default of 0 turns that part off.
#pragma parameter SHADOW "Cast shadows" 0.42 0.0 0.8 0.02
#pragma parameter RELIEF "Relief of the ground" 0.4 0.0 0.6 0.02
#pragma parameter LIGHT "Light, near to far" 0.12 0.0 0.2 0.01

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
precision highp int;
uniform highp sampler2D WorldTexture;
uniform int HasWorld;
uniform float SHADOW;
uniform float RELIEF;
uniform float LIGHT;
in highp vec2 uv;
out vec4 FragColor;

const int kGround = 0, kSky = 1, kOverhead = 2, kSprite = 3;

vec4 World(ivec2 p) {
  return texelFetch(WorldTexture, clamp(p, ivec2(0), ivec2(TextureSize) - 1), 0);
}

// The upper 4 bits of the tag are the priority, the lower 4 bits are the layer.
int Kind(vec4 world) {
  int tag = int(world.a * 255.0 + 0.5), layer = tag & 15;
  return layer == 4 || layer == 6 ? kSprite : layer == 5 ? kSky : tag >= 0xb0 ? kOverhead : kGround;
}

bool IsSprite(ivec2 p) {
  return Kind(World(p)) == kSprite;
}

float Luma(vec4 c) {
  return dot(c.rgb, vec3(0.299, 0.587, 0.114));
}

// The shadow of the characters. Each one is a cutout that stands on its lowest pixel, and the
// light comes from the top left. The point of the cutout that is h pixels high puts its shadow
// 0.6 h to the right of its foot and 0.3 h below it. So look for a point and its foot, for
// each height. Small things and what hangs beside a body (an arm, a sword) have no foot.
float CastShadow(ivec2 p) {
  for (int h = 1; h <= 28; h++) {
    ivec2 foot = p - ivec2(vec2(0.6, 0.3) * float(h) + 0.5);
    if (IsSprite(foot) && IsSprite(foot - ivec2(0, h)) && IsSprite(foot - ivec2(0, 5)) &&
        !IsSprite(foot + ivec2(0, 2)) && !IsSprite(foot + ivec2(-4, 4)) && !IsSprite(foot + ivec2(4, 4)))
      return 1.0 - 0.5 * float(h) / 28.0;
  }
  return 0.0;
}

// The shadow of what Link can walk behind (roofs, the tops of statues) on what is right below.
float EaveShadow(ivec2 p) {
  for (int i = 1; i <= 4; i++)
    if (Kind(World(p - ivec2(0, i))) == kOverhead)
      return 0.8 - 0.15 * float(i);
  return 0.0;
}

// How much darker the ground is at p than |here|. A character there does not count, and
// neither does blue: that is water or sky, and it lies below the ground, not above it.
float Drop(float here, ivec2 p) {
  vec4 c = World(p);
  float blue = smoothstep(0.08, 0.2, c.b - c.r);
  return Kind(c) == kSprite ? 0.0 : smoothstep(0.15, 0.6, here - Luma(c)) * (1.0 - blue);
}

void main() {
  ivec2 p = ivec2(uv * TextureSize);
  vec4 world = World(p);
  int kind = Kind(world);
  float light = 1.0 + mix(-LIGHT, LIGHT, uv.y);

  if (kind == kGround || kind == kOverhead) {
    // The ground has no depth of its own, so brightness stands in for it: a much darker pixel
    // (an outline, a wall) stands above this one. Between two of them there is no shadow.
    float here = Luma(world);
    float shine = Drop(here, p + 1);
    float shade = max(Drop(here, p - 1), 0.6 * Drop(here, p - 2)) * (1.0 - max(shine, Drop(here, p + 2)));
    light += RELIEF * (0.5 * shine - shade);
    float shadow = kind == kGround ? max(CastShadow(p), EaveShadow(p)) : CastShadow(p);
    light *= 1.0 - SHADOW * shadow;
  }
  FragColor = vec4(HasWorld != 0 ? world.rgb * light : world.rgb, 1.0);
}

#endif
