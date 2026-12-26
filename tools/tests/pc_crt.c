// Checks the CRT filters (src/crt.c): no window shows, and no game data is needed.
// usage: pc_crt [gpu]    (with SDL's software renderer, or with the computer's own)
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <SDL.h>
#include "../../src/crt.h"

static int g_failed;
static SDL_Renderer *g_gpu;
static const char *g_now;

static void Check(int ok, const char *what) {
  if (!ok)
    printf("FAILED  %s: %s\n", g_now, what), g_failed++;
}

typedef struct Out { SDL_Surface *s; SDL_Renderer *r; } Out;

static SDL_Texture *g_target;

static Out NewOut(int w, int h) {
  Out o = { SDL_CreateRGBSurfaceWithFormat(0, w, h, 32, SDL_PIXELFORMAT_ARGB8888), NULL };
  if (g_gpu) {
    o.r = g_gpu;
    SDL_SetRenderTarget(g_gpu, NULL);
    SDL_DestroyTexture(g_target);
    g_target = SDL_CreateTexture(g_gpu, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_TARGET, w, h);
    SDL_SetRenderTarget(g_gpu, g_target);
  } else {
    o.r = SDL_CreateSoftwareRenderer(o.s);
  }
  return o;
}

static void FreeOut(Out o) {
  Crt_Destroy();
  if (!g_gpu)
    SDL_DestroyRenderer(o.r);
  SDL_FreeSurface(o.s);
}

// A frame of one color. Past the frame the texture is blue:
// none of it may show. One more row and column has the frame's color, as SdlRenderer_EndDraw does.
static void Draw(Out o, int w, int h, uint32_t color, int filter) {
  SDL_Texture *t = SDL_CreateTexture(o.r, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, w + 50, h + 50);
  uint32_t *p = malloc((w + 50) * (h + 50) * 4);
  for (int y = 0; y < h + 50; y++) {
    for (int x = 0; x < w + 50; x++)
      p[y * (w + 50) + x] = x <= w && y <= h ? color : 0xff0000ff;
  }
  SDL_UpdateTexture(t, NULL, p, (w + 50) * 4);
  SDL_SetRenderDrawColor(o.r, 0, 0, 0, 255);
  SDL_RenderClear(o.r);
  Crt_Draw(o.r, t, &(SDL_Rect) { 0, 0, w, h }, filter);
  SDL_ClearError();
  if (g_gpu) {
    // With a logical size it reads only the picture, not the bars.
    int lw, lh;
    SDL_RenderGetLogicalSize(o.r, &lw, &lh);
    SDL_RenderSetLogicalSize(o.r, 0, 0);
    SDL_RenderReadPixels(o.r, NULL, SDL_PIXELFORMAT_ARGB8888, o.s->pixels, o.s->pitch);
    SDL_RenderSetLogicalSize(o.r, lw, lh);
  } else {
    SDL_RenderPresent(o.r);
  }
  Check(!*SDL_GetError(), SDL_GetError());
  SDL_DestroyTexture(t);
  free(p);
}

// The mean of a color channel (0 blue, 1 green, 2 red) in a part of the picture.
static float Mean(Out o, int x0, int y0, int w, int h, int channel) {
  double sum = 0;
  for (int y = y0; y < y0 + h; y++) {
    for (int x = x0; x < x0 + w; x++)
      sum += ((uint8_t *)o.s->pixels)[y * o.s->pitch + x * 4 + channel];
  }
  return sum / ((double)w * h);
}

// The filter keeps two textures. After a change they must be as new ones.
static void CheckLikeNew(Out o, int filter, const char *what) {
  size_t size = (size_t)o.s->pitch * o.s->h;
  Draw(o, 224, 398, 0xffcef7d6, filter);
  void *kept = SDL_memcpy(malloc(size), o.s->pixels, size);
  Crt_Destroy();
  Draw(o, 224, 398, 0xffcef7d6, filter);
  Check(!memcmp(kept, o.s->pixels, size), what);
  free(kept);
}

