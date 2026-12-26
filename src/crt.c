// CRT filters (key CrtFilter): the frame as an old screen shows it. They draw with what every SDL
// renderer has, so they are the same on each device, with no shader:
// - the frame, and once more on top of itself for the light that the next layers take;
// - a dark line between the lines of the frame (g_lines: four texels for each line, so the GPU
//   makes the slope between them);
// - the glass, pixel for pixel on the screen (g_glass): the red, green and blue stripes, and for
//   the television its round corners and darker edges.
// The television's picture bends outward: its layers draw on a grid of triangles.
#include <math.h>
#include <SDL.h>
#include "types.h"
#include "util.h"
#include "crt.h"

typedef struct CrtLook {
  float lines;    // how dark it is between two lines, 0 to 1
  float stripes;  // how much of the other two colors a stripe takes, 0 to 1
  float light;    // the part of the frame that is added again, 0 to 1
  float bend;     // how far the corners go in
  bool slots;     // the stripes are in short pieces
} CrtLook;

static const CrtLook kCrtLooks[kCrt_Count] = {
  [kCrt_Scanlines] = { 0.36f, 0, 0.08f, 0, false },
  [kCrt_Monitor] = { 0.36f, 0.18f, 0.12f, 0, false },
  [kCrt_Television] = { 0.32f, 0.18f, 0.12f, 0.03f, true },
};

enum { kGridX = 32, kGridY = 24 };

static SDL_Texture *g_lines, *g_glass;
static int g_lines_n, g_glass_w, g_glass_h, g_glass_filter;
static float g_lines_dark;

static SDL_Texture *NewLayer(SDL_Renderer *renderer, SDL_Texture *old, int w, int h, const uint32 *pixels, SDL_ScaleMode mode) {
  if (old)
    SDL_DestroyTexture(old);
  SDL_Texture *t = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STATIC, w, h);
  if (t) {
    SDL_UpdateTexture(t, NULL, pixels, w * 4);
    SDL_SetTextureBlendMode(t, SDL_BLENDMODE_MOD);
    SDL_SetTextureScaleMode(t, mode);
  }
  return t;
}

static uint32 Gray(float v) {
  return 0xff000000 | (uint32)(v * 255 + 0.5f) * 0x10101;
}

static void MakeLines(SDL_Renderer *renderer, int n, float dark) {
  uint32 *p = malloc(n * 4 * sizeof(uint32));
  for (int i = 0; i < n * 4; i++)
    p[i] = Gray((i & 3) == 0 || (i & 3) == 3 ? 1 - dark : 1);
  g_lines = NewLayer(renderer, g_lines, 1, n * 4, p, SDL_ScaleModeLinear);
  g_lines_n = n, g_lines_dark = dark;
  free(p);
}

// How much light of the glass's edge gets through at a place, -1 to 1 on both axes.
static float EdgeLight(float x, float y, float aspect, float bend) {
  float bx = x * (1 + bend * y * y), by = y * (1 + bend * x * x), r = 0.08f;
  float dx = fmaxf(fabsf(bx) * aspect - (aspect - r), 0), dy = fmaxf(fabsf(by) - (1 - r), 0);
  float in = (r - sqrtf(dx * dx + dy * dy)) / 0.012f;
  return fminf(fmaxf(in, 0), 1) * (1 - 0.13f * (bx * bx + by * by));
}

static void MakeGlass(SDL_Renderer *renderer, int w, int h, int filter) {
  const CrtLook *look = &kCrtLooks[filter];
  // One red, green and blue stripe together: about 480 of them on the height of the screen.
  int period = IntMax(3, (h + 240) / 480);
  uint32 *p = malloc((size_t)w * h * sizeof(uint32));
  if (!p)
    return;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      float at = (float)(x % period) * 3 / period, step = 3.0f / period, rgb[3], light = 1;
      if (look->slots && (y + (x / period & 1) * period) % (2 * period) < (period + 2) / 4)
        light -= look->stripes;
      if (look->bend)
        light *= EdgeLight((x + 0.5f) * 2 / w - 1, (y + 0.5f) * 2 / h - 1, (float)w / h, look->bend);
      for (int c = 0; c < 3; c++) {
        float cover = fmaxf(fminf(at + step, c + 1) - fmaxf(at, c), 0) / step;
        rgb[c] = light * (1 - look->stripes * (1 - cover)) * 255 + 0.5f;
      }
      p[(size_t)y * w + x] = 0xff000000 | (uint32)rgb[0] << 16 | (uint32)rgb[1] << 8 | (uint32)rgb[2];
    }
  }
  g_glass = NewLayer(renderer, g_glass, w, h, p, SDL_ScaleModeNearest);
  g_glass_w = w, g_glass_h = h, g_glass_filter = filter;
  free(p);
}

// Draws a part of a texture on the whole picture, bent as the glass.
static void DrawLayer(SDL_Renderer *renderer, SDL_Texture *t, const SDL_Rect *src, float light, float w, float h, float bend) {
  static SDL_Vertex vertices[(kGridY + 1) * (kGridX + 1)];
  static int indices[kGridY * kGridX * 6];
  uint8 c = (uint8)(light * 255);
  if (!bend) {
    SDL_SetTextureColorMod(t, c, c, c);
    SDL_RenderCopy(renderer, t, src, NULL);
    SDL_SetTextureColorMod(t, 255, 255, 255);
    return;
  }
  int tw, th;
  SDL_QueryTexture(t, NULL, NULL, &tw, &th);
  float u = src ? (float)src->w / tw : 1, v = src ? (float)src->h / th : 1;
  int n = 0;
  for (int i = 0; i <= kGridY; i++) {
    for (int j = 0; j <= kGridX; j++) {
      float x = j * 2.0f / kGridX - 1, y = i * 2.0f / kGridY - 1;
      vertices[i * (kGridX + 1) + j] = (SDL_Vertex) {
        { (x * (1 - bend * y * y) + 1) * w / 2, (y * (1 - bend * x * x) + 1) * h / 2 },
        { c, c, c, 255 }, { u * j / kGridX, v * i / kGridY } };
      if (i < kGridY && j < kGridX) {
        int a = i * (kGridX + 1) + j, b = a + kGridX + 1;
        int corners[6] = { a, a + 1, b, b, a + 1, b + 1 };
        memcpy(&indices[n], corners, sizeof(corners));
        n += 6;
      }
    }
  }
  SDL_RenderGeometry(renderer, t, vertices, (kGridX + 1) * (kGridY + 1), indices, n);
}

void Crt_Draw(SDL_Renderer *renderer, SDL_Texture *frame, const SDL_Rect *src, int filter) {
  const CrtLook *look = &kCrtLooks[filter];
  SDL_Rect view;
  float scale_x, scale_y;
  SDL_RenderGetViewport(renderer, &view);
  SDL_RenderGetScale(renderer, &scale_x, &scale_y);
  int w = (int)(view.w * scale_x + 0.5f), h = (int)(view.h * scale_y + 0.5f);
  if (w <= 0 || h <= 0)
    return;
  // The maps and menus have four rows for each line of the game.
  int n = src->h > 2 * 240 ? src->h / 4 : src->h;
  // With fewer than 3 pixels for a line, the lines would make a pattern of their own.
  float dark = look->lines * fminf(fmaxf((float)h / n - 2, 0), 1);
  if (!g_lines || n != g_lines_n || dark != g_lines_dark)
    MakeLines(renderer, n, dark);
  if (look->stripes && (!g_glass || w != g_glass_w || h != g_glass_h || filter != g_glass_filter))
    MakeGlass(renderer, w, h, filter);

  if (look->stripes)
    SDL_SetTextureScaleMode(frame, SDL_ScaleModeLinear);
  DrawLayer(renderer, frame, src, 1, view.w, view.h, look->bend);
  // Only a little: more of it turns the bright colors white.
  SDL_SetTextureBlendMode(frame, SDL_BLENDMODE_ADD);
  DrawLayer(renderer, frame, src, look->light, view.w, view.h, look->bend);
  SDL_SetTextureBlendMode(frame, SDL_BLENDMODE_NONE);
  if (g_lines)
    DrawLayer(renderer, g_lines, NULL, 1, view.w, view.h, look->bend);
  if (look->stripes && g_glass)
    DrawLayer(renderer, g_glass, NULL, 1, view.w, view.h, 0);
}

void Crt_Destroy(void) {
  SDL_DestroyTexture(g_lines);
  SDL_DestroyTexture(g_glass);
  g_lines = g_glass = NULL;
}