int main(int argc, char **argv) {
  static const int kScreens[][2] = { { 1280, 800 }, { 1920, 1080 }, { 2622, 1206 }, { 640, 448 } };
  static const int kFrames[][3] = { { 398, 224, 224 }, { 596, 336, 336 }, { 796, 448, 448 }, { 1592, 896, 224 } };
  static const char *const kNames[] = { "off", "scanlines", "monitor", "television" };
  if (argc > 1) {
    SDL_Init(SDL_INIT_VIDEO);
    SDL_Window *window = SDL_CreateWindow("", 0, 0, 64, 64, SDL_WINDOW_HIDDEN);
    g_gpu = SDL_CreateRenderer(window, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_TARGETTEXTURE);
    if (!g_gpu)
      return printf("No renderer: %s\n", SDL_GetError()), 1;
  }
  for (int s = 0; s < 4; s++) {
    int w = kScreens[s][0], h = kScreens[s][1];
    Out o = NewOut(w, h);
    for (int filter = kCrt_Scanlines; filter < kCrt_Count; filter++) {
      for (int f = 0; f < 4; f++) {
        char now[100];
        snprintf(now, sizeof(now), "%s, a frame of %d by %d on %d by %d", kNames[filter], kFrames[f][0], kFrames[f][1], w, h);
        g_now = now;
        Draw(o, kFrames[f][0], kFrames[f][1], 0xffcef7d6, filter);
        int cx = w / 2 - 60, cy = h / 2 - 60;
        float r = Mean(o, cx, cy, 120, 120, 2), g = Mean(o, cx, cy, 120, 120, 1), b = Mean(o, cx, cy, 120, 120, 0);
        Check(g > 0.7f * 0xf7 && g <= 0xf7 * 1.09f, "the picture is much darker or brighter");
        Check(g > r * 1.08f && g > b * 1.05f, "the pale green loses its color");
        // Each line of the game has its dark edge, or no line at all when the screen is too coarse.
        float lines = (float)h / kFrames[f][2], low = 1e9f, high = 0;
        for (int y = cy; y < cy + 40; y++) {
          float m = Mean(o, w / 4, y, w / 2, 1, 1);
          low = SDL_min(low, m), high = SDL_max(high, m);
        }
        Check(lines < 3 || low < 0.86f * high, "no lines");
        Check(lines > 2 || filter == kCrt_Television || low > 0.97f * high, "lines on a screen that is too coarse for them");
        // No pattern of its own: strips of some lines are all as bright. The software renderer draws
        // a bent layer with no smoothing, so its strips differ more.
        int strip = (int)(lines * 8 + 0.5f), n = h / 2 / strip;
        low = 1e9f, high = 0;
        for (int i = 0; i < n; i++) {
          float m = Mean(o, w / 2 - 30, h / 4 + i * strip, 60, strip, 1);
          low = SDL_min(low, m), high = SDL_max(high, m);
        }
        Check(low > (g_gpu || filter != kCrt_Television ? 0.95f : 0.9f) * high, "wide dark and light strips");
        int corner = Mean(o, 0, 0, 4, 4, 1) + Mean(o, w - 4, h - 4, 4, 4, 1);
        Check((corner < 4) == (filter == kCrt_Television), "the corners");
        for (int side = 0; side < 4; side++) {
          int x = side == 0 ? 2 : side == 1 ? w - 8 : w / 2, y = side == 2 ? 2 : side == 3 ? h - 8 : h / 2;
          Check(Mean(o, x, y, 6, 6, 1) > 60 && Mean(o, x, y, 6, 6, 1) > Mean(o, x, y, 6, 6, 0), "the edge is not the frame's edge");
        }
      }
    }
    FreeOut(o);
  }
  // A window of another shape: the bars stay black, and the picture is in the middle.
  Out o = NewOut(1000, 1000);
  for (int filter = kCrt_Scanlines; filter < kCrt_Count; filter++) {
    g_now = kNames[filter];
    SDL_RenderSetLogicalSize(o.r, 398, 224);
    Crt_Destroy();
    Draw(o, 398, 224, 0xffffffff, filter);
    Check(Mean(o, 0, 0, 1000, 215, 1) == 0 && Mean(o, 0, 785, 1000, 215, 1) == 0, "something draws on the bars");
    Check(Mean(o, 450, 230, 100, 540, 1) > 150, "no picture between the bars");
    SDL_RenderSetLogicalSize(o.r, 224, 398);
    CheckLikeNew(o, filter, "the window has a new shape, and the picture is still made for the old one");
    CheckLikeNew(o, filter % (kCrt_Count - 1) + 1, "the filter before this one still shows");
  }
  FreeOut(o);
  if (g_failed)
    printf("%d checks failed.\n", g_failed);
  else
    printf("All checks passed.\n");
  return g_failed != 0;
}
